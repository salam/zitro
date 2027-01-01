import CryptoKit
import Foundation

/// What is for sale, as the server says it. The price is never the app's.
struct Ware { let id: String, title: String, seller: String, amount: Int }
/// An offer with a number and an end: this is what gets signed.
struct PayOrder { let id: String, title: String, seller: String, amount: Int, currency: String, expires: Int
    /// The same text as pay_text() in webpage2/api/pay_lib.php, built from what the screen shows.
    var text: String { ["zitro-pay-1", id, seller, title, "\(amount)", currency, "\(expires)"].joined(separator: "\n") }
    init?(_ j: [String: Any]?) {
        guard let j, let i = j["id"] as? String, let t = j["title"] as? String, let s = j["seller"] as? String, let a = j["amount"] as? Int, let c = j["currency"] as? String else { return nil }
        id = i; title = t; seller = s; amount = a; currency = c; expires = j["expires"] as? Int ?? 0
    }
}
struct Receipt { let id: String, title: String, amount: Int, state: String, at: Date }

/// Paying, TEST VERSION without real money (docs/EGG_PAY.md). The card is at Stripe. The egg has a key of its own that signs a purchase after the PIN;
/// here the Secure Enclave of the iPhone stands in for the security chip of the real egg.
@MainActor enum Pay {
    struct State { var ready = false, frozen = false, card = "", most = 0, left = 0, offers: [Ware] = [], receipts: [Receipt] = [], setup = "none" }
    static let server = ProcessInfo.processInfo.environment["PAY_URL"] ?? "https://zitro.spot/api/pay.php"
    /// Tests put their own server in here.
    static var wire: (([String: Any]) async throws -> [String: Any])?

    static func francs(_ a: Int) -> String { String(format: "CHF %d.%02d", a / 100, a % 100) }
    static func spoken(_ a: Int) -> String { a % 100 == 0 ? "\(a / 100) Franken" : "\(a / 100) Franken \(a % 100)" }

    // ---- the key
    private static func make() -> String { if SecureEnclave.isAvailable, let k = try? SecureEnclave.P256.Signing.PrivateKey() { return "se:" + k.dataRepresentation.base64EncodedString() }; return "sw:" + P256.Signing.PrivateKey().rawRepresentation.base64EncodedString() }
    private static func open(_ s: String?) -> (pub: String, sign: (Data) throws -> Data)? {
        guard let s, let d = Data(base64Encoded: String(s.dropFirst(3))) else { return nil }
        if s.hasPrefix("se:") { return (try? SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: d)).map { k in (k.publicKey.x963Representation.base64EncodedString(), { try k.signature(for: $0).derRepresentation }) } }
        return (try? P256.Signing.PrivateKey(rawRepresentation: d)).map { k in (k.publicKey.x963Representation.base64EncodedString(), { try k.signature(for: $0).derRepresentation }) }
    }
    static var pub: String? { open(Secret.get("payKey"))?.pub }
    /// The code that blocks paying from any browser; shown again only after the PIN.
    static var lockCode: String? { Secret.get("payLock") }
    /// Without the key nobody can pay with this egg, whatever the server still knows. Goes together with a forgotten PIN.
    static func forget() { for k in ["payKey", "payLock", "payKeyNew", "payLockNew"] { Secret.set(k, nil) } }

    // ---- the server
    private static func ask(_ e: Egg, _ q: [String: Any]) async throws -> [String: Any] {
        guard !(e.guardian.on && e.guardian.money) else { throw EggError.blocked }      // also when another program leads here
        if let wire { return try await wire(q) }
        guard !Egg.testing || server.hasPrefix("http://127.") else { throw EggError.offline }; guard let key = Plan.key else { throw Trouble.key }
        let body = try JSONSerialization.data(withJSONObject: q); var r = URLRequest(url: URL(string: server)!, timeoutInterval: 30); r.httpMethod = "POST"; r.httpBody = body
        r.setValue(key, forHTTPHeaderField: "X-Zitro-Egg"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        try await e.net.connect("zitro"); try await e.net.pay(body.count + 400); let d: Data, a: URLResponse
        do { (d, a) = try await URLSession.shared.data(for: r) } catch is CancellationError { throw CancellationError() } catch { throw EggError.offline }
        try? await e.net.pay(d.count + 300); let c = (a as? HTTPURLResponse)?.statusCode ?? 0, j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
        if c == 404 && j == nil || c == 503 && j?["error"] as? String == "not_set_up" { throw Trouble.none }; if c == 403 { throw Trouble.key }; if c == 409 { throw Trouble.other }
        guard c == 200, let j else { throw EggError.server(c) }; return j
    }
    enum Trouble: LocalizedError { case none, key, real, other
        var errorDescription: String? { switch self { case .none: "Der Testserver fürs Bezahlen ist noch nicht eingerichtet."; case .key: "Dem Ei fehlt der Schlüssel für zitro.spot."; case .real: "Das ist kein Testserver. Hier wird nicht bezahlt."; case .other: "Sperr zuerst die alte Karte mit dem Sperrcode auf zitro.spot/egg-lock.php" } } }

    static func state(_ e: Egg) async throws -> State {
        let j = try await ask(e, ["do": "state"]); guard j["test"] as? Bool == true else { throw Trouble.real }; var s = State()
        let theirs = j["pub"] as? String
        // The new key counts once the server has the card that belongs to it.
        if let theirs, let n = Secret.get("payKeyNew"), open(n)?.pub == theirs { Secret.set("payKey", n); Secret.set("payLock", Secret.get("payLockNew")); Secret.set("payKeyNew", nil); Secret.set("payLockNew", nil) }
        s.frozen = j["frozen"] as? Bool ?? false; s.ready = j["ready"] as? Bool == true && theirs != nil && theirs == pub; s.setup = j["setup"] as? String ?? "none"
        if let c = j["card"] as? [String: Any] { let n = (c["brand"] as? String ?? "Karte").capitalized, l = c["last4"] as? String ?? ""; s.card = l.isEmpty ? n : "\(n) •••• \(l)" }
        s.most = j["most"] as? Int ?? 0; s.left = j["left"] as? Int ?? 0
        s.offers = (j["offers"] as? [[String: Any]] ?? []).compactMap { o in guard let i = o["id"] as? String, let t = o["title"] as? String, let a = o["amount"] as? Int else { return nil }; return Ware(id: i, title: t, seller: o["seller"] as? String ?? "", amount: a) }
        s.receipts = (j["receipts"] as? [[String: Any]] ?? []).compactMap { o in guard let i = o["id"] as? String, let t = o["title"] as? String, let a = o["amount"] as? Int, let st = o["state"] as? String else { return nil }; return Receipt(id: i, title: t, amount: a, state: st, at: Date(timeIntervalSince1970: o["charged"] as? Double ?? 0)) }
        return s
    }
    /// Starts storing a card: the address of the page where it is entered.
    static func setup(_ e: Egg) async throws -> URL {
        let k = make(); guard let p = open(k)?.pub else { throw EggError.empty }; var q = ["do": "setup", "pub": p]; if let old = open(Secret.get("payKey")) { q["sig"] = try old.sign(Data("zitro-setup-1\n\(p)".utf8)).base64EncodedString() }       // the key that counts allows the new one
        let j = try await ask(e, q)
        guard let u = (j["url"] as? String).flatMap(URL.init), let l = j["lock"] as? String else { throw EggError.empty }; Secret.set("payKeyNew", k); Secret.set("payLockNew", l); return u
    }
    static func order(_ e: Egg, _ o: String) async throws -> PayOrder { guard let r = PayOrder(try await ask(e, ["do": "order", "offer": o])["order"] as? [String: Any]) else { throw EggError.empty }; return r }
    /// Signs exactly what was on the screen. Only the PIN leads here.
    static func sign(_ o: PayOrder) throws -> String { guard let k = open(Secret.get("payKey")) else { throw EggError.empty }; return try k.sign(Data(o.text.utf8)).base64EncodedString() }
    static func send(_ e: Egg, _ id: String, _ sig: String) async throws -> String { try await ask(e, ["do": "pay", "order": id, "sig": sig])["state"] as? String ?? "pending" }
}

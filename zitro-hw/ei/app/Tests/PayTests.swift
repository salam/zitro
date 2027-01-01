import XCTest
import CryptoKit
@testable import ZitroEi

/// Paying, without a server: `wire` plays it, and checks the signature the way the real one does.
@MainActor final class PayTests: XCTestCase {
    private var egg: Egg!, asked: [[String: Any]] = [], pub = "", next = "", lock = "ABCD-EFGH-JKLM", left = 10000, answer = "paid", fail = false, stored = false, frozen = false, receipts: [[String: Any]] = []
    private let kino: [String: Any] = ["id": "0123", "title": "Testkino, 1 Platz", "seller": "Zitro Testkasse", "amount": 1800, "currency": "chf", "expires": 1_900_000_000]
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Codes.reset(); egg = Egg(); egg.net.mode = .wifi; Pay.wire = { [unowned self] in try serve($0) } }
    override func tearDown() async throws { Pay.wire = nil; Codes.reset() }
    private func serve(_ q: [String: Any]) throws -> [String: Any] {
        asked.append(q); if fail { throw EggError.offline }
        switch q["do"] as? String {
        case "setup": next = q["pub"] as! String; return ["url": "https://zitro.spot/egg-lock.php?go=ABCDEFGHJKLM", "lock": lock]
        case "order": return ["order": kino]
        case "pay": return ["state": answer]
        default: var setup = "none"; if !next.isEmpty { setup = stored ? "done" : "waiting"; if stored { pub = next; next = ""; frozen = false } }; let r = !pub.isEmpty && !frozen
            return ["test": true, "ready": r, "frozen": frozen, "setup": setup, "pub": r ? pub : NSNull(), "card": r ? ["brand": "visa", "last4": "4242"] : NSNull(), "most": 5000, "left": left, "offers": [["id": "kino", "title": "Testkino, 1 Platz", "seller": "Zitro Testkasse", "amount": 1800], ["id": "festival", "title": "Testfestival, 1 Tag", "seller": "Zitro Testkasse", "amount": 6500]], "receipts": receipts] }
    }
    private func until(_ n: String, _ s: Double = 6, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { egg.top.tick(); try? await Task.sleep(for: .milliseconds(30)) }; XCTAssertTrue(f(), n) }
    private func pin(_ w: Wallet, _ p: String) { for c in p { w.type(String(c)) } }
    private var pays: [[String: Any]] { asked.filter { $0["do"] as? String == "pay" } }
    private func wallet() async -> Wallet { egg.open("pay"); let w = egg.top as! Wallet; await until("state") { w.s != nil }; return w }
    /// A wallet with a card and the PIN 1234.
    private func ready() async -> Wallet { let w = await wallet(); w.press(); pin(w, "1234"); pin(w, "1234"); await until("qr") { w.view == .qr }; stored = true; await until("card") { w.view == .code }; w.press(); return w }

    func testStoreACardAndPay() async throws {
        let w = await wallet(); XCTAssertFalse(w.s!.ready); w.press(); XCTAssertEqual(w.view, .pin); pin(w, "1234"); pin(w, "1299"); XCTAssertFalse(Codes.hasPin); pin(w, "1234"); pin(w, "1234"); await until("qr") { w.view == .qr }; XCTAssertTrue(w.awake); XCTAssertNil(Pay.pub, "the new key does not count before the card is there")
        stored = true; await until("lock code") { w.view == .code }; XCTAssertEqual(Pay.pub, pub); XCTAssertEqual(Pay.lockCode, lock); XCTAssertFalse((w.gist ?? "").contains("ABCD"), "the code is never read aloud")
        w.press(); w.press(); XCTAssertEqual(w.view, .offers); w.heard("Testkino bitte"); await until("order") { w.view == .confirm }; XCTAssertTrue(pays.isEmpty, "the voice does not pay")
        pin(w, "9999"); XCTAssertEqual(w.view, .confirm); XCTAssertTrue(pays.isEmpty, "a wrong PIN does not pay"); pin(w, "1234"); await until("paid") { w.view == .result }; XCTAssertEqual(w.outcome, "paid"); XCTAssertEqual(pays.count, 1)
        // The server builds the text itself: number, seller, title, price, currency, end.
        let sig = Data(base64Encoded: pays[0]["sig"] as! String)!, key = try P256.Signing.PublicKey(x963Representation: Data(base64Encoded: pub)!), good = "zitro-pay-1\n0123\nZitro Testkasse\nTestkino, 1 Platz\n1800\nchf\n1900000000"
        XCTAssertTrue(key.isValidSignature(try .init(derRepresentation: sig), for: Data(good.utf8))); XCTAssertFalse(key.isValidSignature(try .init(derRepresentation: sig), for: Data(good.replacingOccurrences(of: "1800", with: "180").utf8)))
    }
    func testUnclearIsNotCalledFailed() async {
        let w = await ready(); w.heard("testkino"); await until("order") { w.view == .confirm }; fail = true; pin(w, "1234"); await until("result") { w.view == .result }; XCTAssertEqual(w.outcome, "pending"); XCTAssertTrue(Wallet.say("pending").2.contains("nicht nochmals"))
        fail = false; w.press(); await until("asked again") { w.outcome == "paid" }; XCTAssertEqual(Set(pays.map { $0["order"] as! String }), ["0123"]); XCTAssertEqual(pays[0]["sig"] as! String, pays[1]["sig"] as! String)
        receipts = [["id": "77", "title": "Testkino, 1 Platz", "amount": 1800, "state": "pending", "charged": 1_798_800_000]]; w.press(); w.set(nil); w.close(); let v = await wallet(); v.press(); v.next(); _ = egg.render(); XCTAssertEqual(v.view, .receipts); egg.canvas.hits.first { $0.path.contains(CGPoint(x: 233, y: 160)) }?.act(); await until("looked up") { self.pays.last?["order"] as? String == "77" }
    }
    func testLimitsBeforeThePin() async {
        let w = await ready(); w.heard("testfestival"); XCTAssertEqual(w.view, .result); XCTAssertEqual(w.outcome, "over_limit"); w.press(); left = 1000; w.set(nil); egg.home(); let v = await wallet(); v.heard("testkino"); XCTAssertEqual(v.outcome, "over_day"); XCTAssertTrue(pays.isEmpty); XCTAssertFalse(asked.contains { $0["do"] as? String == "order" })
        for o in ["paid", "pending", "declined", "bank", "over_limit", "over_day", "expired", "frozen", "no_card", "bad_signature", "failed", "was anderes"] { let t = Wallet.say(o).2; XCTAssertEqual(t.contains("nichts abgebucht"), o != "paid" && o != "pending", o) }
    }
    /// Somebody who finds the egg and resets the PIN must not be able to pay.
    func testForgottenPinTakesTheKeyAlong() async {
        let w = await ready(); XCTAssertNotNil(Pay.pub); Codes.reset(); XCTAssertNil(Pay.pub); XCTAssertNil(Pay.lockCode); egg.home(); let v = await wallet(); XCTAssertFalse(v.s!.ready); v.heard("testkino"); XCTAssertEqual(v.view, .card); _ = w
    }
    func testANewCardIsSignedByTheOldKey() async throws {
        let w = await ready(), old = try P256.Signing.PublicKey(x963Representation: Data(base64Encoded: pub)!); stored = false; w.more(nil).acts.first { $0.name == "Neue Karte" }!.act(); pin(w, "1234"); await until("qr") { w.view == .qr }
        let q = asked.last { $0["do"] as? String == "setup" }!; XCTAssertTrue(old.isValidSignature(try .init(derRepresentation: Data(base64Encoded: q["sig"] as! String)!), for: Data("zitro-setup-1\n\(q["pub"]!)".utf8))); XCTAssertEqual(Pay.pub, pub, "the old card stays until the new one is there")
    }
    func testDarkScreenAndChildren() async {
        let w = await ready(); w.more(nil).acts.first { $0.name == "Sperrcode" }!.act(); XCTAssertEqual(w.view, .pin); pin(w, "1234"); XCTAssertEqual(w.view, .code); w.lock(); XCTAssertEqual(w.view, .card)
        w.heard("testkino"); await until("order") { w.view == .confirm }; w.type("1"); w.type("2"); w.lock(); XCTAssertEqual(w.view, .card); XCTAssertTrue(pays.isEmpty)
        egg.guardian = Guardian(on: true, money: true); asked = []; egg.open("pay"); XCTAssertFalse(egg.top is Wallet); let v = Wallet(egg); egg.open(v); await until("refused") { v.trouble != nil }; XCTAssertTrue(asked.isEmpty, "also when another program leads here"); egg.guardian = Guardian()
    }
    func testFrozenAndNotSetUp() async {
        let w = await ready(); frozen = true; w.set(nil); egg.home(); let v = await wallet(); XCTAssertTrue(v.s!.frozen); XCTAssertFalse(v.s!.ready); v.heard("testkino"); XCTAssertEqual(v.view, .card)
        Pay.wire = { _ in throw Pay.Trouble.none }; egg.home(); egg.open("pay"); let u = egg.top as! Wallet; await until("says so") { u.trouble != nil }; XCTAssertTrue(u.trouble!.contains("noch nicht eingerichtet")); Pay.wire = { _ in ["test": false] }; egg.home(); egg.open("pay"); let x = egg.top as! Wallet; await until("real money") { x.trouble != nil }; XCTAssertTrue(x.trouble!.contains("kein Testserver"))
    }
    func testWords() { XCTAssertEqual(Pay.francs(1805), "CHF 18.05"); XCTAssertEqual(Pay.spoken(2450), "24 Franken 50"); egg.command("Bezahlen"); XCTAssertTrue(egg.top is Wallet); egg.home(); egg.command("Zeig mir die Quittungen"); XCTAssertTrue(egg.top is Wallet) }

    /// Every page as a picture: SHOTS = folder on the Mac.
    func testPayShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        func shot(_ n: String, _ w: Wallet) throws { egg.home(); egg.open(w); egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/pay-\(n).png")) }
        for (i, v) in [Wallet.View.card, .offers, .receipts, .pin, .qr, .code, .confirm, .sending].enumerated() { Secret.set("payLock", lock); try shot("\(i)\(v)", Wallet.sample(egg, v)) }
        for o in ["paid", "pending", "declined", "bank", "over_limit", "expired", "no_card"] { try shot("r-\(o)", Wallet.sample(egg, .result, o)) }
        for (n, s, t) in [("none", Pay.State(), nil), ("frozen", { var s = Pay.State(); s.frozen = true; return s }(), nil), ("trouble", nil, Pay.Trouble.none.errorDescription), ("other", nil, Pay.Trouble.other.errorDescription), ("busy", nil, nil)] as [(String, Pay.State?, String?)] { let w = Wallet.sample(egg); w.set(s, t); try shot("c-\(n)", w) }
    }
    /// The whole way against a server on this Mac and Stripe's test mode. Needs PAY_URL, EGG_KEY and SHOTS; somebody has to enter the test card at the address in pay-url.txt.
    func testLivePay() async throws {
        let env = ProcessInfo.processInfo.environment; guard env["PAY_URL"] != nil, let k = env["EGG_KEY"], let out = env["SHOTS"] else { throw XCTSkip("kein Testserver") }
        Pay.wire = nil; let before = Plan.key; Secret.set("eggKey", k); defer { Secret.set("eggKey", before) }
        let w = await wallet(); XCTAssertNil(w.trouble); w.press(); pin(w, "1234"); pin(w, "1234"); await until("page", 20) { w.view == .qr }; try w.link!.absoluteString.write(toFile: "\(out)/pay-url.txt", atomically: true, encoding: .utf8)
        await until("card entered", 50) { w.view == .code }; w.press(); print("LIVE", w.s!.card); w.heard("testkino"); await until("order", 10) { w.view == .confirm }; let t = Date(); pin(w, "1234"); await until("paid", 30) { w.view == .result }; print("LIVE", w.outcome, String(format: "%.1f s", -t.timeIntervalSinceNow)); XCTAssertEqual(w.outcome, "paid")
        await until("receipt", 10) { w.s?.receipts.first?.state == "paid" && w.s?.left == 8200 }; print("LIVE left", w.s!.left)
    }
}

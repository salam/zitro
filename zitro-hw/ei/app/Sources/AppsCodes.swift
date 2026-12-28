import UIKit
import CryptoKit

/// One account for two-factor sign-in. The key itself is in the Keychain, never in here.
/// The optional fields are missing in accounts stored by the first version: 6 digits, 30 s, SHA1.
struct Token: Codable, Identifiable {
    var id = UUID(); var name: String; var account: String?; var digits: Int?; var period: Int?; var algo: String?
    var n: Int { digits ?? 6 }
    var secs: Int { period ?? 30 }
    var hash: String { algo ?? "SHA1" }
}

/// All accounts and the arithmetic (RFC 6238).
enum Codes {
    private(set) static var version = 0
    static var all: [Token] { Store.get("tokens", []) }
    static func key(_ t: Token) -> Data? { Secret.get("totp-\(t.id)").flatMap(base32) }
    /// False if this account is already there.
    static func add(_ t: Token, _ secret: String) throws -> Bool {
        guard let k = base32(secret), (6...8).contains(t.n), (5...300).contains(t.secs), ["SHA1", "SHA256", "SHA512"].contains(t.hash) else { throw Importer.Bad("Diese Art Code kann das Ei nicht.") }
        if all.contains(where: { $0.name == t.name && $0.account == t.account && $0.n == t.n && $0.secs == t.secs && $0.hash == t.hash && key($0) == k }) { return false }
        Secret.set("totp-\(t.id)", secret); guard key(t) == k else { throw Importer.Bad("Der Schlüsselbund hat den Code nicht angenommen.") }
        Store.set("tokens", (all + [t]).sorted { ($0.name + ($0.account ?? "")).localizedStandardCompare($1.name + ($1.account ?? "")) == .orderedAscending }); version += 1; return true
    }
    static func remove(_ t: Token) { Secret.set("totp-\(t.id)", nil); Store.set("tokens", all.filter { $0.id != t.id }); version += 1 }

    // ---- the PIN: four digits, its own, not the one of the child protection
    static var hasPin: Bool { Secret.get("codesPin") != nil }
    static func setPin(_ p: String) -> Bool { guard isPin(p) else { return false }; Secret.set("codesPin", p); tries = 0; return Secret.get("codesPin") == p }
    static func isPin(_ p: String) -> Bool { p.count == 4 && p.allSatisfy { "0123456789".contains($0) } }
    private static var tries: Int { get { Store.get("codesTries", 0) } set { Store.set("codesTries", newValue) } }
    /// Seconds until the next try. After five wrong ones 30 s, then twice as long each time, up to an hour; closing the app does not help.
    static var wait: Int { tries < 5 ? 0 : max(0, Int((Store.get("codesUntil", Date.distantPast).timeIntervalSinceNow).rounded(.up))) }
    static func opens(_ p: String) -> Bool {
        guard wait == 0, let k = Secret.get("codesPin") else { return false }; if p == k { tries = 0; return true }
        tries += 1; if tries >= 5 { Store.set("codesUntil", Date().addingTimeInterval(min(3600, 30 * pow(2, Double(min(tries, 20) - 5))))) }; return false
    }
    /// The only way out when the PIN is forgotten: the accounts go with it.
    static func reset() { all.forEach(remove); Secret.set("codesPin", nil); tries = 0; version += 1 }

    private static let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ234567")
    static func base32(_ s: String) -> Data? {
        var bits = 0, v = 0, o = Data()
        for c in s.uppercased() where c != " " && c != "=" && c != "-" { guard let k = letters.firstIndex(of: c) else { return nil }; v = v << 5 | k; bits += 5; if bits >= 8 { bits -= 8; o.append(UInt8(v >> bits & 255)); v &= (1 << bits) - 1 } }
        return o.isEmpty ? nil : o
    }
    static func text(_ d: Data) -> String {
        var bits = 0, v = 0, o = ""
        for b in d { v = v << 8 | Int(b); bits += 8; while bits >= 5 { bits -= 5; o.append(letters[v >> bits & 31]); v &= (1 << bits) - 1 } }
        if bits > 0 { o.append(letters[v << (5 - bits) & 31]) }; return o
    }
    static func code(_ key: Data, _ t: Date, digits: Int = 6, period: Int = 30, algo: String = "SHA1") -> String {
        let n = withUnsafeBytes(of: UInt64(Int(t.timeIntervalSince1970) / period).bigEndian) { Data($0) }, k = SymmetricKey(data: key), h: [UInt8]
        switch algo { case "SHA256": h = Array(HMAC<SHA256>.authenticationCode(for: n, using: k)); case "SHA512": h = Array(HMAC<SHA512>.authenticationCode(for: n, using: k)); default: h = Array(HMAC<Insecure.SHA1>.authenticationCode(for: n, using: k)) }
        let o = Int(h[h.count - 1] & 15), v = Int(h[o] & 127) << 24 | Int(h[o + 1]) << 16 | Int(h[o + 2]) << 8 | Int(h[o + 3])
        return String(String(repeating: "0", count: 10) + String(v)).suffix(digits).description
    }
    static func spaced(_ c: String) -> String { let k = c.count / 2; return c.prefix(k) + " " + c.suffix(c.count - k) }

    /// Accounts whose name was said, also when it was heard as two words ("git hub").
    static func said(_ s: String) -> [Token] {
        func flat(_ t: String) -> String { String(t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber }) }
        let h = flat(s), l = all, whole = l.filter { let n = flat($0.name); return n.count > 1 && h.contains(n) }
        return whole.isEmpty ? l.filter { ($0.name + " " + ($0.account ?? "")).split { !$0.isLetter && !$0.isNumber }.contains { $0.count > 3 && h.contains(flat(String($0))) } } : whole
    }
}

/// The accounts by name, four to a page, behind a PIN. Only the one that is chosen shows its code.
final class Auth: App {
    private static let per = 4
    var demo = false
    private(set) var page = 0, big: UUID?, unlocked = false, typed = "", wrong = false
    private var first: String?, only: [UUID]?, seen = -1, rows: [Token] = []
    override var fps: Double { 2 }
    private func load() { if seen != Codes.version { seen = Codes.version; rows = Codes.all; if !rows.contains(where: { $0.id == big }) { big = nil } } }
    private var shown: [Token] { rows.filter { only?.contains($0.id) ?? true } }
    /// Codes stay on the egg: nothing here is read aloud, asked about or pinned.
    override func more(_ i: Int?) -> More { More(title: "Codes", acts: unlocked ? [Act("🔒", "Zuschliessen") { [self] in lock() }] : [Act("⌨️", "Neu tippen") { [self] in lock() }, Act("🏠", "Start") { [egg] in egg.home() }], common: false, secret: true) }
    private var pages: Int { max(1, (shown.count + Self.per - 1) / Self.per) }

    override func draw(_ s: Canvas) {
        if demo { large(s, "E-Mail", nil, "492 018", nil, 18, 30); s.tabs(); return }
        load()
        if rows.isEmpty { s.emo(233, 130, "🔑", 70); s.para("Noch keine Codes. Hol sie im Zahnrad mit einem QR-Code.", 32, C.white, y: 220); s.tabs(next: false); return }
        guard unlocked else { pad(s); return }
        if let t = shown.first(where: { $0.id == big }) {
            let now = Date(), left = t.secs - Int(now.timeIntervalSince1970) % t.secs, k = Codes.key(t)
            func code(_ d: Date) -> String { k.map { Codes.spaced(Codes.code($0, d, digits: t.n, period: t.secs, algo: t.hash)) } ?? "fehlt" }
            large(s, t.name, t.account, code(now), left <= 5 ? code(now.addingTimeInterval(Double(left))) : nil, left, t.secs); s.tabs(next: false); return
        }
        page = min(page, pages - 1); s.text(233, 74, "Codes", 26, C.sub, 400)
        for (i, t) in shown.dropFirst(page * Self.per).prefix(Self.per).enumerated() {
            let y = 130 + CGFloat(i) * 68, far = max(abs(y - 24 - 233), abs(y + 24 - 233)), half = min(180, (190 * 190 - far * far).squareRoot()), sub = t.account.flatMap { $0.isEmpty ? nil : $0 }
            s.text(233 - half, sub == nil ? y + 11 : y, t.name, 32, C.white, 500, .left, fit: 2 * half - 30); if let sub { s.text(233 - half, y + 25, sub, 22, C.sub, 400, .left, fit: 2 * half - 30) }
            s.tri(233 + half - 9, y, 9, "right", C.grey); if i < Self.per - 1 { s.rect(233 - half, y + 33, 233 + half, y + 35, C.dark) }
            s.hit(CGRect(x: 40, y: y - 34, width: 386, height: 68)) { [weak self] in self?.big = t.id }
        }
        if pages > 1 { s.text(233, 404, "\(page + 1) von \(pages)", 24, C.sub, 400) }
        s.tabs(next: pages > 1)
    }
    private func large(_ s: Canvas, _ name: String, _ account: String?, _ code: String, _ then: String?, _ left: Int, _ of: Int) {
        s.ring(CGFloat(left) / CGFloat(of), left <= 5 ? C.red : C.blue); s.text(233, 150, name, 32, C.sub, 400, fit: 300); if let account { s.text(233, 184, account, 24, C.sub, 400, fit: 330) }
        s.text(233, 262, code, 88, fit: 390); s.text(233, 322, "noch \(left) s", 28, C.sub, 400); if let then { s.text(233, 366, "dann \(then)", 30, C.white, 500) }
    }

    // ---- PIN
    private func pad(_ s: Canvas) {
        let w: CGFloat = 360 / 11, wait = Codes.hasPin ? Codes.wait : 0
        for (i, k) in ["⌫", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].enumerated() {
            let a = CGFloat(i) * w, p = at(191, a), del = i == 0; s.sector(152, 231, a - w / 2, a + w / 2, del ? C.key : C.dark) { [weak self] in self?.type(k) }
            if del { s.text(p.x, p.y + 11, k, 32, font: .systemFont(ofSize: 32)) } else { s.text(p.x, p.y + 15, k, 42, wait > 0 ? C.grey : C.white) }
        }
        s.text(233, 176, !Codes.hasPin ? first == nil ? "Neue PIN" : "Nochmals" : "PIN", 34, C.white, 500)
        for i in 0..<4 { s.dot(233 + (CGFloat(i) - 1.5) * 42, 232, 12, i < typed.count ? C.white : C.key) }
        s.text(233, 292, wait > 0 ? "Warte \(wait) s" : wrong ? Codes.hasPin ? "Falsche PIN" : "Nicht gleich" : !Codes.hasPin ? "4 Ziffern" : "", 26, wait > 0 || wrong ? C.red : C.sub, 400)
    }
    func type(_ k: String) {
        guard !unlocked else { return }; if k == "⌫" { _ = typed.popLast(); return }
        guard !Codes.hasPin || Codes.wait == 0, typed.count < 4 else { return }; typed += k; wrong = false; egg.motor.buzz([0.03]); guard typed.count == 4 else { return }; let p = typed; typed = ""
        if Codes.hasPin { unlocked = Codes.opens(p); wrong = !unlocked } else if let f = first { first = nil; unlocked = f == p && Codes.setPin(p); wrong = !unlocked } else { first = p }
        if wrong { egg.motor.buzz([0.2]) }
    }
    override func lock() { unlocked = false; typed = ""; first = nil; wrong = false; big = nil; only = nil; page = 0; egg.dirty = true }
    override func close() { lock() }

    private func step(_ d: Int) { guard !demo, unlocked, big == nil else { return }; load(); page = (page + d + pages) % pages }
    override func next() { step(1) }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy != 0 { step(dx + dy > 0 ? -1 : 1) } }
    override func back() -> Bool { guard unlocked else { return false }; if big != nil { big = nil; if shown.count < 2 { only = nil }; return true }; if only != nil { only = nil; page = 0; return true }; return false }
    /// Chosen by voice; without the PIN it stays hidden until the PIN is in.
    func show(_ l: [Token]) { demo = false; page = 0; only = l.count > 1 ? l.map(\.id) : nil; big = l.count == 1 ? l[0].id : nil }
    override func heard(_ t: String) { let l = Codes.said(t); if l.isEmpty { egg.command(t) } else { show(l) } }
}

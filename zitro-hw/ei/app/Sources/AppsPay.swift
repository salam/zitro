import UIKit
import CoreImage.CIFilterBuiltins

/// Four digits on the rim: the PIN of the codes, which also guards paying, the kept talks and the mailbox. Without a PIN yet, a new one is typed twice.
@MainActor final class PinPad {
    private(set) var typed = "", wrong = false; private var first: String?
    func clear() { typed = ""; first = nil; wrong = false }
    /// True as soon as the PIN is right.
    func type(_ k: String, _ m: Motor) -> Bool {
        if k == "⌫" { _ = typed.popLast(); return false }
        guard Codes.mayChoose, !Codes.hasPin || Codes.wait == 0, typed.count < 4 else { return false }; typed += k; wrong = false; m.buzz([0.03]); guard typed.count == 4 else { return false }; let p = typed; typed = ""; var ok = false
        if Codes.hasPin { ok = Codes.opens(p); wrong = !ok } else if let f = first { first = nil; ok = f == p && Codes.setPin(p); wrong = !ok } else { first = p }
        if wrong { m.buzz([0.2]) }; return ok
    }
    var title: String { !Codes.mayChoose ? "Noch keine PIN" : !Codes.hasPin ? first == nil ? "Neue PIN" : "Nochmals" : "PIN" }
    func draw(_ s: Canvas, dots: CGFloat = 232, hint: CGFloat = 292, idle: String? = nil, _ tap: @escaping (String) -> Void) {
        let w: CGFloat = 360 / 11, wait = Codes.hasPin ? Codes.wait : 0
        for (i, k) in ["⌫", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0"].enumerated() {
            let a = CGFloat(i) * w, p = at(191, a), del = i == 0; s.sector(152, 231, a - w / 2, a + w / 2, del ? C.key : C.dark) { tap(k) }
            if del { s.text(p.x, p.y + 11, k, 32, font: .systemFont(ofSize: 32)) } else { s.text(p.x, p.y + 15, k, 42, wait > 0 ? C.grey : C.white) }
        }
        for i in 0..<4 { s.dot(233 + (CGFloat(i) - 1.5) * 42, dots, 12, i < typed.count ? C.white : C.key) }
        s.text(233, hint, !Codes.mayChoose ? Codes.all.isEmpty ? "Zahnrad, Mail" : "Zahnrad, Codes" : wait > 0 ? "Warte \(wait) s" : wrong ? Codes.hasPin ? "Falsche PIN" : "Nicht gleich" : idle ?? (!Codes.hasPin ? "4 Ziffern" : ""), 26, wait > 0 || wrong ? C.red : C.sub, 400)
    }
}

/// «Bezahlen», TEST VERSION: one card, a few invented things to buy, every purchase with the PIN. Every picture says that it is a test.
final class Wallet: App {
    enum View: Equatable { case card, offers, receipts, pin, qr, code, confirm, sending, result }
    private(set) var view = View.card, s: Pay.State?, trouble: String?, order: PayOrder?, outcome = "", link: URL?
    private let pad = PinPad()
    private var loading = false, shows = false, asked = Date(), sig = "", told = Date.distantPast, matrix: [[Bool]] = [], top = 0
    var demo = false
    override var fps: Double { view == .sending || loading ? 8 : 2 }
    override var awake: Bool { view == .qr || view == .sending }
    override func open() { if !demo { load() } }
    private func load() { guard !loading else { return }; loading = true; trouble = nil; run { [self] in defer { loading = false }; do { s = try await Pay.state(egg) } catch is CancellationError {} catch { trouble = error.localizedDescription } } }

    // ---- pictures
    private func test(_ c: Canvas, _ y: CGFloat = 78) { c.rect(143, y - 19, 323, y + 19, C.acc, 19); c.text(233, y + 9, "TEST, kein Geld", 23, C.ink) }
    override func draw(_ c: Canvas) {
        switch view {
        case .card: front(c)
        case .offers: list(c, "Testkauf", (s?.offers ?? []).map { o in (o.title, Pay.francs(o.amount), C.sub, { [weak self] in self?.choose(o.id) }) }, "Nichts zu kaufen")
        case .receipts: list(c, "Quittungen", (s?.receipts ?? []).map { r in (r.title, "\(Pay.francs(r.amount)), \(Self.word(r.state))", r.state == "paid" ? C.green : r.state == "pending" ? C.acc : C.sub, { [weak self] in self?.again(r) }) }, "Noch nichts gekauft")
        case .pin: c.text(233, 176, pad.title, 34, C.white, 500); pad.draw(c) { [weak self] in self?.type($0) }
        case .qr: c.rect(0, 0, 466, 466, C.white); Ticket.paint(c, matrix); c.text(233, 62, "Mit dem Handy scannen", 25, C.black, 600, fit: 270); c.text(233, 430, "Testkarte eingeben", 23, rgb(70, 70, 70), 400, fit: 220)
        case .code:
            c.text(233, 96, "Sperrcode", 30, C.sub, 500); c.text(233, 160, Pay.lockCode ?? "fehlt", 38, C.acc, fit: 400)
            c.para("Schreib ihn auf. Ist das Ei weg, sperrst du damit das Zahlen auf zitro.spot/egg-lock.php", 28, C.white, y: 222, lh: 38); c.tabs(next: false)
        case .confirm:
            guard let o = order else { return }; test(c, 124); c.text(233, 176, o.title, 28, C.white, 500, fit: 270); c.text(233, 226, Pay.francs(o.amount), 42); c.text(233, 258, "an \(o.seller)", 22, C.sub, 400, fit: 270); pad.draw(c, dots: 296, hint: 342, idle: "PIN zum Bezahlen") { [weak self] in self?.type($0) }
        case .sending: test(c); c.text(233, 226, "Zahle", 44); c.text(233, 272, order.map { Pay.francs($0.amount) } ?? "", 30, C.sub, 400); c.arc(222, CGFloat(Date().timeIntervalSince(asked) * 180).truncatingRemainder(dividingBy: 360), CGFloat(Date().timeIntervalSince(asked) * 180).truncatingRemainder(dividingBy: 360) + 70, C.acc, 12)
        case .result:
            let (e, head, body) = Self.say(outcome); test(c); c.emo(233, 150, e, 76); c.text(233, 232, head, 40, outcome == "paid" ? C.green : C.white, fit: 380)
            c.para(outcome == "paid" ? "\(order?.title ?? ""), \(Pay.francs(order?.amount ?? 0)). \(body)" : body, 27, C.white, y: 278, lh: 35); c.tabs(next: false)
        }
    }
    private func front(_ c: Canvas) {
        test(c)
        if let t = trouble { c.emo(233, 160, "💳", 70); c.para(t, 30, C.white, y: 246); c.tabs(next: false); return }
        guard let s else { c.text(233, 240, "Ich schaue nach", 32, C.sub, 400); c.tabs(next: false); return }
        guard s.ready else {
            c.emo(233, 158, s.frozen ? "🔒" : "💳", 74); c.text(233, 242, s.frozen ? "Zahlen ist gesperrt" : "Noch keine Karte", 36, fit: 390)
            c.para(s.frozen ? "Hinterleg die Karte neu, wenn du das Ei wieder hast." : "Hinterleg einmal eine Karte. Danach zahlst du ohne Handy.", 27, C.sub, y: 290, lh: 35); c.talkless("Karte hinterlegen"); c.tabs(next: false); return
        }
        c.emo(233, 152, "💳", 70); c.text(233, 232, s.card, 36, fit: 400); c.text(233, 282, "Heute noch \(Pay.francs(s.left))", 30, C.white, 500, fit: 400); c.text(233, 320, "pro Kauf höchstens \(Pay.francs(s.most))", 24, C.sub, 400, fit: 370); c.talkless("Testkauf"); c.tabs()
    }
    private static let per = 4
    private func list(_ c: Canvas, _ title: String, _ rows: [(String, String, UIColor, () -> Void)], _ none: String) {
        test(c, 56); c.text(233, 108, title, 28, C.sub, 500); if rows.isEmpty { c.text(233, 250, none, 32, C.white, 400) }; if top >= rows.count { top = 0 }
        for (i, r) in rows.dropFirst(top).prefix(Self.per).enumerated() {
            let y = 150 + CGFloat(i) * 63, half: CGFloat = 145        // one column: as wide as the lowest row allows
            c.text(233 - half, y, r.0, 28, C.white, 500, .left, fit: 2 * half); c.text(233 - half, y + 27, r.1, 23, r.2, 400, .left, fit: 2 * half); if i < min(Self.per, rows.count - top) - 1 { c.rect(233 - half, y + 36, 233 + half, y + 38, C.dark) }
            c.hit(CGRect(x: 40, y: y - 27, width: 386, height: 63), r.3)
        }
        if rows.count > Self.per { c.text(233, 428, "\(top / Self.per + 1) von \((rows.count + Self.per - 1) / Self.per)", 22, C.sub, 400) }; c.tabs()
    }
    static func word(_ s: String) -> String { switch s { case "paid": "bezahlt"; case "pending": "noch unklar"; case "declined": "abgelehnt"; case "bank": "Freigabe nötig"; default: "nicht bezahlt" } }
    /// Says honestly whether something was charged.
    static func say(_ s: String) -> (String, String, String) {
        switch s {
        case "paid": ("✅", "Bezahlt", "Nur ein Test, kein gültiges Ticket.")
        case "pending": ("⏳", "Noch unklar", "Kauf es nicht nochmals. Drück vorne, dann frage ich nach. Abgebucht wird höchstens einmal.")
        case "declined": ("❌", "Abgelehnt", "Die Bank hat die Karte abgelehnt. Es wurde nichts abgebucht.")
        case "bank": ("🏦", "Nicht bezahlt", "Die Bank will eine Freigabe am Handy. Es wurde nichts abgebucht.")
        case "over_limit": ("✋", "Zu teuer", "Pro Kauf gehen höchstens 50 Franken. Es wurde nichts abgebucht.")
        case "over_day": ("✋", "Genug für heute", "Pro Tag gehen höchstens 100 Franken. Es wurde nichts abgebucht.")
        case "expired": ("⌛", "Zu lange gewartet", "Das Angebot gilt nicht mehr. Es wurde nichts abgebucht.")
        case "frozen": ("🔒", "Gesperrt", "Zahlen ist mit dem Sperrcode gesperrt. Es wurde nichts abgebucht.")
        case "no_card", "bad_signature": ("💳", "Karte neu hinterlegen", "Karte und Ei passen nicht mehr zusammen. Es wurde nichts abgebucht.")
        default: ("⚠️", "Nicht bezahlt", "Das lag an uns, nicht an der Karte. Es wurde nichts abgebucht.") }
    }

    // ---- what happens
    private func show(_ v: View) { view = v; top = 0; pad.clear(); egg.dirty = true }
    private func choose(_ id: String) {
        guard let s, s.ready, !loading, let o = s.offers.first(where: { $0.id == id }) else { return }; if o.amount > s.most { order = nil; outcome = "over_limit"; show(.result); return }; if o.amount > s.left { order = nil; outcome = "over_day"; show(.result); return }
        loading = true; run { [self] in defer { loading = false }; order = try await Pay.order(egg, id); show(.confirm) }
    }
    /// A purchase whose end is not known: looks it up. The server asks for no signature then, and never charges twice.
    private func again(_ r: Receipt) { guard r.state == "pending", let o = PayOrder(["id": r.id, "title": r.title, "seller": "", "amount": r.amount, "currency": "chf"]) else { return }; order = o; sig = ""; send() }
    func type(_ k: String) {
        guard view == .pin || view == .confirm, !loading, pad.type(k, egg.motor) else { return }
        if view == .confirm { guard let o = order else { return }; do { sig = try Pay.sign(o); send() } catch { outcome = "bad_signature"; show(.result) }; return }
        if shows { shows = false; show(.code); return }
        loading = true; run { [self] in defer { loading = false }; do { let u = try await Pay.setup(egg); link = u; matrix = Ticket.matrix(Pass(title: "", note: "", code: u.absoluteString)); asked = Date(); show(.qr) } catch { show(.card); trouble = error.localizedDescription } }
    }
    /// From here on the amount may be gone: whatever goes wrong now is «unclear», not «failed».
    private func send() {
        guard let o = order, view != .sending else { return }; asked = Date(); show(.sending)
        run { [self] in do { outcome = try await Pay.send(egg, o.id, sig) } catch { outcome = "pending" }; show(.result); egg.motor.buzz(outcome == "paid" ? [0.12, 0.12] : [0.4]); if let n = try? await Pay.state(egg) { s = n } }
    }
    override func tick() {
        guard view == .qr, !loading, -asked.timeIntervalSinceNow > 3 else { return }; asked = Date(); loading = true
        run { [self] in defer { loading = false }; guard let n = try? await Pay.state(egg) else { return }; s = n; guard view == .qr else { return }
            if n.ready, Secret.get("payKeyNew") == nil { egg.motor.buzz([0.12, 0.12]); show(.code) } else if n.setup == "expired" || n.setup == "none" { show(.card); egg.note("Der Code ist abgelaufen") } }
    }

    // ---- buttons and voice
    override func press() {
        switch view {
        case .card: if loading { return }; if trouble != nil { load() } else if s?.ready == true { show(.offers) } else if s != nil { shows = false; show(.pin) }
        case .offers, .receipts: egg.note("Tipp auf eine Zeile")
        case .qr: if let link, !Egg.testing { UIApplication.shared.open(link) }        // the iPhone cannot scan its own screen
        case .pin, .confirm: egg.note("Tipp die PIN"); case .code: show(.card); case .sending: break
        case .result: if outcome == "pending" { send() } else { show(.card) }
        }
    }
    override func next() {
        switch view {
        case .card: if s?.ready == true { show(.offers) }
        case .offers, .receipts: let n = view == .offers ? s?.offers.count ?? 0 : s?.receipts.count ?? 0; if top + Self.per < n { top += Self.per } else { show(view == .offers ? .receipts : .card) }
        default: break }
    }
    override func back() -> Bool { switch view { case .card: return false; case .sending: egg.note("Einen Moment"); return true; case .confirm: show(.offers); return true; default: show(.card); return true } }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { next() } else if dx + dy > 0, view == .offers || view == .receipts { _ = back() } }
    /// A dark screen forgets the digits and the code; a payment on its way goes on.
    override func lock() { if [.pin, .confirm, .code].contains(view) { show(.card) } }
    override func close() { pad.clear() }
    /// The voice may choose, but never pays: that takes the PIN.
    override func heard(_ t: String) { if let o = s?.offers.first(where: { o in o.title.lowercased().split { !$0.isLetter }.first.map { t.lowercased().contains($0) } ?? false }), view != .sending { choose(o.id) } else if t.lowercased().contains("quittung"), view != .sending { show(.receipts) } else { egg.command(t) } }
    override func more(_ i: Int?) -> More {
        More(title: "Bezahlen", acts: view == .sending ? [] : [Act("🧾", "Quittungen") { [self] in show(.receipts) }] + (s?.ready == true ? [Act("🔒", "Sperrcode") { [self] in shows = true; show(.pin) }] : []) + [Act("💳", "Neue Karte") { [self] in shows = false; show(.pin) }, Act("🏠", "Start") { [egg] in egg.home() }], common: false, secret: true)
    }
    override var gist: String? {
        switch view {
        case .card: trouble ?? s.map { $0.ready ? "Testversion, kein echtes Geld. \($0.card.replacingOccurrences(of: "••••", with: "mit den Endziffern")). Heute gehen noch \(Pay.spoken($0.left)). Vorne drücken für einen Testkauf." : $0.frozen ? "Zahlen ist gesperrt." : "Noch keine Karte. Vorne drücken, um eine zu hinterlegen." }
        case .offers: "Testkauf. " + (s?.offers ?? []).map { "\($0.title), \(Pay.spoken($0.amount))" }.joined(separator: ". ")
        case .receipts: (s?.receipts ?? []).isEmpty ? "Noch nichts gekauft." : (s?.receipts ?? []).prefix(4).map { "\($0.title), \(Pay.spoken($0.amount)), \(Self.word($0.state))" }.joined(separator: ". ")
        case .pin: "Tipp die PIN."; case .code: "Das ist dein Sperrcode. Ich lese ihn nicht vor. Schreib ihn auf."; case .qr: "Scanne den Code mit dem Handy und gib dort die Testkarte ein."
        case .confirm: order.map { "\($0.title) für \(Pay.spoken($0.amount)), an \($0.seller). Zum Bezahlen die PIN tippen." }
        case .sending: "Ich zahle gerade."; case .result: { let r = Self.say(outcome); return "\(r.1). \(r.2)" }() }
    }

    /// For the study list and the pictures: nothing in here comes from a server.
    static func sample(_ e: Egg, _ v: View = .card, _ outcome: String = "paid") -> Wallet {
        let w = Wallet(e); w.demo = true; var s = Pay.State(); s.ready = true; s.card = "Visa •••• 4242"; s.most = 5000; s.left = 8200; let day = Date(timeIntervalSince1970: 1_798_800_000)
        s.offers = [Ware(id: "museum", title: "Testmuseum, 1 Eintritt", seller: "Zitro Testkasse", amount: 1200), Ware(id: "kino", title: "Testkino, 1 Platz", seller: "Zitro Testkasse", amount: 1800), Ware(id: "konzert", title: "Testkonzert, 1 Platz", seller: "Zitro Testkasse", amount: 2450), Ware(id: "festival", title: "Testfestival, 1 Tag", seller: "Zitro Testkasse", amount: 6500)]
        s.receipts = [Receipt(id: "a", title: "Testkino, 1 Platz", amount: 1800, state: "paid", at: day), Receipt(id: "b", title: "Testkonzert, 1 Platz", amount: 2450, state: "declined", at: day), Receipt(id: "c", title: "Testmuseum, 1 Eintritt", amount: 1200, state: "pending", at: day)]
        w.s = s; w.order = PayOrder(["id": "x", "title": "Testkino, 1 Platz", "seller": "Zitro Testkasse", "amount": 1800, "currency": "chf", "expires": 0]); w.outcome = outcome; w.matrix = Ticket.matrix(Pass(title: "", note: "", code: "https://zitro.spot/egg-lock.php?go=ABCDEFGHJKLM")); w.view = v; return w
    }
    func set(_ n: Pay.State?, _ t: String? = nil) { s = n; trouble = t }
}

extension Canvas {
    /// What the front button does, beside the button's mark at the bottom.
    func talkless(_ t: String) { text(233, 386, t, 27, C.acc, 600, fit: 280) }
}

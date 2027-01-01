import UIKit

/// A board that lives only on this phone, as if MATI offered what the study asks for.
struct Note: Codable { var text: String, by: String, c: Int, x: CGFloat, y: CGFloat }
@MainActor enum Mati {
    /// Three words of a real board; empty: the demo board.
    static var join: String = Store.get("matiJoin", "") { didSet { Store.set("matiJoin", join) } }
    static var origin: String = Store.get("matiURL", "https://mati.sala.ch") { didSet { Store.set("matiURL", origin) } }
    static let code = ["river", "canvas", "amber"], paper = [C.pink, rgb(255, 226, 120), rgb(170, 215, 255)]
    static let who: [(String, UIColor)] = [("Nora", rgb(214, 60, 160)), ("Ana", rgb(240, 150, 40)), ("Ben", rgb(40, 150, 110)), ("Nexus", rgb(150, 80, 220)), ("Bolt", rgb(30, 170, 225))]
    static func colour(_ n: String) -> UIColor { who.first { $0.0 == n }?.1 ?? C.btn }
    static var notes: [Note] = Store.get("notes", [Note(text: "Demo erst nach der Pause zeigen", by: "Nora", c: 0, x: 74, y: 220), Note(text: "Ideen sammeln bis Freitag", by: "Ana", c: 1, x: 184, y: 220), Note(text: "Fest am Samstag, 14 Uhr", by: "Ben", c: 2, x: 294, y: 220)]) { didSet { Store.set("notes", notes) } }
    static var answered: String = Store.get("answered", "") { didSet { Store.set("answered", answered) } }
    static func pin(_ t: String, _ egg: Egg, by: String = "Du", at p: CGPoint? = nil) {
        if !isDemo(egg) { if let l = MatiLive.now(egg) { l.pin(t) } else { waiting.append((t, nil)); egg.note("Zuerst ein Board wählen"); if !(egg.base is MatiBoard) { egg.open(MatiBoard(egg)) } }; return }
        let free = [CGPoint(x: 340, y: 326), CGPoint(x: 60, y: 326), CGPoint(x: 184, y: 60)], n = notes.count - 3
        notes.append(Note(text: t, by: by, c: notes.count % 3, x: p?.x ?? free[n % 3].x, y: p?.y ?? free[n % 3].y)); if notes.count > 9 { notes.remove(at: 3) }; egg.motor.buzz([0.05]); egg.note("Angeheftet"); Task { try? await egg.net.server(up: t.utf8.count + 200, down: 100, think: 0.05) } }
    static func face(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ n: String, _ px: CGFloat) { s.dot(x, y, r, colour(n)); s.text(x, y + px * 0.36, n, px) }
    static func cursor(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ n: String, _ c: UIColor) { s.poly([(0, 0), (7, 25), (13, 14), (25, 11)].map { CGPoint(x: x + $0.0, y: y + $0.1) }, c); let w = Canvas.width(n, 21); s.rect(x + 16, y + 18, x + 32 + w, y + 46, c, 8); s.text(x + 24 + w / 2, y + 39, n, 21) }
    static func postit(_ s: Canvas, _ t: String, _ c: UIColor, y0: CGFloat = 88, live: Bool = false) {
        s.rect(98, y0, 368, y0 + 220, c); s.poly([CGPoint(x: 368, y: y0 + 180), CGPoint(x: 368, y: y0 + 220), CGPoint(x: 328, y: y0 + 220)], C.black); s.poly([CGPoint(x: 328, y: y0 + 220), CGPoint(x: 328, y: y0 + 180), CGPoint(x: 368, y: y0 + 180)], mix(c, .black, 0.14))
        var px: CGFloat = 36, l = Canvas.wrap(t, px, 600, y: 0, lh: 1, column: 234); while l.count > Int(200 / (px * 1.28)), px > 20 { px -= 2; l = Canvas.wrap(t, px, 600, y: 0, lh: 1, column: 234) }
        for (i, x) in l.enumerated() where CGFloat(i) * px * 1.28 < 190 { s.text(116, y0 + 14 + px + CGFloat(i) * px * 1.28, x.0, px, C.ink, 600, .left) } }
    static func bars(_ s: Canvas, _ x0: CGFloat, _ dx: CGFloat, _ w: CGFloat, _ base: CGFloat, _ k: CGFloat, _ px: CGFloat) { for (i, (v, n)) in zip([22, 36, 52] as [CGFloat], ["Okt", "Nov", "Dez"]).enumerated() { let x = x0 + CGFloat(i) * dx; s.rect(x - w / 2, base - v * k, x + w / 2, base, i < 2 ? rgb(60, 120, 210) : rgb(30, 160, 90), 8); if px > 0 { s.text(x, base - v * k - 12, "\(Int(v))", px, C.ink); s.text(x, base + px + 6, n, px, C.grey, 500) } } }
    static func poster(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat) { let k = w / 100; s.rect(x, y, x + w, y + 130 * k, rgb(255, 205, 90)); s.dot(x + 50 * k, y + 32 * k, 20 * k, rgb(240, 100, 50)); for (t, d, p, f) in [("Sommerfest", 74, 17, 700), ("Samstag, 14 Uhr", 92, 11, 500), ("beim Schulhaus", 106, 11, 500)] as [(String, CGFloat, CGFloat, CGFloat)] { s.text(x + w / 2, y + d * k, t, p * k, C.ink, f) } }
    /// Speech on any MATI screen: a question is looked up, anything else becomes a note, and only after a yes.
    static func heard(_ t: String, _ egg: Egg) { let l = t.lowercased(); if let r = l.range(of: "^(finde heraus|find heraus|such|suche|schau nach)( nach)? ?", options: .regularExpression) { egg.open(MatiFind(egg, String(t[r.upperBound...]))) } else if asks(t), egg.hasAI, !isDemo(egg), let l = MatiLive.now(egg), l.ready { egg.open(Answer(egg, t, about: context(l.words))) } else { egg.open(MatiNote(egg, t)) } }
}
class MatiApp: App { override func heard(_ t: String) { Mati.heard(t, egg) }; override func tick() { MatiLive.shared?.catchUp() } }

final class MatiBoard: MatiApp {
    private lazy var start = MatiStart(egg)
    private var none: Bool { !Mati.isDemo(egg) && Mati.join.isEmpty }
    /// Never the three words: who hears them can join.
    override var gist: String? { if Mati.isDemo(egg) { return "Ein Board zum Ausprobieren, mit \(Mati.who.count) Teilnehmern." }; guard let l = MatiLive.now(egg) else { return start.gist }; let p = l.peers.map(\.name).filter { $0 != Mati.me }; return (p.isEmpty ? "Du bist allein am Board." : "Am Board: \(p.joined(separator: ", ")).") + (l.ready ? " \(l.items.count) Dinge, \(l.new.count) neu." : "") }
    override func back() -> Bool { if Mati.demo, Mati.join.isEmpty, egg.openIsReal { Mati.demo = false; return true }; return false }
    override func more(_ i: Int?) -> More { none ? start.more(i) : Mati.isDemo(egg) ? More(title: "Demo") : MatiLiveBoard(egg).more(nil) }
    private func live(_ s: Canvas, _ l: MatiLive) {
        let p = Array(l.peers.filter { $0.name != Mati.me }.prefix(7)), w = 360 / CGFloat(max(1, p.count)), r: CGFloat = p.count > 5 ? 42 : 50
        for (i, x) in p.enumerated() { let q = at(172, CGFloat(i) * w); s.dot(q, r, x.color); if x.role == "agent" { s.emo(q.x, q.y - 11, "🤖", 36); s.text(q.x, q.y + 30, x.name, 20, fit: 2 * r - 12) } else { s.text(q.x, q.y + 9, x.name, 25, fit: 2 * r - 12) }; s.hit(q.x, q.y, r) { [egg] in egg.open(MatiLiveBoard(egg, of: x.id)) } }
        for (i, t) in l.code.split(separator: "-").enumerated() { s.text(233, 196 + CGFloat(i) * 38, String(t), 35, C.mati, 600, fit: 210) }; s.text(233, 312, l.ready ? l.copyDay.map { "Kopie vom \($0)" } ?? (l.new.isEmpty ? "\(l.items.count) Dinge" : "\(l.new.count) neu") : l.state, 22, l.ready && l.new.isEmpty ? C.sub : C.acc, 500, fit: 220); s.hit(233, 233, 110) { [egg] in egg.open(l.new.isEmpty || l.copyDay != nil ? MatiLiveBoard(egg) : MatiNews(egg)) }; if !l.ready, l.state.contains("asswort") || l.state.contains("gesperrt") { s.text(233, 344, "Passwort im Zahnrad", 21, C.sub, 400) }
        if p.isEmpty { s.text(233, 110, "Du bist allein hier", 26, C.sub, 400); s.pill(233, 372, 150, 42, "Einladen", C.dark, 24) { [egg] in egg.open(MatiInvite(egg)) } }; s.tabs()
    }
    override func draw(_ s: Canvas) {
        if !Mati.isDemo(egg) { if let l = MatiLive.now(egg) { live(s, l) } else { start.draw(s) }; return }
        for (i, p) in Mati.who.enumerated() { let q = at(172, CGFloat(i) * 72); if i == 2, Mati.answered.isEmpty { s.dot(q, 57, C.white) }; s.dot(q, 50, p.1); if i > 2 { s.emo(q.x, q.y - 11, "🤖", 42); s.text(q.x, q.y + 33, p.0, 22) } else { s.text(q.x, q.y + 10, p.0, 28) }
            s.hit(q.x, q.y, 56) { [egg] in switch i { case 0: let z = MatiZoom(egg); z.focus = 0; z.part = 0.45; egg.open(z); case 1: let z = MatiZoom(egg); z.focus = 1; egg.open(z); case 2: egg.open(MatiAsk(egg)); default: egg.open(MatiAgent(egg, i == 3 ? "Nexus" : "Bolt")) } } }
        for (i, t) in Mati.code.enumerated() { s.text(233, 196 + CGFloat(i) * 38, t, 35, C.mati) }; s.text(233, 312, "Demo", 20, C.acc, 500); s.hit(233, 233, 100) { [egg] in egg.open(MatiZoom(egg)) } }
    override func next() { none ? start.next() : egg.open(Mati.isDemo(egg) ? MatiCatchup(egg) : MatiLiveBoard(egg)) }
    override func press() { none ? start.press() : egg.open(MatiShare(egg)) }
}
final class MatiJoin: MatiApp {
    override func draw(_ s: Canvas) { Mati.face(s, 233, 100, 44, "Nora", 27); s.text(233, 184, "lädt dich ein", 32, C.white, 500); for (i, t) in Mati.code.enumerated() { s.text(233, 238 + CGFloat(i) * 42, t, 40, C.mati) }; s.text(233, 376, "Knopf: mitmachen", 28, C.sub, 400); s.tabs(next: false, menu: false, back: .cancel) }
    override func press() { egg.leave(); egg.open(MatiBoard(egg)) }
}
final class MatiCatchup: MatiApp {
    var sel = 2; private let l = [("Nora", "Umsatz ist neu"), ("Bolt", "Tests sind grün"), ("Ben", "fragt dich etwas")]
    override func draw(_ s: Canvas) { s.text(233, 100, "Seit gestern", 34, C.mati); for (i, x) in l.enumerated() { let y = 158 + CGFloat(i) * 68; if i == sel { s.rect(48, y - 32, 418, y + 32, C.acc, 16) }; s.dot(76, y, 14, Mati.colour(x.0)); s.text(104, y + 11, x.0, 30, i == sel ? C.ink : C.white, 700, .left); s.text(180, y + 11, x.1, 30, i == sel ? C.ink : C.white, 400, .left, fit: 226); s.hit(CGRect(x: 48, y: y - 34, width: 370, height: 68)) { [self] in sel = i; enter() } }
        s.text(233, 372, "Knopf: vorlesen", 28, C.sub, 400); s.tabs() }
    private func enter() { if sel == 0 { let z = MatiZoom(egg); z.focus = 0; z.part = 0.45; egg.open(z) } else { egg.open(sel == 1 ? MatiAgent(egg, "Bolt") : MatiAsk(egg)) } }
    override func press() { egg.sound.say(l.map { "\($0.0): \($0.1)." }.joined(separator: " ")) }
    override func next() { egg.open(MatiShare(egg)) }
}
final class MatiAsk: MatiApp {
    override func draw(_ s: Canvas) { Mati.face(s, 233, 84, 42, "Ben", 28); s.text(233, 180, "Demo schon am", 36, C.white, 500); s.text(233, 226, "Mittwoch?", 42); for (x, t, c) in [(134.0, "Ja", rgb(22, 130, 70)), (332, "Nein", C.key)] { s.pill(x, 304, 176, 84, t, c, 40) { [self] in say(t) } }; s.text(233, 398, Mati.answered.isEmpty ? "oder sprechen" : "Deine Antwort: \(Mati.answered)", 24, C.sub, 400, fit: 270); s.tabs(next: false) }
    private func say(_ t: String) { run { [self] in try await egg.net.server(up: 200, down: 100, think: 0.05); Mati.answered = t; egg.motor.buzz([0.05]); egg.note("Ben weiss Bescheid") } }
    override func heard(_ t: String) { say(t) }
}
final class MatiAgent: MatiApp {
    let n: String; var at0 = Date(), said = false, demo = false; init(_ e: Egg, _ n: String) { self.n = n; super.init(e) }
    private var k: Int { demo ? 148 : min(214, 148 + Int(-at0.timeIntervalSinceNow * 1.5)) }
    override func tick() { if k == 214, !said { said = true; egg.motor.buzz([0.15, 0.15]) } }
    override func draw(_ s: Canvas) { let c = Mati.colour(n); s.ring(CGFloat(k) / 214, c); s.emo(233, 100, "🤖", 62); s.text(233, 172, n, 40, c); s.text(233, 232, k == 214 ? "Fertig" : "Tests laufen", 40); s.text(233, 290, "\(k) von 214", 44); s.text(233, 332, "1 Fehler", 30, C.red); s.text(233, 384, "Demo", 20, C.acc, 500); s.tabs(next: false) }
}
final class MatiNote: MatiApp {
    let t: String, c: Int, spot: CGPoint?; init(_ e: Egg, _ t: String, at p: CGPoint? = nil) { self.t = t.prefix(1).uppercased() + t.dropFirst(); c = Mati.notes.count % 3; spot = p; super.init(e) }
    override func draw(_ s: Canvas) { Mati.postit(s, t, Mati.paper[c]); s.text(233, 344, "Ans Board heften?", 28, C.mati, 500); s.pill(233, 382, 110, 46, "Ja", C.green, 26) { [self] in press() }; s.tabs(next: false, back: .cancel) }
    override func press() { let e = egg, x = t, p = spot; e.leave(); Mati.pin(x, e, at: p) }
    override var gist: String? { "\(t). Einmal drücken heftet es ans Board." }
    override func heard(_ t: String) { egg.leave(); egg.open(MatiNote(egg, t, at: spot)) }
}
/// Looks things up in Wikipedia, so that the card can always name its source.
final class MatiFind: MatiApp {
    let q: String; var fact = "", from = ""; init(_ e: Egg, _ q: String) { self.q = q; super.init(e) }
    override func open() { if !fact.isEmpty || Egg.testing { return }; run { [self] in
        let (t, x) = try await Wiki.look(q, egg)
        fact = x; from = "Wikipedia: \(t)"; egg.motor.buzz([0.06]) } }
    override func draw(_ s: Canvas) { s.rect(76, 92, 390, 316, C.tile, 16); s.emo(116, 126, "🔎", 34); s.text(144, 137, fact.isEmpty ? "sucht …" : "Fund", 28, C.grey, 600, .left); let l = Canvas.wrap(fact.isEmpty ? q : fact, 26, y: 176, lh: 31, column: 286)
        for (i, x) in l.prefix(4).enumerated() { s.text(233, 176 + CGFloat(i) * 31, i == 3 && l.count > 4 ? x.0 + " …" : x.0, 26, C.ink, 500, fit: 296) }; s.text(233, 304, from.isEmpty ? "" : "Quelle: \(from)", 20, C.grey, 500, fit: 290); if !fact.isEmpty { s.text(233, 350, "Ans Board heften?", 28, C.mati, 500); s.pill(233, 386, 110, 44, "Ja", C.green, 26) { [self] in press() } }; s.tabs(next: false, back: .cancel) }
    override var gist: String? { fact.isEmpty ? "Ich suche noch." : "\(fact). Quelle: \(from). Einmal drücken heftet es ans Board." }
    override func press() { if !fact.isEmpty { let e = egg, x = String(fact.prefix(110)) + " (\(from))"; e.leave(); Mati.pin(x, e) } }
}
final class MatiShare: MatiApp {
    override func draw(_ s: Canvas) { for (i, x) in [("💡", "Idee"), ("✏️", "Skizze"), ("🔎", "Fund"), Mati.isDemo(egg) ? ("📊", "Zahlen") : ("📝", "Block")].enumerated() { let a = CGFloat(i) * 90; s.sector(82, 232, a - 45, a + 45, C.dark) { [self] in go(i) }; let p = at(162, a); s.emo(p.x, p.y - 20, x.0, 54); s.text(p.x, p.y + 38, x.1, 30) }; s.text(233, 230, "Was teilst", 28, C.mati); s.text(233, 264, "du?", 28, C.mati) }
    private func go(_ i: Int) { switch i { case 0: egg.note("Halten und sagen"); case 1: let p: [Page] = Store.get("pages", []); if let q = p.first(where: { !$0.s.isEmpty || $0.photo != nil }) { if !Mati.isDemo(egg), let l = MatiLive.now(egg) { l.pin(q.words, Sketch.picture(q)); return }; egg.open(MatiNote(egg, "Skizze: \(q.words.isEmpty ? "ohne Titel" : q.words)")) } else { egg.note("Noch keine Skizze") }; case 2: egg.note("Halten: «Suche …»"); default: if !Mati.isDemo(egg) { egg.open(MatiPad(egg)) } else if egg.guardian.on, egg.guardian.money { egg.note("Gesperrt") } else { egg.open(MatiNote(egg, "Einkaufen im Juli: 1'145 Franken (Banky, Demo)")) } } }
}

/// The whole board, then closer: double-tap a tile, slide along the right edge, drag to move.
final class MatiZoom: MatiApp {
    var focus = -1, part: CGFloat = 0, pan = CGPoint.zero, demo = false; private var grab = 0, from = CGPoint.zero, was = CGPoint.zero, still = Date(), first = CGPoint.zero
    override var wantsDouble: Bool { true }
    override var fps: Double { grab > 0 ? 30 : 4 }
    override func tick() { if focus == 1, !demo { let n = part > 0.3 ? 4.0 : 10; if -still.timeIntervalSinceNow > n, egg.net.mode != .off { still = Date(); Task { try? await egg.net.pay(25_000) } } } }       // a fresh still from time to time
    static let tiles: [(CGRect, Int)] = [(CGRect(x: 92, y: 104, width: 134, height: 102), 0), (CGRect(x: 240, y: 104, width: 134, height: 102), 2), (CGRect(x: 146, y: 326, width: 174, height: 86), 1)]
    private var age: String { demo ? "8 s" : "\(max(0, Int(-still.timeIntervalSinceNow))) s" }
    static func whole(_ s: Canvas) {
        s.rect(0, 0, 466, 466, C.felt); s.rect(92, 104, 226, 206, C.tile, 10); for (i, h) in ([22, 36, 52] as [CGFloat]).enumerated() { s.rect(118 + CGFloat(i) * 30, 166 - h, 138 + CGFloat(i) * 30, 166, rgb(60, 120, 210)) }; s.text(159, 195, "Umsatz", 24, C.ink)
        s.rect(240, 104, 374, 206, rgb(16, 18, 24), 10); s.emo(307, 139, "🤖", 44); s.text(307, 192, "148/214", 26, rgb(90, 210, 255)); s.rect(146, 326, 320, 412, C.tile, 10); s.emo(190, 368, "🖼️", 46); s.text(262, 378, "Plakat", 26, C.ink)
        for n in Mati.notes { s.rect(n.x, n.y, n.x + 98, n.y + 92, Mati.paper[n.c]); let w = n.text.split(separator: " ").first { $0.count > 3 } ?? "…"; s.text(n.x + 49, n.y + 55, String(w), 25, C.ink, 600, fit: 88) }; Mati.cursor(s, 196, 118, "Nora", rgb(214, 60, 160)) }
    override func draw(_ s: Canvas) {
        var light = false
        switch focus {
        case -1: let z = 1 + part * 1.2; s.cg.saveGState(); s.cg.translateBy(x: 233 + pan.x, y: 233 + pan.y); s.cg.scaleBy(x: z, y: z); s.cg.translateBy(x: -233, y: -233); s.cg.setFillColor(C.felt.cgColor); s.cg.fill(CGRect(x: -500, y: -500, width: 1500, height: 1500)); Self.whole(s); s.cg.restoreGState()
        case 0: light = true; s.rect(0, 0, 466, 466, C.tile); if part < 0.7 { s.text(233, 96, "Umsatz", 40, C.ink); Mati.bars(s, 133, 100, 70, 330, 3.5, 32); Mati.cursor(s, 268, 178, "Nora", rgb(214, 60, 160)) }
            else { for (v, x, t, c) in [(36, 122, "Nov", rgb(60, 120, 210)), (52, 308, "Dez", rgb(30, 160, 90))] as [(CGFloat, CGFloat, String, UIColor)] { let y = 340 - v * 4.4; s.rect(x - 72, y, x + 72, 340, c, 12); s.text(x, y + 58, "\(Int(v))'000", 40); s.text(x, 384, t, 40, C.grey, 500) }; s.text(308, 210, "+44 %", 32); Mati.cursor(s, 236, 238, "Nora", rgb(214, 60, 160)) }
        case 1: if part < 0.3 { s.rect(0, 0, 466, 466, C.felt); s.text(233, 84, "Anas Fenster", 30); s.rect(60, 112, 406, 334, rgb(226, 229, 236), 10); s.rect(60, 112, 406, 136, rgb(196, 200, 210), 10); for i in 0..<3 { s.dot(75 + CGFloat(i) * 16, 124, 5.5, [rgb(236, 95, 85), rgb(245, 190, 70), rgb(95, 195, 90)][i]) }
                for i in 0..<7 { let y = 150 + CGFloat(i) * 25; s.rect(72, y, 88, y + 16, rgb(150, 156, 168)); s.rect(318, y + 2, 318 + [66, 48, 74, 56, 70, 40, 60][i], y + 8, rgb(150, 156, 168)) }; s.cg.saveGState(); s.cg.clip(to: CGRect(x: 60, y: 136, width: 346, height: 198)); Mati.poster(s, 136, 146, 136); s.cg.restoreGState(); Mati.cursor(s, 226, 278, "Ana", rgb(190, 100, 10)); s.dot(152, 366, 6, C.mati); s.text(168, 376, "Bild vor \(age)", 28, C.white, 500, .left) }
            else { light = true; let w = 200 + 260 * part; s.rect(0, 0, 466, 466, rgb(226, 229, 236)); Mati.poster(s, 233 - w / 2 + pan.x, 170 - w * 0.65 + pan.y, w); Mati.cursor(s, 300 + pan.x, 338 + pan.y, "Ana", rgb(190, 100, 10)); s.rect(146, 414, 320, 452, C.dark, 18); s.text(233, 442, "Bild vor \(demo ? "2 s" : age)", 25, C.white, 500) }
        default: let i = focus - 10; guard i < Mati.notes.count else { focus = -1; return }; let n = Mati.notes[i]; s.rect(0, 0, 466, 466, C.felt); Mati.postit(s, n.text, Mati.paper[n.c], y0: 108); s.text(233, 84, n.by, 30); if n.by == "Du" { s.pill(233, 366, 150, 46, "Entfernen", C.dark, 24) { [self] in Mati.notes.remove(at: i); focus = -1 } }
        }
        s.arc(221, 72, 124, light ? rgb(150, 156, 168) : rgb(84, 90, 102), 9); s.dot(at(216, 124 - 52 * part), 15, C.acc); s.tabs(a: false) }
    override func drag(_ d: Drag) -> Bool {
        switch d {
        case .began(let p): let a = atan2(p.x - 233, 233 - p.y) * 180 / .pi; from = p; first = p; was = pan; grab = hypot(p.x - 233, p.y - 233) > 175 && a > 62 && a < 134 ? 1 : 2; if grab == 1 { slide(a) }; return true
        case .moved(let p): if grab == 1 { slide(atan2(p.x - 233, 233 - p.y) * 180 / .pi) } else if focus == -1 && part > 0 || focus == 1 && part >= 0.3 { let l: CGFloat = 60 + 260 * part; pan = CGPoint(x: max(-l, min(l, was.x + p.x - from.x)), y: max(-l, min(l, was.y + p.y - from.y))) }
        case .ended(let p): let g = grab; grab = 0; if g == 2, hypot(p.x - first.x, p.y - first.y) < 16 { tapped(p) } else if g == 1 { Task { try? await egg.net.pay(12_000) } } }; return true }
    private func slide(_ a: CGFloat) { part = max(0, min(1, (124 - a) / 52)); if part == 0 { pan = .zero } }
    private var lastTap = (Date.distantPast, CGPoint.zero)
    private func tapped(_ p: CGPoint) { let two = -lastTap.0.timeIntervalSinceNow < 0.4; lastTap = (two ? .distantPast : Date(), p); if two { closer(p) } else { egg.tap(p) } }
    func closer(_ p: CGPoint) {
        guard focus == -1 else { part = min(1, part + 0.45); return }; let z = 1 + part * 1.2, q = CGPoint(x: (p.x - 233 - pan.x) / z + 233, y: (p.y - 233 - pan.y) / z + 233)
        if let i = Mati.notes.lastIndex(where: { CGRect(x: $0.x, y: $0.y, width: 98, height: 92).contains(q) }) { focus = 10 + i } else if let t = Self.tiles.first(where: { $0.0.contains(q) }) { if t.1 == 2 { egg.open(MatiAgent(egg, "Bolt")); return }; focus = t.1; part = t.1 == 0 ? 0.45 : 0 } else { return }; pan = .zero; still = Date(); run { [self] in try await egg.net.server(up: 100, down: 25_000, think: 0.05) } }
    override func back() -> Bool { if focus >= 0 { focus = -1; part = 0; pan = .zero; return true }; if part > 0 { part = 0; pan = .zero; return true }; return false }
    override func next() { if focus < 0 { egg.open(MatiCatchup(egg)) } else { part = part >= 0.99 ? 0 : min(1, part + 0.3) } }
}

// ---------------------------------------------------------------- calls
final class Contacts: App {
    static let start = ["Papa", "Oma", "Mama", "Lea", "Götti"]
    var l: [String] = Store.get("people", Contacts.start), sel = 2; private var from = CGPoint.zero, base = 0
    /// A paired one stays in the ring, also when the settings no longer name them.
    override func open() { l = Store.get("people", Contacts.start); for p in egg.funk.book.all where !l.contains(where: { $0.caseInsensitiveCompare(p.name) == .orderedSame }) { l.append(p.name) }; sel = max(0, min(sel, l.count - 1)) }
    private func peer(_ i: Int) -> FunkPeer? { i >= 0 && i < l.count ? egg.funk.book.named(l[i]) : nil }
    override var gist: String? { sel >= 0 && sel < l.count ? "\(l[sel]). \(peer(sel).map { egg.funk.here($0) ? "Ist da. Einmal drücken ruft an." : "Nicht im selben WLAN oder die App ist zu." } ?? "Noch nicht gekoppelt.")" : "Keine Kontakte." }
    override func draw(_ s: Canvas) { let p = peer(sel); s.text(233, 62, egg.funk.book.all.isEmpty ? "Anrufen" : p.map { egg.funk.here($0) ? "ist da" : "nicht da" } ?? "nicht gekoppelt", 24, p.map(egg.funk.here) == true ? C.green : C.sub, p == nil ? 400 : 600); for (i, n) in l.enumerated() { let d = i - sel, y = 233 + CGFloat(d) * 60; guard abs(d) < 3 else { continue }; if d == 0 { s.rect(90, y - 28, 376, y + 28, C.acc, 28); s.text(233, y + 12, n, 34, C.ink, 500, fit: 260) } else { s.text(233, y + 10, n, 29, mix(C.black, C.white, abs(d) == 1 ? 0.75 : 0.4), 400, fit: 250) }; if let q = peer(i) { s.dot(d == 0 ? 108 : 78 + CGFloat(abs(d)) * 12, y, 6, egg.funk.here(q) ? C.green : C.grey) }; s.hit(CGRect(x: 90, y: y - 30, width: 286, height: 60), id: i) { [self] in if d == 0 { press() } else { sel = i } } }; s.tabs() }
    override func drag(_ d: Drag) -> Bool { switch d { case .began(let p): from = p; base = sel; case .moved(let p): let n = max(0, min(l.count - 1, base + Int(((from.y - p.y) / 45).rounded()))); if n != sel { sel = n; egg.motor.buzz([0.03]) }; case .ended(let p): if hypot(p.x - from.x, p.y - from.y) < 16 { egg.tap(p) } }; return true }
    override func drop() { sel = base }
    override func more(_ i: Int?) -> More { let k = i ?? sel; guard k < l.count else { return More(common: false) }; let p = peer(k); return More(title: l[k], acts: [Act(p == nil ? "🔗" : "📞", p == nil ? "Koppeln" : "Anrufen") { [self] in sel = k; if p != nil { press() } else { egg.open(FunkPairing(egg, l[k]), id: "calls") } }, Act("🎙️", "Testanruf") { [self] in sel = k; egg.open(Call(egg, l[k]), id: "calls") }, Act("🔔", "Testklingeln") { [self] in sel = k; next() }] + (p.map { q in [Act("🗑️", "Entkoppeln") { [self] in egg.funk.book.remove(q); egg.note("\(q.name) kann nicht mehr anrufen") }] } ?? []) + [Act("⬆️", "Nach oben") { [self] in l.insert(l.remove(at: k), at: 0); sel = 0; Store.set("people", l) }], common: false) }
    /// Only someone paired can really be called. For the others a page says so, and offers the test call.
    override func press() { guard sel >= 0, sel < l.count else { return }; if let p = peer(sel) { if egg.net.mode == .off { egg.note("Kein Netz"); return }; egg.open(FunkCall(egg, egg.funk.call(p))) } else { egg.open(FunkStart(egg, l[sel])) } }
    /// Right button: a test call the other way round, which says that it is one.
    override func next() { let n = l[sel]; egg.note("Testanruf in 8 s"); let e = egg; Task { try? await Task.sleep(for: .seconds(8)); if !(e.top is Call), e.funk.talk == nil { e.wake(); let c = Call(e, n); c.state = .incoming; e.open(c, id: "calls") } } }
    override func heard(_ t: String) { let q = t.lowercased(); if let i = l.firstIndex(where: { q.contains($0.lowercased()) }) { sel = i; press() } else { egg.note("Kenne ich nicht") } }
}

/// The test call, without anyone at the other end. The other person is an echo: you hear your own words, late by the delay of the way there and back.
final class Call: App, Lit {
    override var rush: Bool { true }
    enum State { case dialing, incoming, talk, add, board, end }
    let who: String; var state = State.dialing, began = Date(), spot: CGPoint?, note = "", pinned = 0, hears = false, demo = false; private var ring = Date.distantPast, sent = Date()
    init(_ e: Egg, _ w: String) { who = w; super.init(e) }
    override var ownMic: Bool { true }
    override var awake: Bool { state != .end }
    override var fps: Double { egg.listening ? 15 : 5 }
    var lamp: UIColor? { state == .end ? nil : state == .incoming ? (Int(Date().timeIntervalSince1970 * 2) % 2 == 0 ? C.green : nil) : C.green }
    override func open() { guard !demo, !Egg.testing else { return }; if state == .dialing { run { [self] in do { try await egg.net.server(up: 2000, down: 3000, think: 1.5) } catch { egg.leave(); throw error }; if state == .dialing { state = .talk; began = Date(); egg.motor.buzz([0.1]) } } } }
    override func tick() {
        if state == .incoming, -ring.timeIntervalSinceNow > 2.5 { ring = Date(); egg.motor.buzz([0.5, 0.5]); egg.sound.alarm() }
        if egg.listening, state != .end, spot == nil, -sent.timeIntervalSinceNow > 0.1 { sent = Date(); egg.net.voice(300) } }
    private var time: String { let t = demo ? 134 : max(0, Int(-began.timeIntervalSinceNow)); return String(format: "%02d:%02d", t / 60, t % 60) }
    override func draw(_ s: Canvas) {
        let live = egg.listening || demo
        switch state {
        case .dialing: s.text(233, 215, who, 66, fit: 380); s.text(233, 262, demo ? "wird angerufen …" : "Testanruf …", 30, C.sub, 400); s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .incoming: s.ring(1, C.green, inset: 4, width: 14); s.text(233, 130, demo ? "Anruf" : "Testanruf", 30, C.sub, 400); s.text(233, 230, who, 72, fit: 380); s.text(233, 300, "Knopf drücken", 30, C.white, 400); s.text(233, 338, "zum Annehmen", 30, C.white, 400); s.tabs(next: false, menu: false, back: .cancel)
        case .talk: s.ring(1, C.green, inset: 4, width: 6); s.text(233, 92, time, 28, C.sub, 400); s.text(233, 215, who, 66, fit: 380); s.text(233, 262, live ? "hört dich" : hears ? "spricht" : "Halten zum Sprechen", 30, live ? C.green : hears ? C.acc : C.sub, 500)
            if demo { for (i, h) in ([14, 30, 46, 62, 40, 54, 26, 38, 16] as [CGFloat]).enumerated() { let x = 233 + CGFloat(i - 4) * 18; s.rect(x - 5, 325 - h / 2, x + 5, 325 + h / 2, C.btn, 5) } } else if live || hears { egg.bars(s, 233, 325, live ? C.btn : C.acc) } else { s.text(233, 330, "Testanruf: du hörst dein Echo", 23, C.sub, 400) }; s.tabs(menu: false, back: .cancel, live: live)
        case .add: s.ring(1, C.green, inset: 4, width: 6); s.text(233, 82, "\(who)  \(time)", 28, C.green, 500, fit: 260); s.text(233, 138, "Board dazu?", 38); s.rect(66, 164, 400, 262, C.felt, 22); s.text(233, 206, Mati.code.joined(separator: " "), 32, C.mati); s.text(233, 242, "zuletzt benutzt", 25, C.sub, 400); s.hit(CGRect(x: 66, y: 164, width: 334, height: 98)) { [self] in state = .board; Task { try? await egg.net.pay(25_000) } }
            s.pill(233, 313, 302, 74, "Neues Board", C.dark, 32) { [self] in Mati.notes.removeAll { $0.by == "Du" }; state = .board }; s.tabs(next: false, menu: false, back: .cancel)
        case .board:
            if spot != nil, live || !note.isEmpty { s.rect(0, 0, 466, 466, C.felt); s.ring(1, mix(C.felt, C.green, 0.45), inset: 4, width: 8); s.text(243, 82, "\(who) hört nichts", 25, C.pink, 500, fit: 290); Mati.postit(s, (note.isEmpty ? egg.sound.words : note) + "|", C.pink, y0: 98); s.text(233, 348, "Loslassen: anheften", 26, C.white, 500); s.tabs(next: false, menu: false, back: .cancel, live: true, mic: rgb(214, 100, 150)) }
            else { MatiZoom.whole(s); s.ring(1, C.green, inset: 4, width: 8); s.text(233, 74, "\(who)  \(time)", 28, C.green, 600, fit: 250); s.hit(CGRect(x: 0, y: 0, width: 466, height: 466)) { [self] in let p = egg.point, r = CGRect(x: p.x - 10, y: p.y - 10, width: 20, height: 20); if MatiZoom.tiles.contains(where: { $0.0.intersects(r) }) || Mati.notes.contains(where: { CGRect(x: $0.x, y: $0.y, width: 98, height: 92).intersects(r) }) { spot = nil } else { spot = p; egg.motor.buzz([0.03]) } }
                if let p = spot { s.rect(p.x - 30, p.y - 28, p.x + 30, p.y + 28, C.pink); s.text(p.x, p.y + 12, "+", 36, C.ink) }; s.tabs(next: false, menu: false, live: live, mic: spot == nil ? C.btn : rgb(214, 100, 150)) }
        case .end: s.text(233, 100, "Aus dem Anruf", 29, C.mati); let n = demo ? 3 : pinned; s.emo(134, 172, "📌", 42); s.text(176, 185, n == 1 ? "1 Notiz" : "\(n) Notizen", 36, C.white, 500, .left); s.emo(134, 240, "⏱️", 42); s.text(176, 253, "\(time) Minuten", 36, C.white, 500, .left); if demo { s.emo(134, 308, "✅", 42); s.text(176, 321, "2 Aufgaben", 36, C.white, 500, .left) }; s.text(233, 372, n > 0 ? "Schon am Board" : "Knopf: fertig", 28, C.mati, 500); s.tabs(next: false, back: .back) }
    }
    override func press() { switch state { case .incoming: egg.sound.stopTone(); state = .talk; began = Date(); case .end: egg.leave(); default: egg.note("Halten zum Sprechen") } }
    override func next() { if state == .talk { state = .add } }
    override func holdNext() { if state != .talk { super.holdNext() } }
    override var nameNext: String { state == .talk ? "" : "Menü" }
    override func more(_ i: Int?) -> More { switch state { case .talk: More(title: who, acts: [Act("🧩", "Board dazu") { [self] in state = .add }, Act("🔊", "Lauter") { [egg] in egg.sound.volume += 0.15 }, Act("🔉", "Leiser") { [egg] in egg.sound.volume -= 0.15 }, Act("📴", "Auflegen") { [self] in _ = back() }], common: false); case .dialing, .incoming: More(title: who, acts: [Act("📴", state == .incoming ? "Ablehnen" : "Abbrechen") { [self] in egg.sound.stopTone(); egg.leave() }] + (state == .incoming ? [Act("📞", "Annehmen") { [self] in press() }, Act("🔇", "Nicht klingeln") { [egg] in egg.sound.stopTone(); egg.silent = true }] : []), common: false)
        case .add, .board: More(title: who, acts: [Act("🎙️", "Nur reden") { [self] in spot = nil; note = ""; state = .talk }, Act("📴", "Auflegen") { [self] in state = .talk; _ = back() }], common: false)
        case .end: More(title: who, acts: [Act("📞", "Nochmals") { [self] in egg.leave(); egg.open(Call(egg, who), id: "calls") }, Act("🏠", "Start") { [egg] in egg.home() }], common: false) } }
    override func back() -> Bool { switch state { case .add: state = .talk; case .board: if spot != nil { spot = nil; note = "" } else { state = .talk }; case .talk: state = .end; length = -began.timeIntervalSinceNow; case .incoming, .dialing: egg.sound.stopTone(); return false; case .end: return false }; return true }
    private var length = 0.0
    override func micDown() { if state == .incoming || state == .dialing { return }; hears = false }
    override func micUp() {
        guard state != .end, state != .incoming, egg.sound.taken else { return }
        if state == .board, let p = spot { run { [self] in note = egg.sound.words; let t = try await egg.sound.understood(); note = ""; spot = nil; if !t.isEmpty { Mati.pin(t, egg, at: CGPoint(x: min(330, max(40, p.x - 49)), y: min(330, max(60, p.y - 46)))); pinned += 1 } }; return }
        let wait = egg.net.callDelay * 2, clip = egg.sound.clip; egg.sound.drop(); run { [self] in guard egg.net.mode != .off else { throw EggError.offline }; try await Task.sleep(for: .seconds(wait)); guard state == .talk || state == .board, !egg.listening else { return }; hears = true; egg.sound.play(file: clip) { [weak self] in self?.hears = false; self?.egg.dirty = true } } }
    override func close() { if state == .incoming { egg.sound.stopTone() } }
}

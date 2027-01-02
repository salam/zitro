import UIKit
import Vision

final class Calc: App {
    override var shares: Bool { true }
    static var radial: Bool { get { Store.get("calcRadial", true) } set { Store.set("calcRadial", newValue) } }
    var e = "", done = false, view: Bool?
    private var radial: Bool { view ?? Self.radial }
    private var result: String { Sum.value(e).map(Sum.show) ?? "" }
    override var gist: String? { e.isEmpty ? "Null." : done || result.isEmpty ? e : result }
    func tap(_ k: String) {
        switch k { case "⌫": if done { e = "" } else if !e.isEmpty { e.removeLast() }; done = false
        case "=": if let v = Sum.value(e) { e = v.isFinite ? Sum.show(v) : ""; done = true; if !v.isFinite { egg.note("Geht nicht") } }
        default: let op = "+−×÷".contains(k); if done && !op { e = "" }; done = false; if op { if e.isEmpty { if k == "−" { e = k }; return }; if let l = e.last, "+−×÷".contains(l) { e.removeLast() } }
            if k == ",", let part = e.split(whereSeparator: { "+−×÷".contains($0) }).last, part.contains(","), !"+−×÷".contains(e.last!) { return }; if e.count < 24 { e += k } }
    }
    private var pretty: String { e.map { "+−×÷".contains($0) ? " \($0) " : String($0) }.joined() }
    private func dots(_ s: Canvas, _ y: CGFloat, _ on: Int) { for i in 0..<2 { s.dot(233 + (CGFloat(i) - 0.5) * 24, y, 5, i == on ? C.white : C.grey) } }
    override func draw(_ s: Canvas) {
        if radial {
            for (i, k) in ["⌫", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", ","].enumerated() { let a = CGFloat(i) * 30, d = k.first!.isNumber; s.sector(152, 231, a - 15, a + 15, d ? C.dark : C.key) { [self] in tap(k) }; let p = at(191, a); if k == "⌫" { s.text(p.x, p.y + 11, k, 32, font: UIFont.systemFont(ofSize: 32)) } else { s.text(p.x, p.y + 15, k, 42, C.white, 500) } }
            for (i, k) in "+−×÷".enumerated() { let a = 270 - CGFloat(i + 1) * 45; s.sector(62, 147, a, a + 45, rgb(60, 84, 140)) { [self] in tap(String(k)) }; let p = at(106, a + 22.5); s.text(p.x, p.y + 14, String(k), 42, C.white, 500) }
            s.sector(0, 57, 90, 270, C.acc, gap: 0) { [self] in tap("=") }; s.text(233, 278, "=", 44, C.ink); dots(s, 112, 1)
            s.text(233, 172, done || e.isEmpty ? "" : pretty, 32, C.sub, 400, fit: 230); s.text(233, 220, done || result.isEmpty ? (e.isEmpty ? "0" : e) : result, 54, fit: 250)
        } else {
            dots(s, 424, 0); s.text(350, 88, e.isEmpty ? "0" : pretty, 34, C.white, 500, .right, fit: 240)
            for (j, r) in ["789÷", "456×", "123−", "0,=+"].enumerated() { for (i, k) in r.enumerated() { let x = 233 + (CGFloat(i) - 1.5) * 80, y = 148 + CGFloat(j) * 72; s.rect(x - 36, y - 32, x + 36, y + 32, k == "=" ? C.acc : i < 3 ? C.dark : C.key, 16); s.text(x, y + 13, String(k), 36, k == "=" ? C.ink : C.white, 500); s.hit(CGRect(x: x - 39, y: y - 35, width: 78, height: 70)) { [self] in tap(String(k)) } } }
            s.hit(CGRect(x: 90, y: 30, width: 290, height: 76)) { [self] in tap("⌫") }
        }
    }
    override func swipe(_ dx: Int, _ dy: Int) { if dx != 0 { let r = !radial; if view != nil { view = r }; Self.radial = r } }
    override func next() { swipe(1, 0) }
    override func press() { tap("=") }
    override func more(_ i: Int?) -> More { let v = Sum.value(e); return More(title: result.isEmpty ? "Rechner" : result, acts: [Act("🧹", "Alles löschen") { [self] in e = ""; done = false }, Act(radial ? "🔢" : "⭕", radial ? "Tastenfeld" : "Als Ring") { [self] in swipe(1, 0) }] + (v == nil ? [] : [Act("💶", "Franken in Euro") { [self] in egg.command("\(result) Franken in Euro") }]), text: e.isEmpty ? "" : "\(pretty) = \(result)", common: v != nil) }
    override func heard(_ t: String) { if let s = Words.sum(t) { egg.open(CalcVoice(egg, s)) } else { egg.command(t) } }
}
final class CalcVoice: App {
    override var shares: Bool { true }
    let e: String; init(_ g: Egg, _ e: String) { self.e = e; super.init(g) }
    var value: String { Sum.value(e).map(Sum.show) ?? "?" }
    override var gist: String? { value }
    override func open() { egg.sound.say(value) }
    override func draw(_ s: Canvas) { s.text(233, 150, e.map { "+−×÷".contains($0) ? " \($0) " : String($0) }.joined(), 40, C.sub, 400, fit: 330); s.text(233, 280, value, value.count > 6 ? 84 : 130, fit: 430); s.tabs(next: false) }
    override func heard(_ t: String) { let l = t.lowercased(); if let s = Words.sum((["plus", "minus", "mal", "durch", "geteilt"].contains { l.hasPrefix($0) } ? value + " " : "") + t) { egg.leave(); egg.open(CalcVoice(egg, s)) } else { egg.command(t) } }
}

// ---------------------------------------------------------------- chess
struct Board {
    var sq: [Character], white = true, castle = "KQkq", ep = -1            // sq[0] = a8
    init(_ fen: String = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1") {
        let p = fen.split(separator: " ").map(String.init); sq = p[0].flatMap { c -> [Character] in c == "/" ? [] : c.isNumber ? Array(repeating: ".", count: c.wholeNumberValue!) : [c] }
        white = p.count < 2 || p[1] == "w"; castle = p.count > 2 ? p[2] : "KQkq"; if p.count > 3, p[3] != "-", let i = Board.index(p[3]) { ep = i }
    }
    static func name(_ i: Int) -> String { "\("abcdefgh".map { $0 }[i % 8])\(8 - i / 8)" }
    static func index(_ s: String) -> Int? { let c = Array(s); guard c.count == 2, let f = "abcdefgh".map({ $0 }).firstIndex(of: c[0]), let r = c[1].wholeNumberValue, (1...8).contains(r) else { return nil }; return (8 - r) * 8 + f }
    struct Move: Equatable { let from: Int, to: Int; var promo: Character = "." }
    private static let jump: [Character: [(Int, Int)]] = ["n": [(1, 2), (2, 1), (-1, 2), (-2, 1), (1, -2), (2, -1), (-1, -2), (-2, -1)], "k": [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)], "r": [(1, 0), (0, 1), (-1, 0), (0, -1)], "b": [(1, 1), (-1, 1), (1, -1), (-1, -1)], "q": [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 1), (-1, 1), (1, -1), (-1, -1)]]
    func attacked(_ i: Int, byWhite w: Bool) -> Bool {
        let x = i % 8, y = i / 8, low = { (c: Character) in Character(c.lowercased()) }
        for dx in [-1, 1] { let a = x + dx, b = y + (w ? 1 : -1); if (0..<8).contains(a), (0..<8).contains(b), sq[b * 8 + a] == (w ? "P" : "p") { return true } }
        for (k, dirs) in Board.jump where k != "q" { for (dx, dy) in dirs { var a = x + dx, b = y + dy, first = true
            while (0..<8).contains(a), (0..<8).contains(b) { let c = sq[b * 8 + a]; if c != "." { if c.isUppercase == w { let l = low(c); if l == k || (l == "q" && (k == "r" || k == "b")) { return true } }; break }; if k == "n" || k == "k" { break }; first = false; a += dx; b += dy }; _ = first } }
        return false
    }
    func inCheck(_ w: Bool) -> Bool { sq.firstIndex(of: w ? "K" : "k").map { attacked($0, byWhite: !w) } ?? true }
    func after(_ m: Move) -> Board {
        var b = self; let p = sq[m.from], l = p.lowercased(); b.sq[m.to] = m.promo == "." ? p : m.promo; b.sq[m.from] = "."; b.ep = -1; b.white.toggle()
        if l == "p" { if m.to == ep { b.sq[m.to + (white ? 8 : -8)] = "." }; if abs(m.to - m.from) == 16 { b.ep = (m.to + m.from) / 2 } }
        if l == "k", abs(m.to - m.from) == 2 { let r = m.to > m.from ? (m.from + 3, m.from + 1) : (m.from - 4, m.from - 1); b.sq[r.1] = b.sq[r.0]; b.sq[r.0] = "." }
        for i in [m.from, m.to] { let gone = [0: "q", 7: "k", 4: "kq", 56: "Q", 63: "K", 60: "KQ"][i] ?? ""; b.castle.removeAll { gone.contains($0) } }; return b
    }
    func moves() -> [Move] {
        var out: [Move] = []
        for i in 0..<64 where sq[i] != "." && sq[i].isUppercase == white {
            let x = i % 8, y = i / 8, k = Character(sq[i].lowercased())
            func add(_ t: Int) { if k == "p", t / 8 == 0 || t / 8 == 7 { for q in "qrbn" { out.append(Move(from: i, to: t, promo: white ? Character(q.uppercased()) : q)) } } else { out.append(Move(from: i, to: t)) } }
            if k == "p" { let d = white ? -1 : 1; if (0..<8).contains(y + d), sq[i + 8 * d] == "." { add(i + 8 * d); if y == (white ? 6 : 1), sq[i + 16 * d] == "." { add(i + 16 * d) } }
                for dx in [-1, 1] where (0..<8).contains(x + dx) && (0..<8).contains(y + d) { let t = i + 8 * d + dx; if t == ep || (sq[t] != "." && sq[t].isUppercase != white) { add(t) } } }
            else { for (dx, dy) in Board.jump[k]! { var a = x + dx, b = y + dy; while (0..<8).contains(a), (0..<8).contains(b) { let t = b * 8 + a; if sq[t] == "." { add(t) } else { if sq[t].isUppercase != white { add(t) }; break }; if k == "n" || k == "k" { break }; a += dx; b += dy } }
                if k == "k", !attacked(i, byWhite: !white) {
                    if castle.contains(white ? "K" : "k"), sq[i + 1] == ".", sq[i + 2] == ".", !attacked(i + 1, byWhite: !white) { add(i + 2) }
                    if castle.contains(white ? "Q" : "q"), sq[i - 1] == ".", sq[i - 2] == ".", sq[i - 3] == ".", !attacked(i - 1, byWhite: !white) { add(i - 2) } } }
        }
        return out.filter { !after($0).inCheck(white) }
    }
    private static let worth: [Character: Int] = ["p": 100, "n": 320, "b": 330, "r": 500, "q": 900, "k": 0]
    var score: Int { var s = 0; for i in 0..<64 where sq[i] != "." { let c = sq[i], x = abs(2 * (i % 8) - 7), y = abs(2 * (i / 8) - 7), l = Character(c.lowercased()); let v = Board.worth[l]! + (l == "k" ? 0 : l == "p" ? (c.isUppercase ? 6 - i / 8 : i / 8 - 1) * 6 + (7 - x) : (14 - x - y) * 2); s += c.isUppercase ? v : -v }; return white ? s : -s }
    func search(_ d: Int, _ a: Int, _ b: Int) -> Int {
        if d == 0 { return score }; let ms = moves(); if ms.isEmpty { return inCheck(white) ? -100_000 - d : 0 }; var a = a
        for m in ms.sorted(by: { (sq[$0.to] != "." ? 1 : 0) > (sq[$1.to] != "." ? 1 : 0) }) { let v = -after(m).search(d - 1, -b, -a); if v >= b { return b }; a = max(a, v) }; return a
    }
    func best(_ depth: Int = 2) -> Move? { moves().map { ($0, -after($0).search(depth, -1_000_000, 1_000_000) + Int.random(in: 0...8)) }.max { $0.1 < $1.1 }?.0 }
    func perft(_ d: Int) -> Int { d == 0 ? 1 : moves().reduce(0) { $0 + after($1).perft(d - 1) } }
    var fen: String { (0..<8).map { r in var o = "", n = 0; for c in sq[r * 8..<r * 8 + 8] { if c == "." { n += 1 } else { if n > 0 { o += "\(n)"; n = 0 }; o.append(c) } }; return o + (n > 0 ? "\(n)" : "") }.joined(separator: "/") + " \(white ? "w" : "b") \(castle.isEmpty ? "-" : castle) \(ep < 0 ? "-" : Board.name(ep))" }
}

/// You are white. First the piece in the ring, then the square; both are coloured the same on the board.
final class Chess: App {
    var b = Board(Store.get("chess", Board().fen)), from = -1, kind: Character = ".", page = 0, big = false, busy = false, last: Board.Move?, demo = false
    override var gist: String? { let end = b.moves().isEmpty; return (last.map { "Letzter Zug: \(Board.name($0.from)) nach \(Board.name($0.to)). " } ?? "") + (end ? "Das Spiel ist zu Ende." : busy ? "Zitro denkt nach." : b.inCheck(true) ? "Schach! Du bist am Zug." : "Du bist am Zug.") }
    private static let kinds: [(Character, String, UIColor)] = [("k", "♚", rgb(255, 214, 40)), ("q", "♛", rgb(255, 120, 190)), ("r", "♜", rgb(255, 132, 60)), ("b", "♝", rgb(110, 220, 110)), ("n", "♞", rgb(95, 185, 255)), ("p", "♟", C.white)]
    private static let goals = [rgb(255, 214, 40), rgb(255, 120, 190), rgb(110, 220, 110), rgb(255, 132, 60), rgb(95, 185, 255), rgb(190, 140, 255), rgb(80, 230, 220)]
    private func glyph(_ s: Canvas, _ c: Character, _ x: CGFloat, _ y: CGFloat, _ px: CGFloat, _ col: UIColor, edge: CGFloat = 0) { let g = Self.kinds.first { $0.0 == Character(c.lowercased()) }!.1; s.text(x, y, g + "\u{FE0E}", px, col, font: UIFont(name: "AppleSymbols", size: px * 1.15) ?? .systemFont(ofSize: px), edge: edge) }
    private var targets: [Int] { from < 0 ? [] : Array(Set(b.moves().filter { $0.from == from }.map(\.to))).sorted { Board.name($0) < Board.name($1) } }
    private func grid(_ s: Canvas, _ o: CGFloat, _ q: CGFloat, _ light: UIColor, _ dark: UIColor, _ px: CGFloat, _ colour: (Int) -> UIColor?) {
        for i in 0..<64 { let x = o + CGFloat(i % 8) * q, y = o + CGFloat(i / 8) * q, hot = last.map { $0.from == i || $0.to == i } ?? false; s.rect(x, y, x + q, y + q, colour(i) ?? (hot ? rgb(150, 140, 80) : (i / 8 + i % 8) % 2 == 0 ? light : dark)) }
        if from >= 0 { let x = o + CGFloat(from % 8) * q, y = o + CGFloat(from / 8) * q; s.line([CGPoint(x: x + 1.5, y: y + 1.5), CGPoint(x: x + q - 1.5, y: y + 1.5), CGPoint(x: x + q - 1.5, y: y + q - 1.5), CGPoint(x: x + 1.5, y: y + q - 1.5), CGPoint(x: x + 1.5, y: y)], C.white, 3) }
        for i in 0..<64 where b.sq[i] != "." { let w = b.sq[i].isUppercase; glyph(s, b.sq[i], o + CGFloat(i % 8) * q + q / 2, o + CGFloat(i / 8) * q + q * 0.82, px, w ? (from < 0 && !big ? Self.kinds.first { $0.0 == Character(b.sq[i].lowercased()) }!.2 : C.white) : C.ink, edge: w ? 1.2 : 0) }
    }
    override func draw(_ s: Canvas) {
        if big { grid(s, 69, 41, rgb(222, 205, 170), rgb(120, 92, 62), 36) { [self] i in targets.contains(i) ? rgb(130, 170, 90) : nil }
            for i in 0..<64 { s.hit(CGRect(x: 69 + CGFloat(i % 8) * 41, y: 69 + CGFloat(i / 8) * 41, width: 41, height: 41)) { [self] in if targets.contains(i) { go(i) } else if b.sq[i].isUppercase, !busy { from = i; kind = Character(b.sq[i].lowercased()) } } }; return }
        let ms = b.moves(), over = ms.isEmpty
        let t = targets, per = t.count > 7 ? 6 : 7, shown = Array(t.dropFirst(page * per).prefix(per)), more = t.count > 7
        if over || busy { s.sector(140, 232, 0, 360, C.dark, gap: 0); if over { s.text(233, 58, b.inCheck(b.white) ? (b.white ? "Matt" : "Gewonnen!") : "Patt", 34, C.acc); s.text(233, 428, "Knopf: neu", 26, C.white, 500) } else { s.text(233, 58, "Ich denke …", 28, C.sub, 400) } }
        else if from < 0 {
            let on = Self.kinds.filter { k in ms.contains { Character(b.sq[$0.from].lowercased()) == k.0 } }, w = 360 / CGFloat(on.count)
            for (i, k) in on.enumerated() { let m = (CGFloat(i) + 0.5) * w; s.sector(60, 232, CGFloat(i) * w, CGFloat(i + 1) * w, C.dark) { [self] in pick(k.0) }; let p = mid(m); glyph(s, k.0, p.x, p.y + 19, 54, k.2) }
        } else {
            let n = shown.count + (more ? 1 : 0), w = 360 / CGFloat(max(1, n))
            for i in 0..<n { let m = (CGFloat(i) + 0.5) * w, p = mid(m); if i < shown.count { let g = shown[i]; s.sector(60, 232, CGFloat(i) * w, CGFloat(i + 1) * w, C.dark) { [self] in go(g) }; s.text(p.x, p.y + 13, Board.name(g), 38, Self.goals[i]) } else { s.sector(60, 232, CGFloat(i) * w, CGFloat(i + 1) * w, C.key) { [self] in page = (page + 1) * per < t.count ? page + 1 : 0 }; s.text(p.x, p.y + 10, "mehr", 28, C.white) } }
        }
        s.rect(100, 100, 366, 366, C.black); grid(s, 105, 32, rgb(176, 172, 164), rgb(112, 108, 102), 29) { i in shown.firstIndex(of: i).map { Self.goals[$0] } }
        s.hit(CGRect(x: 105, y: 105, width: 256, height: 256)) { [self] in if from >= 0 { pick(kind) } }
    }
    private func mid(_ m: CGFloat) -> CGPoint { let t = m * .pi / 180; return at((232 + 133 / max(abs(sin(t)), abs(cos(t)))) / 2, m) }
    /// Tapping the same kind again takes the next piece of that kind.
    func pick(_ k: Character) { let own = Array(Set(b.moves().map(\.from).filter { Character(b.sq[$0].lowercased()) == k })).sorted(); guard !own.isEmpty else { return }; let n = own.firstIndex(of: from).map { ($0 + 1) % own.count } ?? 0; kind = k; page = 0; from = own[n] }
    func go(_ t: Int) {
        guard !busy, let m = b.moves().first(where: { $0.from == from && $0.to == t }) else { return }; old.append(b.fen); b = b.after(m); last = m; from = -1; page = 0; save(); guard !b.moves().isEmpty else { egg.motor.buzz([0.2]); return }; busy = true; let now = b
        Task { let r = await Task.detached(priority: .userInitiated) { now.best() }.value; try? await Task.sleep(for: .milliseconds(400)); if let r, now.fen == b.fen { b = b.after(r); last = r; egg.motor.buzz(b.inCheck(true) ? [0.1, 0.1] : [0.05]) }; busy = false; save(); egg.dirty = true }
    }
    private func save() { if !demo { Store.set("chess", b.fen) } }
    override func next() { big.toggle() }
    override func more(_ i: Int?) -> More { More(title: "Schach", acts: [Act("💡", "Tipp") { [self] in guard !busy, b.white else { return }; let now = b; busy = true; Task { let m = await Task.detached(priority: .userInitiated) { now.best() }.value; busy = false; if let m, now.fen == b.fen { from = m.from; kind = Character(b.sq[m.from].lowercased()); egg.note("\(Board.name(m.from)) nach \(Board.name(m.to))") }; egg.dirty = true } },
        Act("↩️", "Zug zurück") { [self] in if !busy, let o = old.popLast() { b = Board(o); from = -1; last = nil; save() } else { egg.note("Kein Zug da") } }, Act("🔁", "Neues Spiel") { [self] in if !busy { old.append(b.fen); b = Board(); from = -1; last = nil; save() } }], common: false) }
    private var old: [String] = []
    override func back() -> Bool { if from >= 0 { from = -1; page = 0; return true }; return false }
    override func press() { if b.moves().isEmpty { b = Board(); last = nil; save() } else { egg.note(b.inCheck(true) ? "Schach!" : "Du bist am Zug") } }
    override func open() { if !b.white, !demo { b = Board(); save() } }
    override func heard(_ t: String) { let k = t.lowercased().replacingOccurrences(of: " ", with: ""); let c = k.matches(of: /[a-h][1-8]/).map { String($0.0) }.compactMap(Board.index)
        if c.count == 2, b.moves().contains(where: { $0.from == c[0] && $0.to == c[1] }) { from = c[0]; go(c[1]); return }
        let p = [("springer", "n"), ("läufer", "b"), ("turm", "r"), ("dame", "q"), ("könig", "k")].first { k.contains($0.0) }.map { Character($0.1) } ?? "p", m = b.moves().filter { c.last == $0.to && Character(b.sq[$0.from].lowercased()) == p }
        if Set(m.map(\.from)).count == 1 { from = m[0].from; go(m[0].to) } else { egg.note(m.isEmpty ? "Zug nicht möglich" : "Welche Figur?") } }
}

// ---------------------------------------------------------------- sketch
struct Stroke: Codable { var c: Int, p: [CGPoint] }
/// `photo`: a picture under the strokes, `made`: what became of the sketch, both as files; `sees`: what the AI recognised.
struct Page: Codable { var s: [Stroke] = [], words = "", at = Date(); var photo: String?, made: [String]?, sees: String? }
final class Sketch: App {
    static let pens = [rgb(45, 45, 50), rgb(50, 120, 215), rgb(56, 150, 70), rgb(240, 170, 20), rgb(214, 64, 56)], names = ["schwarz", "blau", "grün", "gelb", "rot"]
    enum View { case draw, read, clean, made }
    var pages: [Page] = Store.get("pages", [Page()]), i = 0, pen = 0, view = View.draw, reading = false, demo = false, clean: UIImage?, k = 0, working = ""
    override var fps: Double { working.isEmpty ? 6 : 12 }
    override var awake: Bool { view == .draw || !working.isEmpty }
    private func save() { if !demo { Store.set("pages", pages) } }
    static func paint(_ s: Canvas, _ l: [Stroke], w: CGFloat = 7) { for x in l { s.line(x.p, pens[x.c], w, round: true) } }
    static func picture(_ l: [Stroke], w: CGFloat = 7) -> UIImage { let c = Canvas(); c.frame { s in s.rect(0, 0, 466, 466, C.paper); paint(s, l, w: w) }; return UIImage(cgImage: c.image()!) }
    /// A page as a picture, with the photo under it.
    static func picture(_ p: Page) -> UIImage { let c = Canvas(); c.frame { s in ground(s, p); paint(s, p.s) }; return UIImage(cgImage: c.image()!) }
    private static func ground(_ s: Canvas, _ p: Page) { s.rect(0, 0, 466, 466, C.paper); if let f = p.photo, let i = Atelier.load(f) { s.image(i, CGRect(x: 0, y: 0, width: 466, height: 466)) } }
    private var made: [String] { pages[i].made ?? [] }
    /// What a question is about: the picture on the screen, and the sketch it came from.
    private var context: ([UIImage], String) {
        let p = pages[i]; var l = [Self.picture(p)], t = p.photo == nil ? "Die Person hat auf dem Gerät eine Skizze gezeichnet." : "Die Person hat auf dem Gerät auf ein Foto gezeichnet."
        if view == .made, k < made.count, let m = Atelier.load(made[k]) { l = [m, l[0]]; t += " Das erste Bild wurde daraus gemacht, das zweite ist die Skizze." }
        if !p.words.isEmpty { t += " Gelesene Wörter: «\(p.words)»." }; if let e = p.sees, !e.isEmpty { t += " Zu sehen ist: \(e)." }
        if !Atelier.can { t += " Du siehst das Bild nicht, nur diese Angaben." }; return (l, t) }
    override func draw(_ s: Canvas) {
        let p = pages[i]
        if !working.isEmpty { s.image(Self.picture(p), CGRect(x: 133, y: 96, width: 200, height: 200)); s.cg.setStrokeColor(C.black.cgColor); s.cg.setLineWidth(60); s.cg.strokeEllipse(in: CGRect(x: 103, y: 66, width: 260, height: 260)); let a = CGFloat(Date().timeIntervalSince1970 * 200).truncatingRemainder(dividingBy: 360); s.arc(112, a, a + 100, C.acc, 8, centre: CGPoint(x: 233, y: 196)); s.text(233, 350, "\(working) entsteht …", 30, C.white, 500); s.text(233, 384, "dauert bis zu 2 Minuten", 22, C.sub, 400); s.tabs(next: false, menu: false, back: .cancel, a: false); return }
        switch view {
        case .made:
            k = min(k, max(0, made.count - 1)); if k < made.count, let m = Atelier.load(made[k]) { s.image(m, CGRect(x: 0, y: 0, width: 466, height: 466)) } else { s.text(233, 240, "Bild fehlt", 32) }; s.tabs(next: made.count > 1)
        case .draw:
            Self.ground(s, p); Self.paint(s, p.s); let l = (pen + 4) % 5, r = (pen + 1) % 5
            s.arc(233, 296, 330, Self.pens[l], 43); s.arc(233, 30, 64, Self.pens[r], 43); let a = at(211, 313), b = at(211, 47); s.tri(a.x, a.y, 10, "left", C.white); s.tri(b.x, b.y, 10, "right", C.white); s.arc(233, 334, 386, Self.pens[pen], 14)
            if p.s.isEmpty, p.photo == nil { s.text(233, 220, "Zeichnen mit dem Finger", 26, C.grey, 400) }; s.tabs(next: false, menu: false, back: .none)
        case .read:
            s.image(Self.picture(p), CGRect(x: 128, y: 40, width: 210, height: 210)); s.cg.setStrokeColor(C.black.cgColor); s.cg.setLineWidth(60); s.cg.strokeEllipse(in: CGRect(x: 98, y: 10, width: 270, height: 270))
            let words = reading ? "lese …" : !p.words.isEmpty ? p.words : p.sees ?? "Keine Wörter gefunden"
            s.para(words, words.count > 18 ? 32 : 40, C.white, 600, y: 300, lh: 38, until: 342)
            s.text(233, 372, reading ? "" : p.words.isEmpty ? "Halten und erklären" : "Stimmt das?", 25, C.sub, 400); if demo { s.pill(233, 404, 190, 42, "Sauber zeichnen", C.dark, 22) { [self] in tidy() } } else { s.pill(172, 404, 116, 42, "Sauber", C.dark, 22) { [self] in tidy() }; s.pill(300, 404, 128, 42, "Umwandeln", C.btn, 22) { [self] in choose() } }; s.tabs(back: .cancel)
        case .clean:
            if let clean { s.image(clean, CGRect(x: 0, y: 0, width: 466, height: 466)) }; s.text(233, 404, "auf dem Gerät geglättet", 20, C.grey, 400); s.tabs()
        }
    }
    override func drag(_ d: Drag) -> Bool {
        guard view == .draw, working.isEmpty else { return false }
        switch d { case .began(let p): pages[i].s.append(Stroke(c: pen, p: [p])); case .moved(let p): if let q = pages[i].s.last?.p.last, hypot(p.x - q.x, p.y - q.y) > 3 { pages[i].s[pages[i].s.count - 1].p.append(p) }; case .ended: pages[i].at = Date(); save() }; return true
    }
    override func next() { switch view { case .draw: pen = (pen + 1) % 5; case .read: tidy(); case .clean: if made.isEmpty { view = .draw } else { k = 0; view = .made }; case .made: k = (k + 1) % max(1, made.count) } }
    override var nameNext: String { "Menü" }
    override var nameBack: String { view == .draw ? "Fertig" : "Zeichnen" }
    override var patience: Double { view == .draw ? 0.9 : 0.55 }        // writing small must not open the wheel
    override var slack: CGFloat { view == .draw ? 6 : 16 }
    override func drop() { if !pages[i].s.isEmpty { pages[i].s.removeLast() } }
    override func more(_ n: Int?) -> More {
        if view == .made { return More(title: "Bild", acts: [Act("💬", "Was ist das?") { [self] in heard("Was ist auf dem Bild zu sehen?") }, Act("🧩", "Ans Board") { [self] in pin() }, Act("🎨", "Anders") { [self] in choose() }, Act("🖼️", "Darauf malen") { [self] in pages.insert(Page(photo: made[k]), at: 0); i = 0; view = .draw; save() }, Act("🗑️", "Löschen") { [self] in if k < made.count { pages[i].made?.remove(at: k); save(); if made.isEmpty { view = .draw } } }], common: false) }
        return More(title: "Skizze \(i + 1) von \(pages.count)", acts: [Act("🎨", "Umwandeln") { [self] in choose() }, Act("🧩", "Ans Board") { [self] in pin() }, Act("↩️", "Rückgängig") { [self] in heard("rückgängig") }, Act("📄", "Neue Seite") { [self] in heard("neue Seite") }, Act("⏭️", made.isEmpty ? "Nächste Seite" : "Bilder dazu") { [self] in if made.isEmpty { heard("nächste Seite") } else { k = 0; view = .made } }, Act("🗑️", "Löschen") { [self] in heard("lösch") }], common: false) }
    private func pin() { let im = view == .made && k < made.count ? Atelier.load(made[k]) ?? Self.picture(pages[i]) : Self.picture(pages[i]); if let l = MatiLive.now(egg) { l.pin(pages[i].words, im) } else { Mati.waiting.append((pages[i].words, im)); egg.note("Zuerst ein Board wählen"); egg.open(MatiBoard(egg)) } }
    private func choose() { guard !pages[i].s.isEmpty || pages[i].photo != nil else { egg.note("Zuerst etwas zeichnen"); return }; egg.lay(Wheel(egg, "Als …", Atelier.styles.map { x in Act(x.emoji, x.name) { [self] in convert(x.name, x.prompt) } })) }
    private var job: Task<Void, Never>?
    /// Sends the sketch, or the picture made before, to the image model and keeps the result with the page.
    func convert(_ name: String, _ prompt: String, from old: UIImage? = nil) {
        guard Atelier.can else { egg.note("Dafür fehlt der KI-Schlüssel (Zahnrad)"); return }; guard working.isEmpty else { return }; let p = pages[i], at = p.at, source = old ?? Self.picture(p), hint = [p.words, p.sees ?? ""].filter { !$0.isEmpty }.joined(separator: ". "); working = name
        job = Task { [self] in defer { working = ""; egg.dirty = true }
            do { let im = try await Atelier.convert(source, prompt, hint, egg), f = try Atelier.keep(im); try Task.checkCancellation(); guard let n = pages.firstIndex(where: { $0.at == at }) else { return }; pages[n].made = [f] + (pages[n].made ?? []); save(); if n == i { k = 0; view = .made }; egg.motor.buzz([0.1, 0.1]) }
            catch { if !(error is CancellationError), !Task.isCancelled { egg.note(error.localizedDescription) } } } }
    override func close() { if !egg.keeps(self) { job?.cancel() } }
    override func back() -> Bool { if !working.isEmpty { job?.cancel(); working = ""; return true }; if view == .draw { pen = (pen + 4) % 5 } else { view = .draw }; return true }
    override func holdBack() { view == .draw ? egg.leave() : (view = .draw) }
    override func press() { if view == .draw { read() } else { view = .draw } }
    func read() {
        guard !pages[i].s.isEmpty || pages[i].photo != nil else { return }; view = .read; guard !demo else { return }; reading = true; let im = Self.picture(pages[i]), k = i, n = pages[i].s.reduce(0) { $0 + $1.p.count * 3 }
        run { [self] in defer { reading = false }; try await egg.net.server(up: n, down: 300, think: 0.6); var r = RecognizeTextRequest(); r.recognitionLanguages = [Locale.Language(identifier: "de-DE")]; let o = try await r.perform(on: im.cgImage!); pages[k].words = o.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " "); save()
            if Atelier.can, k < pages.count { let t = try await egg.ask("Was ist gezeichnet? Nenne nur die Sache, höchstens 8 Wörter, kein ganzer Satz.", about: "Skizze von Hand.", pics: [im]); if k < pages.count { pages[k].sees = t; save() } } }
    }
    /// Straightens nearly straight strokes, closes and rounds nearly round ones, smooths the rest. Done here, not by an AI.
    static func tidy(_ s: Stroke) -> Stroke {
        guard s.p.count > 3, let a = s.p.first, let z = s.p.last else { return s }; let len = hypot(z.x - a.x, z.y - a.y), way = zip(s.p, s.p.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        if way < len * 1.12 { var b = z; if abs(z.x - a.x) < len * 0.12 { b.x = a.x } else if abs(z.y - a.y) < len * 0.12 { b.y = a.y }; return Stroke(c: s.c, p: [a, b]) }
        if len < way * 0.2, way > 90 { let xs = s.p.map(\.x), ys = s.p.map(\.y), c = CGPoint(x: (xs.min()! + xs.max()!) / 2, y: (ys.min()! + ys.max()!) / 2); var rx = (xs.max()! - xs.min()!) / 2, ry = (ys.max()! - ys.min()!) / 2; if abs(rx - ry) < max(rx, ry) * 0.2 { rx = (rx + ry) / 2; ry = rx }
            let off = s.p.reduce(0) { $0 + abs(hypot(($1.x - c.x) / max(1, rx), ($1.y - c.y) / max(1, ry)) - 1) } / CGFloat(s.p.count); if off < 0.13 { return Stroke(c: s.c, p: (0...48).map { let t = CGFloat($0) / 48 * 2 * .pi; return CGPoint(x: c.x + rx * cos(t), y: c.y + ry * sin(t)) }) } }
        let xs = s.p.map(\.x), ys = s.p.map(\.y); if max(xs.max()! - xs.min()!, ys.max()! - ys.min()!) < 50, way > len * 1.12 { return s }      // small: probably writing
        let corners = simplify(s.p, 6)
        if corners.count <= 6 { return Stroke(c: s.c, p: corners) }          // a house, a door, a table: straight edges stay straight
        if way / CGFloat(s.p.count) > 15 { return s }
        var p = s.p
        for _ in 0..<3 {
            var q: [CGPoint] = [p[0]]
            for i in 1..<(p.count - 1) {
                let x: CGFloat = p[i - 1].x + 2 * p[i].x + p[i + 1].x, y: CGFloat = p[i - 1].y + 2 * p[i].y + p[i + 1].y
                q.append(CGPoint(x: x / 4, y: y / 4))
            }
            q.append(p[p.count - 1]); p = q
        }
        return Stroke(c: s.c, p: p)
    }
    /// Douglas-Peucker: drops every point closer than `e` to the line around it.
    static func simplify(_ p: [CGPoint], _ e: CGFloat) -> [CGPoint] {
        guard p.count > 2, let a = p.first, let z = p.last else { return p }
        let dx = z.x - a.x, dy = z.y - a.y, len = max(0.001, hypot(dx, dy)); var far: CGFloat = 0, at = 0
        for i in 1..<(p.count - 1) { let q = p[i], d: CGFloat = len < 1 ? hypot(q.x - a.x, q.y - a.y) : abs(dy * (q.x - a.x) - dx * (q.y - a.y)) / len; if d > far { far = d; at = i } }
        return far <= e ? [a, z] : simplify(Array(p[0...at]), e).dropLast() + simplify(Array(p[at...]), e)
    }
    func tidy() { clean = Self.picture(pages[i].s.map(Self.tidy), w: 9); view = .clean }
    override func heard(_ t: String) {
        let l = t.lowercased()
        if l.contains("neue seite") || l.contains("neues blatt") { pages.insert(Page(), at: 0); i = 0; view = .draw; save(); return }
        if l.contains("lösch") { for f in (pages[i].made ?? []) { Atelier.drop(f, pages.enumerated().filter { $0.offset != i }.map(\.element)) }; pages.remove(at: i); if pages.isEmpty { pages = [Page()] }; i = 0; view = .draw; save(); return }
        if l.contains("rückgängig") { if !pages[i].s.isEmpty { pages[i].s.removeLast(); save() }; return }
        if l.contains("nächste seite") { i = (i + 1) % pages.count; return }
        if let k = Self.names.firstIndex(where: { l == $0 }) { pen = k; return }
        if l.firstMatch(of: /\b(ans? board|anheften|heft)/) != nil { pin(); return }
        if let x = Atelier.style(l) { convert(x.name, x.prompt); return }
        // "mach den Himmel rot" changes the picture, everything else is a question about it
        if l.firstMatch(of: /^(mach|ändere|änder|füge|färbe|ersetze|entferne|verwandle|male|zeichne|wandle)\b/) != nil { convert("Bild", t, from: view == .made && k < made.count ? Atelier.load(made[k]) : nil); return }
        let c = context, a = Answer(egg, t, about: c.1); a.pic = c.0[0]; a.pics = c.0; egg.open(a)
    }
}

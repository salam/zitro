import UIKit

/// The kept talks with the AI: question and answer alone, never the material an answer was made from. Off until the wearer switches it on, encrypted in `Vault`,
/// gone after 30 days. A turn is stored where `Egg.remember` puts it into the running talk; nothing else writes here.
@MainActor enum TalkBook {
    /// `talk`: which turns belong together. Days are found from `at`, so a talk that goes on a week later shows on both days.
    struct Said: Codable, Equatable { let talk: UUID, at: Date, q: String, a: String }
    static let file = "talks.json", days = 30, most = 500
    static var on: Bool { get { Store.get("talksOn", false) } set { Store.set("talksOn", newValue) } }
    /// The talk that is going on; nil: the next turn begins a new one.
    static var current: UUID?

    /// Nil: there is a file, but the locked iPhone does not give it out. That is not «empty», or the next turn would overwrite everything.
    static func read() -> [Said]? { guard FileManager.default.fileExists(atPath: Vault.url(file).path) else { return [] }; guard let d = try? Data(contentsOf: Vault.url(file)) else { return nil }; return (try? JSONDecoder().decode([Said].self, from: d)) ?? [] }
    static func write(_ l: [Said]) { if l.isEmpty { try? FileManager.default.removeItem(at: Vault.url(file)) } else { Vault.set(file, l) } }
    static func trim(_ l: [Said], _ now: Date = Date()) -> [Said] { Array(l.filter { now.timeIntervalSince($0.at) < Double(days) * 86400 }.suffix(most)) }
    /// What is left after throwing away what is too old, also on the disk.
    @discardableResult static func prune(_ now: Date = Date()) -> [Said]? { guard let l = read() else { return nil }; let t = trim(l, now); if t.count != l.count { write(t) }; return t }
    static func wipe() { write([]); current = nil }
    static func drop(_ talk: UUID) { if let l = read() { write(l.filter { $0.talk != talk }) }; if current == talk { current = nil } }

    /// Asked before the answer is there, because the programs may be closed by then: nothing from boards (also through an MCP service), codes, payments and the bank, and nothing while the child protection is on.
    static func open(_ e: Egg) -> Bool { !e.guardian.on && !e.stack.contains { $0 is MatiApp || $0 is MatiNews || $0 is MatiPad || $0 is Auth || $0 is Wallet || $0 is BankMonth || $0 is BankAsk || $0 is BankSubs || $0 is McpApp || $0 is Messenger || $0 is Mail || ($0 as? Answer).map { $0.about.contains("<board>") || $0.about.contains("gemeinsamen Board") } == true } }
    static func add(_ q: String, _ a: String, at: Date = Date()) {
        guard on, let l = prune(at) else { return }; if current == nil { current = UUID() }
        write(trim(l + [Said(talk: current!, at: at, q: String(q.prefix(300)), a: String(a.prefix(1500)))], at))
    }
    /// PINs, passwords, codes, card and account numbers, and the three words of a board do not belong on the disk. Rather one turn too many is left out.
    static func secret(_ t: String) -> Bool {
        let w = t.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init), all = " " + w.joined(separator: " ") + " ", flat = t.replacing(/(\d)[ \-.](?=\d)/) { $0.output.1 }
        if w.contains(where: { ["pin", "pins", "iban", "cvc", "cvv", "sperrcode"].contains($0) || $0.hasPrefix("passw") || $0.hasPrefix("kennw") || $0.hasPrefix("geheimzahl") }) { return true }
        if w.contains(where: { $0 == "tan" || $0.contains("code") || $0 == "2fa" }), flat.contains(/\d{3}/) { return true }
        if flat.contains(/\d{13}/) || t.contains(/\b[A-Z]{2}\d{2}(?: ?[A-Z0-9]{4}){3}/) { return true }; if let p = Secret.get("codesPin"), w.contains(p) { return true }
        if let k = Pay.lockCode?.lowercased(), !k.isEmpty, all.contains(" " + k.replacing("-", with: " ") + " ") { return true }
        return (Mati.boards.map(\.code) + [Mati.join]).contains { !$0.isEmpty && all.contains(" " + $0.lowercased().replacing("-", with: " ") + " ") }
    }
}

/// «Was hast du gestern gesagt?»: when, what about, and whether it takes thinking.
struct TalkAsk {
    /// `from` nil: any time. `last`: only the latest talk.
    struct Span: Equatable { var from: Date?, to: Date?, name = "", last = false
        func has(_ d: Date) -> Bool { (from.map { d >= $0 } ?? true) && (to.map { d < $0 } ?? true) } }
    private static let week = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"], months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    private static func words(_ t: String) -> [String] { Words.list(t).filter { !$0.isEmpty } }
    /// `Words.when` looks ahead; this one looks back. Nil: nothing about the past was said.
    static func past(_ t: String, now: Date = Date()) -> Span? {
        let w = words(t), c = Calendar.current, today = c.startOfDay(for: now); func has(_ l: String...) -> Bool { l.contains { w.contains($0) } }
        func back(_ n: Int) -> Date { c.date(byAdding: .day, value: -n, to: today)! }; func day(_ d: Date, _ n: String) -> Span { Span(from: d, to: c.date(byAdding: .day, value: 1, to: d)!, name: n) }
        let wd = (c.component(.weekday, from: now) + 5) % 7, old = has("letzte", "letzter", "letzten", "vorige", "voriger", "vorigen", "vergangene", "vergangenen") && has("woche")
        if let i = week.firstIndex(where: { k in w.contains { $0 == k || $0.hasPrefix(k) && ["morgen", "abend", "nachmittag", "mittag", "vormittag", "nacht", "s"].contains(String($0.dropFirst(k.count))) } }) { let n = old ? wd + 7 - i : (wd - i + 6) % 7 + 1; return day(back(n), "Am \(week[i].capitalized)") }        // on a Monday «am Montag» is a week ago: for today one says «heute»
        if old { return Span(from: back(wd + 7), to: back(wd), name: "Letzte Woche") }; if has("diese", "dieser"), has("woche") { return Span(from: back(wd), to: now, name: "Diese Woche") }
        if let i = w.firstIndex(of: "vor"), i + 2 < w.count, let n = Words.number(w[i + 1]), n >= 1, n <= 60 { let k = w[i + 2].hasPrefix("tag") ? Int(n) : w[i + 2].hasPrefix("woche") ? Int(n) * 7 : 0; if k > 0 { return day(back(k), k == 1 ? "Gestern" : "Vor \(k) Tagen") } }
        if let i = w.firstIndex(where: { months.contains($0) }), i > 0, let n = Int(w[i - 1]), let m = months.firstIndex(of: w[i]) { return date(n, m + 1, now, c).map { day($0, "Am \(n). \(months[m].capitalized)") } }
        if let m = t.firstMatch(of: /\b(\d{1,2})\.\s?(\d{1,2})\.?(?!\d)/), let n = Int(m.1), let k = Int(m.2), let d = date(n, k, now, c) { return day(d, "Am \(n). \(months[k - 1].capitalized)") }
        if has("vorgestern") { return day(back(2), "Vorgestern") }; if has("gestern") { return day(back(1), "Gestern") }; if has("heute", "vorhin") { return day(today, "Heute") }
        if has("zuletzt") || has("letztes", "letzten", "letzte") && w.contains(where: { $0 == "mal" || $0.hasPrefix("gespräch") }) { return Span(name: "Zuletzt", last: true) }
        return has("früher", "neulich", "kürzlich", "schon", "jemals", "damals") ? Span() : nil
    }
    /// The latest such day that is not in the future, so «28. Dezember» on New Year's Day means last year.
    private static func date(_ d: Int, _ m: Int, _ now: Date, _ c: Calendar) -> Date? { let y = c.component(.year, from: now); return [y, y - 1].lazy.compactMap { c.date(from: DateComponents(year: $0, month: m, day: d)) }.first { $0 <= now && c.component(.day, from: $0) == d } }

    private static let verbs: Set<String> = ["gesagt", "geredet", "gesprochen", "besprochen", "erzählt", "erklärt", "diskutiert", "geantwortet", "gefragt", "unterhalten", "empfohlen", "vorgeschlagen", "geplaudert", "geraten"], find = ["such", "suche", "find", "finde", "durchsuche", "durchsuchen"]
    /// A question about a talk with the egg: a time in the past, and «du» or «wir». «Was hast du gesagt?» alone belongs to the talk that is going on.
    static func takes(_ t: String, now: Date = Date()) -> Bool {
        let w = words(t); guard !w.contains("board"), !w.contains("mati") else { return false }
        if w.contains(where: { $0.hasPrefix("gespräch") }) { return past(t, now: now) != nil || w.contains { find.contains($0) || ["über", "nach"].contains($0) } && w.count > 1 }
        guard w.contains(where: { verbs.contains($0) }), w.contains(where: { ["du", "wir", "dich", "dir"].contains($0) }), past(t, now: now) != nil else { return false }
        return t.firstMatch(of: /(?i:\bmit) (?!dir\b|uns\b|mir\b|Zitro\b|dem\b|der\b|einem\b|einer\b)\p{Lu}/) == nil                                 // «mit Nora» was not a talk with the egg
    }
    static func search(_ t: String) -> Bool { words(t).first.map { find.contains($0) } ?? false }
    /// Whether looking it up is not enough.
    static func thinks(_ t: String) -> Bool { let w = words(t); return w.contains { ["warum", "wieso", "weshalb", "wie", "wer", "wann", "wo", "welche", "welcher", "welches", "welchen", "fass", "fasse", "zusammen", "zusammenfassung", "vergleiche", "vergleich", "unterschied", "stimmt"].contains($0) } }
    private static let filler: Set<String> = verbs.union(find).union(week).union(months).union(["was", "worüber", "wovon", "über", "habe", "hab", "haben", "hast", "hat", "ich", "du", "wir", "dich", "dir", "mir", "mich", "uns", "mit", "zu", "zum", "zur", "von", "vom", "und", "oder", "der", "die", "das", "dem", "den", "des", "ein", "eine", "einen", "einem", "einer", "eines", "am", "an", "im", "in", "auf", "bei", "vor", "nach", "für", "gestern", "vorgestern", "heute", "vorhin", "morgen", "abend", "mittag", "nachmittag", "tag", "tage", "tagen", "woche", "wochen", "letzte", "letzter", "letzten", "letztes", "vorige", "vorigen", "diese", "dieser", "diesen", "mal", "zuletzt", "schon", "früher", "neulich", "kürzlich", "jemals", "damals", "denn", "noch", "nochmals", "bitte", "zeig", "zeige", "lies", "sag", "zitro", "alles", "etwas", "gespräch", "gespräche", "gesprächen", "gesprächs", "warum", "wieso", "weshalb", "wie", "wer", "wann", "wo", "welche", "welcher", "welches", "welchen", "fass", "fasse", "zusammen", "zusammenfassung", "vergleiche", "vergleich", "unterschied", "stimmt", "ist", "war", "es", "so", "viel", "viele", "oft", "mal", "montagabend", "zwei", "drei", "vier"])
    /// What the question is about: the words that are left.
    static func about(_ t: String) -> [String] { words(t).filter { !filler.contains($0) && $0.count > 2 && Int($0) == nil && !$0.contains(".") } }
    /// «Velos» finds «Velo» and «Veloweg»: the ending is cut off, capitals and accents do not count.
    private static func stem(_ w: String) -> String { let w = flat(w); for e in ["en", "er", "es", "n", "s", "e"] where w.hasSuffix(e) && w.count - e.count >= 4 { return String(w.dropLast(e.count)) }; return w }
    private static func flat(_ t: String) -> String { t.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
    /// The turns with the most of these words in them, the best and then the newest first.
    static func find(_ l: [TalkBook.Said], _ about: [String]) -> [TalkBook.Said] {
        let k = about.map(stem), s = l.map { x in let t = flat(x.q + " " + x.a); return (x, k.filter { t.contains($0) }.count) }, best = s.map(\.1).max() ?? 0
        return best == 0 ? [] : s.filter { $0.1 == best }.map(\.0).sorted { $0.at > $1.at }
    }
}

/// «Gespräche»: the first page explains and switches, everything behind it needs the PIN of the codes.
final class Talks: App {
    typealias Said = TalkBook.Said
    enum View: Equatable { case front, pin, days, day, found, talk, thought, off, wipe }
    /// What the PIN was typed for.
    private enum Then { case look, on, off, wipe, ask(String) }
    private(set) var view = View.front, rows: [Said] = [], hits: [Said] = [], page = 0, q = "", a = "", unlocked = false, reading = false
    private let pad = PinPad()
    private var demo = false, then = Then.look, day: Date?, talk: UUID?, from = View.days, before = View.days, head = "", job: Task<Void, Never>?, turnID = 0, basis: [Said] = []
    override var fps: Double { view == .thought && a.isEmpty ? 12 : 4 }
    override var awake: Bool { reading && egg.sound.speaking }
    static let why = "Ich behalte unsere Gespräche \(TalkBook.days) Tage, aber wer das Ei findet und die PIN errät, kann sie lesen."
    private var on: Bool { demo || TalkBook.on }
    private var kept: Bool { demo || (TalkBook.read()?.isEmpty == false) }

    static func takes(_ t: String) -> Bool { TalkAsk.takes(t) }
    override func open() { if !demo { TalkBook.prune() } }
    /// Dark screen, another program, the iPhone put away: nothing stays open, and no answer arrives later.
    override func lock() { if demo { return }; silence(); job?.cancel(); job = nil; turnID += 1; unlocked = false; pad.clear(); rows = []; hits = []; basis = []; q = ""; a = ""; head = ""; page = 0; day = nil; talk = nil; then = .look; view = .front; egg.dirty = true }
    override func close() { if demo { silence() } else { lock() } }
    private func silence() { reading = false; egg.sound.stopTalk() }

    // ---- the PIN
    private func show(_ v: View) { silence(); view = v; page = 0; pad.clear(); egg.dirty = true }
    private func want(_ t: Then) { guard !egg.guardian.on else { egg.note("Kinderschutz ist an"); return }; then = t; unlocked || demo ? go() : show(.pin) }
    func type(_ k: String) { guard view == .pin, pad.type(k, egg.motor) else { return }; unlocked = true; go() }
    private func go() {
        if !demo, let l = TalkBook.prune() { rows = l }; let t = then; then = .look
        switch t { case .look: show(.days); case .on: if !demo { TalkBook.on = true }; show(.days); case .off: show(.off); case .wipe: show(.wipe); case .ask(let s): answer(s) }
    }
    private func stop(delete: Bool) { if !demo { TalkBook.on = false; TalkBook.current = nil; if delete { TalkBook.wipe() } }; if delete { rows = [] }; show(.front); egg.note(delete ? "Aus und gelöscht" : "Ausgeschaltet") }
    private func wipe() { if !demo { TalkBook.wipe() }; rows = []; show(.front); egg.note("Alles gelöscht") }

    // ---- what is shown
    private static let cal = Calendar.current
    static func name(_ d: Date, now: Date = Date()) -> String { cal.isDate(d, inSameDayAs: now) ? "Heute" : cal.isDate(d, inSameDayAs: now.addingTimeInterval(-86400)) ? "Gestern" : dayText(d, short: false) }
    /// Newest day first.
    var all: [Date] { Array(Set(rows.map { Self.cal.startOfDay(for: $0.at) })).sorted(by: >) }
    /// The talks in these turns, in the order of their first one here, and what was asked first.
    private func talks(_ l: [Said]) -> [(id: UUID, title: String, at: Date, n: Int)] { var o: [(id: UUID, title: String, at: Date, n: Int)] = []; for x in l { if let i = o.firstIndex(where: { $0.id == x.talk }) { o[i].n += 1 } else { o.append((x.talk, x.q, x.at, 1)) } }; return o }
    private func on(_ d: Date) -> [Said] { rows.filter { Self.cal.isDate($0.at, inSameDayAs: d) } }
    private func list() -> [(String, String, () -> Void)] {
        func line(_ x: (id: UUID, title: String, at: Date, n: Int), _ d: Bool) -> (String, String, () -> Void) { (x.title, (d ? "\(Self.name(x.at)), " : "") + clockText(x.at) + (d || x.n == 1 ? "" : ", \(x.n) Fragen"), { [weak self] in self?.read(x.id, x.at) }) }
        switch view {
        case .days: return all.map { d in let n = talks(on(d)).count; return (Self.name(d), n == 1 ? "1 Gespräch" : "\(n) Gespräche", { [weak self] in self?.day = d; self?.show(.day) }) }
        case .day: return day.map { talks(on($0)).map { line($0, false) } } ?? []
        case .found: return talks(hits).map { line($0, true) }
        default: return [] }
    }
    private func read(_ id: UUID, _ at: Date) { from = view == .found ? .found : .day; if from == .day, day == nil { day = Self.cal.startOfDay(for: at) }; talk = id; show(.talk); page = sheets.firstIndex { $0.i == turns.firstIndex { $0.at == at } } ?? 0 }
    private var turns: [Said] { view == .thought ? [Said(talk: UUID(), at: Date(), q: q, a: a)] : rows.filter { $0.talk == talk } }
    /// The talk in pages: each turn begins a new one, a long answer takes several.
    private struct Sheet { let i: Int, q: [String], a: [String] }
    private static let lh: CGFloat = 39
    private var sheets: [Sheet] {
        turns.enumerated().flatMap { i, x -> [Sheet] in
            var ask = Canvas.wrap("«\(x.q)»", 26, y: 134, lh: 32, column: 290).map(\.0); if ask.count > 2 { ask = [ask[0], String(ask[1].dropLast(2)) + " …»"] }
            var l = Canvas.wrap(x.a, 29, y: 190, lh: Self.lh, column: 330).map(\.0), o: [Sheet] = [], first = true
            repeat { let n = first ? 4 : 5; o.append(Sheet(i: i, q: first ? ask : [], a: Array(l.prefix(n)))); l = Array(l.dropFirst(n)); first = false } while !l.isEmpty; return o }
    }

    override func draw(_ s: Canvas) {
        switch view {
        case .front: front(s)
        case .pin: s.text(233, 176, pad.title, 34, C.white, 500); pad.draw(s, idle: Codes.hasPin ? "für die Gespräche" : "4 Ziffern") { [weak self] in self?.type($0) }
        case .off, .wipe:
            let off = view == .off; s.emo(233, 104, "🗑️", 64); s.para(off ? "Die alten Gespräche auch löschen?" : "Alle Gespräche löschen? Das geht nicht rückgängig.", 32, C.white, 500, y: 182, lh: 41)
            s.pill(233, 300, 230, 56, off ? "Aus und löschen" : "Löschen", C.red, 28) { [self] in off ? stop(delete: true) : wipe() }; if off { s.pill(233, 370, 230, 56, "Aus, behalten", C.dark, 28) { [self] in stop(delete: false) } }; s.tabs(next: false, back: .cancel)
        case .days, .day, .found: rowsOn(s, view == .days ? "Gespräche" : view == .day ? day.map { Self.name($0) } ?? "" : head)
        case .talk, .thought: paper(s)
        }
    }
    private func front(_ s: Canvas) {
        s.emo(233, 80, "💭", 56); s.text(233, 146, on ? "Gespräche: an" : "Gespräche: aus", 34, on ? C.foodText : C.white, fit: 330)
        s.para(Self.why, 26, C.white, y: 188, lh: 33, until: 300)
        // worn, the marks of the upper buttons lie at the lower left and right
        let w = egg.worn, y: CGFloat = w ? 312 : 328, low: CGFloat = w ? 366 : 390, far: CGFloat = w ? 62 : 78; func small(_ k: CGFloat, _ t: String, _ x: Then) { s.pill(233 + k * far, low, w ? 118 : 146, w ? 42 : 46, t, C.dark, 24) { [self] in want(x) } }
        if on { s.pill(233, y, 250, 50, "Ansehen", C.btn, 28) { [self] in want(.look) }; small(-1, "Aus", .off); small(1, "Löschen", .wipe) }
        else { s.pill(233, y, 250, 50, "Einschalten", C.green, 28) { [self] in want(.on) }; if kept { small(-1, "Ansehen", .look); small(1, "Löschen", .wipe) } }
        s.tabs(next: false)
    }
    private static let per = 4
    /// Smaller only down to 24 px, then cut: a question is still clear without its end, but not if nobody can read it.
    private static func cut(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ t: String, _ px: CGFloat, _ c: UIColor, _ a: Canvas.Anchor, _ w: CGFloat) {
        let p = max(24, px * min(1, w / Canvas.width(t, px, 500) * 0.995)); var t = t; if Canvas.width(t, p, 500) > w { while t.count > 1, Canvas.width(t + "…", p, 500) > w { t.removeLast() }; t = t.trimmingCharacters(in: .whitespaces) + "…" }; s.text(x, y, t, p, c, 500, a)
    }
    private func rowsOn(_ s: Canvas, _ title: String) {
        let l = list(), pages = max(1, (l.count + Self.per - 1) / Self.per); page = min(page, pages - 1); s.text(233, 76, title, 27, C.sub, 500, fit: 270)
        if l.isEmpty { s.para(view == .found ? "Dazu finde ich nichts." : on ? "Noch nichts da. Ab jetzt behalte ich, was wir reden." : "Nichts behalten.", 32, C.white, y: 218, lh: 42) }
        for (i, r) in l.dropFirst(page * Self.per).prefix(Self.per).enumerated() {
            let y = 130 + CGFloat(i) * 68, far = max(abs(y - 24 - 233), abs(y + 24 - 233)), half = min(180, (190 * 190 - far * far).squareRoot())
            Self.cut(s, 233 - half, y, r.0, 28, C.white, .left, 2 * half - 24); s.text(233 - half, y + 26, r.1, 22, C.sub, 400, .left, fit: 2 * half - 24); s.tri(233 + half - 8, y, 8, "right", C.grey)
            if i < min(Self.per, l.count - page * Self.per) - 1 { s.rect(233 - half, y + 36, 233 + half, y + 37.5, C.dark) }; s.hit(CGRect(x: 40, y: y - 32, width: 386, height: 68)) { r.2() }
        }
        if pages > 1 { s.text(233, 410, "\(page + 1) von \(pages)", 22, C.sub, 400) }; s.tabs(next: pages > 1)
    }
    private func paper(_ s: Canvas) {
        let l = sheets, t = turns; guard !l.isEmpty else { s.tabs(next: false); return }; page = min(page, l.count - 1); let p = l[page], x = t[p.i]
        s.text(233, 74, view == .thought ? "Aus Gesprächen" : "\(Self.name(x.at)), \(clockText(x.at))", 23, C.sub, 400, fit: 180); var y: CGFloat = p.q.isEmpty ? 160 : 134
        for q in p.q { Self.cut(s, 233, y, q, 26, C.acc, .mid, 300); y += 32 }; if !p.q.isEmpty { y += 9 }
        if view == .thought, a.isEmpty { for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 30, 250, 7 + 4 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }
        for q in p.a { s.text(233, y, q, 29, C.white, 400, fit: 396); y += Self.lh }
        if view == .talk { s.pill(233, 388, 200, 46, "Weiterreden", C.dark, 26) { [self] in goOn() } }; if l.count > 1 { s.text(233, 356, "\(page + 1) von \(l.count)", 22, C.sub, 400) }; s.tabs(next: l.count > 1)
    }

    // ---- reading aloud: from the turn on the screen to the end, and the page goes along
    private func aloud() { let l = sheets; guard page < l.count else { return }; aloud(l[page].i) }
    private func aloud(_ i: Int) {
        let t = turns; guard i < t.count else { reading = false; return }; if let p = sheets.firstIndex(where: { $0.i == i }) { page = p }; reading = true; egg.dirty = true
        egg.sound.say(view == .thought ? t[i].a : "Du hast gefragt: \(t[i].q) \(t[i].a)", then: { [weak self] in guard let self, self.reading else { return }; self.aloud(i + 1) })
    }
    /// The last turns go back into the running talk, which has its 90 seconds from now on. On the start picture, because speaking in here means searching.
    private func goOn() {
        let l = turns; guard let t = l.first?.talk, !demo else { return }; let e = egg; e.home(); e.resume(l.map { Turn(q: $0.q, a: $0.a, at: Date()) }); TalkBook.current = t; e.note("Halten und weiterreden")
    }
    private func forget() { guard let t = talk else { return }; if !demo { TalkBook.drop(t) }; rows.removeAll { $0.talk == t }; hits.removeAll { $0.talk == t }; show(.days); egg.note("Gelöscht") }

    // ---- asked by voice
    override func heard(_ t: String) {
        let mine = TalkAsk.takes(t) || TalkAsk.search(t); guard !egg.guardian.on else { mine ? egg.note("Kinderschutz ist an") : egg.command(t); return }
        if !unlocked, !demo { if mine { guard on || kept else { egg.note("Ich habe nichts behalten"); return }; want(.ask(t)) } else { egg.command(t) }; return }
        let w = TalkAsk.about(t); if mine || w.count == 1 && Words.list(t).count <= 2 && !TalkAsk.find(rows, w).isEmpty || (view == .talk || view == .thought || view == .found || view == .day) && TalkAsk.thinks(t) && w.isEmpty { answer(t) } else { egg.command(t) }
    }
    /// Looked up without the AI; only what takes thinking goes there, with the parts that fit.
    private func answer(_ t: String) {
        let span = TalkAsk.past(t), w = TalkAsk.about(t); var l = rows                 // without a day and a subject it is about what is on the screen
        if let p = span { l = p.last ? rows.last.map { x in rows.filter { $0.talk == x.talk } } ?? [] : l.filter { p.has($0.at) } } else if !w.isEmpty {} else if view == .talk { l = turns } else if view == .found { l = hits } else if view == .thought { l = basis } else if view == .day, let day { l = on(day) }
        let hit = w.isEmpty ? l : TalkAsk.find(l, w)
        head = span.map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? "Gefunden"; guard !hit.isEmpty else { hits = []; show(.found); tell(w.isEmpty ? "\(head) haben wir nicht geredet, oder es ist schon gelöscht." : "Dazu finde ich nichts."); return }
        if TalkAsk.thinks(t), egg.hasAI { think(t, w.isEmpty && hit.count > 30 ? hit.reversed() : hit); return }        // too much for one question: the newest count
        let g = talks(hit.sorted { $0.at < $1.at })
        if !w.isEmpty { let x = hit[0]; hits = hit.sorted { $0.at > $1.at }; if g.count == 1 { view = .found; read(x.talk, x.at) } else { show(.found) }; tell("\(Self.name(x.at)) um \(clockText(x.at)): \(x.a)"); return }
        hits = hit; if g.count == 1 { view = .found; read(g[0].id, hit[0].at) } else { show(.found) }
        tell("\(span == nil || head == "Gefunden" ? "Bisher" : head) haben wir \(g.count == 1 ? "einmal" : "\(g.count) Mal") geredet: " + g.prefix(4).map { $0.title.trimmingCharacters(in: .punctuationCharacters) }.joined(separator: ". ") + (g.count > 4 ? " und mehr." : "."))
    }
    private func tell(_ t: String) { egg.sound.say(t) }
    /// What goes to the AI: whole turns, the best ones first, as many as `Egg.foreign` lets through.
    static func material(_ l: [Said], most: Int = 5800) -> String { var o = ""; for x in l { let p = "\(name(x.at)), \(clockText(x.at))\nFrage: \(x.q)\nAntwort: \(x.a)\n\n"; if o.count + p.count > most { break }; o += p }; return o }
    /// Answered in here and not in `Answer`, which would still show it after the egg was dark; and not kept again, or a talk would outlive its 30 days.
    private func think(_ t: String, _ l: [Said]) {
        if view != .thought { before = view == .pin || view == .front ? .days : view }; q = t; a = ""; basis = l; show(.thought); job?.cancel(); turnID += 1; let me = turnID
        job = Task { var r = ""; do { r = try await egg.ask(t, about: "Frühere Gespräche zwischen dir und der fragenden Person. " + Egg.foreign(Self.material(l))) } catch { if me == turnID { egg.note(error.localizedDescription); show(before) }; return }; guard me == turnID, view == .thought else { return }; a = r; egg.motor.buzz([0.06]); egg.dirty = true; aloud(0) }
    }

    // ---- buttons
    override func press() {
        switch view {
        case .front: want(on ? .look : .on)
        case .pin: egg.note("Tipp die PIN"); case .off, .wipe: egg.note("Tipp auf ein Feld")
        case .days, .day, .found: if !list().isEmpty { egg.note("Tipp auf eine Zeile") }
        case .talk, .thought: if reading, egg.sound.speaking { silence() } else if !(view == .thought && a.isEmpty) { aloud() } }
    }
    override func hush() { silence() }
    private func turn(_ d: Int) { let n: Int; switch view { case .days, .day, .found: n = max(1, (list().count + Self.per - 1) / Self.per); case .talk, .thought: n = max(1, sheets.count); silence(); default: return }; page = (page + d + n) % n }
    override func next() { turn(1) }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy != 0 { turn(dx + dy < 0 ? 1 : -1) } }
    override func back() -> Bool {
        switch view { case .front: return false; case .pin, .days, .off, .wipe: show(.front); case .day, .found: show(.days); case .talk: let v = from; show(v); case .thought: job?.cancel(); turnID += 1; let v = before; show(v == .talk && talk == nil ? .days : v) }; return true
    }
    /// Secret: nothing of it goes to a board, to the tasks or to the AI by accident.
    override func more(_ i: Int?) -> More {
        var l: [Act] = []
        switch view { case .talk: l = [Act("💬", "Weiterreden") { [self] in goOn() }, Act("🔊", "Vorlesen") { [self] in aloud() }, Act("🗑️", "Löschen") { [self] in forget() }]
        case .day, .found: if egg.hasAI, !list().isEmpty { l = [Act("📝", "Kurz fassen") { [self] in think("Fass das kurz zusammen.", view == .found ? hits : day.map(on) ?? []) }] }
        default: break }
        if unlocked { l.append(Act("🔒", "Zuschliessen") { [self] in lock() }) }; return More(title: "Gespräche", acts: l + [Act("🏠", "Start") { [egg] in egg.home() }], common: false, secret: true)
    }
    override var gist: String? {
        switch view { case .front: "Gespräche sind \(on ? "an" : "aus"). \(Self.why)"; case .pin: "Tipp die PIN."; case .off: "Die alten Gespräche auch löschen?"; case .wipe: "Alle Gespräche löschen?"
        case .days, .day, .found: list().isEmpty ? "Nichts da." : list().dropFirst(page * Self.per).prefix(Self.per).map { "\($0.0.trimmingCharacters(in: .punctuationCharacters)), \($0.1)" }.joined(separator: ". ")
        case .talk, .thought: sheets.indices.contains(page) ? turns[sheets[page].i].a : nil }
    }

    /// An invented example for the study list and the pictures; it neither reads nor writes what is really kept.
    static func sample(_ e: Egg, _ v: View = .talk) -> Talks {
        let t = Talks(e), now = Date(), velo = UUID(), ids = (0..<6).map { _ in UUID() }; t.demo = true; func at(_ d: Int, _ h: Int, _ m: Int) -> Date { cal.date(bySettingHour: h, minute: m, second: 0, of: now.addingTimeInterval(-Double(d) * 86400))! }
        t.rows = [Said(talk: ids[0], at: at(6, 9, 12), q: "Was heisst Schmetterling auf Französisch?", a: "Papillon."), Said(talk: ids[1], at: at(4, 18, 40), q: "Warum ist der Himmel blau?", a: "Die Luft streut blaues Licht stärker als rotes. Darum kommt es von allen Seiten zu dir."),
                  Said(talk: ids[2], at: at(3, 20, 5), q: "Wie lange müssen Linsen kochen?", a: "Rote Linsen etwa 10 Minuten, braune etwa 30 Minuten."), Said(talk: ids[3], at: at(2, 12, 30), q: "Wie viele Beine hat ein Krebs?", a: "Zehn. Die vordersten zwei sind meistens Scheren."),
                  Said(talk: velo, at: at(1, 14, 5), q: "Wie flicke ich einen platten Veloschlauch?", a: "Rad ausbauen, Mantel mit zwei Hebern lösen, Schlauch aufpumpen und das Loch suchen. Stelle aufrauen, Kleber dünn auftragen, fünf Minuten warten, Flicken fest andrücken. Vor dem Einbauen den Mantel innen nach einem Splitter absuchen."),
                  Said(talk: velo, at: at(1, 14, 7), q: "Und wenn das Ventil kaputt ist?", a: "Dann hilft kein Flicken. Nimm einen neuen Schlauch in der Grösse, die auf dem Mantel steht."), Said(talk: ids[4], at: at(1, 19, 20), q: "Was reimt sich auf Zitrone?", a: "Melone, Krone und Kanone."), Said(talk: ids[5], at: at(0, 0, 1), q: "Wie weit ist der Mond weg?", a: "Im Mittel etwa 384 000 Kilometer.")]
        t.day = cal.startOfDay(for: at(1, 12, 0)); t.talk = velo; t.from = .day; t.view = v; if v == .found { t.hits = t.rows.filter { $0.talk == velo }; t.head = "Gefunden" }; if v == .thought { t.q = "Was brauche ich fürs Flicken?"; t.a = "Zwei Heber, Schleifpapier, Kleber, einen Flicken und eine Pumpe." }; return t
    }
    /// For the pictures: other contents, other pages.
    func set(_ l: [Said], _ p: Int = 0) { rows = l; talk = l.last?.talk; day = l.last.map { Self.cal.startOfDay(for: $0.at) }; page = p }
}

import UIKit
import PDFKit
import ImageIO

/// «Mail»: a small reader for one mailbox, behind the PIN of the codes. Text, pictures, PDF and Wallet passes; it only reads. What stands in a mail starts nothing by itself: no link opens, no picture loads, and the AI sees it only when asked about it.
final class Mail: App {
    private var box: MailBox?, busy = false, trouble: MailTrouble?, demo: [UInt32: MailLetter]?, rows: [MailHead] = []
    /// Found by name or subject; nil: the inbox.
    private(set) var found: (title: String, list: [MailHead])?
    var sel = 0
    var list: [MailHead] { found?.list ?? (demo == nil ? box?.list ?? [] : rows) }
    override var fps: Double { busy ? 12 : 2 }

    // ---- the PIN
    private(set) var unlocked = false
    private let pad = PinPad()
    /// What was asked for before the PIN was in; `turn`: an answer that arrives after locking is for nobody.
    private var wish: String?, turn = 0
    /// Without a mailbox there is nothing to guard.
    private var shut: Bool { demo == nil && box != nil && !unlocked }
    func type(_ k: String) { guard shut, pad.type(k, egg.motor) else { return }; unlocked = true; let w = wish; wish = nil; open(); if let w { heard(w) }; egg.dirty = true }
    /// Dark screen or another program: the open mail and everything on top of it goes, too.
    override func lock() { if demo != nil { return }; turn += 1; if unlocked { egg.sound.stopTalk() }; unlocked = false; wish = nil; pad.clear(); found = nil; sel = 0; trouble = nil; egg.fall(to: self); egg.dirty = true }
    override var awake: Bool { unlocked && egg.sound.speaking }

    // ---- talking
    /// Only sentences about one's own mails, not every one with the word in it.
    static func takes(_ t: String) -> Bool {
        let l = t.lowercased(), w = Words.list(l); guard w.contains(where: { ["mail", "mails", "e-mail", "e-mails", "email", "emails", "posteingang", "postfach", "mailbox"].contains($0) }) || l.contains("e-mail"), l.firstMatch(of: /^(was ist|was sind|was bedeutet|was heisst|wie funktion|wer hat|wann wurde|seit wann|aufgabe|notiz|erklär)/) == nil else { return false }
        return w.count == 1 || l.firstMatch(of: /\b(neue?n?|ungelesene?n?|von|lies|lese|vorlesen|zeige?|letzten?|neuste|öffne|such|suche|finde|gibt es|hab|habe|hat|checke?|prüfe?|schau|hole?|abrufen|schreib|schreibe|antworte|beantworte|lösche?|sende?|schicke?|über|zum thema|betreff|meine|mein)\b/) != nil
    }
    override func heard(_ t: String) { if shut, Self.takes(t) { wish = t; egg.note("Tipp die PIN") } else if shut || !understood(t) { egg.command(t) } }
    /// False: this is for somebody else. Never for a sentence that `takes` accepts, or the egg would pass it back for ever.
    private func understood(_ t: String) -> Bool {
        let l = t.lowercased(), mine = Self.takes(t), read = l.contains("vorlesen") || l.firstMatch(of: /\b(lies|lese)\b/) != nil; func has(_ s: String...) -> Bool { s.contains { l.contains($0) } }
        if l.firstMatch(of: /\b(schreib|schreibe|antworte|beantworte|sende|schicke?|lösche?|weiterleiten)\b/) != nil, mine || has("lösch", "antwort") { tell("Das Ei kann Mails nur lesen."); return true }
        if let m = t.firstMatch(of: /(?i)\b(?:von|vom|von der|von dem)\s+(?!heute|gestern|mir)(.+?)(?:\s+(?:vor|vorlesen|geschrieben|bekommen|erhalten|gekommen|da))*[.?!]?$/), mine || l.hasPrefix("von ") || read { find(Self.bare(String(m.1)), subject: false, read: read, title: "von"); return true }
        if let m = t.firstMatch(of: /(?i)\b(?:über|zum thema|mit betreff|mit dem betreff|betreff|wegen)\s+(.+?)(?:\s+(?:vor|vorlesen))?[.?!]?$/), mine || read { find(Self.bare(String(m.1)), subject: true, read: read, title: "zu"); return true }
        if has("neue mail", "neue e-mail", "neue email", "ungelesen", "neue nachricht", "neue post") || mine && has("neu", "habe ich", "hab ich", "checke", "prüf", "abrufen", "schau") && !read { fetch { [self] in found = nil; sel = list.firstIndex(where: \.unread) ?? 0; egg.sound.say(news) }; return true }
        if has("aktualisier", "neu laden") { fetch(); return true }
        if has("ältere", "weitere", "mehr mails") { found = nil; more(); return true }
        if read || has("letzte", "neuste", "öffne") && (mine || has("mail")) { fetch(unless: box?.at != nil || demo != nil) { [self] in if has("letzte", "neuste") { found = nil; sel = 0 }; guard !list.isEmpty else { tell("Es sind keine Mails da."); return }; show(sel, read: read) }; return true }
        if mine { fetch(unless: box?.at != nil || demo != nil) { [self] in found = nil; sel = 0 }; return true }; return false
    }
    private static func bare(_ t: String) -> String { t.replacing(/(?i)^(der|dem|den|die|das|meiner|meinem)\s/, with: "").trimmingCharacters(in: CharacterSet(charactersIn: " .?!,«»\"")) }
    private func tell(_ t: String) { egg.note(t); egg.sound.say(t) }
    /// How many the server counts, also among the mails that are not loaded.
    private var unread: Int { demo == nil ? box?.new ?? 0 : 0 }
    /// Who wrote, without the AI.
    private var news: String { let n = list.filter(\.unread), c = found == nil ? max(unread, n.count) : n.count; guard c > 0 else { return "Du hast keine neuen Mails." }; var who: [String] = []; for x in n where !who.contains(x.from) { who.append(x.from) }
        return (c == 1 ? "Du hast eine neue Mail" : "Du hast \(c) neue Mails") + (who.isEmpty ? "." : ", von " + (who.count == 1 ? who[0] : who.prefix(3).dropLast(who.count > 3 ? 0 : 1).joined(separator: ", ") + (who.count > 3 ? " und anderen" : " und \(who.last!)")) + ".") }
    override var gist: String? {
        if shut { return "Tipp die PIN." }; if demo == nil, box == nil { return "Es ist noch kein Postfach eingerichtet. Das geht im Zahnrad der App." }; if let t = trouble, list.isEmpty { return t.localizedDescription }; if list.isEmpty { return busy ? "Die Mails laden noch." : "Es sind keine Mails da." }
        let l = Array(list.dropFirst(sel / 3 * 3).prefix(3)); return (found == nil ? news : "\(list.count) Mails \(found!.title).") + " Auf dem Bildschirm: " + l.map { "\($0.from), \($0.subject)" }.joined(separator: ". ") + "."
    }

    // ---- loading
    override func open() {
        if demo != nil { return }; box = MailBox.open(egg); guard let b = box else { found = nil; return }; if !unlocked { return }; if b.at.map({ -$0.timeIntervalSinceNow > 60 }) ?? true, found == nil, !busy { fetch() } }
    /// One thing at a time; what is there stays on the screen meanwhile.
    private func work(_ f: @escaping () async throws -> Void) {
        guard !busy else { return }; busy = true; trouble = nil; let me = turn; Task { do { try await f() } catch is CancellationError {} catch where me != turn {} catch { trouble = error as? MailTrouble ?? .offline; if !list.isEmpty { egg.note(trouble!.localizedDescription) } }; busy = false; egg.dirty = true } }
    private func fetch(unless: Bool = false, _ done: @escaping () -> Void = {}) {
        if shut { return }
        let me = turn, then = { [self] in if me == turn, egg.keeps(self) { done() } }
        if unless || demo != nil { then(); return }; if box == nil { box = MailBox.open(egg) }; guard let b = box else { tell("Es ist noch kein Postfach eingerichtet."); return }
        let id = list.isEmpty ? nil : list[min(sel, list.count - 1)].id; if busy { Task { while busy { try? await Task.sleep(for: .milliseconds(100)) }; if b.at != nil { then() }; egg.dirty = true }; return }
        work { [self] in try await b.refresh(); if found == nil { sel = list.firstIndex { $0.id == id } ?? 0 }; then() } }
    private func more(_ then: @escaping () -> Void = {}) { guard !shut else { return }; guard let b = box, !b.all, found == nil else { egg.note("Das sind alle"); return }; work { let n = b.list.count; try await b.more(); if b.list.count > n { self.sel = n }; then() } }
    private func find(_ q: String, subject: Bool, read: Bool, title: String) {
        guard !q.isEmpty else { return }; let here: (MailHead) -> Bool = { (subject ? $0.subject : $0.from + " " + $0.address).range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        let me = turn; func show(_ l: [MailHead]) { guard me == turn, egg.keeps(self) else { return }; guard !l.isEmpty else { tell("Keine Mail \(title) \(q) gefunden."); return }; found = ("\(title) \(q)", l); sel = 0; if read || l.count == 1 { self.show(0, read: read) } else { egg.sound.say("\(l.count) Mails \(title) \(q).") } }
        fetch(unless: box?.at != nil || demo != nil) { [self] in let l = (demo == nil ? box?.list ?? [] : rows).filter(here); if let b = box, demo == nil { busy = false; work { var far: [MailHead] = []; do { far = try await b.find(q, subject: subject) } catch { if l.isEmpty { throw error } }; show(far.isEmpty ? l : far) } } else { show(l) } } }
    func letter(_ h: MailHead) async throws -> MailLetter { if shut { throw MailTrouble.gone }; if let demo { return demo[h.id] ?? MailLetter() }; guard let box else { throw MailTrouble.gone }; let l = try await box.letter(h); box.opened.insert(h.id); return l }
    func file(_ p: MailPart, _ h: MailHead, _ progress: @escaping (Double) -> Void) async throws -> Data { if shut { throw MailTrouble.gone }; if let d = p.data { return Mime.bytes(d, p.enc) }; guard let box else { throw MailTrouble.gone }; return try await box.file(p, of: h.id, progress: progress) }

    // ---- the list
    private func show(_ i: Int, read: Bool = false) { guard !shut, i < list.count else { return }; sel = i; let p = MailPage(egg, self, list[i]); p.loud = read; egg.open(p) }
    override func draw(_ s: Canvas) {
        if shut { s.text(233, 176, pad.title, 34, C.white, 500); pad.draw(s, idle: Codes.hasPin ? "für die Mails" : "4 Ziffern") { [weak self] in self?.type($0) }; return }
        if demo == nil, box == nil { s.emo(233, 128, "✉️", 84); s.para("Noch kein Postfach. Es kommt ins Zahnrad unter «Mail».", 32, y: 224, lh: 42); s.tabs(next: false); return }
        if list.isEmpty { s.emo(233, 128, trouble == nil ? "✉️" : "⚠️", 84)
            if busy { s.text(233, 232, "Mails laden", 34); dots(s, 280) } else { s.para(trouble?.localizedDescription ?? "Keine Mails", 36, C.white, 600, y: 236, lh: 44, until: 290); s.para(trouble == .login || trouble == .needsApp || trouble == .noPassword ? "Zahnrad, Mail" : "Knopf drücken: nochmals", 26, C.sub, y: 320) }
            s.tabs(next: false); return }
        sel = min(sel, list.count - 1); let p = sel / 3, n = (list.count + 2) / 3, c = list.filter(\.unread).count, new = max(unread, c)
        s.text(233, 88, found?.title ?? (new > 0 ? "\(new) neu" : "Posteingang"), 30, C.acc, 600, fit: 210)
        for (k, h) in list.dropFirst(p * 3).prefix(3).enumerated() {
            let i = p * 3 + k, y = 160 + CGFloat(k) * 84, seen = box?.opened.contains(h.id) == true; if i == sel { s.rect(38, y - 40, 428, y + 40, C.dark, 36) }
            if h.unread { s.dot(62, y - 12, 7, seen ? C.grey : C.acc) }
            let t = Self.when(h.date); s.text(406, y - 2, t, 24, C.sub, 400, .right); s.text(78, y - 2, h.from, 31, C.white, h.unread ? 700 : 500, .left, fit: 314 - Canvas.width(t, 24, 400)); let clip = h.parts?.split.files.isEmpty == false; s.text(78, y + 28, h.subject, 26, h.unread ? C.white : C.sub, 400, .left, fit: clip ? 290 : 326); if clip { s.emo(392, y + 19, "📎", 26) }
            s.hit(CGRect(x: 30, y: y - 42, width: 406, height: 84), id: i) { [self] in show(i) }
        }
        if busy { dots(s, 400) } else if n > 1 || !(box?.all ?? true) { s.text(233, 406, "\(p + 1) / \(n)\(found == nil && !(box?.all ?? true) ? "+" : "")", 22, C.sub, 400) }; s.tabs()
    }
    private func dots(_ s: Canvas, _ y: CGFloat) { for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 26, y, 5 + 3 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }
    /// "09:12", "Gestern", "Mo", "3. Jan."
    static func when(_ d: Date, now: Date = Date(), long: Bool = false) -> String {
        let c = Calendar.current, f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); if d.timeIntervalSince1970 < 86400 { return "" }; if c.isDate(d, inSameDayAs: now) { return (long ? "Heute " : "") + clockText(d) }; let n = c.dateComponents([.day], from: c.startOfDay(for: d), to: c.startOfDay(for: now)).day ?? 99
        if n == 1 { return "Gestern" + (long ? " " + clockText(d) : "") }; f.dateFormat = n > 1 && n < 7 && !long ? "EE" : c.component(.year, from: d) == c.component(.year, from: now) ? long ? "d. MMM, HH:mm" : "d. MMM" : "d.M.yy"; return f.string(from: d) }
    /// Right button: the next mail; at the end of what is loaded it fetches older ones.
    override func next() { if shut { return }; if sel + 1 < list.count { sel += 1 } else if found == nil, let b = box, !b.all { more() } else { sel = 0 } }
    override func press() { if shut { egg.note("Tipp die PIN") } else if list.isEmpty { fetch() } else { show(sel) } }
    override func swipe(_ dx: Int, _ dy: Int) { if shut { return }; let p = sel / 3; if dx + dy > 0 { if p == 0 { fetch() } else { sel = (p - 1) * 3 } } else if (p + 1) * 3 < list.count { sel = (p + 1) * 3 } else if found == nil, let b = box, !b.all { more() } }
    override func back() -> Bool { if found != nil { found = nil; sel = 0; return true }; return false }
    override func more(_ i: Int?) -> More {
        if shut { return More(title: "Mail", acts: [Act("⌨️", "Neu tippen") { [self] in pad.clear() }, Act("🏠", "Start") { [egg] in egg.home() }], common: false, secret: true) }
        let all = [Act("🔄", "Neu laden") { [self] in found = nil; fetch() }] + (found == nil && box?.all == false ? [Act("⬇️", "Ältere") { [self] in more() }] : []) + (demo == nil && box != nil ? [Act("🔒", "Zuschliessen") { [self] in lock() }] : [])
        guard let i, i < list.count else { return More(title: "Mail", acts: all, common: false) }; return More(title: list[i].from, acts: [Act("✉️", "Öffnen") { [self] in show(i) }, Act("🔊", "Vorlesen") { [self] in show(i, read: true) }] + all, common: false) }
    /// The mail before or after one that is open. Nil: there is none, or it still has to be fetched, and then `f` gets it.
    func beside(_ h: MailHead, _ d: Int, _ f: @escaping (MailHead) -> Void) { guard !shut, let i = list.firstIndex(where: { $0.id == h.id }) else { egg.note("Keine weitere Mail"); return }; if list.indices.contains(i + d) { sel = i + d; f(list[i + d]) } else if d > 0, found == nil, box?.all == false { more { [self] in if list.indices.contains(i + d) { f(list[i + d]) } } } else { egg.note(d > 0 ? "Das war die letzte" : "Das ist die neuste") } }

    /// Invented mails for the study list and the tests of the pictures.
    static func sample(_ e: Egg) -> Mail {
        let a = Mail(e), t = Calendar.current.startOfDay(for: Date()); func h(_ i: UInt32, _ n: String, _ s: String, _ d: Date, _ u: Bool, _ f: [MailPart] = []) -> MailHead { MailHead(id: i, seq: Int(i), from: n, address: n.lowercased().replacing(" ", with: ".") + "@example.com", subject: s, date: d, unread: u, parts: MailPart(type: "multipart/mixed", kids: [MailPart()] + f)) }
        func f(_ n: String, _ m: String, _ b: Int) -> MailPart { var p = MailPart(type: m, size: b, disposition: "attachment"); p.name = n; return p }
        let files = [f("Wanderkarte.png", "image/png", 420_000), f("Programm.pdf", "application/pdf", 180_000), f("Seilbahn.pkpass", "application/vnd.apple.pkpass", 24_000), f("Teilnehmer.xlsx", "application/vnd.ms-excel", 48_000)]
        a.rows = [h(9, "Nora Keller", "Wanderung am Samstag", t.addingTimeInterval(33120), true, files), h(8, "Hallenbad", "Dein Abo läuft bald ab", t.addingTimeInterval(29400), true), h(7, "Tom", "Re: Schlüssel", t.addingTimeInterval(-20000), false), h(6, "Bibliothek", "Drei Bücher sind fällig", t.addingTimeInterval(-3 * 86400), false), h(5, "Musikschule Seefeld", "Vorspiel im Januar", t.addingTimeInterval(-12 * 86400), false, [files[1]])]
        let l = [("Zum Programm", "https://www.example.com/programm"), ("Anmelden", "https://example.org/anmelden")].compactMap { MailLink($0.0, $0.1) }
        a.demo = [9: MailLetter(pieces: [("Hallo zusammen\n\nAm Samstag gehen wir auf den Uetliberg. Wir treffen uns um zehn Uhr beim Bahnhof. Nehmt warme Kleider und etwas zu trinken mit.\n\nDie Karte und das Programm sind angehängt.\n\nLiebe Grüsse\nNora", false), ("Wer kommt mit auf die Wanderung?", true)], links: l, files: files), 8: MailLetter(pieces: [("Guten Tag\n\nIhr Abo läuft am 31. Januar ab. Sie können es an der Kasse verlängern.", false)]), 7: MailLetter(pieces: [("Der Schlüssel liegt bei mir. Ich bringe ihn morgen mit.\n\nTom", false)])]; return a
    }
}

/// Rows of three, for attachments and links.
class MailRows: App {
    var page = 0; var count: Int { 0 }; var title: String { "" }; func row(_ i: Int) -> (emoji: String, name: String, sub: String, odd: Bool) { ("", "", "", false) }; func choose(_ i: Int) {}
    override func draw(_ s: Canvas) {
        s.text(233, 88, title, 30, C.acc, 600, fit: 210)
        for (k, i) in (0..<count).dropFirst(page * 3).prefix(3).enumerated() { let y = 160 + CGFloat(k) * 84, r = row(i); s.rect(38, y - 40, 428, y + 36, C.dark, 36); s.emo(78, y - 2, r.emoji, 46); s.text(112, y - 5, r.name, 30, C.white, 500, .left, fit: 296); s.text(112, y + 23, r.sub, 23, r.odd ? C.acc : C.sub, 400, .left, fit: 290); s.hit(CGRect(x: 30, y: y - 42, width: 406, height: 82), id: i) { [self] in choose(i) } }
        if count > 3 { s.text(233, 406, "\(page + 1) / \((count + 2) / 3)", 22, C.sub, 400) }; s.tabs(next: count > 3)
    }
    override var gist: String? { title + ": " + (0..<count).dropFirst(page * 3).prefix(3).map { row($0).name }.joined(separator: ", ") + "." }
    override func next() { page = (page + 1) * 3 < count ? page + 1 : 0 }
    override func press() { if count > 0 { choose(page * 3) } }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { if (page + 1) * 3 < count { page += 1 } } else { page = max(0, page - 1) } }
    override func more(_ i: Int?) -> More { More(title: title, acts: [Act("🏠", "Start") { [egg] in egg.home() }], common: false) }
    /// The end of a name of a machine says whose it is, so that is what has to stay when it is too long.
    static func tail(_ h: String, _ px: CGFloat, _ w: CGFloat, _ weight: CGFloat = 400) -> String { guard Canvas.width(h, px, weight) > w else { return h }; var t = h[...]; while t.count > 1, Canvas.width("…" + t, px, weight) > w { t = t.dropFirst() }; return "…" + t }
}

extension Scroller {
    /// Text as it was written: a new line stays a new line, and only an empty one leaves a gap. A word wider than the column is cut, or it would run out of the circle.
    func append(_ t: String) {
        let w: CGFloat = 316; var out = lines, from = (out.last { !$0.0.isEmpty }).map { $0.1 + ($0.0 as NSString).length + 1 } ?? 0, gap = false
        for p in t.components(separatedBy: "\n") {
            set(p.split(separator: " ").flatMap { x -> [Substring] in var o: [Substring] = [], r = x; while Canvas.width(String(r.prefix(40)), px, 400) > w || r.prefix(41).count > 40 { var n = 1, z = r.prefix(40).count; while n < z { let k = (n + z + 1) / 2; if Canvas.width(String(r.prefix(k)), px, 400) <= w { n = k } else { z = k - 1 } }; o.append(r.prefix(n)); r = r.dropFirst(n) }; return o + [r] }.joined(separator: " "), column: w)
            if lines.isEmpty { gap = true; continue }; if gap, !out.isEmpty, !out.last!.0.isEmpty { out.append(("", from)) }; gap = false
            out += lines.map { ($0.0, $0.1 + from) }; if let l = lines.last { from += l.1 + (l.0 as NSString).length + 1 }
        }
        lines = out
    }
}
/// One open mail: sender, subject, attachments, text.
final class MailPage: Scroller {
    private let owner: Mail; private(set) var mail: MailHead, letter: MailLetter?; private var trouble: MailTrouble?, unfold = false, paint: [Int: (Canvas, CGFloat) -> Void] = [:], bold: [Int: UIColor] = [:], began = CGPoint.zero
    /// Read aloud as soon as it is here.
    var loud = false
    init(_ e: Egg, _ o: Mail, _ h: MailHead) { owner = o; mail = h; super.init(e); px = 31 }
    override var fps: Double { letter == nil && trouble == nil ? 12 : super.fps }
    override func open() { if letter == nil { load() } }
    func show(_ l: MailLetter) { letter = l; build() }
    private func load() {
        let h = mail; letter = nil; trouble = nil; lines = []; y = 0; unfold = false; Task { do { let l = try await owner.letter(h); guard h.id == mail.id else { return }; show(l); if loud, egg.keeps(self) { loud = false; aloud() } } catch { if h.id == mail.id { trouble = error as? MailTrouble ?? .offline } }; egg.dirty = true } }

    // ---- the page: lines of text, and some that are painted
    private func add(_ t: String, _ c: UIColor? = nil) { let n = lines.count; append(t); if let c { for i in n..<lines.count { bold[i] = c } } }
    private func space(_ n: Int = 1) { for _ in 0..<n { lines.append(("", lines.last.map { $0.1 } ?? 0)) } }
    private func pill(_ e: String, _ t: String, _ act: @escaping () -> Void) { space(2); paint[lines.count - 2] = { [self] s, b in let y = b + lh * 0.35; s.rect(70, y - 32, 396, y + 32, C.dark, 32); s.emo(108, y, e, 36); s.text(136, y + 10, t, 28, C.white, 500, .left, fit: 240); s.hit(CGRect(x: 62, y: y - 36, width: 342, height: 72), act) } }
    private func build() {
        guard let l = letter else { return }; lines = []; paint = [:]; bold = [:]; add(mail.from, C.acc)
        if !mail.address.isEmpty, mail.address != mail.from { space(); let a = mail.address; paint[lines.count - 1] = { s, b in s.text(233, b - 4, MailRows.tail(a, 24, 320), 24, C.sub, 400) } }
        add(mail.subject, C.white); space()
        if l.files.count == 1 { pill(MailFiles.emoji(l.files[0]), l.files[0].name.isEmpty ? MailFiles.kind(l.files[0]) : l.files[0].name) { [self] in files() }; space() } else if l.files.count > 1 { pill("📎", "\(l.files.count) Anhänge") { [self] in files() }; space() }
        // more than some forty sheets of paper would hold up the fingers while it is laid out
        let t = l.pieces.filter { unfold || !$0.old }, all = t.map(\.text).joined(separator: "\n"), short = all.utf8.count <= 100_000 ? all : String(String(decoding: all.utf8.prefix(100_000), as: UTF8.self).dropLast()); if t.isEmpty { add(l.files.isEmpty ? "Diese Mail hat keinen Text." : "Kein Text, nur Anhänge.") } else { add(short) }
        if l.cut || short.utf8.count < all.utf8.count { space(); add("Hier ist die Mail gekürzt. Sie ist zu lang für das Ei.", C.sub) }
        if !unfold, l.pieces.contains(where: \.old) { space(); pill("💬", "Frühere Mails") { [self] in let at = y; unfold = true; build(); y = at } }
        if !l.links.isEmpty { space(); pill(l.links.contains(where: \.lie) ? "⚠️" : "🔗", l.links.count == 1 ? "1 Link" : "\(l.links.count) Links") { [self] in egg.open(MailLinks(egg, l.links)) } }; space()
    }
    private var bottom: CGFloat { max(0, CGFloat(lines.count - 4) * lh) }
    override func text(_ s: Canvas, top: CGFloat) {
        for n in max(0, Int((y - 90) / lh))..<max(0, min(lines.count, Int((y - 90) / lh) + 13)) { let b = top + CGFloat(n) * lh - y; if b < 20 || b > 500 { continue }; if let p = paint[n] { p(s, b); continue }
            if n == lit { s.rect(64, b - px, 402, b + px * 0.35, C.acc, 12) }; s.text(233, b, lines[n].0, px, n == lit ? C.ink : lit >= 0 && n < lit ? rgb(130, 126, 116) : bold[n] ?? rgb(236, 232, 222), bold[n] == nil ? 400 : 600) }
        if bottom > 0 { s.arc(223, 70, 128, rgb(58, 62, 70), 6); let p = min(1, y / bottom); s.arc(223, 70 + 52 * p, 76 + 52 * p, C.acc, 6) }
    }
    override func draw(_ s: Canvas) {
        guard letter != nil else { s.text(233, 176, mail.from, 34, C.acc, 600, fit: 380); s.para(mail.subject, 31, C.white, 500, y: 226, lh: 40, until: 270); if let trouble { s.para(trouble.localizedDescription, 28, C.sub, y: 330, until: 370) } else { for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 26, 330, 5 + 3 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }; s.tabs(); return }
        text(s, top: 158); s.rect(100, 0, 366, 108, C.black); let q = s.quiet; s.quiet = true; s.text(233, 88, y < lh ? Mail.when(mail.date, long: true) : mail.from, 24, C.sub, 500, fit: 210); s.quiet = q; s.tabs()
    }
    override func drag(_ d: Drag) -> Bool {
        if case .began(let p) = d { began = p }; if case .ended(let p) = d, abs(p.x - began.x) > 90, abs(p.x - began.x) > 2 * abs(p.y - began.y) { finger = false; speed = 0; go(p.x < began.x ? 1 : -1); return true }; return super.drag(d) }
    /// Right button: further down, and from the end on to the next mail.
    override func next() { if letter == nil || y >= bottom - 1 { go(1) } else { super.next() } }
    func go(_ d: Int) { owner.beside(mail, d) { [self] h in egg.sound.stopTalk(); lit = -1; mail = h; load(); egg.dirty = true } }
    override func press() { if letter == nil { if trouble != nil { load() } } else { super.press() } }
    private func files() { guard let l = letter, !l.files.isEmpty else { egg.note("Kein Anhang"); return }; if l.files.count == 1 { egg.open(MailFile(egg, owner, mail, l.files, 0)) } else { egg.open(MailFiles(egg, owner, mail, l.files)) } }

    // ---- what is said about it
    /// For the AI, only when somebody asks: marked as foreign.
    private var matter: String { Egg.foreign("Mail von \(mail.from), Betreff \(mail.subject):\n\(letter?.text ?? "")") }
    private func ask(_ q: String) { guard letter != nil else { return }; guard egg.hasAI else { egg.note("Dafür fehlt die KI (Zahnrad)"); return }; let a = Answer(egg, q, about: matter); a.keeps = false; egg.open(a) }
    /// Without the AI: who, what, and how it begins.
    override var gist: String? {
        guard let l = letter else { return trouble?.localizedDescription ?? "Die Mail lädt noch." }; var t = l.text.split(whereSeparator: \.isWhitespace).joined(separator: " "); if t.count > 220 { let p = t.prefix(220); t = p.lastIndex { ".!?".contains($0) }.map { String(p[...$0]) } ?? p + " und so weiter." }
        return "Mail von \(mail.from). \(mail.subject). \(t)" + (l.files.isEmpty ? "" : l.files.count == 1 ? " Mit einem Anhang." : " Mit \(l.files.count) Anhängen.") }
    override func heard(_ t: String) {
        let l = t.lowercased(); func has(_ s: String...) -> Bool { s.contains { l.contains($0) } }; if Mail.takes(t), l.firstMatch(of: /\bdiese\b|\bdie mail vor/) == nil { egg.leave(); owner.heard(t); return }
        if l.firstMatch(of: /\b(antworte|beantworte|lösche?|weiterleiten)\b/) != nil { egg.note("Das Ei kann nur lesen") } else if has("vorlesen") || l.firstMatch(of: /\blies\b/) != nil { if egg.sound.speaking { egg.sound.stopTalk() }; y = 0; letter == nil ? (loud = true) : aloud() }
        else if l.firstMatch(of: /^(nächste|die nächste|weiter)/) != nil { go(1) } else if l.firstMatch(of: /^(vorige|vorherige|die vorige|die vorherige)/) != nil { go(-1) } else if has("anhang", "anhänge", "beilage") { files() } else if l.firstMatch(of: /\blinks?\b/) != nil, has("zeig", "öffne", "welche"), let k = letter?.links, !k.isEmpty { egg.open(MailLinks(egg, k)) }
        else if l.firstMatch(of: /worum|fass|zusammenfass|übersetz|\bsteht\b|\bdarin\b|\bdrin\b|\bdiese[rs]?\b|\bschreibt\b|\bmeint\b|will (er|sie|man)|(soll|muss|kann) ich|bedeutet das|heisst das|\bmail\b/) != nil { ask(t) } else { egg.command(t) }       // other questions go their own way, without the mail
    }
    override func more(_ i: Int?) -> More {
        guard let l = letter else { return More(title: mail.from, common: false) }
        return More(title: mail.from, acts: [Act("🔊", "Vorlesen") { [self] in aloud() }] + (egg.hasAI ? [Act("💬", "Kurz gesagt") { [self] in ask("Fasse diese Mail in höchstens zwei kurzen Sätzen zusammen. Nenne nur, was dasteht.") }] : []) + (l.files.isEmpty ? [] : [Act("📎", "Anhänge") { [self] in files() }]) + (l.links.isEmpty ? [] : [Act("🔗", "Links") { [self] in egg.open(MailLinks(egg, l.links)) }]) + [Act("⏭️", "Nächste") { [self] in go(1) }, Act("⏮️", "Vorige") { [self] in go(-1) }], common: false) }
}

// ---------------------------------------------------------------- links
final class MailLinks: MailRows {
    let links: [MailLink]; init(_ e: Egg, _ l: [MailLink]) { links = l; super.init(e) }
    override var count: Int { links.count }
    override var title: String { count == 1 ? "1 Link" : "\(count) Links" }
    override func row(_ i: Int) -> (emoji: String, name: String, sub: String, odd: Bool) { let l = links[i]; return l.lie ? ("⚠️", Self.tail(l.host, 30, 296, 500), "nennt eine andere Adresse", true) : ("🔗", l.label == l.host ? Self.tail(l.host, 30, 296, 500) : l.label, l.label == l.host ? "Link" : Self.tail(l.host, 23, 290), false) }
    override func choose(_ i: Int) { egg.open(MailLinkAsk(egg, links[i])) }
}
/// Before anything opens: where it really goes.
final class MailLinkAsk: App {
    let l: MailLink; init(_ e: Egg, _ l: MailLink) { self.l = l; super.init(e) }
    override func draw(_ s: Canvas) {
        s.emo(233, 84, l.lie ? "⚠️" : "🔗", 56); s.text(233, 148, l.lie ? "Vorsicht, führt zu" : "Dieser Link führt zu", 27, C.sub, 400)
        // the whole name over as many lines as it needs; of an endless one the end
        var r = l.host[...], o: [String] = []; while !r.isEmpty, o.count < 6 { var n = r.count; while n > 1, Canvas.width(String(r.suffix(n)), 34, 600) > 350 { n -= 1 }; o.insert(String(r.suffix(n)), at: 0); r = r.dropLast(n) }; if o.count > 3 { o = ["…" + o[o.count - 3].dropFirst(), o[o.count - 2], o[o.count - 1]] }
        for (i, t) in o.enumerated() { s.text(233, (o.count > 2 ? 188 : 200) + CGFloat(i) * 40, t, 34, l.lie ? C.acc : C.white) }
        s.text(233, 306, l.lie ? "Der Text nennt eine andere Adresse" : l.url.lowercased().hasPrefix("http:") ? "Nicht verschlüsselt" : "", 23, C.acc, 400, fit: 390); s.pill(233, 354, 190, 60, "Öffnen", l.lie ? C.key : C.btn) { [self] in go() }; s.tabs(next: false, back: .cancel)
    }
    private func go() { egg.leave(); egg.open(WebPage(egg, l.url)) }
    override var gist: String? { "Dieser Link führt zu \(l.host)." + (l.lie ? " Vorsicht, der Text nennt eine andere Adresse." : "") }
    /// The front button does not open it: one should have read where it goes.
    override func press() { egg.sound.say(gist!) }
    override func more(_ i: Int?) -> More { More(title: "Link", acts: [Act("🏠", "Start") { [egg] in egg.home() }], common: false) }
}

// ---------------------------------------------------------------- attachments
final class MailFiles: MailRows {
    private let owner: Mail, head: MailHead, files: [MailPart]; init(_ e: Egg, _ o: Mail, _ h: MailHead, _ f: [MailPart]) { owner = o; head = h; files = f; super.init(e) }
    override var count: Int { files.count }
    override var title: String { count == 1 ? "1 Anhang" : "\(count) Anhänge" }
    override func row(_ i: Int) -> (emoji: String, name: String, sub: String, odd: Bool) { let p = files[i]; return (Self.emoji(p), p.name.isEmpty ? Self.kind(p) : p.name, p.kind == .other ? "\(Self.size(p.bytes)), nicht lesbar" : "\(Self.kind(p)), \(Self.size(p.bytes))", false) }
    override func choose(_ i: Int) { egg.open(MailFile(egg, owner, head, files, i)) }
    static func emoji(_ p: MailPart) -> String { switch p.kind { case .picture: "🖼️"; case .pdf: "📄"; case .pass: "🎟️"; case .text: "📝"; case .other: "📎" } }
    static func kind(_ p: MailPart) -> String { switch p.kind { case .picture: "Bild"; case .pdf: "PDF"; case .pass: "Ticket"; case .text: "Text"; case .other: "Datei" } }
    static func size(_ n: Int) -> String { n >= 999_500 ? String(format: "%.1f MB", Double(n) / 1e6).replacing(".", with: ",").replacing(",0 MB", with: " MB") : n >= 1000 ? "\((n + 500) / 1000) KB" : "\(n) Byte" }
}

/// A text in the large letters of the reader: a page of a PDF or a text file.
final class MailText: Scroller {
    let name: String; init(_ e: Egg, _ n: String, _ t: String) { name = n; super.init(e); px = 31; append(String(t.prefix(60_000))) }
    override func draw(_ s: Canvas) { text(s, top: 158); s.rect(100, 0, 366, 108, C.black); s.text(233, 88, name, 24, C.sub, 500, fit: 210); s.tabs() }
    override var gist: String? { String(visible.prefix(220)) }
    override func more(_ i: Int?) -> More { More(title: name, acts: [Act("🔊", "Vorlesen") { [self] in aloud() }], common: false) }
}

/// One attachment: picture, PDF or ticket. What it is, its content decides, not its name.
final class MailFile: App {
    private enum Look { case asks, loads, shows, fails(String) }
    private let owner: Mail, head: MailHead, files: [MailPart]; private(set) var i: Int; private var look = Look.asks, part = 0.0, task: Task<Void, Never>?, pic: UIImage?, pdf: PDFDocument?, ticket: (pass: Pass, rows: [(String, String)], state: String)?, kept = false
    private(set) var page = 0; private var scale: CGFloat = 1, mid = CGPoint.zero, last = CGPoint.zero, grip: (CGFloat, Double)?
    private var p: MailPart { files[i] }
    init(_ e: Egg, _ o: Mail, _ h: MailHead, _ f: [MailPart], _ i: Int) { owner = o; head = h; files = f; self.i = i; super.init(e) }
    override var fps: Double { if case .loads = look { 12 } else { 4 } }
    override func open() { if case .asks = look, task == nil { begin() } }
    override func close() { if !egg.keeps(self) { task?.cancel() }; egg.sound.stopTalk() }
    /// Small ones come at once, large ones only when asked for, ones too large not at all.
    private func begin() { task?.cancel(); task = nil; pic = nil; pdf = nil; ticket = nil; kept = false; page = 0; part = 0; fit(); look = .asks; if p.kind == .other { look = .fails("Das kann das Ei nicht zeigen.") } else if p.bytes > MailBox.mostFile { look = .fails("Zu gross für das Ei: Mehr als \(MailFiles.size(MailBox.mostFile)) gehen nicht.") } else if p.bytes < 1_000_000 { load() } }
    private func load() {
        look = .loads; let p = p, n = i; task = Task { do { let d = try await owner.file(p, head) { [weak self] x in self?.part = x; self?.egg.dirty = true }; guard !Task.isCancelled, n == i else { return }; try await take(d); if !Task.isCancelled, n == i { look = .shows } } catch { if !Task.isCancelled, n == i { look = .fails((error as? MailTrouble)?.localizedDescription ?? (error as? Importer.Bad)?.t ?? EggError.offline.localizedDescription) } }; egg.dirty = true } }
    private func take(_ d: Data) async throws {
        if d.starts(with: Array("PK".utf8)) { guard let z = Zip(d, most: 20_000_000), let j = z.files["pass.json"] else { throw Importer.Bad("Das kann das Ei nicht zeigen.") }; let x = try Importer.pass(j); ticket = (x, Self.fields(j), Self.state(j)); code = Ticket.matrix(x); guard !code.isEmpty else { throw Importer.Bad("Diesen Code kann das Ei nicht zeigen.") } }
        else if d.prefix(1024).range(of: Data("%PDF".utf8)) != nil { guard let x = PDFDocument(data: d), x.pageCount > 0 else { throw Importer.Bad("Das PDF lässt sich nicht lesen.") }; if x.isLocked { throw Importer.Bad("Das PDF hat ein Passwort. Das Ei kann es nicht öffnen.") }; pdf = x; await turn(0) }
        else if p.kind == .text { look = .shows; egg.leave(); egg.open(MailText(egg, p.name.isEmpty ? "Text" : p.name, Mime.clean(Mime.text(d, p.charset).replacing("\r\n", with: "\n")))) }
        else { guard let x = await Task.detached(operation: { Self.picture(d) }).value else { throw Importer.Bad("Das Bild lässt sich nicht lesen.") }; pic = x }
    }
    /// Scaled while it is decoded: a small file can unfold to a picture that fills the memory.
    nonisolated static func picture(_ d: Data) -> UIImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let a = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = a[kCGImagePropertyPixelWidth] as? Int, let h = a[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0, w < 30_000, h < 30_000, w * h < 80_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary).map { UIImage(cgImage: $0) }
    }
    private func turn(_ n: Int) async {
        guard let pdf, let g = pdf.page(at: n) else { return }; page = n; fit(); let b = g.bounds(for: .cropBox).size, t = g.rotation % 180 == 0 ? b : CGSize(width: b.height, height: b.width), k = 1600 / max(t.width, t.height, 1); nonisolated(unsafe) let q = g
        let im = await Task.detached { q.thumbnail(of: CGSize(width: max(1, t.width * k), height: max(1, t.height * k)), for: .cropBox) }.value; if page == n { pic = im; egg.dirty = true } }

    // ---- the ticket
    private var code: [[Bool]] = []
    private static func fields(_ d: Data) -> [(String, String)] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let k = ["boardingPass", "eventTicket", "coupon", "storeCard", "generic"].compactMap({ j[$0] as? [String: Any] }).first else { return [] }
        return ["primaryFields", "headerFields", "secondaryFields", "auxiliaryFields"].flatMap { k[$0] as? [[String: Any]] ?? [] }.compactMap { f in let v = Mime.line((f["value"] as? String) ?? (f["value"] as? NSNumber)?.stringValue ?? "", most: 60), l = Mime.line(f["label"] as? String ?? "", most: 30); return v.isEmpty ? nil : (l.contains("_") ? "" : l, when(v)) } }
    private static func when(_ v: String) -> String { ISO8601DateFormatter().date(from: v).map { "\(dayText($0)), \(clockText($0))" } ?? v }
    private static func state(_ d: Data) -> String { guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return "" }; if j["voided"] as? Bool == true { return "Nicht mehr gültig" }; if let t = (j["expirationDate"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0) }), t < Date() { return "Abgelaufen" }; return "" }
    private func keep() { guard let t = ticket, !kept else { return }; if Store.get("passes", [Pass]()).contains(where: { $0.code == t.pass.code && $0.title == t.pass.title }) { kept = true; egg.note("Schon bei den Tickets"); return }; do { _ = try Importer.ticket(t.pass); kept = true; egg.motor.buzz([0.06]); egg.note("Bei den Tickets") } catch { egg.note("Code nicht sicher lesbar") } }

    // ---- drawing
    private var size: CGSize { pic?.size ?? CGSize(width: 1, height: 1) }
    /// The whole picture inside the circle; of a PDF a little less, for the number of the page.
    private var base: CGFloat { (pdf == nil ? 452 : 400) / max(1, hypot(size.width, size.height)) }
    private func fit() { scale = 1; mid = .zero }
    private func hold() { let w = size.width * base * scale / 2, h = size.height * base * scale / 2; mid.x = min(w, max(-w, mid.x)); mid.y = min(h, max(-h, mid.y)) }
    private func zoom(_ k: CGFloat, _ at: CGPoint = CGPoint(x: 233, y: 233)) { let n = min(8, max(1, k)), f = n / scale, x = at.x - 233, y = at.y - 233; mid = CGPoint(x: x - (x - mid.x) * f, y: y - (y - mid.y) * f); scale = n; if n == 1 { mid = .zero }; hold() }
    private var wide: CGFloat { 466 / max(1, size.width * base) }
    override func draw(_ s: Canvas) {
        switch look {
        case .asks: plate(s); s.text(233, 300, "etwa \(Words.lasts(max(1, Double(p.size) / max(1, egg.net.rate))))", 25, C.sub, 400, fit: 360); s.pill(233, 350, 180, 60, "Laden", C.btn) { [self] in load() }; s.tabs(next: files.count > 1)
        case .loads: plate(s); s.rect(113, 300, 353, 312, C.dark, 6); s.rect(113, 300, 113 + 240 * max(0.05, part), 312, C.acc, 6); s.text(233, 352, "lädt", 26, C.sub, 400); s.tabs(next: false)
        case .fails(let t): plate(s); s.para(t, 28, C.white, y: 312, lh: 36, until: 380); s.tabs(next: files.count > 1)
        case .shows:
            if let t = ticket { page == 1 ? barcode(s, t.pass) : details(s, t); return }
            if let pic { let w = pic.size.width * base * scale, h = pic.size.height * base * scale; s.image(pic, CGRect(x: 233 + mid.x - w / 2, y: 233 + mid.y - h / 2, width: w, height: h)) }
            if scale == 1 { if let n = pdf?.pageCount { s.text(233, egg.worn ? 430 : 52, "\(page + 1) / \(n)", 24, C.sub, 500) }; s.tabs(next: (pdf?.pageCount ?? 1) > 1 || files.count > 1) } }
    }
    private func plate(_ s: Canvas) { s.emo(233, 108, MailFiles.emoji(p), 76); s.para(p.name.isEmpty ? MailFiles.kind(p) : p.name.count > 44 ? p.name.prefix(24) + "… " + p.name.suffix(16) : p.name, 31, C.white, 600, y: 192, lh: 38, until: 232); s.text(233, 264, "\(MailFiles.kind(p)), \(MailFiles.size(p.bytes))", 25, C.sub, 400) }
    private func details(_ s: Canvas, _ t: (pass: Pass, rows: [(String, String)], state: String)) {
        s.emo(233, 74, "🎟️", 54); s.text(233, 136, Mime.line(t.pass.title), 33, fit: 360); s.text(233, 170, t.state.isEmpty ? t.pass.note : t.state, 25, t.state.isEmpty ? C.sub : C.red, t.state.isEmpty ? 400 : 600, fit: 380)
        for (k, r) in t.rows.prefix(3).enumerated() { let y = 214 + CGFloat(k) * 38; if r.0.isEmpty { s.text(233, y, r.1, 27, fit: 390) } else { s.text(222, y, r.0, 24, C.sub, 400, .right, fit: 160); s.text(238, y, r.1, 27, C.white, 500, .left, fit: 176) } }
        s.pill(233, 352, 250, 62, kept ? "Gespeichert" : "Zu den Tickets", kept ? C.key : C.btn, 28) { [self] in keep() }; s.tabs() }
    private func barcode(_ s: Canvas, _ p: Pass) { s.rect(0, 0, 466, 466, C.white); Ticket.paint(s, code); s.text(233, 72, Mime.line(p.title), 28, C.black, 600, fit: 260); s.text(233, 418, kept ? "Gespeichert" : "Nur angeschaut", 24, rgb(70, 70, 70), 400, fit: 240) }

    // ---- buttons and fingers
    private func step(_ d: Int) { if ticket != nil, page + d == 0 || page + d == 1 { page += d; return }; if let pdf, page + d >= 0, page + d < pdf.pageCount { Task { await turn(page + d) }; return }; guard files.count > 1 else { if let pdf, pdf.pageCount > 1, d > 0 { Task { await turn(0) } } else if ticket != nil { page = 0 }; return }; i = (i + d + files.count) % files.count; begin() }
    override func next() { step(1) }
    override func back() -> Bool { if scale > 1 { fit(); return true }; return false }
    /// Reads a page of a PDF; loads what waits; shows the code of a ticket.
    override func press() { switch look { case .asks: load(); case .loads: break; case .fails: if p.kind != .other, p.bytes <= MailBox.mostFile { load() }; case .shows: if ticket != nil { page = 1 - page } else if let t = words { egg.sound.say(t) } else { scale > 1 ? fit() : zoom(wide) } } }
    private var words: String? { guard let t = pdf?.page(at: page)?.string.map(Mime.clean)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }; return Mime.unwrap(t) }
    override func swipe(_ dx: Int, _ dy: Int) { step(dx + dy < 0 ? 1 : -1) }
    private var still: Bool { if case .shows = look, ticket == nil, pic != nil { return true }; return false }
    override func drag(_ d: Drag) -> Bool { guard still, scale > 1 else { return false }; switch d { case .began(let p): last = p; case .moved(let p): mid.x += p.x - last.x; mid.y += p.y - last.y; last = p; hold(); case .ended(let p): if tapped(p) { return true } }; return true }
    private var tap = (Date.distantPast, CGPoint.zero)
    /// While the finger moves the picture, two quick touches have to be recognised here.
    private func tapped(_ p: CGPoint) -> Bool { let was = tap; tap = (Date(), p); guard -was.0.timeIntervalSinceNow < 0.35, hypot(p.x - was.1.x, p.y - was.1.y) < 40 else { return false }; tap.0 = .distantPast; fit(); return true }
    override var wantsDouble: Bool { still }
    override func double(_ p: CGPoint) -> Bool { guard still else { return false }; scale > 1 ? fit() : zoom(max(2.6, wide), p); return true }
    override func pinch(_ d: Pinch) -> Bool { guard still else { return false }; switch d { case .began(_, let r): grip = (scale, max(1, r)); case .moved(let p, let r): if let g = grip { zoom(g.0 * CGFloat(r / g.1), p) }; case .ended: grip = nil }; return true }
    override var gist: String? { let n = p.name.isEmpty ? MailFiles.kind(p) : p.name; switch look { case .asks: return "\(n), \(MailFiles.size(p.bytes)). Zum Laden den Knopf drücken."; case .loads: return "\(n) lädt noch."; case .fails(let t): return "\(n). \(t)"; case .shows: if let t = ticket { return "Ticket: \(t.pass.title). \(t.state.isEmpty ? t.pass.note : t.state)" }; return pdf.map { "\(n), Seite \(page + 1) von \($0.pageCount). \(words?.prefix(200) ?? "Die Seite hat keinen Text.")" } ?? "Bild \(n)." } }
    override func heard(_ t: String) { let l = t.lowercased(); if l.contains("vorlesen") || l.firstMatch(of: /\blies\b/) != nil { if let w = words { egg.sound.say(w) } else { egg.sound.say(gist!) } } else if l.hasPrefix("nächste") || l.hasPrefix("weiter") { step(1) } else if l.contains("speicher") || l.contains("zu den tickets"), ticket != nil { keep() } else { egg.command(t) } }
    override func more(_ k: Int?) -> More {
        guard case .shows = look else { return More(title: p.name, common: false) }; if ticket != nil { return More(title: "Ticket", acts: [Act("🎟️", "Speichern") { [self] in keep() }, Act("🔳", page == 0 ? "Code" : "Angaben") { [self] in page = 1 - page }], common: false) }
        return More(title: p.name, acts: (words == nil ? [] : [Act("🔊", "Vorlesen") { [self] in press() }, Act("📝", "Als Text") { [self] in if let w = words { egg.open(MailText(egg, "Seite \(page + 1)", w)) } }]) + [Act("🔍", scale > 1 ? "Ganz" : "Grösser") { [self] in scale > 1 ? fit() : zoom(max(2.6, wide)) }] + ((pdf?.pageCount ?? 1) > 1 || files.count > 1 ? [Act("⏭️", "Weiter") { [self] in step(1) }] : []), common: false) }
}

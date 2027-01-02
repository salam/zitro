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

    /// An attachment for the viewers. Its bytes come through here, so that nothing arrives any more once the mailbox is locked.
    func item(_ p: MailPart, _ h: MailHead) -> FileItem { FileItem(p.name, p.type, size: p.bytes, charset: p.charset) { [self] in try await file(p, h, $0) } }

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
        if l.files.count == 1 { let f = owner.item(l.files[0], mail); pill(f.emoji, f.title) { [self] in files() }; space() } else if l.files.count > 1 { pill("📎", "\(l.files.count) Anhänge") { [self] in files() }; space() }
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
    private func files() { guard let l = letter, !l.files.isEmpty else { egg.note("Kein Anhang"); return }; let f = l.files.map { owner.item($0, mail) }; egg.open(f.count == 1 ? FileApp(egg, f) : FileList(egg, f)) }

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
/// Several files one below the other; which viewer opens one, `FileKind` knows.
final class FileList: MailRows {
    private let files: [FileItem], what: (String, String); init(_ e: Egg, _ f: [FileItem], _ one: String = "Anhang", _ many: String = "Anhänge") { files = f; what = (one, many); super.init(e) }
    override var count: Int { files.count }
    override var title: String { count == 1 ? "1 \(what.0)" : "\(count) \(what.1)" }
    override func row(_ i: Int) -> (emoji: String, name: String, sub: String, odd: Bool) { let f = files[i]; return (f.emoji, f.title, f.kind == nil ? "\(FileItem.size(f.size)), nicht lesbar" : f.line, false) }
    override func choose(_ i: Int) { egg.open(FileApp(egg, files, i)) }
}

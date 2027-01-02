import UIKit

/// «Chat»: the chats of all services in one list, one message at a time. Without an account invented people (marked DEMO everywhere); the iPhone's own sheet is always there.
/// Nothing is sent but by the green field on the glass: not by a button, not by the voice, not by a suggestion.
final class Messenger: App {
    enum View: Equatable { case list, filter, talk, answer, draft, react, link, date }
    private(set) var view = View.list, book: ChatBook, id = "", focus: UUID?, page = 0
    /// What is about to go out: words, or a reaction to the message in `focus`.
    private(set) var words = "", sign: String?, to: String?
    private var offer: ChatOffer?, link: ChatLink?
    /// What the list is cut down to: one service, or the chats that somebody may have meant, with the words that wait for one of them.
    private(set) var only: String?, pick: [String] = [], pending: String?, asked: String?
    /// The message that is tried again, and since when new messages are to be read aloud as soon as all have asked.
    private var redo: ChatMessage?, reads: Date?
    init(_ e: Egg, _ b: ChatBook? = nil) { book = b ?? .shared; super.init(e) }
    private var locked: Bool { egg.guardian.on && egg.guardian.calls }
    override var fps: Double { thread.typing != nil && view == .talk || now?.state == .waiting ? 10 : 3 }
    override var awake: Bool { book.sheet.open }

    // ---- where we are
    /// The newest conversation first, of all services together; the iPhone's has no messages at first and stands last. Real ones without a message are found by their name only.
    private var order: [ChatThread] { book.threads.filter { t in pick.isEmpty ? (only == nil || t.mark.id == only) && (t.by == nil || !t.list.isEmpty || t.id == id) : pick.contains(t.id) }.enumerated().sorted { a, b in let x = a.element.list.last?.at ?? .distantPast, y = b.element.list.last?.at ?? .distantPast; return x == y ? a.offset < b.offset : x > y }.map(\.element) }
    /// Chats can vanish (signed out, left elsewhere). Then this one is empty: never another one, or a draft would go to the wrong person.
    var thread: ChatThread { (view == .list ? order.first { $0.id == id } ?? order.first : book.threads.first { $0.id == id }) ?? ChatThread(id: "", name: "", face: "❔", kind: .person, list: []) }
    var now: ChatMessage? { thread.list.first { $0.id == focus } ?? thread.list.last }
    private var index: Int { thread.list.firstIndex { $0.id == now?.id } ?? 0 }
    private var sheet: Bool { thread.kind == .phone }
    private var real: Bool { view == .list || view == .filter ? !book.accounts.isEmpty : !thread.demo }
    private var bridge: Bool { thread.by == "matrix" && thread.service != "matrix" }
    private var shut: Bool { thread.lock == true || thread.deny != nil }; private var why: String { thread.deny ?? "Verschlüsselter Chat" }
    /// The terms of Telegram do not allow an AI to work with what comes from there, over a bridge as well. A chat that has vanished counts too: a file of it may still be open.
    override var sealed: Bool { view != .list && view != .filter && (thread.service == "telegram" || thread.id.isEmpty) }
    private var signs: [String] { (book.carrier(thread) as? ChatAccount)?.signs ?? Self.signs }
    private func go(_ v: View) { view = v; page = 0; egg.dirty = true }
    /// Opens a conversation at the first message that is new.
    func enter(_ t: String) { guard book.at(t) != nil else { return }; id = t; to = nil; view = .talk; focus = (thread.list.first { !$0.mine && $0.seen != true } ?? thread.list.last)?.id; go(.talk); see(); let w = pending, who = asked; pick = []; pending = nil; asked = nil; if sheet { to = who }; if let w, !shut { w.isEmpty ? go(.answer) : write(w) } }
    private func see() { if let m = now, view == .talk { book.see(m.id, id) } }
    private func step(_ d: Int) { let l = thread.list; guard !l.isEmpty else { return }; focus = l[(index + d + l.count) % l.count].id; page = 0; see(); egg.dirty = true }
    override func open() { if book.take(Date()) != nil { egg.dirty = true }; book.start(egg) }
    override func close() { book.stop(); reads = nil }
    override func lock() { book.stop() }
    override func tick() {
        book.start(egg); book.look(at: view == .list || view == .filter ? nil : id); if let r = reads, book.accounts.allSatisfy(\.fresh) || -r.timeIntervalSinceNow > 15 { reads = nil; readNew() }
        if view != .list, view != .filter, book.at(id) == nil { words = ""; sign = nil; id = ""; go(.list); egg.note("Dieser Chat ist weg") }
        let last = now?.id == thread.list.last?.id; guard let wrote = book.take(Date()) else { return }; egg.dirty = true
        if wrote { egg.motor.buzz([0.06, 0.06]); if view == .talk, last, page >= pages.count - 1 { focus = thread.list.last?.id; page = 0; see() } }          // who reads an older one stays there
    }

    // ---- the message in pieces that fit the circle
    private enum Piece { case lines([String]), pic(String, [String]), card(ChatCard, [String]) }
    private static let px: CGFloat = 31, column: CGFloat = 290
    private func cut(_ l: [String], _ n: Int) -> [Piece] { stride(from: 0, to: l.count, by: n).map { .lines(Array(l[$0..<min(l.count, $0 + n)])) } }
    private var pages: [Piece] {
        guard let m = now else { return [] }; let l = ChatText.lines([m.info ?? "", ChatText.shown(m.text)].filter { !$0.isEmpty }.joined(separator: ". "), Self.px, 400, Self.column), n = thread.kind == .group && !m.mine ? 4 : 5
        if let p = m.pic { return l.count < 2 ? [.pic(p, l)] : [.pic(p, [])] + cut(l, n) }
        if let c = m.card { let k = ChatText.lines(ChatText.shown(c.text), 27, 400, Self.column); return (k.count < 4 ? [.card(c, k)] : [.card(c, [])] + cut(ChatText.lines(ChatText.shown(c.text), Self.px, 400, Self.column), n)) + cut(l, n) }
        return l.isEmpty ? [.lines(["(leer)"])] : cut(l, n)
    }
    private var draftPages: [[String]] { let l = ChatText.lines(words, Self.px, 400, Self.column); return stride(from: 0, to: max(1, l.count), by: 4).map { Array(l[min($0, l.count)..<min(l.count, $0 + 4)]) } }

    // ---- what can be answered
    /// Without suggestions of the other side a few words of our own, for when one cannot speak.
    static let quick = ["Ja", "Nein", "Bin unterwegs", "Ich melde mich später"]
    var offers: [ChatOffer] {
        guard !shut else { return [] }; guard let m = now, !m.mine, !sheet else { return Self.quick.map { ChatOffer(name: $0) } }
        let l = (m.offers ?? []) + ChatText.links(m.text + " " + (m.card?.text ?? "")).map { ChatOffer(kind: .link, name: $0.parts.1, link: $0.url.absoluteString) }; return thread.kind == .stranger || l.contains { $0.kind == .reply } ? l : l + Self.quick.map { ChatOffer(name: $0) }
    }
    private static let per = 4
    func take(_ o: ChatOffer) {
        switch o.kind {
        case .reply: write(o.name)
        case .link: if let k = o.link.flatMap({ ChatLink($0) }) { link = k; go(.link) } else { egg.note("Kein gültiger Link") }
        case .date: if let d = o.date, d > Date() { offer = o; go(.date) } else { egg.note("Schon vorbei") } }
    }
    private func write(_ t: String) { guard !shut else { egg.note(why); return }; words = t; sign = nil; redo = nil; go(.draft) }
    /// The green field. The only place from which something goes out.
    func confirm() {
        guard !locked else { return }
        switch view {
        case .draft:
            guard book.at(id) != nil, !shut else { egg.note("Hier geht das nicht"); return }; guard page >= draftPages.count - 1 else { page += 1; return }
            if let sign, let m = now { book.react(sign, on: m.id, id, egg) } else { guard !words.isEmpty else { return }; if sheet, !ChatSheet.able { egg.note("Geht auf diesem iPhone nicht"); return }; if book.sheet.open { return }; book.send(words, to: to, again: redo?.text == words ? redo?.id : nil, id, egg); focus = thread.list.last?.id }
            words = ""; sign = nil; redo = nil; go(.talk)
        case .link: guard let link else { return }; if link.host.hasSuffix(".example") { egg.note("Erfunden, führt nirgends hin") } else { egg.open(WebPage(egg, link.url.absoluteString)) }
        case .date: guard let o = offer, let d = o.date else { return }; egg.clock.allow(); egg.clock.list.append(Due(kind: .reminder, title: thread.name, date: d)); egg.note("Erinnert um \(clockText(d))"); go(.talk)
        default: break }
    }

    // ---- pictures
    /// On every page: whether this is played or real.
    private func mark(_ s: Canvas, _ echt: Bool) { let y: CGFloat = s.worn ? 41 : 32; s.rect(187, y, 279, y + 32, echt ? C.green : C.acc, 16); s.text(233, y + 25, echt ? "ECHT" : "DEMO", 24, C.ink, 700) }
    /// Whose chat it is, on every page of one.
    private func badge(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ v: ChatService, rim: UIColor = C.black) { s.dot(x, y, 21, rim); s.dot(x, y, 18, v.color); s.text(x, y + 8, v.sign, 22, C.white, 700) }
    private static let skins = [rgb(64, 92, 128), rgb(120, 74, 92), rgb(70, 104, 76), rgb(122, 92, 50), rgb(92, 78, 130)]
    private func face(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ f: String, _ px: CGFloat, _ of: String = "") { if f.hasPrefix("@") { s.dot(x, y, px / 2, Self.skins[of.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 997 } % Self.skins.count]); s.text(x, y + px * 0.19, String(f.dropFirst()), px * 0.52, C.white, 600) } else if f.hasPrefix("shop-") { s.pic(f, x, y, px) } else { s.emo(x, y, f, px) } }
    private func head(_ s: Canvas, _ t: String, _ c: UIColor = C.white) { mark(s, real); badge(s, 306, s.worn ? 57 : 48, thread.mark); s.text(233, 99, Self.short(t, 28, 250), 28, c, 600) }
    /// A draft says through which service it goes, also where that one only comes in over a bridge.
    private func via(_ s: Canvas) { s.text(233, 129, thread.way, 24, C.sub, 500, fit: 300) }
    /// The address behind a name; of a long one the beginning goes, not the server it belongs to.
    private static func address(_ a: String, _ px: CGFloat, _ w: CGFloat) -> String { var x = a; while x.count > 8, Canvas.width("…" + x, px, 400) > w { x.removeFirst() }; return x == a ? a : "…" + x }
    private func green(_ s: Canvas, _ t: String) { s.pill(233, 358, 292, 62, t, C.green, 29) { [self] in confirm() } }
    override func draw(_ s: Canvas) {
        if locked { s.emo(233, 170, "🔒", 80); s.text(233, 270, "Chat ist gesperrt", 36, fit: 390); s.tabs(next: false); return }
        switch view { case .list: list(s); case .filter: filter(s); case .talk: talk(s); case .answer: answer(s); case .draft: draft(s); case .react: react(s); case .link: link(s); case .date: date(s) }
    }
    /// Cut at the end, but never smaller: below 22 px nobody can read it.
    private static func short(_ t: String, _ px: CGFloat, _ w: CGFloat) -> String { var x = String(t.prefix(60)); if x == t, Canvas.width(x, px, 400) <= w { return x }; while !x.isEmpty, Canvas.width(x + "…", px, 400) > w { x.removeLast() }; return x.trimmingCharacters(in: .whitespaces) + "…" }
    private static func preview(_ t: ChatThread) -> String {
        if let w = t.typing { return "\(w) schreibt" }; guard let m = t.list.last else { return t.kind == .phone ? "Echt schreiben" : "Noch leer" }
        if m.state == .failed { return "Nicht gesendet" }; if m.text.isEmpty, let i = m.info { return t.lock == true ? "Verschlüsselt" : i }; let x = !m.text.isEmpty ? ChatText.shown(m.text) : m.pic != nil ? "Bild" : m.card?.title ?? ""; return (t.kind == .phone ? "" : m.mine ? "Du: " : "") + x
    }
    private func list(_ s: Canvas) {
        mark(s, real); let l = order, n = l.firstIndex { $0.id == thread.id } ?? 0, p = n / 3, new = l.reduce(0) { $0 + $1.unread }, where_ = only.map { ChatService.of($0).name }, bad = trouble
        if !pick.isEmpty { s.text(233, 99, "Welcher Chat?", 28, C.acc, 500) } else { s.text(233, 99, Self.short(new > 0 ? (where_.map { $0 + ", " } ?? "") + "\(new) neue" : bad ?? where_ ?? (asking ? "Chat, lädt" : "Chat"), new == 0 && bad != nil ? 24 : 28, 250), new == 0 && bad != nil ? 24 : 28, new > 0 || bad != nil ? C.acc : C.sub, 500) }
        if l.isEmpty { s.text(233, 240, "Keine Chats", 30, C.sub, 400) }
        for (i, t) in l.dropFirst(p * 3).prefix(3).enumerated() {
            let y = 160 + CGFloat(i) * 86, m = t.list.last; if t.id == thread.id { s.rect(58, y - 40, 408, y + 40, C.dark, 40) }; face(s, 101, y, t.face, 58, t.name); badge(s, 126, y + 20, t.mark, rim: t.id == thread.id ? C.dark : C.black)
            let word = Self.preview(t)
            s.text(150, y - 3, Self.short(t.name, 30, t.unread > 0 ? 200 : 240), 30, C.white, 600, .left); s.text(154, y + 26, Self.short(word, 23, 232), 23, t.kind == .phone ? C.green : t.unread > 0 ? C.white : C.sub, 400, .left)
            if t.unread > 0 { s.dot(376, y - 14, 17, C.acc); s.text(376, y - 5, "\(min(9, t.unread))", 24, C.ink, 700) }
            s.hit(CGRect(x: 40, y: y - 42, width: 386, height: 84), id: i + p * 3) { [self] in enter(t.id) }
        }
        let k = (l.count + 2) / 3; if k > 1 { for i in 0..<k { s.dot(233 + (CGFloat(i) - CGFloat(k - 1) / 2) * 20, 400, 5, i == p ? C.white : C.key) } }; s.tabs()
    }
    private var asking: Bool { book.accounts.contains { !$0.fresh } }
    /// What keeps an account from working. The others go on.
    private var trouble: String? { book.accounts.first { $0.problem != nil }.map { "\(ChatService.of($0.id).name): \($0.problem ?? "")" } }
    /// All, then one line for each service that has a chat.
    private var services: [(String?, String, Int)] {
        let marks: [ChatService] = book.threads.filter { $0.by == nil || !$0.list.isEmpty }.map(\.mark); var l: [(String?, String, Int)] = [(nil, "Alle", marks.count)]
        for v in ChatService.all + [ChatService.other] { let n = marks.filter { $0 == v }.count; if n > 0 { l.append((v.id, v.name, n)) } }; return l
    }
    private func filter(_ s: Canvas) {
        mark(s, real); s.text(233, 99, "Welche Chats?", 28, C.white, 600); let l = services, k = (l.count + Self.per - 1) / Self.per; page = min(page, k - 1)
        for (i, v) in l.dropFirst(page * Self.per).prefix(Self.per).enumerated() {
            let y = 145 + CGFloat(i) * 64; s.rect(74, y - 28, 392, y + 28, v.0 == only ? C.btn : C.dark, 28); if let x = v.0 { badge(s, 106, y, .of(x), rim: v.0 == only ? C.btn : C.dark) }
            s.text(138, y + 10, v.1, 28, C.white, 600, .left, fit: 200); s.text(362, y + 10, "\(v.2)", 26, C.sub, 500); s.hit(CGRect(x: 60, y: y - 32, width: 346, height: 64), id: i) { [self] in show(v.0) }
        }
        s.tabs(next: k > 1)
    }
    private func show(_ service: String?) { only = service; pick = []; pending = nil; asked = nil; id = ""; go(.list) }
    /// Ticks as one knows them: one for sent, two for delivered, blue ones for read.
    private func ticks(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ st: ChatMessage.State) { let n = st == .sent ? 1 : st == .delivered || st == .read ? 2 : 0; for i in 0..<n { let x = x + CGFloat(i) * 9; s.line([CGPoint(x: x, y: y - 8), CGPoint(x: x + 6, y: y - 2), CGPoint(x: x + 17, y: y - 16)], st == .read ? C.blue : C.sub, 3, round: true) } }
    /// A bridge has taken it, no more: whether the service behind it did, nobody has said yet.
    static func word(_ m: ChatMessage, real: Bool, sheet: Bool = false, bridge: Bool = false) -> String {
        let w = switch m.state { case nil: ""; case .waiting: sheet ? "wartet auf das iPhone" : "unterwegs"; case .sent: bridge ? "an Brücke übergeben" : "gesendet"; case .delivered: "zugestellt"; case .read: "gelesen"; case .failed: "nicht gesendet"; case .handed: "ans iPhone übergeben"; case .unclear: "unklar, ob gesendet" }
        return w.isEmpty || real ? w : "Demo: " + w
    }
    private func talk(_ s: Canvas) {
        let t = thread; head(s, t.unread > 0 ? "\(t.name), \(t.unread) neue" : t.name)
        guard let m = now else { s.para(ChatSheet.able ? "Hier schreibst du echte Nachrichten. Das iPhone zeigt sie dir, abschicken musst du sie dort. Antworten kommen nur aufs iPhone." : "Dieses iPhone kann keine Nachrichten senden.", 28, C.white, y: 160, margin: 44, lh: 37, until: 350); if ChatSheet.able { s.talkless("Schreiben") }; s.tabs(next: false); return }
        let all = pages; page = min(page, max(0, all.count - 1)); let x0: CGFloat = m.mine ? 76 : 66, x1 = x0 + 324, bg = m.mine ? C.btn : C.dark, sender = t.kind == .group && !m.mine
        var y0: CGFloat = 118, y1: CGFloat = 326; func bubble(_ h: CGFloat) { y0 = 222 - h / 2; y1 = 222 + h / 2; s.rect(x0, y0, x1, y1, bg, 30) }
        switch all[page] {
        case .lines(let l): bubble(CGFloat(l.count) * 39 + 24 + (sender ? 30 : 0)); var y = y0 + 42; if sender { s.text(x0 + 18, y - 7, Self.short(m.who, 24, 280), 24, C.mati, 600, .left); y += 30 }; for (i, k) in l.enumerated() { s.text(x0 + 18, y + CGFloat(i) * 39, k, Self.px, m.text.isEmpty && m.info != nil ? C.sub : C.white, 400, .left) }
        case .pic(let p, let l): bubble(l.isEmpty ? 200 : 208); let r = CGRect(x: x0 + 6, y: y0 + 6, width: 312, height: l.isEmpty ? 188 : 150); Self.picture(s, p, r, 25); for (i, k) in l.enumerated() { s.text(x0 + 18, r.maxY + 34 + CGFloat(i) * 36, k, 29, C.white, 400, .left, fit: 290) }
        case .card(let c, let l): let h = 66 + CGFloat(l.count) * 33 + (c.pic == nil ? 0 : 78); bubble(h); var y = y0 + 12; if let p = c.pic { face(s, (x0 + x1) / 2, y + 36, p, 72); y += 78 }; s.text((x0 + x1) / 2, y + 30, c.title, 32, C.white, 600, fit: 290); for (i, k) in l.enumerated() { s.text((x0 + x1) / 2, y + 65 + CGFloat(i) * 33, k, 27, C.white, 400) } }
        if let k = m.marks, !k.isEmpty { let w = CGFloat(min(4, k.count)) * 38 + 14, x = m.mine ? x0 + 22 : x1 - 22 - w; s.rect(x - 3, y1 - 17, x + w + 3, y1 + 29, C.black, 23); s.rect(x, y1 - 14, x + w, y1 + 26, C.key, 20); for (i, z) in k.prefix(4).enumerated() { s.emo(x + 26 + CGFloat(i) * 38, y1 + 6, z.sign, 30) } }
        s.mark(CGRect(x: 40, y: 110, width: 386, height: 240), 0); s.hit(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), id: 0) { [self] in if page < pages.count - 1 { page += 1 } else if m.file != nil { look(m) } else { press() } }
        let time = Calendar.current.isDateInToday(m.at) ? clockText(m.at) : dayText(m.at), st = Self.word(m, real: real, sheet: sheet, bridge: bridge), line = [all.count > 1 ? "\(page + 1)/\(all.count)" : "", time, st].filter { !$0.isEmpty }.joined(separator: "  "), w = min(300, Canvas.width(line, 23, 400)), two = [.delivered, .read].contains(m.state) || m.state == .sent && !bridge
        s.text(233 - (two ? 17 : 0), 378, line, 23, m.state == .failed || m.state == .unclear ? C.acc : C.sub, 400, fit: 300); if two, let st = m.state { ticks(s, 233 - 17 + w / 2 + 9, 378, st) }
        if let who = t.typing { let a = "\(who) schreibt", w = Canvas.width(Self.short(a, 26, 190), 26, 600); s.text(221, 412, Self.short(a, 26, 190), 26, C.acc, 600); for i in 0..<3 { s.dot(221 + min(190, w) / 2 + 12 + CGFloat(i) * 11, 407, 2.5 + 1.5 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }
        else { s.text(233, 412, shut ? thread.deny ?? "Nur ansehen" : [.failed, .unclear].contains(m.state) ? "Nochmals" : m.mine ? "Schreiben" : t.kind == .stranger ? "Ansehen" : "Antworten", 26, shut ? C.sub : C.acc, 600) }; s.tabs(next: t.list.count > 1 || all.count > 1)
    }
    /// A file of a message, in the shared viewers.
    private func look(_ m: ChatMessage) {
        guard let f = m.file, let by = thread.by else { return }; egg.open(FileApp(egg, [FileItem(f.name, f.mime, size: f.size) { [book, egg] p in guard let a = book.accounts.first(where: { $0.id == by }) else { throw ChatError.out }; return try await a.fetch(f, egg, p) }])) }
    private func answer(_ s: Canvas) {
        head(s, sheet ? to.map { "An \($0)" } ?? "Schreiben" : thread.kind == .stranger ? thread.name : "An \(thread.name)"); let l = offers, k = max(1, (l.count + Self.per - 1) / Self.per); page = min(page, k - 1)
        for (i, o) in l.dropFirst(page * Self.per).prefix(Self.per).enumerated() {
            let y = 145 + CGFloat(i) * 64, sign = o.kind == .link ? "🔗" : o.kind == .date ? "🔔" : ""; s.rect(74, y - 28, 392, y + 28, o.kind == .reply ? C.btn : C.key, 28); if !sign.isEmpty { s.emo(102, y, sign, 32) }
            s.text(sign.isEmpty ? 233 : 247, y + 10, o.name, 28, C.white, 600, fit: sign.isEmpty ? 300 : 250); s.hit(CGRect(x: 60, y: y - 32, width: 346, height: 64), id: i) { [self] in take(o) }
        }
        if l.isEmpty { s.text(233, 240, "Nichts zum Antworten", 30, C.sub, 400) }; if thread.kind == .stranger { s.para("Unbekannte Nummer. Antworte nur, wenn du sie kennst.", 26, C.sub, y: 250, margin: 60, lh: 34, until: 330) }; s.talk(400, up: false, px: 25); s.tabs(next: k > 1)
    }
    private func draft(_ s: Canvas) {
        head(s, sheet ? to.map { "An \($0)" } ?? "Echte Nachricht" : "An \(thread.name)"); via(s)
        if let sign { s.emo(233, 204, sign, 104); s.text(233, 300, Self.short("zu «\(ChatText.shown(now?.text ?? "").prefix(40))»", 24, 330), 24, C.sub, 400); green(s, "Reagieren"); s.tabs(next: false); return }
        let all = draftPages; page = min(page, all.count - 1); let l = all[page], h = CGFloat(l.count) * 38 + 20; s.rect(71, 231 - h / 2, 395, 231 + h / 2, C.btn, 28); for (i, k) in l.enumerated() { s.text(89, 231 - h / 2 + 39 + CGFloat(i) * 38, k, Self.px, C.white, 400, .left) }
        if page < all.count - 1 { s.pill(233, 358, 292, 62, "Weiterlesen", C.key, 29) { [self] in confirm() } } else { green(s, sheet ? "Im iPhone öffnen" : "Senden") }
        s.text(233, 414, page < all.count - 1 ? "\(page + 1) von \(all.count)" : thread.by != nil && thread.whom != nil ? Self.address(thread.whom!, 23, 286) : all.count > 1 ? "\(page + 1) von \(all.count)" : sheet ? "Empfänger dort wählen" : "Halten: neu sprechen", 23, C.sub, 400); s.tabs(next: all.count > 1)
    }
    static let signs = ["👍", "❤️", "😂", "😮", "😢", "🎉"]
    private func react(_ s: Canvas) {
        for (i, x) in signs.enumerated() { let a = CGFloat(i) * 60 + 30, p = at(148, a); s.sector(100, 196, a - 30, a + 30, now?.marks?.contains(ChatMark(who: "", sign: x)) == true ? C.btn : C.dark) { [self] in words = ""; sign = x; go(.draft) }; s.emo(p.x, p.y, x, 62) }
        s.rect(187, 200, 279, 234, real ? C.green : C.acc, 17); s.text(233, 226, real ? "ECHT" : "DEMO", 24, C.ink, 700); s.text(233, 266, "Reagieren", 27, C.white, 600); s.tabs(next: false)
    }
    private func link(_ s: Canvas) {
        guard let k = link else { return }; head(s, "Link von \(now?.who ?? "")"); let (sub, main) = k.parts; var y: CGFloat = 152
        s.text(233, y, "führt zu", 24, C.sub, 400); y += 46; var l = [main], px: CGFloat = 38; if Canvas.width(main, px, 700) > 360 { px = 32 }          // whole, never shortened: the end of it is what counts
        if Canvas.width(main, px, 700) > 384, let dot = main.firstIndex(of: ".") { l = Array(ChatText.lines(String(main[..<dot]), px, 700, 384).suffix(2)) + [String(main[dot...])] }
        for x in l { s.text(233, y, x, px, C.white, 700); y += px + 6 }; if !sub.isEmpty { let all = "\(sub).\(main)", one = "genauer: " + all; for x in Canvas.width(one, 22, 400) <= 384 ? [one] : Array(ChatText.lines(all, 22, 400, 384).prefix(k.warning == nil ? 2 : 1)) { s.text(233, y - 6, x, 22, C.sub, 400); y += 27 } }
        if let w = k.warning { s.para(w, 25, C.acc, 500, y: y + 4, margin: 40, lh: 30, until: 320) }
        green(s, "Öffnen"); s.tabs(next: false)
    }
    private func date(_ s: Canvas) { guard let o = offer, let d = o.date else { return }; head(s, thread.name); s.emo(233, 160, "🔔", 64); s.text(233, 236, dayText(d, short: false), 32, C.white, 500, fit: 390); s.text(233, 292, clockText(d), 48); green(s, "Eintragen"); s.tabs(next: false) }
    /// The demo's one picture, drawn; a real one would be a file.
    static func picture(_ s: Canvas, _ n: String, _ r: CGRect, _ round: CGFloat) {
        s.cg.saveGState(); s.cg.addPath(CGPath(roundedRect: r, cornerWidth: round, cornerHeight: round, transform: nil)); s.cg.clip(); defer { s.cg.restoreGState() }
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        s.fill(r, rgb(150, 200, 232)); s.dot(q(0.8, 0.2), r.height * 0.1, rgb(255, 224, 120)); s.poly([q(0, 0.62), q(0.2, 0.22), q(0.36, 0.45), q(0.55, 0.12), q(0.78, 0.48), q(0.9, 0.36), q(1, 0.5), q(1, 0.65), q(0, 0.65)], rgb(104, 128, 150)); s.poly([q(0.48, 0.25), q(0.55, 0.12), q(0.625, 0.24), q(0.57, 0.21), q(0.54, 0.27)], C.white)
        s.poly([q(0, 0.58), q(0.3, 0.5), q(0.6, 0.58), q(1, 0.52), q(1, 0.68), q(0, 0.68)], rgb(74, 128, 84)); s.fill(CGRect(x: r.minX, y: r.minY + r.height * 0.64, width: r.width, height: r.height * 0.4), rgb(46, 112, 168)); for (x, y) in [(0.1, 0.74), (0.66, 0.78), (0.24, 0.9), (0.76, 0.93)] as [(CGFloat, CGFloat)] { s.line([q(x, y), q(x + 0.14, y)], rgb(120, 176, 216), 2.5, round: true) }
        s.poly([q(0.38, 0.8), q(0.62, 0.8), q(0.57, 0.9), q(0.43, 0.9)], rgb(170, 70, 50)); s.line([q(0.5, 0.8), q(0.5, 0.5)], rgb(90, 60, 40), 3); s.poly([q(0.515, 0.52), q(0.515, 0.77), q(0.61, 0.77)], C.paper)
    }

    // ---- buttons, finger, voice
    /// Front button: opens the answer, and reads aloud where there is nothing to answer yet. It never sends.
    override func press() {
        guard !locked else { return }
        switch view {
        case .list: enter(thread.id)
        case .filter: egg.note("Tipp auf einen Dienst")
        case .talk: if shut { egg.note(why) } else if let m = now, [.failed, .unclear].contains(m.state) { to = m.to; write(m.text); redo = m } else { go(.answer) }
        case .react: egg.note("Tipp auf ein Bild")
        default: if let g = gist { egg.sound.say(g) } }
    }
    override func next() {
        switch view {
        case .list: let l = order, n = l.firstIndex { $0.id == thread.id } ?? 0; if !l.isEmpty { id = l[(n + 1) % l.count].id }
        case .filter: page = (page + 1) * Self.per < services.count ? page + 1 : 0
        case .talk: if page < pages.count - 1 { page += 1 } else { step(1) }
        case .answer: page = (page + 1) * Self.per < offers.count ? page + 1 : 0
        case .draft: page = (page + 1) % draftPages.count; default: break }
    }
    override func back() -> Bool { switch view { case .list: if only == nil, pick.isEmpty { return false }; show(nil); case .filter: go(.list); case .talk: go(.list); case .answer, .react: go(.talk); case .draft: words = ""; go(sign == nil ? .answer : .talk); sign = nil; case .link, .date: go(.answer) }; return true }
    override func swipe(_ dx: Int, _ dy: Int) { let d = dx + dy; if d < 0 { next(); return }; switch view { case .talk: if page > 0 { page -= 1 } else { step(-1) }; case .list: let l = order, n = l.firstIndex { $0.id == thread.id } ?? 0; if !l.isEmpty { id = l[(n + l.count - 1) % l.count].id }; case .answer, .draft, .filter: page = max(0, page - 1); default: break } }
    static var people: [String] { Store.get("people", Contacts.start) }
    /// Words that are no names, whatever somebody calls a room: «Schick mir …» belongs to others.
    private static let never: Set<String> = ["mir", "mich", "uns", "dir", "ihm", "ihr", "ein", "eine", "einen", "an", "der", "die", "das", "den", "dem", "bitte", "mal", "etwas", "auf", "in", "es"]
    /// By the whole name, a person also by the first one.
    private static func calls(_ t: ChatThread) -> [String] { let n = t.name, f = t.kind == .person ? n.split(separator: " ").first.map(String.init) : nil; return ([n] + (f.map { [$0] } ?? [])).filter { $0.count > 1 && !never.contains($0.lowercased()) } }
    private static func open(_ b: ChatBook) -> [ChatThread] { b.threads.filter { $0.kind != .stranger && $0.kind != .phone } }
    private static func wish(_ t: String, _ b: ChatBook) -> ChatWish? { ChatWish.of(t, people + open(b).flatMap { calls($0) }) }
    static func takes(_ t: String) -> Bool { wish(t, .shared) != nil }
    override var hints: [String] { Self.people + book.threads.prefix(60).map(\.name) }
    /// The chats that «Schreib Nora …» can mean. The demo steps back behind one's own people.
    private func goals(_ who: String, _ on: String?) -> [ChatThread] {
        let w = who.lowercased(), phone = book.threads.filter { $0.kind == .phone }; if on == "phone" || on == "sms" { return phone }
        let l = Self.open(book).filter { t in Self.calls(t).contains { $0.lowercased() == w } && (on == nil || t.service == on) }; guard on == nil, Self.people.contains(who) else { return l }; return l.filter { !$0.demo } + phone
    }
    /// When one last wrote there oneself. Not who wrote last: a stranger who calls himself «Mama» would catch the next message.
    private func wrote(_ t: ChatThread, _ who: String) -> Date? { t.kind == .phone ? t.list.last { $0.to == who }?.at : t.wrote }
    private func write(to who: String, _ text: String, _ on: String?) {
        let l = goals(who, on); guard !l.isEmpty else { egg.note(Self.short(on.map { "Kein Chat mit \(who) auf \(ChatService.of($0).name)" } ?? "Kein Chat mit \(who)", 27, 280)); return }
        let used = l.filter { wrote($0, who) != nil }.max { wrote($0, who)! < wrote($1, who)! }
        guard let t = l.count == 1 ? l[0] : used else { pick = l.map(\.id); pending = text; asked = who; only = nil; id = l[0].id; go(.list); egg.note("Welcher Chat?"); return }
        pick = []; pending = nil; asked = nil; enter(t.id); focus = thread.list.last?.id; if t.kind == .phone { to = who }; if shut { egg.note(why) } else { text.isEmpty ? go(.answer) : write(text) }
    }
    /// Reads what is new, of all services, and counts only what was read as seen.
    private func readNew() {
        var l: [(ChatThread, ChatMessage)] = []; for t in order { l += t.list.filter { !$0.mine && $0.seen != true }.map { (t, $0) } }; let part = l.prefix(8), bad = trouble.map { " " + $0 + "." } ?? ""
        let text = part.map { t, m in "\(t.kind == .group ? "\(m.who) in \(t.name)" : m.who), \(t.mark.name): \(ChatText.cap(full(m), 300))" }.joined(separator: " ")
        for (t, m) in part { book.see(m.id, t.id) }; egg.sound.say(source + (l.isEmpty ? "Keine neuen Nachrichten." : text + (l.count > part.count ? " Und \(l.count - part.count) weitere." : "")) + bad); egg.dirty = true
    }
    /// Whatever is said in a conversation becomes a draft, never a command. One's own people go the real way, also if somebody in the demo has the same name.
    override func heard(_ t: String) {
        guard !locked else { egg.note("Gesperrt"); return }; let l = t.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if view != .list, view != .filter {
            if ["vorlesen", "lies vor", "lies es vor", "lies das vor"].contains(l) { if let g = gist { egg.sound.say(g) }; return }; if view == .draft || view == .answer, ["senden", "abschicken", "absenden", "ja, senden"].contains(l) { egg.note("Zum Senden grün antippen"); return }
            write(ChatText.said(t)); return
        }
        if let m = l.wholeMatch(of: /(?:zeig|zeige|filter|filtere)(?: mir)?(?: nur)? (?:die |alle )?(?:chats (?:auf|von|aus) )?(.+?)(?: chats)?|nur (.+)/), let s = ChatWish.service(m.1 ?? m.2 ?? "") { show(s); return }; if ["alle", "alle chats", "zeig alle", "zeig alle chats"].contains(l) { show(nil); return }
        switch Self.wish(t, book) {
        case .list: id = (order.first { $0.unread > 0 } ?? thread).id
        case .read: reads = Date(); egg.note("Liest gleich vor")
        case .write(let who, let text, let on): guard !who.isEmpty else { egg.note("Wem? Tipp auf einen Chat"); return }; write(to: who, text, on)
        case nil: if let x = book.threads.first(where: { $0.name.count > 1 && l.contains($0.name.lowercased()) }) { enter(x.id) } else { egg.command(t) } }
    }

    // ---- reading aloud and the wheel
    private var source: String { book.accounts.isEmpty && (view == .list || view == .filter || thread.demo) ? "Demo. " : "" }
    private func full(_ m: ChatMessage) -> String { let l = [m.pic == nil ? "" : "Ein Bild.", m.card.map { "\($0.title). \($0.text)." } ?? "", m.info.map { $0 + "." } ?? "", ChatText.shown(m.text, aloud: true)].filter { !$0.isEmpty }; return TenorFeed.spoken(l.isEmpty ? "Leere Nachricht" : l.joined(separator: " ")) }
    /// Always its own words: a summary by an AI would carry other people's messages there without being asked.
    override var gist: String? {
        if locked { return "Chat ist gesperrt." }
        switch view {
        case .list: let l = order.filter { $0.unread > 0 }; return source + (l.isEmpty ? "Keine neuen Nachrichten." : "Neue Nachrichten: " + l.map { "\($0.unread) von \($0.name) auf \($0.mark.name)" }.joined(separator: ", ") + ".") + (trouble.map { " " + $0 + "." } ?? "")
        case .filter: return source + "Dienste: " + services.map { "\($0.1), \($0.2)" }.joined(separator: "; ") + "."
        case .talk: guard let m = now else { return "Hier schreibst du echte Nachrichten über das iPhone. Vorne drücken zum Schreiben." }; let st = Self.word(m, real: real, sheet: sheet, bridge: bridge).replacingOccurrences(of: "Demo: ", with: ""); return source + (m.mine ? "Du hast geschrieben: \(full(m))\(st.isEmpty ? "" : " Stand: \(st).")" : "\(m.who) schreibt\(thread.by == nil ? "" : " auf \(thread.mark.name)"): \(full(m))") + (m.marks.map { l in l.isEmpty ? "" : " Reaktionen: \(l.count)." } ?? "")
        case .answer: return source + (offers.isEmpty ? "" : "Zur Auswahl: " + offers.map { $0.kind == .link ? "Link zu \($0.link.flatMap { ChatLink($0) }?.host ?? "")" : $0.name }.joined(separator: ", ") + ". ") + "Oder halten und sprechen."
        case .draft: return source + (sign != nil ? "Reaktion an \(thread.name). Grün antippen schickt sie." : "Entwurf\(sheet ? to.map { " an \($0)" } ?? "" : " an \(thread.name)"), \(thread.way)\(thread.by == nil ? "" : thread.whom.map { ", Adresse \($0)" } ?? ""): \(TenorFeed.spoken(words)). Noch nicht gesendet. Grün antippen \(sheet ? "öffnet ihn im iPhone. Dort wählst du, an wen er geht" : "sendet").")
        case .react: return source + "Wähl eine Reaktion."
        case .link: return source + "Der Link führt zu \(link?.host ?? ""). \(link?.warning ?? "") Grün antippen öffnet ihn."
        case .date: return source + "Erinnerung \(offer?.date.map { "\(dayText($0, short: false)) um \(clockText($0))" } ?? ""). Grün antippen trägt sie ein." }
    }
    override func more(_ i: Int?) -> More {
        let title = real ? "ECHT" : "DEMO", read = Act("🔊", "Vorlesen") { [self] in if let g = gist { egg.sound.say(g) } }; guard !locked else { return More(common: false) }
        if view == .list || view == .filter { return More(title: title, acts: [read, Act("🔎", "Filter") { [self] in go(.filter) }, Act("📣", "Neue lesen") { [self] in reads = Date() }] + (book.accounts.isEmpty ? [Act("🔄", "Demo neu") { [self] in book.again(); show(nil) }] : []) + [Act("🏠", "Start") { [egg] in egg.home() }], common: false) }
        guard view == .talk, let m = now else { return More(title: title, acts: [read], common: false) }; var l = (m.file == nil ? [] : [Act("📎", "Öffnen") { [self] in look(m) }]) + [read]
        if !m.mine { if book.carrier(thread)?.can.contains(.marks) == true, thread.kind != .stranger, !shut, thread.by == nil || m.remote != nil { l.append(Act("👍", "Reagieren") { [self] in go(.react) }) }; if egg.hasAI, !sealed, !m.text.isEmpty || m.card != nil { l.append(Act("💬", "Erklären") { [egg] in egg.open(Answer(egg, "Erklär mir diese Nachricht kurz.", about: ChatText.foreign(m))) }) } }
        l.append(Act("🗑️", "Löschen") { [self] in let j = index; book.drop(m.id, id); focus = thread.list.isEmpty ? nil : thread.list[min(j, thread.list.count - 1)].id; page = 0; egg.note("Nur hier gelöscht") }); return More(title: title, acts: l, common: false)
    }

    /// For the study list and the pictures: a book of its own, which is not kept.
    static func sample(_ e: Egg) -> Messenger { let m = Messenger(e, ChatBook(keeps: false)); m.enter("nora"); m.step(1); return m }
}

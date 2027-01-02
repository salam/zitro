import UIKit
import MessageUI

// ---------------------------------------------------------------- what a chat is made of
/// One message; `who` is empty for one's own. Everything optional is rare or may come later.
struct ChatMessage: Codable, Equatable, Identifiable {
    /// `handed`: given to the iPhone's own Messages, which tells nothing more. `unclear`: the app ended while it was on its way.
    enum State: String, Codable { case waiting, sent, delivered, read, failed, handed, unclear }
    var id = UUID(), who = "", text = "", at = Date()
    var state: State?, seen: Bool?, pic: String?, card: ChatCard?, offers: [ChatOffer]?, marks: [ChatMark]?, to: String?
    /// Of real services: its name there, the address of who wrote it, and what stands instead of words that cannot be shown.
    var remote: String?, from: String?, info: String?
    /// Something one can open. It is fetched only then, and never kept.
    var file: ChatFile?
    /// When it has to vanish, as the one who wrote it or the chat decided.
    var until: Date?
    var mine: Bool { who.isEmpty }
}
/// Where a service has a file, in its own words, and what the sender says about it.
struct ChatFile: Codable, Equatable { var key: String, name: String, mime: String, size: Int
    /// What stands in the bubble. A long name loses its middle, so that the message itself keeps its place; the end says what it is.
    static func line(_ what: String, _ name: String) -> String { "\(what)\(name.isEmpty ? "" : " " + (name.count > 26 ? "\(name.prefix(14))…\(name.suffix(9))" : name)), antippen zum Öffnen" }
}
/// A reaction; `who` is empty for one's own. `from` and `remote` as in a message.
struct ChatMark: Codable, Equatable { var who: String, sign: String, from: String? = nil, remote: String? = nil }
struct ChatCard: Codable, Equatable { var title: String, text: String, pic: String? = nil }
/// A suggested answer or the button of a card. It does nothing by itself: a reply becomes a draft, a link is shown before it opens.
struct ChatOffer: Codable, Equatable { enum Kind: String, Codable { case reply, link, date }; var kind: Kind = .reply; var name: String; var link: String? = nil; var date: Date? = nil }
struct ChatThread: Codable, Identifiable {
    enum Kind: String, Codable { case person, group, firm, stranger, phone }
    let id: String; var name: String, face: String, kind: Kind, list: [ChatMessage], typing: String? = nil
    /// `service`: whose mark it bears. `by`: the account it came through, empty for the demo and the iPhone. `room`: its address there. `whom`: the address of
    /// the other side, which nobody can choose as freely as a name. `lock`: encrypted, so nothing may be written here. `wrote`: when one last wrote oneself. `deny`: why one cannot write here although it can be read.
    var service: String? = nil, by: String? = nil, room: String? = nil, whom: String? = nil, lock: Bool? = nil, wrote: Date? = nil, deny: String? = nil
    var demo: Bool { by == nil && kind != .phone }
    var mark: ChatService { .of(kind == .phone ? "phone" : service) }
    /// What the draft names: also when another service only comes in over a bridge.
    var way: String { kind == .phone ? "iPhone" : (by ?? (ChatService.direct.contains(service ?? "") ? service : "matrix")) == service ? mark.name : "\(mark.name) über Matrix" }
    var unread: Int { list.filter { !$0.mine && $0.seen != true }.count }
}

// ---------------------------------------------------------------- the ways a message can take
/// What a way can do. The screens show a tick, a reaction or a typing sign only if its carrier reported one.
struct ChatAbility: OptionSet { let rawValue: Int; static let ticks = ChatAbility(rawValue: 1), marks = ChatAbility(rawValue: 2), answers = ChatAbility(rawValue: 4) }
enum ChatOut { case message(ChatMessage), mark(String, on: UUID) }
enum ChatEvent: Codable { case state(UUID, ChatMessage.State), typing(String?), incoming(ChatMessage), mark(UUID, ChatMark) }
enum ChatError: LocalizedError { case cancelled, failed, unable, unclear, secret, barred, large, out, busy, bad(String)
    var errorDescription: String? { switch self { case .cancelled, .failed: "Nicht gesendet"; case .unable: "Dieses iPhone kann keine Nachrichten senden"; case .unclear: "Unklar, ob gesendet"; case .secret: "Verschlüsselt, gestoppt"; case .barred: "Gesperrt"
        case .large: "Zu viel für das Ei"; case .out: "Abgemeldet"; case .busy: "Dienst will eine Pause"; case .bad(let t): t } } }

/// The demo people, the iPhone's own sheet, later the modem of the egg (SMS).
@MainActor protocol ChatCarrier: AnyObject {
    var can: ChatAbility { get }
    /// Returns when the carrier has taken it, with the state that is certain then; throws if it has not.
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State
}

/// Invented people with a few fixed answers. Nothing leaves the phone; only the delay of the egg's network is played.
@MainActor final class ChatDemo: ChatCarrier {
    struct Due: Codable { var at: Date, thread: String, event: ChatEvent }
    var due: [Due] = []
    let can: ChatAbility = [.ticks, .marks, .answers]
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State {
        switch o {
        case .mark: try await egg.net.server(up: 300, down: 150, think: 0.1)
        case .message(let m): try await egg.net.server(up: 400 + m.text.utf8.count, down: 150, think: 0.1); due += Self.plan(m, in: t, Date()) }
        return .sent
    }
    /// What happened up to now: thread and event.
    func news(_ now: Date) -> [(Date, String, ChatEvent)] { guard due.contains(where: { $0.at <= now }) else { return [] }; let l = due.filter { $0.at <= now }.sorted { $0.at < $1.at }; due.removeAll { $0.at <= now }; return l.map { ($0.at, $0.thread, $0.event) } }
    /// What follows a message: delivered, read, typing, an answer. A stranger's number stays silent, with one tick.
    static func plan(_ m: ChatMessage, in t: ChatThread, _ now: Date) -> [Due] {
        guard t.kind != .stranger, t.kind != .phone else { return [] }; let who = t.kind == .group ? "Beat" : t.name
        func d(_ s: Double, _ e: ChatEvent) -> Due { Due(at: now.addingTimeInterval(s), thread: t.id, event: e) }
        let (say, offers, mark) = answer(m.text, t); var l = [d(0.7, .state(m.id, .delivered)), d(1.9, .state(m.id, .read))]
        if let mark { l.append(d(2.3, .mark(m.id, ChatMark(who: who, sign: mark)))) }
        return l + [d(2.8, .typing(who)), d(5.5, .typing(nil)), d(5.5, .incoming(ChatMessage(who: who, text: say, at: now.addingTimeInterval(5.5), offers: offers.isEmpty ? nil : offers.map { ChatOffer(name: $0) })))]
    }
    private static func answer(_ text: String, _ t: ChatThread) -> (String, [String], String?) {
        let w = Words.list(text); func has(_ l: String...) -> Bool { l.contains { w.contains($0) } }
        switch t.id {
        case "nora":
            if has("nein", "leider", "nicht", "abgesagt") { return ("Schade. Dann ein andermal!", [], nil) }
            if has("wann", "uhr", "zeit") { return ("Um 10 Uhr beim Steg. Geht das?", ["Ja, das geht", "Lieber um 11 Uhr"], nil) }
            if has("ja", "gern", "gerne", "dabei", "super") { return ("Super! Nimm etwas Warmes mit, auf dem See zieht es.", ["Mach ich"], "👍") }
        case "cafe":
            if has("bestätigen", "ja") { return ("Danke, dein Tisch ist bestätigt. Bis Samstag!", [], nil) }
            if has("absagen", "nein") { return ("Schade. Der Tisch ist abgesagt.", [], nil) }
        case "ausflug": if has("ja", "gern", "dabei", "ich") { return ("Notiert. Damit sind wir zu dritt.", [], "👍") }
        default: break }
        return t.list.filter(\.mine).count % 2 == 0 ? ("Ich bin erfunden und verstehe nur ein paar Wörter.", ["Ja, gern", "Leider nein"], nil) : ("Alles klar, danke!", [], "👍")
    }
}

/// The only way an app in Switzerland has today: Apple's own message sheet, filled in by the egg, sent by the person. Afterwards the app knows one of
/// three things: handed over, cancelled, failed. Not to whom it went, whether the text was changed, whether it became iMessage, RCS or SMS,
/// whether it arrived, and no answer.
@MainActor final class ChatSheet: NSObject, ChatCarrier, @preconcurrency MFMessageComposeViewControllerDelegate {
    let can: ChatAbility = []
    /// For the tests: stands in for Apple's sheet.
    static var show: ((String) async -> MessageComposeResult)?
    static var able: Bool { show != nil || !Egg.testing && MFMessageComposeViewController.canSendText() }
    private var wait: CheckedContinuation<MessageComposeResult, Never>?
    private(set) var open = false                   // the egg stays awake behind it
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State {
        guard case .message(let m) = o, Self.able, !open else { throw ChatError.unable }; open = true; defer { open = false }
        switch await ask(m.text) { case .sent: return .handed; case .cancelled: throw ChatError.cancelled; default: throw ChatError.failed }
    }
    /// The recipient stays empty: the egg knows its people only by name, and the sheet has its own search.
    private func ask(_ text: String) async -> MessageComposeResult {
        if let f = Self.show { return await f(text) }
        var top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.rootViewController; while let p = top?.presentedViewController { top = p }; guard let top else { return .failed }
        let v = MFMessageComposeViewController(); v.messageComposeDelegate = self; v.body = text; v.isModalInPresentation = true          // only its own buttons close it, and both of them report
        return await withCheckedContinuation { wait = $0; top.present(v, animated: true) }
    }
    func messageComposeViewController(_ v: MFMessageComposeViewController, didFinishWith r: MessageComposeResult) { v.dismiss(animated: true); wait?.resume(returning: r); wait = nil }
}

// ---------------------------------------------------------------- all chats
/// Kept encrypted on the phone (`Vault`). One book for all open programs; the examples of the study have their own, which is not kept.
/// Invented and real chats never stand side by side: with the first account the demo goes, with the last one it comes back.
@MainActor final class ChatBook {
    /// `past`: from where each account goes on, in the same file as its messages, so that one is never ahead of the other.
    private struct Kept: Codable { var threads: [ChatThread], due: [ChatDemo.Due]?, past: [String: Data]? }
    static let file = "chat.json", phone = "phone", days = 30.0, most = 60, chats = 200
    private static var one: ChatBook?
    static var shared: ChatBook { if let one { return one }; let b = ChatBook(keeps: true); one = b; return b }
    static func reset() { one?.accounts.forEach { $0.stop() }; one = nil; try? FileManager.default.removeItem(at: Vault.url(file)) }
    var threads: [ChatThread], past: [String: Data] = [:]; let demo = ChatDemo(), sheet = ChatSheet(); private let keeps: Bool
    private(set) var accounts: [ChatAccount] = []
    /// Something came from an account since `take` was last asked; true: somebody wrote.
    private var news: Bool?, swept = Date.distantPast
    init(keeps: Bool) {
        self.keeps = keeps
        if keeps, let k = Vault.get(Self.file, nil as Kept?), !k.threads.isEmpty { threads = k.threads; demo.due = k.due ?? []; past = k.past ?? [:] } else { threads = Self.people(Date()) }
        if keeps { accounts = ChatAccounts.saved() }; arrange(); trim()
        let fresh = Self.people(Date())
        for i in threads.indices {
            threads[i].typing = nil; if threads[i].demo, threads[i].service == nil { threads[i].service = fresh.first { $0.id == threads[i].id }?.service }
            for j in threads[i].list.indices where threads[i].list[j].state == .waiting { threads[i].list[j].state = .unclear }
        }
    }
    func save() { if keeps { Vault.set(Self.file, Kept(threads: threads, due: demo.due, past: past)) } }
    /// No account, no real chat; an account, no invented one.
    private func arrange() {
        let ids = Set(accounts.map(\.id)); threads.removeAll { t in t.by.map { !ids.contains($0) } ?? false }; past = past.filter { ids.contains($0.key) }; let all = Self.people(Date())
        if !accounts.isEmpty { threads.removeAll(where: \.demo); demo.due = [] } else if !threads.contains(where: \.demo) { threads = all.filter(\.demo) + threads }
        if !threads.contains(where: { $0.kind == .phone }) { threads += all.filter { $0.kind == .phone } }
    }
    /// Messages of real services are kept for a limited time and number.
    private func trim() {
        let old = Date().addingTimeInterval(-Self.days * 86400); for i in threads.indices { if threads[i].by != nil { threads[i].list.removeAll { $0.at < old || $0.until.map { $0 <= Date() } == true } }; if threads[i].list.count > Self.most { threads[i].list = Array(threads[i].list.suffix(Self.most)) } }
        func last(_ t: ChatThread) -> Date { t.list.last?.at ?? .distantPast }
        let real = threads.filter { $0.by != nil }.sorted { last($0) > last($1) }; if real.count > Self.chats { let out = Set(real.dropFirst(Self.chats).map(\.id)); threads.removeAll { out.contains($0.id) } }
    }
    func add(_ a: ChatAccount) { guard !accounts.contains(where: { $0.id == a.id }) else { return }; accounts.append(a); arrange(); news = news ?? false; save() }
    /// Takes the account and everything that came through it away, before anything is asked of its server.
    func remove(_ id: String) { accounts.removeAll { $0.id == id }; arrange(); news = news ?? false; save() }
    /// All accounts listen on their own: what stops one leaves the others alone.
    func start(_ egg: Egg) { guard ChatWeb.open(egg) else { stop(); return }; for a in accounts { a.start(self, egg) } }
    func stop() { for a in accounts { a.stop() } }
    /// Which chat is open, for the services that fetch its messages only then.
    func look(at id: String?) { let t = id.flatMap { at($0) }.map { threads[$0] }; for a in accounts { a.look(at: t?.by == a.id ? t?.room : nil) } }
    /// One step of an account: its messages and the place from where it goes on, in one write.
    func merge(_ id: String, _ f: () -> (Bool, Data?)) { guard accounts.contains(where: { $0.id == id }) else { return }; let (wrote, state) = f(); past[id] = state; trim(); news = wrote || news == true; save() }

    func carrier(_ t: ChatThread) -> ChatCarrier? { if t.kind == .phone { return sheet }; if t.by == nil { return demo }; return accounts.first { $0.id == t.by } }
    /// Chats can go at any time (signed out, left): whoever holds an id has to ask again.
    func at(_ id: String) -> Int? { threads.firstIndex { $0.id == id } }
    func put(_ m: ChatMessage, _ id: String) { guard let i = at(id) else { return }; if let j = threads[i].list.firstIndex(where: { $0.id == m.id }) { threads[i].list[j] = m } else { threads[i].list.append(m) }; save() }
    /// Goes on when the program is left: what became of it stands in the conversation. Whoever calls this has asked the person.
    /// `again`: the message that is tried once more; it keeps its number, by which a service knows that it is the same one.
    func send(_ text: String, to: String? = nil, again: UUID? = nil, _ id: String, _ egg: Egg) {
        guard let i = at(id), threads[i].lock != true, threads[i].deny == nil, let c = carrier(threads[i]) else { egg.note("Nicht gesendet"); return }; let t = threads[i]; var m = ChatMessage(text: text, state: .waiting, to: to)
        if let again { m.id = again; threads[i].list.removeAll { $0.id == again } }; threads[i].wrote = m.at; put(m, id)
        Task { do { m.state = try await c.send(.message(m), in: t, egg) } catch { if case ChatError.unclear = error { m.state = .unclear } else { m.state = .failed }; if at(id) != nil { egg.note((error as? LocalizedError)?.errorDescription ?? "Nicht gesendet") } }; settle(m, id); egg.dirty = true }
    }
    /// A tick that came first is not taken back by the slower «sent».
    private func settle(_ m: ChatMessage, _ id: String) { guard let i = at(id), let j = threads[i].list.firstIndex(where: { $0.id == m.id }), threads[i].list[j].state == .waiting else { return }; threads[i].list[j].state = m.state; save() }
    func name(_ m: UUID, _ remote: String, _ id: String) { guard let i = at(id), let j = threads[i].list.firstIndex(where: { $0.id == m }) else { return }; threads[i].list[j].remote = remote }
    func react(_ sign: String, on m: UUID, _ id: String, _ egg: Egg) {
        guard let i = at(id), threads[i].lock != true, let c = carrier(threads[i]), c.can.contains(.marks) else { return }; let t = threads[i]
        if !t.demo, t.list.first(where: { $0.id == m })?.marks?.contains(where: { $0.who.isEmpty && $0.sign == sign }) == true { egg.note("Schon gesendet"); return }
        Task { do { _ = try await c.send(.mark(sign, on: m), in: t, egg); if let i = at(id) { mark(m, ChatMark(who: "", sign: sign), i) } } catch { egg.note((error as? LocalizedError)?.errorDescription ?? "Nicht gesendet") }; egg.dirty = true }
    }
    func see(_ m: UUID, _ id: String) { guard let i = at(id), let j = threads[i].list.firstIndex(where: { $0.id == m }), !threads[i].list[j].mine, threads[i].list[j].seen != true else { return }; threads[i].list[j].seen = true; save() }
    var unread: Int { threads.reduce(0) { $0 + $1.unread } }
    func drop(_ m: UUID, _ id: String) { guard let i = at(id) else { return }; threads[i].list.removeAll { $0.id == m }; save() }
    /// True if somebody wrote, nil if nothing happened.
    func take(_ now: Date) -> Bool? {
        if now.timeIntervalSince(swept) > 1 { swept = now; if threads.contains(where: { $0.by != nil && $0.list.contains { $0.until.map { $0 <= now } == true } }) { trim(); news = news ?? false; save() } }
        var wrote = news; news = nil; let l = demo.news(now); guard !l.isEmpty else { return wrote }; wrote = wrote ?? false
        for (_, id, e) in l { guard let i = at(id) else { continue }
            switch e {
            case .incoming(var m): m = ChatText.clean(m); m.seen = nil; threads[i].list.append(m); threads[i].typing = nil; wrote = true
            case .typing(let w): threads[i].typing = w
            case .state(let m, let s): if let j = threads[i].list.firstIndex(where: { $0.id == m }) { threads[i].list[j].state = s }
            case .mark(let m, let k): mark(m, k, i) } }
        save(); return wrote
    }
    /// In the demo one reaction per person, and the same one again takes it back. Real ones are counted as their service sends them.
    func mark(_ m: UUID, _ k: ChatMark, _ i: Int) {
        guard let j = threads[i].list.firstIndex(where: { $0.id == m }) else { return }; let old = threads[i].list[j].marks ?? []; defer { save() }
        if threads[i].demo { threads[i].list[j].marks = old.filter { $0.who != k.who } + (old.contains(k) ? [] : [k]); return }
        func same(_ o: ChatMark) -> Bool { o.sign == k.sign && (k.who.isEmpty ? o.who.isEmpty : o.from == k.from) }
        threads[i].list[j].marks = Array((old.filter { !same($0) } + [ChatMark(who: k.who, sign: k.sign, from: k.from, remote: k.remote ?? old.first(where: same)?.remote)]).suffix(30))
    }
    /// Starts the demo anew; what was handed to the iPhone stays in the list, and real chats are not touched.
    func again() { guard accounts.isEmpty else { return }; demo.due = []; threads.removeAll(where: \.demo); arrange(); save() }

    /// Everybody here is invented; the addresses end in `.example`, which never leads anywhere.
    static func people(_ now: Date) -> [ChatThread] {
        func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
        let sat = Calendar.current.nextDate(after: now.addingTimeInterval(86400), matching: DateComponents(hour: 18, minute: 0, weekday: 7), matchingPolicy: .nextTime) ?? now.addingTimeInterval(4 * 86400)
        return [
            ChatThread(id: "nora", name: "Nora", face: "shop-guest-woman-12", kind: .person, list: [
                ChatMessage(text: "Was machst du am Wochenende?", at: ago(48), state: .read, marks: [ChatMark(who: "Nora", sign: "😂")]),
                ChatMessage(who: "Nora", text: "Da fahren wir hin!", at: ago(14), pic: "lake"),
                ChatMessage(who: "Nora", text: "Kommst du am Samstag mit auf den See? Wir haben noch einen Platz im Boot.", at: ago(12), offers: [ChatOffer(name: "Ja, gern"), ChatOffer(name: "Leider nein"), ChatOffer(name: "Wann genau?")])], service: "matrix"),
            ChatThread(id: "cafe", name: "Café Muster", face: "shop-coffee", kind: .firm, list: [
                ChatMessage(who: "Café Muster", text: "", at: ago(95), card: ChatCard(title: "Dein Tisch", text: "Samstag um 19 Uhr, zwei Personen", pic: "shop-cupcake"), offers: [ChatOffer(name: "Bestätigen"), ChatOffer(name: "Absagen"), ChatOffer(kind: .link, name: "Speisekarte", link: "https://www.cafe-muster.example/karte"), ChatOffer(kind: .date, name: "Erinnern um 18 Uhr", date: sat)])], service: "rcs"),
            ChatThread(id: "ausflug", name: "Ausflug", face: "⛰️", kind: .group, list: [
                ChatMessage(who: "Beat", text: "Ich habe die Hütte angefragt. Es hat sechs Betten und einen Holzofen, Wasser gibt es am Brunnen vor dem Haus. Wir müssten bis Ende Monat Bescheid geben, sonst geht sie an andere. Wer ist dabei?", at: ago(190), seen: true, offers: [ChatOffer(name: "Ich bin dabei"), ChatOffer(name: "Ich weiss es noch nicht")]),
                ChatMessage(who: "Nora", text: "Ich!", at: ago(185), seen: true, marks: [ChatMark(who: "Beat", sign: "👍")])], service: "whatsapp"),
            ChatThread(id: "fremd", name: "Unbekannt", face: "❔", kind: .stranger, list: [
                ChatMessage(who: "Unbekannt", text: "Ihr Paket wartet. Bitte Gebühr zahlen: https://paketpost.example@gratis-geschenk.example/zahlen", at: ago(1500))], service: "sms"),
            ChatThread(id: phone, name: "Übers iPhone", face: "📱", kind: .phone, list: []),
        ]
    }
}

// ---------------------------------------------------------------- foreign text
/// Where an address really leads, whatever the text around it says.
struct ChatLink: Equatable {
    let url: URL, host: String
    /// Web addresses only; anything else is not a link here.
    init?(_ s: String) { guard let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), let h = u.host?.lowercased(), !h.isEmpty else { return nil }; url = u; host = h }
    /// The part that says whose address it is, and what stands before it.
    var parts: (String, String) {
        let l = host.split(separator: ".").map(String.init), n = Self.double.contains(l.suffix(2).joined(separator: ".")) ? 3 : 2; guard l.count > n, !number else { return ("", host) }
        return (l.dropLast(n).joined(separator: "."), l.suffix(n).joined(separator: "."))
    }
    /// Endings of two parts. Others exist; then too little is shown as the owner, and the whole address still stands there.
    private static let double: Set<String> = ["co.uk", "org.uk", "ac.uk", "gov.uk", "com.au", "net.au", "co.nz", "co.jp", "co.in", "co.za", "com.br", "com.tr", "com.mx", "com.cn", "co.at", "or.at", "co.il", "co.kr"]
    private var number: Bool { host.contains(":") || host.allSatisfy { $0.isNumber || $0 == "." } }
    var warning: String? {
        if url.user != nil { return "Der Text täuscht eine andere Adresse vor." }; if host.contains("xn--") { return "In der Adresse stehen fremde Zeichen." }
        if number { return "Die Adresse hat keinen Namen." }; return url.scheme?.lowercased() == "http" ? "Die Verbindung ist nicht verschlüsselt." : nil
    }
}
enum ChatText {
    /// Without signs that one cannot see but that turn or hide the text around them.
    /// Nor with piles of accents, which would run over the lines above and below.
    static func clean(_ t: String) -> String {
        var v = String.UnicodeScalarView(), pile = 0
        for c in t.unicodeScalars { let k = c.properties.generalCategory; if k == .format, c.value != 0x200D { continue }; pile = k == .nonspacingMark || k == .enclosingMark ? pile + 1 : 0; if pile < 4 { v.append([.control, .lineSeparator, .paragraphSeparator].contains(k) ? " " : c) } }
        return String(v)
    }
    /// Counted in the smallest parts: one letter can carry any number of them.
    static func cap(_ t: String, _ n: Int) -> String { let u = t.unicodeScalars; return u.count <= n ? t : String(String.UnicodeScalarView(u.prefix(n))) + "…" }
    /// A name that somebody gave themselves; nothing if one would not see it. An empty name means oneself here, so it must never come from outside.
    static func name(_ x: Any?) -> String? {
        guard let s = x as? String else { return nil }; let t = clean(cap(s, 60)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.unicodeScalars.contains { !$0.properties.isDefaultIgnorableCodePoint && !$0.properties.isWhitespace && $0.value != 0x2800 && ![.nonspacingMark, .control].contains($0.properties.generalCategory) } ? t : nil
    }
    static func clean(_ m: ChatMessage) -> ChatMessage { var m = m; m.who = clean(m.who); m.text = clean(m.text); m.card = m.card.map { ChatCard(title: clean($0.title), text: clean($0.text), pic: $0.pic) }; m.offers = m.offers.map { l in l.prefix(11).map { var o = $0; o.name = clean(o.name); return o } }; return m }
    private static func found(_ t: String) -> [(Range<String.Index>, ChatLink)] {
        var l: [(Range<String.Index>, ChatLink)] = [], from = t.startIndex
        while let r = t.range(of: #"(?i)\b(https?://|www\.)[^\s<>«»"]+"#, options: .regularExpression, range: from..<t.endIndex) {
            var s = String(t[r]); while let c = s.last, ".,;:!?)".contains(c) { s.removeLast() }; from = r.upperBound
            if let k = ChatLink(s.lowercased().hasPrefix("www.") ? "https://" + s : s) { l.append((r.lowerBound..<t.index(r.lowerBound, offsetBy: s.count), k)) } }
        return l
    }
    static func links(_ t: String) -> [ChatLink] { found(t).map(\.1) }
    /// As shown and read aloud: an address is replaced by where it really leads.
    static func shown(_ t: String, aloud: Bool = false) -> String { var t = t; for (r, k) in found(t).reversed() { t.replaceSubrange(r, with: aloud ? "Link zu \(k.host)" : "[\(k.host)]") }; return t }
    /// Lines of one width; a word that is too long is cut into pieces instead of being lost.
    static func lines(_ t: String, _ px: CGFloat, _ w: CGFloat, _ column: CGFloat) -> [String] {
        var out: [String] = [], cur = ""
        for word in t.split(whereSeparator: \.isWhitespace).map(String.init) {
            var x = word; let n = cur.isEmpty ? x : cur + " " + x; if Canvas.width(n, px, w) <= column { cur = n; continue }; if !cur.isEmpty { out.append(cur) }
            while Canvas.width(x, px, w) > column { var k = x.count; while k > 1, Canvas.width(String(x.prefix(k)), px, w) > column { k -= 1 }; out.append(String(x.prefix(k))); x = String(x.dropFirst(k)) }; cur = x
        }
        return cur.isEmpty ? out : out + [cur]
    }
    /// «dass ich später komme» becomes «Ich komme später»; what it cannot turn stays as it was said. The person reads it before it goes anywhere.
    static func said(_ t: String) -> String {
        var b = t.trimmingCharacters(in: CharacterSet(charactersIn: " ,:.")); func big(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
        guard b.lowercased().hasPrefix("dass ") else { return big(b) }; b = String(b.dropFirst(5)); var w = b.split(separator: " ").map(String.init)
        guard w.count > 2, ["ich", "wir"].contains(w[0].lowercased()), !b.contains(","), let v = w.popLast() else { return big("dass " + b) }
        for p in ["vorbei", "zurück", "heim", "mit", "auf", "aus", "ein", "los", "weg", "vor", "ab", "an"] where v.lowercased().hasPrefix(p) && v.count > p.count + 3 && !v.lowercased().hasPrefix("antwort") { return big(([w[0], String(v.dropFirst(p.count))] + w.dropFirst() + [p]).joined(separator: " ")) }
        return big(([w[0], v] + w.dropFirst()).joined(separator: " "))
    }
    /// What goes to an AI, and only when asked for. Short enough that the talk so far, which is cut, keeps the closing mark of `Egg.foreign`.
    @MainActor static func foreign(_ m: ChatMessage) -> String {
        Egg.foreign("Nachricht von \(m.who.prefix(40)): " + shown([m.text, m.card.map { "\($0.title). \($0.text)" } ?? ""].filter { !$0.isEmpty }.joined(separator: " ")).prefix(1000))
    }
}

/// What was said to the egg about messages. Narrow on purpose: «Nachrichten» are the news, and mails have their own program.
enum ChatWish: Equatable {
    /// `on`: the service that was named.
    case list, read, write(to: String, text: String, on: String?)
    /// «auf Matrix», «über WhatsApp», «per SMS». Spoken names come written in several ways.
    private static let spoken = ["matrix": "matrix|metrix", "xmpp": "xmpp|jabber", "whatsapp": "whats ?app", "telegram": "telegram|telegramm", "signal": "signal", "sms": "sms", "phone": "iphone|imessage|i message", "facebook": "messenger|facebook", "gmessages": "google messages"]
    static func service(_ s: some StringProtocol) -> String? { let l = s.lowercased(); return ChatService.all.first { k in l.range(of: "^(?:\(spoken[k.id] ?? NSRegularExpression.escapedPattern(for: k.name.lowercased())))$", options: .regularExpression) != nil }?.id }
    private static let way = "(?:auf|über|via|per|mit|in|übers)\\s+(" + ChatService.all.map { spoken[$0.id] ?? NSRegularExpression.escapedPattern(for: $0.name) }.joined(separator: "|") + ")(?![\\p{L}])"
    static func of(_ text: String, _ names: [String]) -> ChatWish? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines), l = t.lowercased()
        if l.firstMatch(of: /^(hat mir jemand|wer hat mir) (etwas |was )?geschrieben/) != nil { return .list }
        if l.firstMatch(of: /^(bitte )?(lies|lese) (mir )?(bitte )?(die |meine )?(neuen|ungelesenen|neue) (nachrichten|chats|mitteilungen)( bitte)?( vor)?( bitte)?[.!]?$/) != nil { return .read }
        if l.firstMatch(of: /^(bitte )?(schreib|schreibe|schick|schicke|neue) (eine |ne )?(neue )?(nachricht|sms)[.!]?$/) != nil { return .write(to: "", text: "", on: nil) }
        let all = names.sorted { $0.count > $1.count }.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|"); guard !all.isEmpty else { return nil }
        let form = #"(?i)^(?:bitte )?(?:(?:schreib|schreibe|schick|schicke|sende|antworte)\s+(?:"# + way + #"\s+)?(?:(?:eine\s+|ne\s+)?(?:nachricht|sms)\s+)?|(?:neue\s+)?(?:nachricht|sms)\s+(?=an\s))(?:an\s+|der\s+|dem\s+)*("# + all + #")(?![\p{L}])(?:\s+"# + way + #")?[\s,:]*(?:(?:eine\s+|ne\s+)?(?:nachricht|sms)(?![\p{L}])(?:\s+"# + way + #")?[\s,:]*)?(.*)$"#          // a comma before «über Signal» makes it part of the message
        guard let r = try? NSRegularExpression(pattern: form, options: [.dotMatchesLineSeparators]), let m = r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let a = Range(m.range(at: 2), in: t), let b = Range(m.range(at: 5), in: t) else { return nil }; let on = [1, 3, 4].compactMap { Range(m.range(at: $0), in: t) }.first.flatMap { service(t[$0]) }
        // «Schreib Oma auf die Liste» belongs to another program; the same words inside a message do not
        if String(t[b]).lowercased().firstMatch(of: /^(?:eine?|ne)\s+(?:e-?)?mail|^(?:auf|an|ans|in)\b.*(?:liste|board|pinnwand|aufgaben)/) != nil { return nil }
        let who = names.first { $0.lowercased() == t[a].lowercased() } ?? String(t[a]); return .write(to: who, text: ChatText.said(String(t[b])), on: on)
    }
}

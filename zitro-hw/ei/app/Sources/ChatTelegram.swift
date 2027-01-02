import Foundation

/// A file or picture of a message: where it lies and what it is. The name is from outside and only to be shown.
struct TgFile: Equatable {
    let id, hash: Int64, ref: Data, dc: Int, size: Int, name: String, mime: String
    /// Which size of a picture; nothing for a file.
    let form: String?
    static let most = 10_000_000, piece = 512 * 1024
    var place: Tl { .thing(form == nil ? "inputDocumentFileLocation" : "inputPhotoFileLocation", ["id": .int(id), "access_hash": .int(hash), "file_reference": .bytes(ref), "thumb_size": .text(form ?? "")]) }
    /// Nothing for what vanishes after a look: Telegram wants that opened only once, and the egg cannot promise it.
    init?(_ m: Tl?) {
        guard let m, m["ttl_seconds"] == nil, let x = m["document"] ?? m["photo"], x.name == "document" || x.name == "photo", let i = x.int("id"), let h = x.int("access_hash"), let r = x["file_reference"]?.data else { return nil }; id = i; hash = h; ref = r; dc = x.num("dc_id")
        if x.name == "document" { form = nil; size = max(0, x.num("size")); mime = ChatText.clean(ChatText.cap(x.text("mime_type") ?? "", 80)); name = x.items("attributes").first { $0.name == "documentAttributeFilename" }?.text("file_name").flatMap { ChatText.name($0) } ?? "Datei" }
        else { let l = x.items("sizes").compactMap { s -> (String, Int)? in guard let t = s.text("type") else { return nil }; if s.name == "photoSize" { return (t, s.num("size")) }; if s.name == "photoSizeProgressive" { return (t, s.items("sizes").compactMap { x -> Int? in if case .int(let n) = x { return Int(n) }; return nil }.max() ?? 0) }; return nil }; guard let b = l.max(by: { $0.1 < $1.1 }) else { return nil }; form = b.0; size = max(0, b.1); mime = "image/jpeg"; name = "Bild" }
    }
}

/// Telegram, as the person and not as a bot: with Telegram's own protocol, straight to its servers (`TgTalk`). What the server has is put into the book; nothing goes out but what the person sends.
/// Secret chats live on one device only and never come here. Of pictures, files and votes only the word is shown; a file is loaded when the person opens it.
@MainActor final class ChatTelegram: ChatAccount {
    /// One value in the keychain: with it one is the person.
    struct Key: Codable { var talk: TgKey, app: TgApp, user: Int64, name: String }
    /// Somebody or some chat; its key is «u», «c» or «h» (user, group, channel) and the number. `hash` is what Telegram wants to see again before one may write there.
    struct Peer: Codable, Equatable { var hash: Int64?, name = "Unbekannt", at: String?, contact: Bool?, bot: Bool?, wide: Bool?, count: Int?, mute: Int64?, deny: String?, pts: Int?, inbox = 0, outbox = 0; mutating func up(_ w: WritableKeyPath<Peer, Int>, _ n: Int) { self[keyPath: w] = max(self[keyPath: w], n) } }
    /// The place in Telegram's four counters, and everybody who has been seen.
    struct Past: Codable { var pts = 0, qts = 0, date = 0, seq = 0, peers: [String: Peer] = [:], salt: Int64?, shift: Double? }
    static let slot = "chatTelegram"
    static var saved: ChatTelegram? { guard let s = Secret.get(slot), let k = try? JSONDecoder().decode(Key.self, from: Data(s.utf8)), k.talk.key.count == 256 else { return nil }; return ChatTelegram(k) }
    /// Whether others may see that the person has read and is online. Telegram's terms ask for it, the chat promises to send nothing by itself: so the person decides.
    static var tells: Bool { get { Store.get("telegramTells", false) } set { Store.set("telegramTells", newValue) } }

    let id = "telegram", can: ChatAbility = [.ticks, .marks]; var name: String { key.name }
    /// Of the six signs of the egg two are not allowed at Telegram; these are.
    let signs = ["👍", "❤️", "😁", "😱", "😢", "🎉"]
    private(set) var problem: String?, fresh = false
    private var key: Key, talk: TgTalk?, gone = false, task: Task<Void, Never>?, past: Past?, sending = 0, ending = false, ready = false, odd = 0; private weak var book: ChatBook?, egg: Egg?
    /// What has to be fetched, and since when: a missing piece often comes by itself within half a second.
    private var sides: [Int: TgTalk] = [:], loads = 0, gap: Date?, holes: [String: Date] = [:], open: String?, loaded: Set<String> = [], poll = Date.distantPast, typing: [String: Date] = [:], told: [String: Int] = [:], heard = Date()
    init(_ k: Key, _ t: TgTalk? = nil) { key = k; talk = t }

    // ---- listening
    func start(_ b: ChatBook, _ egg: Egg) {
        ending = false; guard task == nil, !gone else { return }; book = b; self.egg = egg; fresh = false; if past == nil { past = b.past[id].flatMap { try? JSONDecoder().decode(Past.self, from: $0) } ?? Past() }
        task = Task { [weak self] in
            var wait = 2.0
            while let self, !self.gone, !Task.isCancelled, ChatWeb.open(egg) {
                do { try await self.run(egg) { wait = 2 } } catch {
                    guard !Task.isCancelled, !self.gone else { return }; self.ready = false; self.talk?.close();          // whoever ended it has closed the line, and a new one may be open already
                    self.fresh = true; egg.dirty = true; let f = error as? TgFault; self.problem = f?.out == true ? "Abgemeldet" : f.map { $0 == .lost ? "keine Antwort" : $0.errorDescription ?? "" } ?? ChatWeb.brief(error); if f?.out == true { return }
                    if let n = f?.number("USER_MIGRATE_") { try? await self.move(n, egg) }
                    try? await Task.sleep(for: .seconds(max(wait, Double(min(f?.number("FLOOD_WAIT_") ?? 0, 3600))))); wait = min(60, wait * 2)
                }
            }
        }
    }
    /// A message that is on its way still gets its answer.
    func stop() { if sending > 0, !gone { ending = true } else { kill() } }
    private func kill() {
        ending = false; task?.cancel(); task = nil; if ready, Self.tells, !gone, let t = talk { ready = false; Task { _ = try? await t.call("account.updateStatus", ["offline": .flag(true)], within: 3); if self.task == nil, !self.gone { t.close() } } } else { ready = false; talk?.close() }; loaded = []; open = nil; if loads == 0 { shutSides() }
        if let book { for k in typing.keys { if let i = book.at("telegram:" + k) { book.threads[i].typing = nil } } }; typing = [:]
    }
    private func line(_ egg: Egg) -> TgTalk {
        if let talk { talk.came = { [weak self] in self?.take($0) }; talk.missed = { [weak self] in self?.gap = .distantPast }; return talk }
        var k = key.talk; if let s = past?.salt { k.salt = s }; if let s = past?.shift { k.shift = s }; let t = TgTalk(k, key.app, egg); talk = t; return line(egg)
    }
    private func run(_ egg: Egg, _ well: () -> Void) async throws {
        let t = line(egg); try await t.open(); guard let p = past else { throw TgFault.lost }; if p.pts == 0 { try await begin() } else { try await difference() }
        try live(); ready = true; problem = nil; fresh = true; egg.dirty = true; well(); heard = Date(); if Self.tells { _ = try await t.call("account.updateStatus", ["offline": .flag(false)]) }
        while t.alive, !gone {
            try await Task.sleep(for: .milliseconds(150)); try live(); let now = Date(); for (k, d) in typing where d < now { typing[k] = nil; if let book, let i = book.at("telegram:" + k) { book.threads[i].typing = nil; egg.dirty = true } }
            if let g = gap, -g.timeIntervalSince(now) > 0.5 || g == .distantPast { gap = nil; try await difference() } else if now.timeIntervalSince(heard) > 900 { try await difference() }
            for (k, d) in holes where now.timeIntervalSince(d) > 0.5 { holes[k] = nil; try await channel(k) }
            if let k = open { if loaded.insert(k).inserted { try await history(k, 30) }; if k.hasPrefix("h"), now > poll { try await channel(k) } }
            if Self.tells { try await tell() }
        }
        try live(); throw t.fault ?? TgFault.lost
    }
    private func live() throws { guard !gone, !Task.isCancelled else { throw CancellationError() } }
    /// Which chat the person is looking at; its last messages are fetched once, and a channel is asked again as its server wishes.
    func look(at room: String?) { guard room != open else { return }; open = room; poll = .distantPast }
    private func keep(_ f: (inout Past, ChatBook) -> Bool) {
        guard !gone, var p = past, let book else { return }; p.salt = talk?.key.salt; p.shift = talk?.key.shift; var done = p; book.merge(id) { let w = f(&p, book); trim(&p, book); done = p; return (w, try? JSONEncoder().encode(p)) }; past = done; egg?.dirty = true
    }
    private func trim(_ p: inout Past, _ book: ChatBook) { guard p.peers.count > 1500 else { return }; var need = Set(book.threads.filter { $0.by == id }.flatMap { t in [t.room ?? ""] + t.list.compactMap(\.from) }); need.formUnion(p.peers.filter { $0.value.contact == true }.keys.prefix(500)); p.peers = p.peers.filter { need.contains($0.key) } }

    // ---- what was missed
    /// The first time, or after so long that Telegram does not say any more what has happened: the list of the chats as it is now.
    private func begin(hole: Bool = false) async throws {
        guard let t = talk else { throw TgFault.lost }; let s = try await t.call("updates.getState"), d = try await t.call("messages.getDialogs", ["folder_id": 0, "offset_date": 0, "offset_id": 0, "offset_peer": .thing("inputPeerEmpty", [:]), "limit": 40, "hash": 0]); try live(); var more: [(String, Int)] = []
        keep { p, book in
            state(s, &p, force: true); people(d, &p, book); let all = d.items("messages")
            for x in d.items("dialogs") where x.name == "dialog" {
                guard let k = Self.key(x["peer"]), p.peers[k] != nil else { continue }; dialog(x, k, &p); let i = thread(k, p, book), top = x.num("top_message"); if hole, let l = book.threads[i].list.last(where: { $0.remote != nil }), Self.number(l) < top { missing(i, book) }
                if let m = all.first(where: { $0.num("id") == top && Self.key($0["peer_id"]) == k }) { _ = message(m, &p, book) }; if x.num("unread_count") > 1, more.count < 8 { more.append((k, min(30, x.num("unread_count") + 2))) }
            }
            return false
        }
        for (k, n) in more { try await history(k, n) }
    }
    private func missing(_ i: Int, _ book: ChatBook) { guard book.threads[i].list.last?.info != Self.lack else { return }; book.threads[i].list.append(ChatMessage(who: book.threads[i].name, at: book.threads[i].list.last?.at ?? Date(), seen: true, info: Self.lack)) }
    private static let lack = "Hier fehlen Nachrichten: Es kamen zu viele, seit Chat zuletzt offen war."
    private func dialog(_ x: Tl, _ k: String, _ p: inout Past) { p.peers[k]?.inbox = x.num("read_inbox_max_id"); p.peers[k]?.outbox = x.num("read_outbox_max_id"); p.peers[k]?.mute = x["notify_settings"]?.int("mute_until"); if let n = x.int("pts") { p.peers[k]?.pts = Int(n) } }
    private func history(_ k: String, _ n: Int) async throws {
        guard let t = talk, let peer = input(k) else { return }; let r: Tl
        do { r = try await t.call("messages.getHistory", ["peer": peer, "offset_id": 0, "offset_date": 0, "add_offset": 0, "limit": .int(Int64(n)), "max_id": 0, "min_id": 0, "hash": 0]) } catch let e as TgFault where !e.out && t.alive { return }          // this one chat cannot be read; the others can
        try live(); keep { p, book in people(r, &p, book); for m in r.items("messages").reversed() { _ = message(m, &p, book) }; return false }
    }
    /// Everything since the last place, in steps. What cannot be read is tried once more over a new line, and then left out: better a hole that is shown than a chat that stands still.
    private func difference() async throws {
        guard let t = talk else { throw TgFault.lost }; heard = Date()
        for _ in 0..<50 {
            guard let p = past else { return }; let d: Tl
            do { d = try await t.call("updates.getDifference", ["pts": .int(Int64(p.pts)), "pts_limit": 200, "pts_total_limit": 3000, "date": .int(Int64(p.date)), "qts": .int(Int64(p.qts))]) }
            catch TgFault.odd { odd += 1; if odd > 1 { odd = 0; try await begin(hole: true); return }; throw TgFault.odd } catch let e as TgFault { if case .said(400, _) = e { try await begin(hole: true); return }; throw e }
            try live(); odd = 0; switch d.name {
            case "updates.differenceEmpty": keep { p, _ in p.date = d.num("date"); p.seq = d.num("seq"); return false }; return
            case "updates.differenceTooLong": try await begin(hole: true); return
            default: let s = d["state"] ?? d["intermediate_state"] ?? 0; keep { p, book in people(d, &p, book); let w = batch(d, &p, book); state(s, &p); return w }; if d.name == "updates.difference" { return } }
        }
        gap = Date()
    }
    private func channel(_ k: String) async throws {
        guard let t = talk, let p = past?.peers[k], case .thing(_, let d)? = input(k), let hash = d["access_hash"], let n = d["channel_id"] else { return }; guard let from = p.pts else { poll = Date().addingTimeInterval(30); try await first(k); return }; var pts = from
        for _ in 0..<10 {
            let r: Tl; do { r = try await t.call("updates.getChannelDifference", ["channel": .thing("inputChannel", ["channel_id": n, "access_hash": hash]), "filter": .thing("channelMessagesFilterEmpty", [:]), "pts": .int(Int64(max(1, pts))), "limit": 50]) } catch let e as TgFault where !e.out && t.alive { poll = Date().addingTimeInterval(60); return }; try live()
            keep { p, book in
                people(r, &p, book); if let x = r["dialog"] { dialog(x, k, &p); let i = thread(k, p, book); if !book.threads[i].list.isEmpty { missing(i, book) }; for m in r.items("messages").reversed() { _ = message(m, &p, book) }; return false }; let w = batch(r, &p, book); p.peers[k]?.pts = r.num("pts"); return w }
            pts = past?.peers[k]?.pts ?? pts; poll = Date().addingTimeInterval(Double(min(300, max(5, r.num("timeout"))))); if r.has("final") { return }
        }
    }
    /// A chat of which only the name was known: how far it is, and its last messages.
    private func first(_ k: String) async throws {
        guard let t = talk, let peer = input(k) else { return }; let d: Tl; do { d = try await t.call("messages.getPeerDialogs", ["peers": [.thing("inputDialogPeer", ["peer": peer])]]) } catch let e as TgFault where !e.out && t.alive { return }; try live(); var n = 0
        keep { p, book in people(d, &p, book); guard let x = d.items("dialogs").first(where: { Self.key($0["peer"]) == k }) else { return false }; dialog(x, k, &p); n = x.num("unread_count"); return d.items("messages").filter { Self.key($0["peer_id"]) == k }.reduce(false) { message($1, &p, book) || $0 } }; if n > 1 { try await history(k, min(30, n + 2)) }
    }
    private func state(_ s: Tl, _ p: inout Past, force: Bool = false) { guard s.name == "updates.state" else { return }; p.pts = force ? s.num("pts") : max(p.pts, s.num("pts")); p.qts = s.num("qts"); p.date = s.num("date"); p.seq = s.num("seq") }
    /// First which of them are one's own: otherwise a message whose answer got lost would stand there twice.
    private func batch(_ d: Tl, _ p: inout Past, _ book: ChatBook) -> Bool {
        let l = d.items("other_updates"); var w = false; for u in l where u.name == "updateMessageID" { _ = apply(u, &p, book) }; for m in d.items("new_messages") where message(m, &p, book) { w = true }
        for u in l where u.name != "updateMessageID" { if let k = Self.channel(u), let n = u.int("pts_count"), !fits(u.num("pts"), Int(n), k, &p) { continue }; if apply(u, &p, book) { w = true } }; return w
    }

    // ---- what comes by itself
    /// Only while «Chat» is open: a line that is still there for a file or a last word brings nothing into the book. The numbers do not go on then, and so the next start fetches it.
    private func take(_ u: Tl) {
        guard !gone, task != nil, past != nil else { return }; heard = Date(); var l: [Tl] = []
        switch u.name {
        case "updateShort": if let x = u["update"] { l = [x] }
        case "updateShortMessage", "updateShortChatMessage":
            guard case .thing(_, var d) = u, let p = past else { return }; let other = u.int("user_id").map { "u\($0)" } ?? "c\(u.num("chat_id"))", from = u.int("from_id").map { "u\($0)" } ?? other; guard p.peers[other] != nil, u.has("out") || p.peers[from] != nil else { gap = Date(); return }
            d["peer_id"] = u.int("user_id").map { .thing("peerUser", ["user_id": .int($0)]) } ?? .thing("peerChat", ["chat_id": u["chat_id"] ?? 0]); d["from_id"] = u["from_id"].map { .thing("peerUser", ["user_id": $0]) }; l = [.thing("updateNewMessage", ["message": .thing("message", d), "pts": d["pts"] ?? 0, "pts_count": d["pts_count"] ?? 0])]
        case "updates", "updatesCombined": l = u.items("updates"); default: gap = .distantPast; return }
        if l.allSatisfy({ Self.light.contains($0.name) }) { for x in l { passing(x) }; return }
        keep { p, book in
            people(u, &p, book); var w = false; let seq = u.num("seq"), first = u.int("seq_start").map { Int($0) } ?? seq, old = seq > 0 && p.seq + 1 > first; if seq > 0, p.seq + 1 < first { gap = gap ?? Date() }
            for x in l.filter({ $0.name == "updateMessageID" }) + l.filter({ $0.name != "updateMessageID" }) {
                if Self.light.contains(x.name) { passing(x); continue }
                if let n = x.int("pts_count") { guard fits(x.num("pts"), Int(n), Self.channel(x), &p) else { continue } } else if old, x.name != "updateMessageID" { continue }; if apply(x, &p, book) { w = true }
            }
            if seq > 0, p.seq + 1 == first { p.seq = seq; p.date = max(p.date, u.num("date")) }; return w
        }
    }
    private static let light: Set<String> = ["updateUserTyping", "updateChatUserTyping", "updateChannelUserTyping", "updateUserStatus"]
    private static func channel(_ u: Tl) -> String? { u.name.contains("Channel") ? u.int("channel_id").map { "h\($0)" } ?? key(u["message"]?["peer_id"]) : nil }
    /// True if this is exactly the next step of its counter. Steps already taken are left out, and where one is missing it is fetched.
    private func fits(_ pts: Int, _ n: Int, _ k: String?, _ p: inout Past) -> Bool {
        if let k { guard let have = p.peers[k]?.pts else { p.peers[k]?.pts = pts; return true }; if have + n == pts { p.peers[k]?.pts = pts; return true }; if have + n < pts { holes[k] = holes[k] ?? Date() }; return false }
        if p.pts + n == pts { p.pts = pts; return true }; if p.pts + n < pts { gap = gap ?? Date() }; return false
    }
    private func apply(_ u: Tl, _ p: inout Past, _ book: ChatBook) -> Bool {
        switch u.name {
        case "updateNewMessage", "updateNewChannelMessage": return u["message"].map { message($0, &p, book) } ?? false
        case "updateEditMessage", "updateEditChannelMessage": if let m = u["message"] { _ = message(m, &p, book, edit: true) }
        case "updateMessageID": mine(u.int("random_id") ?? 0, u.num("id"), book)
        // the numbers of channels are their own: the same number elsewhere is another message
        case "updateDeleteMessages", "updateDeleteChannelMessages":
            let ids = Set(u.items("messages").compactMap { x -> String? in if case .int(let n) = x { return "\(n)" }; return nil }), k = u.int("channel_id").map { "h\($0)" }
            for i in book.threads.indices where book.threads[i].by == id && (k == nil ? book.threads[i].room?.hasPrefix("h") == false : book.threads[i].room == k) { for j in book.threads[i].list.indices where ids.contains(book.threads[i].list[j].remote ?? "") { Self.wipe(&book.threads[i].list[j]) } }
        case "updateReadHistoryInbox", "updateReadChannelInbox": guard let k = Self.key(u["peer"]) ?? u.int("channel_id").map({ "h\($0)" }) else { return false }; p.peers[k]?.up(\.inbox, u.num("max_id")); read(k, p, book)
        case "updateReadHistoryOutbox", "updateReadChannelOutbox": guard let k = Self.key(u["peer"]) ?? u.int("channel_id").map({ "h\($0)" }) else { return false }; p.peers[k]?.up(\.outbox, u.num("max_id")); read(k, p, book)
        case "updateMessageReactions": if let k = Self.key(u["peer"]), let i = book.at("telegram:" + k), let j = book.threads[i].list.firstIndex(where: { $0.remote == "\(u.num("msg_id"))" }), let r = u["reactions"] { book.threads[i].list[j].marks = marks(r, p, book.threads[i].list[j].marks) }
        case "updateChannelTooLong": holes["h\(u.num("channel_id"))"] = .distantPast
        case "updateNotifySettings": if let k = Self.key(u["peer"]?["peer"]) { p.peers[k]?.mute = u["notify_settings"]?.int("mute_until") }
        case "updateUserName": let k = "u\(u.num("user_id"))"; if let n = ChatText.name([u.text("first_name"), u.text("last_name")].compactMap { $0 }.joined(separator: " ")) { p.peers[k]?.name = n; if book.at("telegram:" + k) != nil { _ = thread(k, p, book) } }
        case "updateServiceNotification": if let t = ChatText.name(u.text("message")) { egg?.note(t) }
        default: break }
        return false
    }
    private static func wipe(_ m: inout ChatMessage) { m.text = ""; m.info = "Gelöscht"; m.marks = nil; m.offers = nil; m.file = nil; m.seen = m.mine ? m.seen : true }
    private func read(_ k: String, _ p: Past, _ book: ChatBook) { guard let i = book.at("telegram:" + k), let x = p.peers[k] else { return }; for j in book.threads[i].list.indices { let m = book.threads[i].list[j], n = Self.number(m); guard n > 0 else { continue }; if m.mine { if n <= x.outbox, m.state == .sent { book.threads[i].list[j].state = .read } } else if n <= x.inbox { book.threads[i].list[j].seen = true } } }
    private func passing(_ u: Tl) {
        guard let book, let p = past, let a = u["action"] else { return }; let user = u.int("user_id").map { "u\($0)" } ?? Self.key(u["from_id"]) ?? "", k = u.int("channel_id").map { "h\($0)" } ?? u.int("chat_id").map { "c\($0)" } ?? user; guard user != "u\(key.user)", let n = p.peers[user]?.name, let i = book.at("telegram:" + k) else { return }
        let on = a.name == "sendMessageTypingAction"; guard on || a.name == "sendMessageCancelAction" else { return }; typing[k] = on ? Date().addingTimeInterval(6) : nil; book.threads[i].typing = on ? n : nil; egg?.dirty = true          // Telegram's word for it holds for six seconds
    }

    // ---- who and where
    private static func key(_ p: Tl?) -> String? { guard let p else { return nil }; return p.int("user_id").map { "u\($0)" } ?? p.int("chat_id").map { "c\($0)" } ?? p.int("channel_id").map { "h\($0)" } }
    /// What the server tells about people and chats. Of some it tells only a part («min»): that never replaces what is known.
    private func people(_ d: Tl, _ p: inout Past, _ book: ChatBook) {
        var new: [String] = []
        for u in d.items("users") where u.name == "user" {
            let k = "u\(u.num("id"))"; if u.has("min"), p.peers[k] != nil { continue }; var x = p.peers[k] ?? Peer(); let nick = u.text("username") ?? u.items("usernames").first { $0.has("active") }?.text("username")
            x.name = k == "u\(key.user)" ? "Gespeichertes" : u.has("deleted") ? "Gelöschtes Konto" : ChatText.name([u.text("first_name"), u.text("last_name")].compactMap { $0 }.joined(separator: " ")) ?? "Unbekannt"; if !u.has("min") { x.hash = u.int("access_hash") ?? x.hash }
            x.at = nick.map { "@" + ChatText.clean(ChatText.cap($0, 40)) } ?? u.text("phone").map { "+" + $0.filter(\.isNumber).prefix(20) }; x.contact = u.has("contact") || k == "u\(key.user)"; x.bot = u.has("bot")
            x.deny = u.has("deleted") ? "Dieses Konto gibt es nicht mehr" : u["send_paid_messages_stars"] != nil ? "Schreiben kostet hier Geld" : nil; p.peers[k] = x; new.append(k)
        }
        for c in d.items("chats") {
            let wide = c.name.hasPrefix("channel"), k = (wide ? "h" : "c") + "\(c.num("id"))"; guard c.name != "chatEmpty", !(c.has("min") && p.peers[k] != nil) else { continue }
            if c.name.hasSuffix("Forbidden") || c.has("left") || c.has("deactivated") || c["migrated_to"] != nil { book.threads.removeAll { $0.by == id && $0.room == k }; if c.name.hasSuffix("Forbidden") { p.peers[k] = nil; continue } }
            var x = p.peers[k] ?? Peer(); x.name = ChatText.name(c.text("title")) ?? "Ohne Namen"; if !c.has("min") { x.hash = c.int("access_hash") ?? x.hash }; x.wide = wide && !c.has("megagroup") && !c.has("gigagroup"); x.count = c.int("participants_count").map { Int($0) } ?? x.count
            x.at = (c.text("username") ?? c.items("usernames").first { $0.has("active") }?.text("username")).map { "@" + ChatText.clean(ChatText.cap($0, 40)) }; func barred(_ r: String) -> Bool { c[r]?.has("send_messages") == true || c[r]?.has("send_plain") == true }; let chief = c.has("creator") || c["admin_rights"] != nil
            x.deny = x.wide == true ? (c.has("creator") || c["admin_rights"]?.has("post_messages") == true ? nil : "Kanal, nur lesen") : barred("banned_rights") || barred("default_banned_rights") && !chief ? "Hier darfst du nicht schreiben" : c["send_paid_messages_stars"] != nil && !chief ? "Schreiben kostet hier Geld" : nil; p.peers[k] = x; new.append(k)
        }
        for k in new where book.at("telegram:" + k) != nil { _ = thread(k, p, book) }
    }
    /// How Telegram wants to be told where something goes. Nothing if that was never said: then nothing can be sent there.
    private func input(_ k: String) -> Tl? {
        guard let n = Int64(k.dropFirst()) else { return nil }; if k == "u\(key.user)" { return .thing("inputPeerSelf", [:]) }; if k.hasPrefix("c") { return .thing("inputPeerChat", ["chat_id": .int(n)]) }
        guard let h = past?.peers[k]?.hash else { return nil }; return k.hasPrefix("u") ? .thing("inputPeerUser", ["user_id": .int(n), "access_hash": .int(h)]) : .thing("inputPeerChannel", ["channel_id": .int(n), "access_hash": .int(h)])
    }
    /// The chat in the book, made if there is none yet. Who is not among the contacts is a stranger, whatever they call themselves.
    private func thread(_ k: String, _ p: Past, _ book: ChatBook) -> Int {
        let i: Int, x = p.peers[k] ?? Peer(); if let j = book.at("telegram:" + k) { i = j } else { book.threads.append(ChatThread(id: "telegram:" + k, name: "", face: "", kind: .group, list: [], service: id, by: id, room: k)); i = book.threads.count - 1 }
        book.threads[i].name = x.name; book.threads[i].kind = !k.hasPrefix("u") ? .group : x.contact == true ? .person : x.bot == true ? .firm : .stranger; book.threads[i].deny = x.deny
        book.threads[i].whom = k.hasPrefix("u") ? x.at ?? (k == "u\(key.user)" ? nil : "ohne öffentlichen Namen") : [x.at, x.count.map { "\($0) " + (x.wide == true ? "Abonnenten" : "Personen") }].compactMap { $0 }.joined(separator: ", "); if book.threads[i].whom == "" { book.threads[i].whom = x.wide == true ? "Kanal" : "Gruppe" }
        book.threads[i].face = "@" + (x.name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "#"); return i
    }
    /// The name; also the address, if somebody else in this chat bears the same one.
    private func called(_ k: String, _ p: Past, _ t: ChatThread) -> String { let n = p.peers[k]?.name ?? "Unbekannt"; guard t.kind == .group, t.list.contains(where: { $0.from != k && !$0.mine && $0.who.lowercased().hasPrefix(n.lowercased()) }) else { return n }; return "\(n) (\(p.peers[k]?.at ?? String(k.dropFirst())))" }

    // ---- messages
    private static func number(_ m: ChatMessage) -> Int { m.remote.flatMap { Int($0) } ?? 0 }
    /// True if somebody wrote who may make the egg buzz.
    private func message(_ m: Tl, _ p: inout Past, _ book: ChatBook, edit: Bool = false) -> Bool {
        let n = m.num("id"); guard m.name == "message" || m.name == "messageService", n > 0, let k = Self.key(m["peer_id"]) else { return false }; if edit, book.at("telegram:" + k) == nil { return false }
        let i = thread(k, p, book), at = min(Date(), Date(timeIntervalSince1970: Double(max(0, m.num("date"))))), until = m.int("ttl_period").map { Date(timeIntervalSince1970: Double(m.num("date")) + Double($0)) }; if let until, until < Date() { return false }
        let own = m.has("out") || k == "u\(key.user)", from = Self.key(m["from_id"]) ?? (own ? "u\(key.user)" : k), who = own ? "" : called(from, p, book.threads[i]), x = p.peers[k] ?? Peer(), remote = "\(n)", got = Self.opens(m["media"]), file = got.map { ChatFile(key: "\(k)/\(n)", name: $0.form == nil ? $0.name : "", mime: $0.mime, size: $0.size) }; let (text, info, offers) = words(m, p, book.threads[i])
        if files.count > 2000 { files = [:] }; files["\(k)/\(n)"] = got
        if let j = book.threads[i].list.firstIndex(where: { $0.remote == remote }) {
            guard book.threads[i].list[j].info != "Gelöscht" else { return false }; book.threads[i].list[j].text = text; book.threads[i].list[j].info = info; book.threads[i].list[j].offers = offers; book.threads[i].list[j].file = file; book.threads[i].list[j].until = until; if own, n <= x.outbox { book.threads[i].list[j].state = .read }; book.threads[i].list[j].marks = m["reactions"].flatMap { marks($0, p, book.threads[i].list[j].marks) }; return false
        }
        guard !edit else { return false }; let seen = own || n <= x.inbox
        // one of one's own whose answer got lost can come back without the number it was sent under: then the words and the time tell which one it is
        if own, let j = book.threads[i].list.firstIndex(where: { $0.mine && $0.remote == nil && $0.info == nil && $0.state == .unclear && $0.text == text && abs($0.at.timeIntervalSince(at)) < 120 }) { book.threads[i].list[j].remote = remote; book.threads[i].list[j].from = from; book.threads[i].list[j].state = n <= x.outbox ? .read : .sent; return false }
        let new = ChatMessage(who: who, text: text, at: at, state: own ? (n <= x.outbox ? .read : .sent) : nil, seen: own ? nil : seen ? true : nil, offers: offers, marks: m["reactions"].flatMap { marks($0, p, nil) }, remote: remote, from: from, info: info, file: file, until: until)
        let j = book.threads[i].list.lastIndex { Self.number($0) > 0 ? Self.number($0) < n : $0.at <= at }.map { $0 + 1 } ?? 0; book.threads[i].list.insert(new, at: j); book.threads[i].typing = nil; typing[k] = nil; if own { book.threads[i].wrote = max(book.threads[i].wrote ?? .distantPast, at) }
        return !seen && !m.has("silent") && (x.mute ?? 0) < Int64(Date().timeIntervalSince1970)
    }
    /// A message of one's own got its number there.
    private func mine(_ random: Int64, _ n: Int, _ book: ChatBook) {
        for i in book.threads.indices where book.threads[i].by == id { guard let j = book.threads[i].list.firstIndex(where: { $0.mine && $0.remote == nil && $0.info == nil && Self.random($0.id) == random }) else { continue }
            // the message itself may have come first
            if let d = book.threads[i].list.firstIndex(where: { $0.remote == "\(n)" }) { book.threads[i].list.remove(at: d); mine(random, n, book); return }; book.threads[i].list[j].remote = "\(n)"; book.threads[i].list[j].from = "u\(key.user)"; if [.waiting, .unclear, .failed].contains(book.threads[i].list[j].state) { book.threads[i].list[j].state = .sent }; return }
    }
    /// The number by which Telegram knows a message before it has one there. Always the same for the same message, also after a restart: so a second try can never become a second message.
    static func random(_ u: UUID) -> Int64 { withUnsafeBytes(of: u.uuid) { TgMath.sha256(Data($0)).long(0) } | 1 }
    /// Words as words; of everything else only what it is. A link behind other words becomes one that shows where it leads.
    private func words(_ m: Tl, _ p: Past, _ t: ChatThread) -> (String, String?, [ChatOffer]?) {
        if m.name == "messageService" { return ("", Self.happened(m["action"]), nil) }
        let b = ChatText.clean(ChatText.cap(m.text("message") ?? "", 4000)).trimmingCharacters(in: .whitespaces); var info: [String] = []
        if let f = m["fwd_from"] { info.append("Weitergeleitet" + ((ChatText.name(f.text("from_name")) ?? Self.key(f["from_id"]).flatMap { p.peers[$0]?.name }).map { " von \($0)" } ?? "")) }
        if let r = m["reply_to"], r.name == "messageReplyHeader", let n = r.int("reply_to_msg_id"), r["reply_to_peer_id"] == nil, !(r.has("forum_topic") && r["reply_to_top_id"] == nil) { let q = t.list.first { $0.remote == "\(n)" }, w = r.text("quote_text") ?? q.map { $0.text.isEmpty ? $0.info ?? "" : $0.text } ?? ""; info.append(w.isEmpty ? "Antwort" : "Antwort auf «\(ChatText.cap(ChatText.shown(ChatText.clean(w)), 40))»") }
        if let f = Self.opens(m["media"]) { info.append(f.form != nil ? ChatFile.line("Bild", "") : ChatFile.line(f.mime.hasPrefix("audio/") ? "Ton" : "Datei", f.name == "Datei" ? "" : f.name)) } else if let w = Self.media(m["media"]) { info.append(w) }; if b.isEmpty, info.isEmpty { info.append("Leere Nachricht") }
        let seen = ChatText.links(b).map(\.url), l = m.items("entities").filter { $0.name == "messageEntityTextUrl" }.compactMap { $0.text("url").flatMap { $0.utf8.count < 2000 ? ChatLink($0) : nil } }.filter { !seen.contains($0.url) }.prefix(5).map { ChatOffer(kind: .link, name: $0.parts.1, link: $0.url.absoluteString) }
        return (b, info.isEmpty ? nil : info.joined(separator: ", "), l.isEmpty ? nil : l)
    }
    /// What the viewers of the egg may be able to show. Not films, stickers and voice messages: for their formats it has no viewer.
    private static func opens(_ m: Tl?) -> TgFile? {
        guard let m, ["messageMediaPhoto", "messageMediaDocument"].contains(m.name), !m.has("voice"), !m.has("video"), !m.has("round"), m["document"]?.items("attributes").contains(where: { ["documentAttributeSticker", "documentAttributeAnimated", "documentAttributeVideo"].contains($0.name) }) != true else { return nil }; return TgFile(m)
    }
    private static func media(_ m: Tl?) -> String? {
        guard let m, !["messageMediaEmpty", "messageMediaWebPage"].contains(m.name) else { return nil }
        switch m.name {
        case "messageMediaPhoto": return "Bild, nicht geladen"
        case "messageMediaDocument":
            if m.has("voice") { return "Sprachnachricht, nicht geladen" }; if m.has("video") || m.has("round") { return "Video, nicht geladen" }; let a = m["document"]?.items("attributes") ?? []; if let s = a.first(where: { $0.name == "documentAttributeSticker" }) { return "Sticker " + ChatText.cap(ChatText.clean(s.text("alt") ?? ""), 8) }; if a.contains(where: { $0.name == "documentAttributeAnimated" }) { return "Bewegtes Bild, nicht geladen" }; if a.contains(where: { $0.name == "documentAttributeAudio" }) { return "Ton, nicht geladen" }; return "Datei, nicht geladen"
        case "messageMediaGeo", "messageMediaGeoLive", "messageMediaVenue": return "Ein Ort, hier nicht gezeigt"; case "messageMediaContact": return "Ein Kontakt, hier nicht gezeigt"; case "messageMediaPoll": return "Umfrage, hier nicht gezeigt"; case "messageMediaToDo": return "Liste, hier nicht gezeigt"; case "messageMediaDice": return "Würfel \(m.num("value"))"; case "messageMediaStory": return "Story, hier nicht gezeigt"; default: return "Kann das Ei nicht zeigen" }
    }
    private static func happened(_ a: Tl?) -> String {
        switch a?.name { case "messageActionPhoneCall": return a?["reason"]?.name == "phoneCallDiscardReasonMissed" ? "Verpasster Anruf" : "Anruf"; case "messageActionGroupCall", "messageActionConferenceCall": return "Gruppenanruf"; case "messageActionChatCreate", "messageActionChannelCreate": return "Gruppe eröffnet"; case "messageActionChatAddUser", "messageActionChatJoinedByLink", "messageActionChatJoinedByRequest": return "Jemand ist dazugekommen"
        case "messageActionChatDeleteUser": return "Jemand ist gegangen"; case "messageActionPinMessage": return "Nachricht angeheftet"; case "messageActionContactSignUp": return "Ist neu bei Telegram"; case "messageActionSetMessagesTTL": return "Löschfrist geändert"; case "messageActionChatEditTitle": return "Neuer Name für die Gruppe"; case "messageActionScreenshotTaken": return "Bildschirmfoto gemacht"; default: return "Ereignis, hier nicht gezeigt" }
    }
    /// One sign for oneself, and for each other sign the people who are named, or one «Andere» for all of them.
    private func marks(_ r: Tl, _ p: Past, _ old: [ChatMark]?) -> [ChatMark]? {
        var l: [ChatMark] = []; let named = r.items("recent_reactions"); func sign(_ x: Tl?) -> String? { x?.name == "reactionPaid" ? "⭐" : x?.text("emoticon").flatMap { ChatText.name($0) }.map { Self.drawn(ChatText.cap($0, 8)) } }
        for c in r.items("results").prefix(12) { guard let s = sign(c["reaction"]) else { continue }; let own = r.has("min") ? old?.contains { $0.who.isEmpty && $0.sign == s } == true : c["chosen_order"] != nil; if own { l.append(ChatMark(who: "", sign: s)) }; guard c.num("count") > (own ? 1 : 0) else { continue }
            let who = named.filter { sign($0["reaction"]) == s && !$0.has("my") }.compactMap { Self.key($0["peer_id"]) }.prefix(5); l += who.isEmpty ? [ChatMark(who: "Andere", sign: s)] : who.map { ChatMark(who: p.peers[$0]?.name ?? "Unbekannt", sign: s, from: $0) } }
        return l.isEmpty ? nil : Array(l.prefix(30))
    }
    /// Telegram writes the heart without the sign that makes it red.
    private static func drawn(_ s: String) -> String { s == "❤" ? "❤️" : s }

    // ---- files, only when the person asks for one
    /// What is needed to fetch the files of the messages, by chat and number. Only in memory; what is missing after a start is asked for again.
    private(set) var files: [String: TgFile] = [:]
    /// The file of a message. Nothing if it has none, or if it may not be fetched because it vanishes after a look.
    private func file(_ key: String, _ egg: Egg, fresh: Bool = false) async throws -> TgFile? {
        let p = key.split(separator: "/"); guard !gone, p.count == 2, let n = Int64(p[1]) else { return nil }; let k = String(p[0]); if !fresh, let f = files[key] { return f }; loads += 1; defer { done() }; let l = line(egg), ids: Tl = [.thing("inputMessageID", ["id": .int(n)])]
        let r: Tl; if k.hasPrefix("h") { guard case .thing(_, let d)? = input(k) else { return nil }; r = try await l.call("channels.getMessages", ["channel": .thing("inputChannel", d), "id": ids]) } else { r = try await l.call("messages.getMessages", ["id": ids]) }
        guard let x = r.items("messages").first(where: { $0.num("id") == Int(n) && Self.key($0["peer_id"]) == k }), let f = Self.opens(x["media"]) else { files[key] = nil; return nil }; files[key] = f; return f
    }
    /// The bytes, piece by piece, into memory. What Telegram says about the size is not believed: it stops as soon as there is more than allowed.
    func fetch(_ x: ChatFile, _ egg: Egg, _ progress: (Double) -> Void) async throws -> Data { try await load(x.key, egg, progress: progress) }
    func load(_ key: String, _ egg: Egg, most: Int = TgFile.most, progress: (Double) -> Void = { _ in }) async throws -> Data {
        guard var f = try await file(key, egg) else { throw ChatError.bad("Hier gibt es keine Datei") }; guard f.size <= most else { throw ChatError.bad("Die Datei ist zu gross fürs Ei") }; loads += 1; defer { done() }; var out = Data(), dc = f.dc, tries = 0
        while true {
            do {
                let r = try await side(dc).call("upload.getFile", ["precise": .on, "location": f.place, "offset": .int(Int64(out.count)), "limit": .int(Int64(TgFile.piece))], within: 60); guard !gone else { throw CancellationError() }; guard r.name == "upload.file", let d = r["bytes"]?.data, d.count <= TgFile.piece else { throw TgFault.odd }; try Task.checkCancellation(); out += d; if f.size > 0 { progress(min(1, Double(out.count) / Double(f.size))) }
                guard out.count <= most else { throw ChatError.bad("Die Datei ist zu gross fürs Ei") }; if d.count < TgFile.piece || f.size > 0 && out.count >= f.size { guard f.size == 0 || out.count == f.size else { throw TgFault.lost }; return out }
            } catch let e as TgFault {
                // the pass to a file runs out after some hours; with the message comes a new one
                tries += 1; guard tries < 4 else { throw e }; if let n = e.number("FILE_MIGRATE_") { dc = n } else if case .said(400, let w) = e, w.hasPrefix("FILE_REFERENCE_"), let g = try await file(key, egg, fresh: true) { f = g; dc = g.dc; out = Data() } else { throw e }
            }
        }
    }
    private func done() { loads -= 1; if loads == 0, task == nil { shutSides(); if sending == 0 { talk?.close() } } }
    /// Only the lines are closed. The keys stay in memory until signing out: a new one for each file would leave the old ones lying there, each of them as good as the person.
    private func shutSides() { for s in sides.values { s.close() } }
    /// Files lie in the centre of whoever sent them. There the egg gets a key of its own, and a pass from the person's own centre.
    private func side(_ dc: Int) async throws -> TgTalk {
        guard let egg, !gone else { throw ChatError.failed }; if dc == key.talk.dc { return line(egg) }; if let s = sides[dc] { return s }; guard let place = TgPlace.of(dc) else { throw TgFault.wrong }; let (t, r) = try await pass(line(egg), place, egg); guard r["user"]?.int("id") == key.user, !gone else { Self.out(t); throw TgFault.wrong }; if let s = sides[dc] { Self.out(t); return s }; sides[dc] = t; return t
    }
    private func pass(_ old: TgTalk, _ place: TgPlace, _ egg: Egg) async throws -> (TgTalk, Tl) {
        let e = try await old.call("auth.exportAuthorization", ["dc_id": .int(Int64(place.id))]), t = TgTalk(try await TgShake.run(egg, place), key.app, egg); do { return (t, try await t.call("auth.importAuthorization", ["id": e["id"] ?? 0, "bytes": e["bytes"] ?? ""])) } catch { t.close(); throw error }
    }

    // ---- writing
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State {
        guard !gone, let room = t.room, t.deny == nil else { throw ChatError.failed }; sending += 1; defer { sending -= 1; if sending == 0, ending { kill() } }
        for _ in 0..<50 where !(ready && talk?.alive == true) && !gone && problem != "Abgemeldet" { try? await Task.sleep(for: .milliseconds(200)) }; guard ready, !gone, let l = talk, l.alive else { throw EggError.offline }; guard let peer = input(room) else { throw ChatError.bad("Diesen Chat kennt das Ei noch zu wenig") }
        do {
            switch o {
            // without a preview: the server would fetch the page behind a link and add a picture that nobody has seen here
            case .message(let m): let r = try await l.call("messages.sendMessage", ["no_webpage": .on, "peer": peer, "message": .text(m.text), "random_id": .int(Self.random(m.id))])
                if r.name == "updateShortSentMessage" { keep { p, b in _ = fits(r.num("pts"), r.num("pts_count"), room.hasPrefix("h") ? room : nil, &p); mine(Self.random(m.id), r.num("id"), b); return false } } else { take(r) }
            case .mark(let s, let on): guard let n = t.list.first(where: { $0.id == on })?.remote.flatMap({ Int64($0) }) else { throw ChatError.failed }; take(try await l.call("messages.sendReaction", ["peer": peer, "msg_id": .int(n), "reaction": [.thing("reactionEmoji", ["emoticon": .text(s.replacingOccurrences(of: "\u{FE0F}", with: ""))])]])) }
            return .sent
        } catch let e as TgFault { switch e { case .lost, .odd, .wrong, .line, .said(500..., _), .said(..<0, _), .said(_, "RANDOM_ID_DUPLICATE"): throw ChatError.unclear; default: throw e } }
    }
    /// Only if the person wants it: up to where everything has been looked at.
    private func tell() async throws {
        guard let book, let t = talk, let p = past else { return }; for x in book.threads where x.by == id { guard let k = x.room, let peer = input(k), let last = x.list.prefix(while: { $0.mine || $0.seen == true }).last(where: { !$0.mine && $0.remote != nil }) else { continue }; let n = Self.number(last); guard n > max(p.peers[k]?.inbox ?? 0, told[k] ?? 0) else { continue }; told[k] = n
            do { if k.hasPrefix("h"), case .thing(_, let d) = peer { _ = try await t.call("channels.readHistory", ["channel": .thing("inputChannel", d), "max_id": .int(Int64(n))]) } else { let r = try await t.call("messages.readHistory", ["peer": peer, "max_id": .int(Int64(n))]); keep { p, _ in p.peers[k]?.up(\.inbox, n); _ = fits(r.num("pts"), r.num("pts_count"), nil, &p); return false } } } catch let e as TgFault where !e.out && t.alive {} }
    }

    // ---- signing in and out
    /// Telegram keeps each person in one of its centres, and now and then moves somebody. The key of the old one fetches a pass for the new one.
    private func move(_ n: Int, _ egg: Egg) async throws {
        guard let old = talk, let place = TgPlace.of(n), n != key.talk.dc else { return }; let (t, r) = try await pass(old, place, egg); old.close(); guard !gone else { Self.out(t); throw TgFault.wrong }; t.close(); guard r["user"]?.int("id") == key.user, !gone else { throw TgFault.wrong }; key.talk = t.key; Secret.set(Self.slot, String(data: try JSONEncoder().encode(key), encoding: .utf8)); talk = t
    }
    /// The key is forgotten here first. Then the server is told, which makes it worthless there too.
    func leave(_ egg: Egg) async -> Bool {
        let t = talk ?? line(egg), others = Array(sides.values), last = task; gone = true; talk = nil; sides = [:]; files = [:]; t.came = nil; t.missed = nil          // the lines are taken away first: nobody who ends may close them before the server has been told
        if let book = book ?? (ChatBook.shared.accounts.contains { $0 === self } ? ChatBook.shared : nil) { Secret.set(Self.slot, nil); book.remove(id) }; past = nil; TgTalk.pause = [:]; last?.cancel(); task = nil; ready = false; t.close(); await last?.value
        let rest = others.map { Self.out($0) }, ok = await Self.out(t, within: 15).value; var all = ok; for x in rest { let b = await x.value; all = all && b }; return all
    }
    /// A key that is not needed any more, at a centre where it stood for the person.
    @discardableResult private static func out(_ t: TgTalk, within: Double = 10) -> Task<Bool, Never> { t.came = nil; t.missed = nil; return Task { defer { t.close() }; guard let r = try? await t.call("auth.logOut", within: within), r.name == "auth.loggedOut" else { return false }; _ = try? await t.call("destroy_auth_key", within: 2); return true } }
}

/// The way in, step by step: number, code, and for some a password. The code goes to Telegram only; the password never leaves the iPhone, only a proof that one knows it.
@MainActor final class TgDoor {
    enum Step: Equatable { case code(String), password(String?), done }
    private(set) var step = Step.code("")
    /// Kept while the person looks up the code in another app.
    static var open: TgDoor?
    private let egg: Egg, app: TgApp, phone: String, book: ChatBook; private var talk: TgTalk, hash = "", mail = false
    private init(_ e: Egg, _ a: TgApp, _ p: String, _ t: TgTalk, _ b: ChatBook) { egg = e; app = a; phone = p; talk = t; book = b }

    static func begin(_ number: String, _ app: TgApp, _ book: ChatBook, _ egg: Egg) async throws -> TgDoor {
        let p = number.filter(\.isNumber), n = number.trimmingCharacters(in: .whitespaces); guard n.hasPrefix("+") || n.hasPrefix("00"), (8...17).contains(p.count) else { throw ChatError.bad("Schreib die Nummer mit der Vorwahl des Landes, zum Beispiel +41 79 …") }; let phone = n.hasPrefix("00") ? String(p.dropFirst(2)) : p
        guard ChatWeb.open(egg) else { throw ChatError.barred }; guard !book.accounts.contains(where: { $0.id == "telegram" }) else { throw ChatError.bad("Schon angemeldet") }; open?.cancel(); var dc = 2
        for _ in 0..<4 {
            guard let place = TgPlace.of(dc) else { throw TgFault.wrong }; let d = TgDoor(egg, app, phone, TgTalk(try await TgShake.run(egg, place), app, egg), book)
            do { try d.came(try await d.talk.call("auth.sendCode", ["phone_number": .text(phone), "api_id": .int(Int64(app.id)), "api_hash": .text(app.hash), "settings": .thing("codeSettings", [:])], within: 40)); if d.step != .done { open = d }; return d }
            catch let e as TgFault { if e == .said(401, "SESSION_PASSWORD_NEEDED") { try await d.lock(); open = d; return d }; d.talk.close(); guard let to = e.number("PHONE_MIGRATE_") ?? e.number("NETWORK_MIGRATE_") ?? e.number("USER_MIGRATE_"), to != dc else { throw e }; dc = to } catch { d.talk.close(); throw error }
        }
        throw TgFault.lost
    }
    private func came(_ r: Tl) throws {
        if r.name == "auth.sentCodeSuccess", let a = r["authorization"] { try enter(a); return }; guard r.name == "auth.sentCode", let h = r.text("phone_code_hash"), let t = r["type"] else { throw ChatError.bad("Telegram verlangt dafür seine eigene App") }; hash = h; mail = false
        switch t.name {
        case "auth.sentCodeTypeApp": step = .code("Der Code steht in deiner Telegram-App, im Chat «Telegram»."); case "auth.sentCodeTypeSms", "auth.sentCodeTypeSmsWord", "auth.sentCodeTypeSmsPhrase": step = .code("Der Code kommt als SMS."); case "auth.sentCodeTypeCall": step = .code("Telegram ruft dich an und sagt den Code.")
        case "auth.sentCodeTypeEmailCode": mail = true; step = .code("Der Code kommt per E-Mail an \(ChatText.clean(t.text("email_pattern") ?? "deine Adresse")).")
        default: throw ChatError.bad("Telegram schickt den Code diesmal nur an seine eigene App. Melde dich zuerst dort an, dann geht es hier.") }
    }
    /// The next way to send the code, if Telegram offers one.
    func again() async throws { guard ChatWeb.open(egg) else { throw ChatError.barred }; try came(try await talk.call("auth.resendCode", ["phone_number": .text(phone), "phone_code_hash": .text(hash)], within: 40)) }
    func code(_ c: String) async throws {
        let c = c.trimmingCharacters(in: .whitespaces); var d: [String: Tl] = ["phone_number": .text(phone), "phone_code_hash": .text(hash)]; if mail { d["email_verification"] = .thing("emailVerificationCode", ["code": .text(c)]) } else { d["phone_code"] = .text(c.contains(where: \.isLetter) ? c : c.filter(\.isNumber)) }
        do { let r = try await talk.call("auth.signIn", d); guard r.name == "auth.authorization" else { throw ChatError.bad("Zu dieser Nummer gibt es kein Konto. Eröffne es zuerst in der Telegram-App.") }; try enter(r) } catch let e as TgFault { guard e == .said(401, "SESSION_PASSWORD_NEEDED") else { throw e }; try await lock() }
    }
    private func lock() async throws { step = .password(try await talk.call("account.getPassword").text("hint").flatMap { ChatText.name($0) }) }
    /// The numbers for the proof are asked for anew each time: Telegram takes each of them once.
    func password(_ w: String) async throws {
        let p = try await talk.call("account.getPassword"); guard let a = p["current_algo"], a.name.hasPrefix("passwordKdfAlgoSHA256"), let s1 = a["salt1"]?.data, let s2 = a["salt2"]?.data, let n = a["p"]?.data, let b = p["srp_B"]?.data, let id = p["srp_id"] else { throw ChatError.bad("Diese Art Passwort kennt das Ei nicht") }; let g = a.num("g")
        guard let r = await Task.detached(operation: { TgMath.srp(w, salt1: s1, salt2: s2, g: g, p: n, b: b) }).value else { throw TgFault.wrong }; try enter(try await talk.call("auth.checkPassword", ["password": .thing("inputCheckPasswordSRP", ["srp_id": id, "A": .bytes(r.a), "M1": .bytes(r.m1)])]))
    }
    private func enter(_ r: Tl) throws {
        guard r.name == "auth.authorization", let u = r["user"], u.name == "user", let n = u.int("id") else { throw TgFault.wrong }; guard ChatWeb.open(egg), !book.accounts.contains(where: { $0.id == "telegram" }) else { let t = talk; Task { _ = try? await t.call("auth.logOut", within: 10); t.close() }; throw ChatError.barred }
        let name = ChatText.name([u.text("first_name"), u.text("last_name")].compactMap { $0 }.joined(separator: " ")) ?? "Telegram", k = ChatTelegram.Key(talk: talk.key, app: app, user: n, name: name); Secret.set(ChatTelegram.slot, String(data: try JSONEncoder().encode(k), encoding: .utf8)); talk.close(); step = .done; Self.open = nil; book.add(ChatTelegram(k, talk))
    }
    func cancel() { let t = talk, d: [String: Tl] = ["phone_number": .text(phone), "phone_code_hash": .text(hash)]; if Self.open === self { Self.open = nil }; guard step != .done else { return }; Task { if t.alive, !d["phone_code_hash"]!.data!.isEmpty { _ = try? await t.call("auth.cancelCode", d, within: 5) }; t.close() } }
}

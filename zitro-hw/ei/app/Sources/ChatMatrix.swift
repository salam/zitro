import Foundation

/// Matrix, over its open client-server interface (spec.matrix.org), at any home server. Sign-in with a password.
/// Encrypted rooms need the official library, which is not in here: they are shown as such, and nothing is ever written into them.
@MainActor final class ChatMatrix: ChatAccount {
    /// One value in the keychain: the key can never be used with another server than the one that gave it.
    struct Key: Codable { var server, user, device, token: String }
    /// What somebody in the room says about a bridge. It counts only if that is the bot itself and the person has confirmed this bot in the settings: on a big public
    /// server strangers share one's domain, and with such a mark they could hide somebody from a room or pass it off as another service.
    struct Bridge: Codable { var service, bot: String }
    /// What is known of a room. The server sends each of these only once.
    struct Room: Codable { var name: String?, alias: String?, heroes: [String] = [], count = 0, people: [String: String] = [:], locked = false, bridges: [String: Bridge] = [:] }
    struct Past: Codable { var since: String?, rooms: [String: Room] = [:], invites: [String] = [], trusted: [String]? }
    static let slot = "chatMatrix"
    static var saved: ChatMatrix? { guard let s = Secret.get(slot), let k = try? JSONDecoder().decode(Key.self, from: Data(s.utf8)), ChatWeb.base(k.server) != nil else { return nil }; return ChatMatrix(k) }

    let id = "matrix", can: ChatAbility = [.ticks, .marks]; var name: String { key.user }
    private(set) var problem: String?, fresh = false
    private let key: Key; private var gone = false, task: Task<Void, Never>?, past: Past?, limit = 20; private weak var book: ChatBook?
    init(_ k: Key) { key = k }
    private func live(_ egg: Egg) -> Bool { !gone && !Task.isCancelled && ChatWeb.open(egg) }

    // ---- listening
    func start(_ b: ChatBook, _ egg: Egg) {
        guard task == nil, !gone else { return }; book = b; fresh = false; open(b)
        task = Task { [weak self] in
            var wait = 2.0
            while let self, self.live(egg) {
                do { try await self.sync(egg); wait = 2; self.problem = nil; self.fresh = true } catch {
                    guard !Task.isCancelled, !self.gone else { return }; if case ChatError.large = error, self.limit > 3 { self.limit = 3; continue }
                    self.problem = ChatWeb.brief(error); self.fresh = true; egg.dirty = true; if case ChatError.out = error { return }; if case ChatError.large = error { return }          // would be as much again each time; goes on when Chat is opened anew
                    try? await Task.sleep(for: .seconds(wait)); wait = min(60, wait * 2)
                }
            }
        }
    }
    private func open(_ b: ChatBook) { if past == nil { past = b.past[id].flatMap { try? JSONDecoder().decode(Past.self, from: $0) } ?? Past() } }
    func stop() { task?.cancel(); task = nil }

    // ---- bridges
    /// The bots that say they are a bridge, for the settings: who, for what, and whether the person has confirmed them.
    func bridges(_ b: ChatBook) -> [(bot: String, services: [String], on: Bool)] {
        open(b); var l: [String: Set<String>] = [:]; for x in past!.rooms.values.flatMap(\.bridges.values) { l[x.bot, default: []].insert(x.service) }; for x in past!.trusted ?? [] where l[x] == nil { l[x] = [] }
        return l.sorted { $0.key < $1.key }.map { ($0.key, $0.value.sorted(), past!.trusted?.contains($0.key) == true) }
    }
    /// The chats that are already there change their name and mark at once.
    func trust(_ bot: String, _ on: Bool, _ b: ChatBook) {
        guard !gone else { return }; open(b); var p = past!; p.trusted = (p.trusted ?? []).filter { $0 != bot } + (on ? [bot] : []); past = p
        b.merge(id) { for (rid, r) in p.rooms { if let i = b.at("matrix:" + rid) { label(&b.threads[i], r, p) } }; return (false, try? JSONEncoder().encode(p)) }
    }
    /// The server holds the answer back until something happens, at most 25 seconds.
    private func sync(_ egg: Egg) async throws {
        let since = past?.since, kinds = ["m.room.name", "m.room.canonical_alias", "m.room.encryption", "m.room.member", "m.bridge", "uk.half-shot.bridge"]
        let filter: [String: Any] = ["presence": ["types": [String]()], "account_data": ["types": [String]()], "room": ["account_data": ["types": [String]()], "ephemeral": ["types": ["m.typing", "m.receipt"]], "state": ["types": kinds, "lazy_load_members": true], "timeline": ["types": kinds + ["m.room.message", "m.room.encrypted", "m.reaction", "m.room.redaction"], "limit": limit, "lazy_load_members": true]]]
        var q = "v3/sync?set_presence=offline&timeout=\(since != nil && fresh ? 25000 : 0)&filter=" + ChatWeb.code(String(decoding: try JSONSerialization.data(withJSONObject: filter, options: .sortedKeys), as: UTF8.self)); if let since { q += "&since=" + ChatWeb.code(since) }
        let r = try await ask(egg, "GET", q, most: 4_000_000, timeout: since == nil ? 120 : 60); try await egg.net.pay(r.data.count); guard live(egg), var p = past, let book else { throw CancellationError() }
        let j = r.json; guard let next = ChatJson.text(j["next_batch"], 4000) else { throw ChatError.failed }; p.since = next
        book.merge(id) { let w = take(ChatJson.dict(j["rooms"]), &p, first: since == nil, book); return (w, try? JSONEncoder().encode(p)) }; past = p; egg.dirty = true
    }
    private func ask(_ egg: Egg, _ method: String, _ path: String, _ body: [String: Any]? = nil, most: Int = 200_000, timeout: Double = 20) async throws -> ChatReply {
        guard !gone else { throw ChatError.out }; let r = try await ChatWeb.ask(egg, method, key.server + "/_matrix/client/" + path, body, key: key.token, most: most, timeout: timeout); guard !(200..<300).contains(r.code) else { return r }
        let code = r.json["errcode"] as? String; if r.code == 401, code == "M_UNKNOWN_TOKEN" { throw ChatError.out }; if r.code == 404, code == "M_NOT_FOUND" { return r }
        if r.code == 429 { let ms = ChatJson.int(r.json["retry_after_ms"], 1000...60_000) ?? 5000; if method == "GET" { try await Task.sleep(for: .milliseconds(ms)) }; throw ChatError.busy }
        throw r.code >= 500 ? ChatError.unclear : ChatError.failed
    }

    // ---- what came
    private func domain(_ user: String) -> Substring { user.firstIndex(of: ":").map { user[user.index(after: $0)...] } ?? "" }
    /// How somebody is called in a room; the address where there is no name, and both where two bear the same.
    private func called(_ u: String, _ r: Room) -> String { guard let n = r.people[u], !n.isEmpty else { return ChatText.name(u) ?? "Unbekannt" }; return r.people.contains { $0.key != u && $0.value.lowercased() == n.lowercased() } ? "\(n) (\(ChatText.clean(u)))" : n }
    private func take(_ rooms: [String: Any], _ p: inout Past, first: Bool, _ book: ChatBook) -> Bool {
        var wrote = false
        for (r, _) in ChatJson.dict(rooms["leave"]) { p.rooms[r] = nil; p.invites.removeAll { $0 == r }; book.threads.removeAll { $0.by == id && $0.room == r } }
        for (r, _) in ChatJson.dict(rooms["invite"]).prefix(50) where r.utf8.count < 256 && !p.invites.contains(r) && p.invites.count < 50 { p.invites.append(r) }          // never accepted here
        for (r, x) in ChatJson.dict(rooms["join"]).prefix(1000) where r.utf8.count < 256 && (p.rooms[r] != nil || p.rooms.count < 1000) { p.invites.removeAll { $0 == r }; if room(r, ChatJson.dict(x), &p, first, book) { wrote = true } }
        return wrote
    }
    private func room(_ rid: String, _ x: [String: Any], _ p: inout Past, _ first: Bool, _ book: ChatBook) -> Bool {
        let known = p.rooms[rid] != nil; var r = p.rooms[rid] ?? Room(); let sum = ChatJson.dict(x["summary"]), line = ChatJson.dict(x["timeline"]), events = ChatJson.list(line["events"], 200)
        if let h = sum["m.heroes"] as? [Any] { r.heroes = h.prefix(6).compactMap { ChatJson.text($0) } }
        if let n = ChatJson.int(sum["m.joined_member_count"], 0...1_000_000) { r.count = n + (ChatJson.int(sum["m.invited_member_count"], 0...1_000_000) ?? 0) }
        for e in ChatJson.list(ChatJson.dict(x["state"])["events"]) + events { state(e, &r) }; p.rooms[rid] = r
        let tid = "matrix:" + rid, at: Int; if let i = book.at(tid) { at = i } else { book.threads.append(ChatThread(id: tid, name: "", face: "", kind: .group, list: [], by: id, room: rid)); at = book.threads.count - 1 }
        var t = book.threads[at]; let old = t.list.count; label(&t, r, p)
        if line["limited"] as? Bool == true, known, old > 0 { t.list.append(ChatMessage(who: t.name, at: ChatJson.time(events.first?["origin_server_ts"]), seen: true, info: "Hier fehlen Nachrichten: Es kamen zu viele, seit Chat zuletzt offen war.")) }
        var new: [UUID] = []; for e in events { if let m = message(e, r, &t) { new.append(m) } }
        if first || !known { let n = ChatJson.int(ChatJson.dict(x["unread_notifications"])["notification_count"], 0...1000) ?? 0; for m in new.dropLast(n) { if let j = t.list.firstIndex(where: { $0.id == m }) { t.list[j].seen = true } } }
        for e in ChatJson.list(ChatJson.dict(x["ephemeral"])["events"], 50) { passing(e, r, &t) }
        book.threads[at] = t; return !first && known && !new.isEmpty
    }
    /// What the chat is called, whose mark it bears and how many are in it. Only a confirmed bot is left out of the count, and only where it really is in the room.
    private func label(_ t: inout ChatThread, _ r: Room, _ p: Past) {
        let mine = r.bridges.sorted { $0.key < $1.key }.map(\.value).filter { p.trusted?.contains($0.bot) == true }, all = Set(r.heroes).union(r.people.keys), bots = Set(mine.map(\.bot)).intersection(all)
        let others = (r.heroes.isEmpty ? r.people.keys.sorted() : r.heroes).filter { $0 != key.user && !bots.contains($0) }, pair = r.count - bots.count == 2
        t.service = mine.first?.service ?? id; t.kind = pair ? .person : .group; if r.locked { t.lock = true }
        t.name = ChatService.plain(r.name ?? r.alias ?? (others.isEmpty ? "Leerer Chat" : others.prefix(3).map { called($0, r) }.joined(separator: ", ")))
        t.whom = pair ? others.first.map { ChatText.clean($0) } : r.alias ?? "\(r.count) Personen"; t.face = "@" + (t.name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "#")
    }
    private func state(_ e: [String: Any], _ r: inout Room) {
        guard let k = e["state_key"] as? String, k.utf8.count < 400, let type = e["type"] as? String, let who = ChatJson.text(e["sender"]) else { return }; let c = ChatJson.dict(e["content"])
        switch type {
        case "m.room.name": r.name = ChatText.name(c["name"])
        case "m.room.canonical_alias": r.alias = ChatText.name(c["alias"])
        case "m.room.encryption": r.locked = true                 // can be switched on only; no later state takes it back
        case "m.room.member": if ["join", "invite"].contains(c["membership"] as? String) { if r.people[k] != nil || r.people.count < 300 { r.people[k] = ChatText.name(c["displayname"]).map(ChatService.plain) ?? "" } } else { r.people[k] = nil }
        // Anybody with rights in a room can write this. Kept is only what a bot on one's own server says about itself; whether it is one's own, the person says.
        case "m.bridge", "uk.half-shot.bridge":
            let key = type + "|" + k; guard domain(who) == domain(self.key.user), !domain(who).isEmpty, ChatJson.text(c["bridgebot"]) == who, let p = ChatJson.text(ChatJson.dict(c["protocol"])["id"]) else { r.bridges[key] = nil; return }
            if r.bridges[key] != nil || r.bridges.count < 5 { r.bridges[key] = Bridge(service: ChatService.bridged(p), bot: who) }
        default: break }
    }
    /// The message that came in, if it is one of somebody else.
    private func message(_ e: [String: Any], _ r: Room, _ t: inout ChatThread) -> UUID? {
        guard let type = e["type"] as? String, let from = ChatJson.text(e["sender"]), let eid = ChatJson.text(e["event_id"]) else { return nil }; let c = ChatJson.dict(e["content"]), mine = from == key.user, rel = ChatJson.dict(c["m.relates_to"]), who = mine ? "" : called(from, r)
        switch type {
        case "m.room.redaction":                                   // the home server lets only those through who may
            guard let x = ChatJson.text(e["redacts"]) ?? ChatJson.text(c["redacts"]) else { return nil }
            for j in t.list.indices { if t.list[j].remote == x { t.list[j].text = ""; t.list[j].info = "Gelöscht"; t.list[j].file = nil; t.list[j].marks = nil } else { t.list[j].marks?.removeAll { $0.remote == x } } }; return nil
        case "m.reaction":
            guard let x = ChatJson.text(rel["event_id"]), let s = ChatText.name(rel["key"]), let j = t.list.firstIndex(where: { $0.remote == x }) else { return nil }; let sign = ChatText.cap(s, 8)
            var l = t.list[j].marks ?? []; l.removeAll { $0.sign == sign && (mine ? $0.who.isEmpty : $0.from == from) }; l.append(ChatMark(who: who, sign: sign, from: from, remote: eid)); t.list[j].marks = Array(l.suffix(30)); return nil
        case "m.room.encrypted": t.lock = true
        case "m.room.message": break
        default: return nil }
        if type == "m.room.message", rel["rel_type"] as? String == "m.replace" {          // corrected, by the one who wrote it
            if let x = ChatJson.text(rel["event_id"]), let j = t.list.firstIndex(where: { $0.remote == x && ($0.from ?? key.user) == from }) { (t.list[j].text, t.list[j].info) = Self.words(ChatJson.dict(c["m.new_content"]), called(from, r)); t.list[j].file = Self.file(ChatJson.dict(c["m.new_content"])) }; return nil
        }
        if t.list.contains(where: { $0.remote == eid }) { return nil }
        if mine, let x = (ChatJson.dict(e["unsigned"])["transaction_id"] as? String).flatMap(UUID.init), let j = t.list.firstIndex(where: { $0.id == x }) { t.list[j].remote = eid; t.list[j].from = from; if [.waiting, .unclear, .failed].contains(t.list[j].state) { t.list[j].state = .sent }; return nil }
        guard type == "m.room.encrypted" || !c.isEmpty else { return nil }; let (text, info) = type == "m.room.encrypted" ? ("", "Verschlüsselt, hier nicht lesbar") : Self.words(c, called(from, r))
        let m = ChatMessage(who: who, text: text, at: ChatJson.time(e["origin_server_ts"]), state: mine ? .sent : nil, remote: eid, from: from, info: info, file: type == "m.room.encrypted" ? nil : Self.file(c)); t.list.append(m); if mine { t.wrote = max(t.wrote ?? .distantPast, m.at); return nil }; return m.id
    }
    /// Words as words; of everything else only what it is. Nothing is fetched.
    private static func words(_ c: [String: Any], _ who: String) -> (String, String?) {
        var b = ChatText.cap(c["body"] as? String ?? "", 4000); let type = c["msgtype"] as? String
        if !ChatJson.dict(ChatJson.dict(c["m.relates_to"])["m.in_reply_to"]).isEmpty, b.hasPrefix("> ") { b = b.components(separatedBy: "\n").drop { $0.hasPrefix(">") }.joined(separator: "\n") }          // the quoted one stands above anyway
        b = ChatText.clean(b).trimmingCharacters(in: .whitespaces)
        if let w = ["m.image": "Bild", "m.video": "Video", "m.audio": "Ton", "m.file": "Datei", "m.sticker": "Bild"][type ?? ""] { let f = c["filename"] as? String; let x = file(c); return (f != nil && f != c["body"] as? String ? b : "", x.map { ChatFile.line(w, $0.name) } ?? "\(w), nicht geladen") }
        switch type { case "m.text", "m.notice": return b.isEmpty ? ("", "Leere Nachricht") : (b, nil); case "m.emote": return (who + " " + b, nil); case "m.location": return ("", "Ein Ort, hier nicht gezeigt"); default: return ("", "Kann das Ei nicht zeigen") }
    }
    /// A file the viewers of the egg may be able to show. In encrypted rooms it has no open address, and there is none here.
    private static func file(_ c: [String: Any]) -> ChatFile? {
        guard ["m.image", "m.audio", "m.file", "m.sticker"].contains(c["msgtype"] as? String ?? ""), let u = ChatJson.text(c["url"]), address(u) != nil else { return nil }; let i = ChatJson.dict(c["info"]), n = ChatText.name(c["filename"]) ?? ChatText.name(c["body"]) ?? ""
        let f = ChatFile(key: u, name: n, mime: ChatJson.text(i["mimetype"], 100) ?? "", size: ChatJson.int(i["size"], 0...2_000_000_000) ?? 0); return FileItem(f.name, f.mime, size: f.size) { _ in Data() }.kind == nil && !["", "application/octet-stream"].contains(f.mime) ? nil : f }
    /// "mxc://server/id"
    private static func address(_ u: String) -> (String, String)? { u.wholeMatch(of: /mxc:\/\/([A-Za-z0-9.:\-\[\]]{1,230})\/([A-Za-z0-9_\-]{1,200})/).map { (String($0.1), String($0.2)) } }
    /// Newer servers want the key for it; older ones only know the old address, which needs none.
    func fetch(_ f: ChatFile, _ egg: Egg, _ progress: (Double) -> Void) async throws -> Data {
        guard !gone, let (s, i) = Self.address(f.key) else { throw ChatError.failed }; let path = "/download/\(ChatWeb.code(s))/\(ChatWeb.code(i))"; func get(_ u: String, _ k: String?) async throws -> ChatReply { try await ChatWeb.ask(egg, "GET", key.server + u + path, key: k, most: FileItem.most, timeout: 60, follows: true) }
        var r = try await get("/_matrix/client/v1/media", key.token); if r.code == 404, r.json["errcode"] as? String == "M_UNRECOGNIZED" { r = try await get("/_matrix/media/v3", nil) }; guard r.code == 200 else { throw ChatError.failed }
        let n = r.data.count; var at = 0; while at < n { let p = min(100_000, n - at); try await egg.net.pay(p); at += p; progress(Double(at) / Double(n)) }; guard !gone, ChatWeb.open(egg) else { throw ChatError.barred }; return r.data }
    private func passing(_ e: [String: Any], _ r: Room, _ t: inout ChatThread) {
        let c = ChatJson.dict(e["content"]); guard e["type"] as? String == "m.receipt" else { if e["type"] as? String == "m.typing" { t.typing = (c["user_ids"] as? [Any] ?? []).prefix(20).compactMap { ChatJson.text($0) }.first { $0 != key.user }.map { called($0, r) } }; return }
        for (x, v) in c.prefix(200) { guard let j = t.list.lastIndex(where: { $0.remote == x }) else { continue }
            let who = Set((ChatJson.dict(ChatJson.dict(v)["m.read"]).keys).prefix(200)).union(ChatJson.dict(ChatJson.dict(v)["m.read.private"]).keys.prefix(200)), other = t.kind == .person && who.contains { $0 == t.whom }
            for i in 0...j { if who.contains(key.user), !t.list[i].mine { t.list[i].seen = true }; if other, t.list[i].mine, [.sent, .delivered].contains(t.list[i].state) { t.list[i].state = .read } } }
    }

    // ---- writing
    /// Asked again right before each message: if the room was encrypted a moment ago, nothing goes out. Only the clear answer «there is no such setting» lets it through.
    private func plain(_ room: String, _ thread: String, _ egg: Egg) async throws {
        let r = try await ask(egg, "GET", "v3/rooms/\(ChatWeb.code(room))/state/m.room.encryption/"); guard !gone else { throw ChatError.out }; if r.code == 404 { return }
        past?.rooms[room]?.locked = true; if let book, let i = book.at(thread) { book.threads[i].lock = true; book.past[id] = try? JSONEncoder().encode(past); book.save() }; throw ChatError.secret
    }
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State {
        guard !gone, let room = t.room, t.lock != true, past?.rooms[room]?.locked != true else { throw ChatError.secret }
        do { try await plain(room, t.id, egg) } catch ChatError.unclear { throw ChatError.failed }                      // it was only a question: nothing has gone out
        let path = "v3/rooms/\(ChatWeb.code(room))/send/"
        switch o {
        case .message(let m): let r = try await put(egg, path + "m.room.message/\(m.id.uuidString)", ["msgtype": "m.text", "body": m.text]); if let e = ChatJson.text(r.json["event_id"]) { book?.name(m.id, e, t.id) }
        case .mark(let s, let on): guard let x = t.list.first(where: { $0.id == on })?.remote else { throw ChatError.failed }; _ = try await put(egg, path + "m.reaction/\(UUID().uuidString)", ["m.relates_to": ["rel_type": "m.annotation", "event_id": x, "key": s]]) }
        return .sent
    }
    private func put(_ egg: Egg, _ path: String, _ body: [String: Any]) async throws -> ChatReply { do { let r = try await ask(egg, "PUT", path, body); guard r.code == 200 else { throw ChatError.failed }; return r } catch is CancellationError { throw ChatError.unclear } }

    // ---- signing in and out
    /// Where a password would go, before one is typed.
    struct Door { let user, server: String; var host: String { URL(string: server)?.host ?? "" } }
    static func find(_ user: String, _ egg: Egg) async throws -> Door {
        let u = user.trimmingCharacters(in: .whitespaces).lowercased(); guard let m = u.wholeMatch(of: /@?([a-z0-9._=\/+\-]{1,200}):([a-z0-9.\-]{1,200}(?::[0-9]{1,5})?)/) else { throw ChatError.bad("So sieht eine Adresse aus: @name:server.ch") }
        let host = String(m.2); var base = ChatWeb.front(host); let w = try await ChatWeb.ask(egg, "GET", base + "/.well-known/matrix/client", most: 50_000, follows: true)
        if w.code == 200 { guard let b = ChatJson.text(ChatJson.dict(w.json["m.homeserver"])["base_url"], 300), let s = ChatWeb.base(b) else { throw ChatError.bad("Der Server nennt keine sichere Adresse") }; base = s.absoluteString }
        let v = try await ChatWeb.ask(egg, "GET", base + "/_matrix/client/versions", most: 50_000); guard v.code == 200, v.json["versions"] is [Any] else { throw ChatError.bad("Hier antwortet kein Matrix-Server") }
        let l = try await ChatWeb.ask(egg, "GET", base + "/_matrix/client/v3/login", most: 50_000); guard l.code == 200, ChatJson.list(l.json["flows"], 50).contains(where: { $0["type"] as? String == "m.login.password" }) else { throw ChatError.bad("Dieser Server lässt nur die Anmeldung im Browser zu. Die kann das Ei noch nicht.") }
        return Door(user: "@\(m.1):\(host)", server: base)
    }
    static func enter(_ d: Door, _ password: String, _ book: ChatBook, _ egg: Egg) async throws {
        guard !book.accounts.contains(where: { $0.id == "matrix" }) else { throw ChatError.bad("Schon angemeldet") }
        let r = try await ChatWeb.ask(egg, "POST", d.server + "/_matrix/client/v3/login", ["type": "m.login.password", "identifier": ["type": "m.id.user", "user": d.user], "password": password, "initial_device_display_name": "Zitro Ei"], most: 50_000)
        if r.code == 403 { throw ChatError.bad("Name oder Passwort stimmt nicht") }; if r.code == 429 { throw ChatError.bad("Zu viele Versuche. Warte ein paar Minuten.") }
        guard r.code == 200, let token = ChatJson.text(r.json["access_token"], 4000), let device = ChatJson.text(r.json["device_id"]) else { throw ChatError.bad("Anmeldung nicht möglich") }
        let a = ChatMatrix(Key(server: d.server, user: d.user, device: device, token: token))                     // a different server in the answer is not followed
        guard r.json["user_id"] as? String == d.user else { _ = await a.leave(egg); throw ChatError.bad("Der Server hat ein anderes Konto geöffnet") }
        guard ChatWeb.open(egg), !book.accounts.contains(where: { $0.id == "matrix" }) else { _ = await a.leave(egg); throw ChatError.barred }
        Secret.set(slot, String(data: try JSONEncoder().encode(a.key), encoding: .utf8)); book.add(a)
    }
    func leave(_ egg: Egg) async -> Bool {
        gone = true; stop(); if let book = book ?? (ChatBook.shared.accounts.contains { $0 === self } ? ChatBook.shared : nil) { Secret.set(Self.slot, nil); book.remove(id) }; past = nil
        return (try? await ChatWeb.ask(egg, "POST", key.server + "/_matrix/client/v3/logout", [:], key: key.token))?.code == 200
    }
    var invites: Int { past?.invites.count ?? 0 }
}

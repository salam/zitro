import XCTest
import Network
import Security
@testable import ZitroEi

/// Plays Telegram on this machine: makes keys, talks encrypted, knows a few people, and keeps the counters the way core.telegram.org/api/updates tells. It is strict with the client and writes down each
/// mistake in `faults`. And it can lie, lose, repeat and blow up. Its RSA key is made anew for each run, so there is no secret key in the source.
final class TinyTelegram: @unchecked Sendable {
    enum Trick { case none, nonce, server, pq, unknownKey, prime, small, hash, proof, giant, tiny, time }
    final class Line { let c: NWConnection; var into: TgMath.Stream?, out: TgMath.Stream?, have = Data(), key: Data?, session: Int64 = 0, nonce = Data(), server = Data(), new = Data(), a = Data(), dc = 0, last: Int64 = 0, asked: [Int64] = [], count: Int32 = 0; init(_ c: NWConnection) { self.c = c } }
    struct Known { let key: Data, dc: Int; var salt: Int64, user = false, greeted = false, sessions: Set<Int64> = [] }
    struct Event { let pts: Int, n: Int, update: Tl }
    static let secret: SecKey = SecKeyCreateRandomKey([kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits: 2048] as CFDictionary, nil)!
    static let lock = TgMath.Lock((SecKeyCopyExternalRepresentation(SecKeyCopyPublicKey(secret)!, nil)! as Data).base64EncodedString())!
    /// The methods too are kinds for it: it has to read what the egg asks.
    static let asks = TlBook(try! String(contentsOf: Bundle.main.url(forResource: "telegram", withExtension: "tl")!, encoding: .utf8).split(separator: "\n").filter { !$0.hasPrefix("---") }.joined(separator: "\n"))
    private let l: NWListener, q = DispatchQueue(label: "tiny-telegram"), book = TlBook.shared; private(set) var port = 0
    private(set) var lines: [Line] = [], known: [Data: Known] = [:]
    // what the tests turn
    var trick = Trick.none, faults: [String] = [], got: [Tl] = [], home = 2, code = "12345", password: String?, hint: String?, lose = false, refuse: [String: (Int, String)] = [:], squeeze = false, ahead = 0.0, names = true, next = "auth.sentCodeTypeApp", tooLong = false, slice = 100, mute: Set<String> = [], blob = Data(), blobHome = 2, blobRef = "alt", behind: Set<String> = [], most = 100, out: [Int] = [], silentHome = false
    // what it knows
    let me: Int64 = 1000; var users: [Int64: Tl] = [:], chats: [String: Tl] = [:], box: [String: [Tl]] = [:], events: [Event] = [], channels: [String: [Event]] = [:], pts = 10, seq = 1, number = 100, randoms: Set<Int64> = [], read: [String: (Int, Int)] = [:], marks: [Int: Tl] = [:]
    private var b = Data(), srp: Int64 = 0; private let salt1 = Data("erstes Salz".utf8), salt2 = Data("zweites Salz".utf8)

    init() async throws {
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); let o = NWProtocolWebSocket.Options(); o.autoReplyPing = true; o.setClientRequestHandler(DispatchQueue(label: "h")) { s, _ in NWProtocolWebSocket.Response(status: s.contains("binary") ? .accept : .reject, subprotocol: "binary") }
        p.defaultProtocolStack.applicationProtocols.insert(o, at: 0); l = try NWListener(using: p); l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.q); let x = Line(c); self.lines.append(x); self.listen(x) }; l.start(queue: q)
        for _ in 0..<100 where l.state != .ready { try await Task.sleep(for: .milliseconds(20)) }; port = Int(l.port?.rawValue ?? 0); let n = port; TgPlace.stand = { (1...5).contains($0) ? TgPlace(id: $0, url: "ws://127.0.0.1:\(n)/apiws", dc: Int32($0), locks: [Self.lock]) : nil }
        users[me] = full("user", ["id": .int(me), "self": .on, "first_name": "Ich", "access_hash": 1]); person(5, "Nora", nick: "nora"); person(6, "Beat"); person(7, "Fremder", contact: false); chats["c20"] = full("chat", ["id": 20, "title": "Familie", "participants_count": 4]); chats["h30"] = full("channel", ["id": 30, "access_hash": 333, "title": "Nachrichten", "broadcast": .on, "participants_count": 9000, "username": "nachrichten"]); chats["h31"] = full("channel", ["id": 31, "access_hash": 331, "title": "Quartier", "megagroup": .on])
    }
    func stop() { l.cancel(); q.sync { lines.forEach { $0.c.cancel() } }; TgPlace.stand = nil; Task { @MainActor in TgTalk.pause = [:] } }
    func set(_ f: () -> Void) { q.sync(execute: f) }
    func asked(_ n: String) -> [Tl] { q.sync { got.filter { $0.name == n } } }
    /// Inside `set`: one message from before the egg came, and the last thing said once more.
    func say2() { _ = write("u5", "Hoi", nil, false, true, 50, false, [:]) }
    func repeatLast(_ u: Tl) { push(all([u])) }
    func cut() { q.sync { for x in lines { x.c.cancel() }; lines = [] } }
    var open: Int { q.sync { lines.count } }

    /// Fields that the schema demands but that do not matter here.
    func full(_ n: String, _ d: [String: Tl] = [:]) -> Tl {
        var d = d; for f in book.byName[n]!.fields where f.of.isEmpty && f.kind != .flags && d[f.name] == nil {
            switch f.kind { case .int, .long: d[f.name] = 0; case .real: d[f.name] = .real(1); case .one("InputStickerSet"): d[f.name] = .thing("inputStickerSetEmpty", [:]); case .bytes: d[f.name] = ""; case .list: d[f.name] = []; case .one("ChatPhoto"): d[f.name] = .thing("chatPhotoEmpty", [:]); case .one("PeerNotifySettings"): d[f.name] = .thing("peerNotifySettings", [:]); case .one("PasswordKdfAlgo"): d[f.name] = .thing("passwordKdfAlgoUnknown", [:]); case .one("SecurePasswordKdfAlgo"): d[f.name] = .thing("securePasswordKdfAlgoUnknown", [:]); default: fatalError("\(n).\(f.name)") } }; return .thing(n, d)
    }
    func person(_ id: Int64, _ n: String, contact: Bool = true, nick: String? = nil) { var d: [String: Tl] = ["id": .int(id), "first_name": .text(n), "access_hash": .int(id * 11)]; if contact { d["contact"] = .on }; if let nick { d["username"] = .text(nick) }; users[id] = full("user", d) }
    static func peer(_ k: String) -> Tl { let n = Tl.int(Int64(k.dropFirst())!); return k.hasPrefix("u") ? .thing("peerUser", ["user_id": n]) : k.hasPrefix("c") ? .thing("peerChat", ["chat_id": n]) : .thing("peerChannel", ["channel_id": n]) }

    // ---- what happens in its world
    /// Somebody writes. `quiet`: the egg is not told, so that it has to notice the hole by itself.
    @discardableResult func say(_ k: String, _ t: String, from: Int64? = nil, out: Bool = false, quiet: Bool = false, ago: Double = 5, short: Bool = false, more: [String: Tl] = [:]) -> Int { q.sync { write(k, t, from, out, quiet, ago, short, more) } }
    private func write(_ k: String, _ t: String, _ from: Int64?, _ out: Bool, _ quiet: Bool, _ ago: Double, _ short: Bool, _ more: [String: Tl], random: Int64? = nil) -> Int {
        number += 1; var d: [String: Tl] = ["id": .int(Int64(number)), "peer_id": Self.peer(k), "date": .int(Int64(Date().timeIntervalSince1970 - ago)), "message": .text(t)]; if let f = out ? me : from { d["from_id"] = Self.peer("u\(f)") }; if out { d["out"] = .on }; d.merge(more) { $1 }
        let m = full(more["action"] == nil ? "message" : "messageService", d.filter { more["action"] == nil || $0.key != "message" }); box[k, default: []].append(m); let wide = k.hasPrefix("h"), e = event(k, full(wide ? "updateNewChannelMessage" : "updateNewMessage", ["message": m]), 1); if wide, quiet || !lines.contains(where: { $0.key.flatMap { known[TgMath.sha1($0).part(12, 8)]?.user } == true }) { behind.insert(k) }; guard !quiet else { return number }
        if short, !wide { let u: Tl = k.hasPrefix("u") ? full("updateShortMessage", ["id": .int(Int64(number)), "user_id": .int(Int64(k.dropFirst())!), "message": .text(t), "pts": .int(Int64(e.pts)), "pts_count": 1, "date": d["date"]!]) : full("updateShortChatMessage", ["id": .int(Int64(number)), "from_id": .int(from ?? 0), "chat_id": .int(Int64(k.dropFirst())!), "message": .text(t), "pts": .int(Int64(e.pts)), "pts_count": 1, "date": d["date"]!]); push(u) } else { push(all([e.update])) }; return number
    }
    /// Counts, remembers for who asks later, and puts the numbers into the update.
    private func event(_ k: String?, _ u: Tl, _ n: Int) -> Event {
        guard case .thing(let name, var d) = u else { fatalError() }; let c = k.flatMap { $0.hasPrefix("h") ? $0 : nil }, now = (c.map { channels[$0]?.last?.pts ?? 1 } ?? pts) + n; d["pts"] = .int(Int64(now)); d["pts_count"] = .int(Int64(n)); let e = Event(pts: now, n: n, update: .thing(name, d)); if let c { channels[c, default: []].append(e) } else { pts = now; events.append(e) }; return e
    }
    func change(_ k: String?, _ u: Tl, _ n: Int = 1, quiet: Bool = false) { q.sync { let e = event(k, u, n); if !quiet { push(all([e.update])) } } }
    func all(_ l: [Tl]) -> Tl { full("updates", ["updates": .list(l), "users": .list(Array(users.values)), "chats": .list(Array(chats.values)), "date": .int(Int64(Date().timeIntervalSince1970))]) }
    func tell(_ u: Tl) { q.sync { push(u) } }
    func short(_ u: Tl) { tell(full("updateShort", ["update": u])) }
    private func push(_ u: Tl) { guard let b = try? book.write(u) else { faults.append("cannot write \(u.name)"); return }; raw(b) }
    private func raw(_ b: Data, asks: Bool = true) { for x in lines where x.key.flatMap({ known[TgMath.sha1($0).part(12, 8)]?.user }) == true { put(x, b, asks) } }
    /// Bytes as they are, inside the encryption.
    func inject(_ b: Data) { q.sync { raw(b) } }
    /// A packet with one thing wrong about it.
    func forge(_ how: String, _ u: Tl) { q.sync { for x in lines { guard let k = x.key, let b = try? book.write(u) else { continue }; let now = Int64((Date().timeIntervalSince1970 + (how == "old" ? -400 : how == "future" ? 100 : 0)) * 4294967296) & ~3 | (how == "parity" ? 0 : 1)
        var d = seal(k, x, how == "session" ? 77 : x.session, now, b, pad: how == "pad" ? 2000 / 16 * 16 : 16, length: how == "length" ? 1 << 20 : nil); if how == "mark" { d[30] ^= 1 }; if how == "id" { d[0] ^= 1 }; frame(x, d); if how == "twice" { frame(x, d); frame(x, d) } } } }

    // ---- the line
    private func listen(_ x: Line) { x.c.receiveMessage { [weak self] d, _, _, e in guard let self, e == nil, let d, !d.isEmpty else { x.c.cancel(); self?.lines.removeAll { $0 === x }; return }; self.bytes(x, d); self.listen(x) } }
    private func bytes(_ x: Line, _ d: Data) {
        var d = d; if x.into == nil { guard d.count >= 64 else { faults.append("start"); return }; let h = d.part(0, 64), back = Data(h.reversed()); x.into = TgMath.Stream(h.part(8, 32), h.part(40, 16)); x.out = TgMath.Stream(back.part(8, 32), back.part(40, 16)); if x.into!.run(h).part(56, 4) != Data(repeating: 0xee, count: 4) { faults.append("cipher") }; d = d.part(64, d.count - 64) }
        x.have += x.into!.run(d); while x.have.count >= 4 { let n = Int(x.have.int(0)); guard n > 0, n < 1 << 20 else { faults.append("frame \(n)"); return }; guard x.have.count >= 4 + n else { return }; let p = x.have.part(4, n); x.have = x.have.part(4 + n, x.have.count - 4 - n); p.long(0) == 0 ? shake(x, p) : talk(x, p) }
    }
    private func frame(_ x: Line, _ d: Data) { x.c.send(content: x.out!.run(Data(le: Int32(d.count)) + d), contentContext: .init(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)]), completion: .contentProcessed { _ in }) }
    private func stamp(_ x: Line) -> Int64 { x.last = max(x.last + 4, Int64((Date().timeIntervalSince1970 + ahead) * 4294967296) & ~3 | 1); return x.last }

    // ---- making a key
    private func shake(_ x: Line, _ p: Data) {
        guard let t = try? Self.asks.read(p.part(20, p.count - 20), .any) else { faults.append("handshake not readable"); return }; if p.long(8) & 3 != 0 { faults.append("number of the message") }
        func say(_ u: Tl) { let b = try! book.write(u); frame(x, Data(count: 8) + Data(le: stamp(x)) + Data(le: Int32(b.count)) + b) }
        switch t.name {
        case "req_pq_multi": x.nonce = t["nonce"]!.data!; x.server = TgMath.random(16); if trick == .giant { x.c.send(content: x.out!.run(Data(le: Int32(0x7ffffff0))), contentContext: .init(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)]), completion: .contentProcessed { _ in }); return }; if trick == .tiny { frame(x, Data(le: Int32(-404))); return }
            say(.thing("resPQ", ["nonce": .bytes(trick == .nonce ? TgMath.random(16) : x.nonce), "server_nonce": .bytes(x.server), "pq": .bytes(trick == .pq ? Data(hex: "1FFFFFFFFFFFFFFF") : Data(hex: "17ED48941A08F981")), "server_public_key_fingerprints": [.int(trick == .unknownKey ? 42 : Self.lock.id)]]))
        case "req_DH_params":
            guard t["p"]?.data == Data(hex: "494C553B"), t["q"]?.data == Data(hex: "53911073"), t.int("public_key_fingerprint") == Self.lock.id, let r = SecKeyCreateDecryptedData(Self.secret, .rsaEncryptionRaw, t["encrypted_data"]!.data! as CFData, nil) as Data? else { faults.append("p, q or key"); return }
            let s = TgMod.pad(r, 256), aes = s.part(32, 224), temp = TgMath.xor(TgMath.sha256(aes), s.part(0, 32)), open = TgMath.ige(aes, key: temp, iv: Data(count: 32), encrypt: false)!, full = Data(open.part(0, 192).reversed()); guard TgMath.sha256(temp + full) == open.part(192, 32) else { faults.append("RSA_PAD"); return }
            var rd = TlBook.Reader(full); guard let i = try? book.read(&rd, .one("P_Q_inner_data")), i.name == "p_q_inner_data_dc", i["nonce"]?.data == x.nonce, i["server_nonce"]?.data == x.server, let new = i["new_nonce"]?.data else { faults.append("inner data"); return }; x.new = new; x.dc = i.num("dc"); x.a = TgMath.random(256); let m = TgMod(TgMath.known)!
            var d = try! book.write(.thing("server_DH_inner_data", ["nonce": .bytes(x.nonce), "server_nonce": .bytes(x.server), "g": trick == .prime ? 4 : 3, "dh_prime": .bytes(trick == .prime ? TelegramProtocolTests.unsafe : TgMath.known), "g_a": .bytes(trick == .small ? Data([1]) : m.power(Data([3]), x.a)), "server_time": .int(Int64(Date().timeIntervalSince1970 + ahead))])); d = TgMath.sha1(trick == .hash ? d + Data([1]) : d) + d; d += TgMath.random((16 - d.count % 16) % 16); let (k, iv) = pass(x)
            say(.thing("server_DH_params_ok", ["nonce": .bytes(x.nonce), "server_nonce": .bytes(trick == .server ? TgMath.random(16) : x.server), "encrypted_answer": .bytes(TgMath.ige(d, key: k, iv: iv, encrypt: true)!)]))
        case "set_client_DH_params":
            let (k, iv) = pass(x), o = TgMath.ige(t["encrypted_data"]!.data!, key: k, iv: iv, encrypt: false)!; var r = TlBook.Reader(o.part(20, o.count - 20)); guard let i = try? book.read(&r, .one("Client_DH_Inner_Data")), TgMath.sha1(o.part(20, r.at)) == o.part(0, 20), i["nonce"]?.data == x.nonce, let gb = i["g_b"]?.data, TgMath.inside(gb, TgMath.known) else { faults.append("g_b"); return }
            let key = TgMod(TgMath.known)!.power(gb, x.a), aux = TgMath.sha1(key).part(0, 8), proof = TgMath.sha1(x.new + Data([1]) + aux).part(4, 16); known[TgMath.sha1(key).part(12, 8)] = Known(key: key, dc: x.dc, salt: TgMath.xor(x.new.part(0, 8), x.server.part(0, 8)).long(0)); say(.thing("dh_gen_ok", ["nonce": .bytes(x.nonce), "server_nonce": .bytes(x.server), "new_nonce_hash1": .bytes(trick == .proof ? TgMath.random(16) : proof)]))
        default: faults.append("unexpected \(t.name)") }
    }
    private func pass(_ x: Line) -> (Data, Data) { let a = TgMath.sha1(x.new + x.server), b = TgMath.sha1(x.server + x.new); return (a + b.part(0, 12), b.part(12, 8) + TgMath.sha1(x.new + x.new) + x.new.part(0, 4)) }

    // ---- the encrypted talk
    private func seal(_ k: Data, _ x: Line, _ session: Int64, _ id: Int64, _ b: Data, pad: Int = 16, length: Int? = nil, seq: Int32 = 1) -> Data { var d = Data(le: known[TgMath.sha1(k).part(12, 8)]?.salt ?? 0) + Data(le: session) + Data(le: id) + Data(le: seq) + Data(le: Int32(length ?? b.count)) + b; d += TgMath.random(pad + (16 - d.count % 16) % 16); let m = TgMath.mark(k, d, 8), (a, iv) = TgMath.keys(k, m, 8); return TgMath.sha1(k).part(12, 8) + m + TgMath.ige(d, key: a, iv: iv, encrypt: true)! }
    private func put(_ x: Line, _ b: Data, _ asks: Bool) { guard let k = x.key else { return }; let s = x.count * 2 + (asks ? 1 : 0); if asks { x.count += 1 }; frame(x, seal(k, x, x.session, stamp(x), b, seq: s)) }
    private func put(_ x: Line, _ t: Tl, asks: Bool = false) { put(x, try! book.write(t), asks) }
    private func talk(_ x: Line, _ p: Data) {
        let id = p.part(0, 8); guard let k = known[id] else { frame(x, Data(le: Int32(-404))); return }; let m = p.part(8, 16), (a, iv) = TgMath.keys(k.key, m, 0), d = TgMath.ige(p.part(24, p.count - 24), key: a, iv: iv, encrypt: false)!; guard TgMath.mark(k.key, d, 0) == m else { faults.append("msg_key"); return }; x.key = k.key
        let salt = d.long(0), session = d.long(8), n = d.long(16), seq = d.int(24), len = Int(d.int(28)); if !(12...1024).contains(d.count - 32 - len) { faults.append("padding") }; if n & 3 != 0 || x.session == session && n <= x.asked.last ?? 0 { faults.append("number") }; x.session = session; x.asked.append(n); let b = d.part(32, len)
        if abs(Double(n >> 32) - Date().timeIntervalSince1970 - ahead) > 60 { put(x, .thing("bad_msg_notification", ["bad_msg_id": .int(n), "bad_msg_seqno": .int(Int64(seq)), "error_code": 16])); return }
        if salt != k.salt { put(x, .thing("bad_server_salt", ["bad_msg_id": .int(n), "bad_msg_seqno": .int(Int64(seq)), "error_code": 48, "new_server_salt": .int(k.salt)])); return }
        guard let t = try? Self.asks.read(b, .any) else { faults.append("not readable"); return }; let service = ["msgs_ack", "msg_resend_req"].contains(t.name); if service == (seq & 1 == 1) { faults.append("seq of \(t.name)") }; if t.name == "msgs_ack" { return }
        if t.name == "ping_delay_disconnect" { put(x, .thing("pong", ["msg_id": .int(n), "ping_id": t["ping_id"]!])); return }; if t.name == "destroy_auth_key" { return }
        var ask = t; if t.name == "invokeWithLayer" { guard t.num("layer") == 225, let i = t["query"], i.name == "initConnection", i.num("api_id") == 4711 else { faults.append("init"); return }; ask = i["query"]!; known[id]!.greeted = true } else if !k.greeted { faults.append("not greeted") }; got.append(ask)
        if mute.contains(ask.name) { return }; let fresh = known[id]!.sessions.insert(session).inserted, r: Tl; do { r = try answer(ask, x, id) } catch let e as Refuse { r = .thing("rpc_error", ["error_code": .int(Int64(e.code)), "error_message": .text(e.word)]) } catch { return }          // swallowed
        var w = try! book.write(r); if squeeze { w = Data(le: Int32(0x3072cfa1)) + Tl.pack(try! TelegramProtocolTests.zip(w)) }; w = Data(le: Int32(bitPattern: 0xf35c6d01)) + Data(le: n) + w; guard fresh else { put(x, w, true); return }
        // the first answer in a container together with the news of the new session, as the real one does
        let s = try! book.write(.thing("new_session_created", ["first_msg_id": .int(n), "unique_id": .int(TgMath.long()), "server_salt": .int(k.salt)])), i = stamp(x), j = stamp(x); x.count += 2; var all = Data(le: Int32(0x73f1f8dc)); all += Data(le: Int32(2)); for (n, d) in [(i, s), (j, w)] { all += Data(le: n); all += Data(le: Int32(1)); all += Data(le: Int32(d.count)); all += d }; put(x, all, false)
    }
    /// A new salt, as the real one has every half an hour.
    func turn() { q.sync { for k in known.keys { known[k]!.salt = TgMath.long() } } }
    func expel() { q.sync { for k in known.keys { known[k]!.user = false } } }
    func forgetKeys() { q.sync { known = [:]; for x in lines { x.c.cancel() }; lines = [] } }
    struct Refuse: Error { let code: Int, word: String }; private struct Swallow: Error {}

    // ---- the service
    private func room(_ p: Tl?) throws -> String {
        guard let p else { throw Refuse(code: 400, word: "PEER_ID_INVALID") }; switch p.name { case "inputPeerSelf": return "u\(me)"; case "inputPeerChat": return "c\(p.num("chat_id"))"
        case "inputPeerUser": guard users[p.int("user_id") ?? 0]?.int("access_hash") == p.int("access_hash") else { throw Refuse(code: 400, word: "PEER_ID_INVALID") }; return "u\(p.num("user_id"))"
        case "inputPeerChannel", "inputChannel": let k = "h\(p.num("channel_id"))"; guard chats[k]?.int("access_hash") == p.int("access_hash") else { throw Refuse(code: 400, word: "CHANNEL_INVALID") }; return k; default: throw Refuse(code: 400, word: "PEER_ID_INVALID") }
    }
    private func state() -> Tl { full("updates.state", ["pts": .int(Int64(pts)), "date": .int(Int64(Date().timeIntervalSince1970)), "seq": .int(Int64(seq))]) }
    private func dialog(_ k: String) -> Tl { let r = read[k] ?? (0, 0), l = box[k] ?? []; var d: [String: Tl] = ["peer": Self.peer(k), "top_message": .int(Int64(l.last?.num("id") ?? 0)), "read_inbox_max_id": .int(Int64(r.0)), "read_outbox_max_id": .int(Int64(r.1)), "unread_count": .int(Int64(l.filter { !$0.has("out") && $0.num("id") > r.0 }.count))]; if k.hasPrefix("h") { d["pts"] = .int(Int64(channels[k]?.last?.pts ?? 1)) }; return full("dialog", d) }
    private var people: [String: Tl] { ["users": .list(Array(users.values)), "chats": .list(Array(chats.values))] }
    private func enter(_ id: Data) -> Tl { known[id]!.user = true; return full("auth.authorization", ["user": users[me]!]) }
    private func answer(_ t: Tl, _ x: Line, _ id: Data) throws -> Tl {
        if let (c, w) = refuse[t.name] { throw Refuse(code: c, word: w) }; let dc = known[id]!.dc
        switch t.name {
        case "auth.sendCode", "auth.resendCode":
            if t.name == "auth.sendCode" { guard t.num("api_id") == 4711, t.text("api_hash") == String(repeating: "ab", count: 16) else { throw Refuse(code: 400, word: "API_ID_INVALID") }; guard t.text("phone_number") == "41791234567" else { throw Refuse(code: 400, word: "PHONE_NUMBER_INVALID") }; if dc != home { throw Refuse(code: 303, word: "PHONE_MIGRATE_\(home)") } }
            let w = t.name == "auth.resendCode" ? "auth.sentCodeTypeSms" : next; return full("auth.sentCode", ["type": full(w, w.hasSuffix("EmailCode") ? ["email_pattern": "i*@e.ch"] : [:]), "phone_code_hash": "hash"])
        case "auth.cancelCode": return .flag(true)
        case "auth.signIn": guard t.text("phone_code_hash") == "hash", (t.text("phone_code") ?? t["email_verification"]?.text("code")) == code else { throw Refuse(code: 400, word: "PHONE_CODE_INVALID") }; if password != nil { throw Refuse(code: 401, word: "SESSION_PASSWORD_NEEDED") }; return enter(id)
        case "account.getPassword":
            let m = TgMod(TgMath.known)!, v = m.power(Data([3]), x2()), pg = TgMod.pad(Data([3]), 256), kv = m.times(TgMod.pad(TgMath.sha256(TgMath.known + pg), 256), v); b = TgMath.random(256); srp += 1; let zero = Data(count: 256), sum = m.minus(kv, m.minus(zero, m.power(Data([3]), b))!)!
            var d: [String: Tl] = ["has_password": .on, "current_algo": .thing("passwordKdfAlgoSHA256SHA256PBKDF2HMACSHA512iter100000SHA256ModPow", ["salt1": .bytes(salt1), "salt2": .bytes(salt2), "g": trick == .prime ? 4 : 3, "p": .bytes(trick == .prime ? TelegramProtocolTests.unsafe : TgMath.known)]), "srp_B": .bytes(sum), "srp_id": .int(srp)]; if let hint { d["hint"] = .text(hint) }; return full("account.password", d)
        case "auth.checkPassword":
            guard let p = t["password"], p.int("srp_id") == srp, let ga = p["A"]?.data else { throw Refuse(code: 400, word: "SRP_ID_INVALID") }; srp += 1; let m = TgMod(TgMath.known)!, pg = TgMod.pad(Data([3]), 256), v = m.power(Data([3]), x2()), zero = Data(count: 256), sum = m.minus(m.times(TgMod.pad(TgMath.sha256(TgMath.known + pg), 256), v), m.minus(zero, m.power(Data([3]), b))!)!, u = TgMath.sha256(ga + sum), s = m.power(m.times(ga, m.power(v, u)), b)
            guard p["M1"]?.data == TgMath.sha256(TgMath.xor(TgMath.sha256(TgMath.known), TgMath.sha256(pg)) + TgMath.sha256(salt1) + TgMath.sha256(salt2) + ga + sum + TgMath.sha256(s)) else { throw Refuse(code: 400, word: "PASSWORD_HASH_INVALID") }; return enter(id)
        case "auth.importAuthorization": guard t["bytes"]?.data == Data("pass".utf8) else { throw Refuse(code: 400, word: "AUTH_BYTES_INVALID") }; return enter(id)
        default: break }
        guard known[id]!.user else { throw Refuse(code: 401, word: "AUTH_KEY_UNREGISTERED") }; if t.name == "auth.exportAuthorization" { return .thing("auth.exportedAuthorization", ["id": 9, "bytes": "pass"]) }; if t.name == "upload.getFile" {
            if dc != blobHome { throw Refuse(code: 303, word: "FILE_MIGRATE_\(blobHome)") }; guard t["location"]?.text("file_reference") == blobRef else { throw Refuse(code: 400, word: "FILE_REFERENCE_EXPIRED") }; let o = t.num("offset"), n = t.num("limit"); guard o % 1024 == 0, n % 1024 == 0, o / 1_048_576 == (o + n - 1) / 1_048_576 else { throw Refuse(code: 400, word: "LIMIT_INVALID") }
            return .thing("upload.file", ["type": .thing("storage.filePdf", [:]), "mtime": 0, "bytes": .bytes(o >= blob.count ? Data() : blob.part(o, min(n, blob.count - o)))]) }
        if dc != home, t.name != "auth.logOut" { throw Refuse(code: 303, word: "USER_MIGRATE_\(home)") }
        switch t.name {
        case "auth.logOut": if silentHome, dc == home { throw Swallow() }; out.append(dc); known[id] = nil; return .thing("auth.loggedOut", [:])
        case "updates.getState": return state()
        case "messages.getDialogs": let l = box.keys.sorted { box[$0]!.last!.num("id") > box[$1]!.last!.num("id") }; return full("messages.dialogs", ["dialogs": .list(l.prefix(most).map(dialog)), "messages": .list(l.prefix(most).map { box[$0]!.last! })].merging(people) { $1 })
        case "messages.getPeerDialogs": let k = try room(t.items("peers").first?["peer"]); return full("messages.peerDialogs", ["dialogs": [dialog(k)], "messages": .list(box[k]?.last.map { [$0] } ?? []), "state": state()].merging(people) { $1 })
        case "messages.getMessages": let n = t.items("id").first!.num("id"); return full("messages.messages", ["messages": .list(box.filter { !$0.key.hasPrefix("h") }.values.joined().filter { $0.num("id") == n })].merging(people) { $1 })
        case "messages.getHistory": let k = try room(t["peer"]); return full("messages.messages", ["messages": .list((box[k] ?? []).suffix(t.num("limit")).reversed())].merging(people) { $1 })
        case "updates.getDifference":
            let from = t.num("pts"), l = events.filter { $0.pts > from }; if l.isEmpty, behind.isEmpty { return full("updates.differenceEmpty", ["date": .int(Int64(Date().timeIntervalSince1970)), "seq": .int(Int64(seq))]) }; if tooLong { tooLong = false; return full("updates.differenceTooLong", ["pts": .int(Int64(pts))]) }
            let late = behind.map { full("updateChannelTooLong", ["channel_id": .int(Int64($0.dropFirst())!)]) }; behind = []          // on a start the channels are named here, and only those that are behind
            let part = l.prefix(slice), end = part.count == l.count, news = part.compactMap { $0.update.name == "updateNewMessage" ? $0.update["message"] : nil }, rest = part.filter { $0.update.name != "updateNewMessage" }.map(\.update) + (names ? news.compactMap { m in sent[m.num("id")].map { full("updateMessageID", ["id": .int(Int64(m.num("id"))), "random_id": .int($0)]) } } : [])
            return full(end ? "updates.difference" : "updates.differenceSlice", ["new_messages": .list(news), "other_updates": .list(rest + late), end ? "state" : "intermediate_state": full("updates.state", ["pts": .int(Int64(part.last?.pts ?? pts)), "date": .int(Int64(Date().timeIntervalSince1970)), "seq": .int(Int64(seq))])].merging(people) { $1 })
        case "updates.getChannelDifference":
            let k = try room(t["channel"]), l = (channels[k] ?? []).filter { $0.pts > t.num("pts") }; if l.isEmpty { return full("updates.channelDifferenceEmpty", ["final": .on, "pts": t["pts"]!, "timeout": 5]) }
            return full("updates.channelDifference", ["final": .on, "pts": .int(Int64(l.last!.pts)), "timeout": 5, "new_messages": .list(l.compactMap { $0.update["message"] }), "other_updates": .list(l.filter { $0.update["message"] == nil }.map(\.update))].merging(people) { $1 })
        case "messages.sendMessage":
            let k = try room(t["peer"]), r = t.int("random_id")!; if k == "h30" { throw Refuse(code: 403, word: "CHAT_WRITE_FORBIDDEN") }; guard randoms.insert(r).inserted else { if let n = sent.first(where: { $0.value == r })?.key, names { return all([full("updateMessageID", ["id": .int(Int64(n)), "random_id": .int(r)])]) }; throw Refuse(code: 500, word: "RANDOM_ID_DUPLICATE") }
            let n = write(k, t.text("message")!, nil, true, true, 0, false, [:]); sent[n] = r; if lose { lose = false; x.c.cancel(); lines.removeAll { $0 === x }; throw Swallow() }; if k.hasPrefix("u") { return full("updateShortSentMessage", ["out": .on, "id": .int(Int64(n)), "pts": .int(Int64(pts)), "pts_count": 1, "date": .int(Int64(Date().timeIntervalSince1970))]) }
            return all([full("updateMessageID", ["id": .int(Int64(n)), "random_id": .int(r)]), (k.hasPrefix("h") ? channels[k]! : events).last!.update])
        case "messages.sendReaction": let k = try room(t["peer"]), s = t.items("reaction").first!; guard ["👍", "❤", "😁", "😱", "😢", "🎉"].contains(s.text("emoticon")) else { throw Refuse(code: 400, word: "REACTION_INVALID") }; return all([full("updateMessageReactions", ["peer": Self.peer(k), "msg_id": t["msg_id"]!, "reactions": full("messageReactions", ["results": [full("reactionCount", ["reaction": s, "count": 1, "chosen_order": 0])]])])])
        case "messages.readHistory": let k = try room(t["peer"]); read[k] = (t.num("max_id"), read[k]?.1 ?? 0); pts += 1; return full("messages.affectedMessages", ["pts": .int(Int64(pts)), "pts_count": 1])
        case "channels.readHistory", "account.updateStatus": return .flag(true)
        default: faults.append("unknown question \(t.name)"); throw Refuse(code: 400, word: "METHOD_INVALID") }
    }
    private var sent: [Int: Int64] = [:]
    /// The server knows the password too, here; with it it works out what the egg has to prove.
    private func x2() -> Data { func around(_ d: Data, _ s: Data) -> Data { TgMath.sha256(s + d + s) }; if stretched?.0 != password { stretched = (password!, around(Scram512.run(around(around(Data(password!.utf8), salt1), salt2), salt1), salt2)) }; return stretched!.1 }
    private var stretched: (String, Data)?
}
import CommonCrypto
private enum Scram512 { static func run(_ p: Data, _ s: Data) -> Data { var o = [UInt8](repeating: 0, count: 64); let p = [UInt8](p).map { CChar(bitPattern: $0) }, s = [UInt8](s); CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), p, p.count, s, s.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 100_000, &o, 64); return Data(o) } }

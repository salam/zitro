import Foundation

/// One of Telegram's data centres. The addresses are those of core.telegram.org/mtproto/transports («TLS URI format»): WebSocket inside TLS, so the system encrypts
/// around it once more and it also gets through nets that let only web pages pass.
struct TgPlace {
    let id: Int, url: String
    /// The number inside the key exchange; 10000 more for Telegram's test centres.
    let dc: Int32, locks: [TgMath.Lock]
    private static let names = ["pluto", "venus", "aurora", "vesta", "flora"]
    /// Telegram's public key. The documentation shows it only behind the sign-in of my.telegram.org; this is the one in the source of both of Telegram's own programs, read on 2027-01-01:
    /// github.com/telegramdesktop/tdesktop, mtproto_dc_options.cpp, and github.com/tdlib/td, PublicRsaKeySharedMain.cpp. Its short name d09d1d85de64fd85 is the one in core.telegram.org/mtproto/samples-auth_key.
    static let lock = TgMath.Lock("""
    MIIBCgKCAQEA6LszBcC1LGzyr992NzE0ieY+BSaOW622Aa9Bd4ZHLl+TuFQ4lo4g
    5nKaMBwK/BIb9xUfg0Q29/2mgIR6Zr9krM7HjuIcCzFvDtr+L0GQjae9H0pRB2OO
    62cECs5HKhT5DZ98K33vmWiLowc621dQuwKWSQKjWf50XYFw42h21P2KXUGyp2y/
    +aEyZ+uVgLLQbRA1dEjSDZ2iGRy12Mk5gpYc397aYp438fsJoHIgJ2lgMv5h7WY9
    t6N/byY9Nw9p21Og3AoXSL2q/2IJ1WRUhebgAdGVMlV1fkuOQoEzR7EdpqtQD9Cs
    5+bfo3Nhmcyvk5ftB0WkJ9z6bNZ7yxrP8wIDAQAB
    """)!
    static func of(_ id: Int) -> TgPlace? {
        #if DEBUG
        if let stand { return stand(id) }
        #endif
        return (1...5).contains(id) ? TgPlace(id: id, url: "wss://\(names[id - 1]).web.telegram.org/apiws", dc: Int32(id), locks: [lock]) : nil
    }
    #if DEBUG
    /// For the tests: a little server on this machine; `ChatWeb.safe` lets no other address through.
    nonisolated(unsafe) static var stand: ((Int) -> TgPlace?)?
    #endif
}

/// What went wrong on the line, as far as the egg can tell.
enum TgFault: LocalizedError, Equatable {
    /// `said`: an answer, with Telegram's own number and word. `line`: a bare number instead of a message. `lost`: no answer came. `wrong`: a check failed, nothing of it was used. `odd`: a kind that the schema does not know.
    case said(Int, String), line(Int), lost, wrong, odd
    /// «FLOOD_WAIT_42»: the number behind a word that begins like this.
    func number(_ word: String) -> Int? { if case .said(_, let w) = self, w.hasPrefix(word) { return Int(w.dropFirst(word.count)) }; return nil }
    /// The key is worth nothing any more.
    var out: Bool { switch self { case .said(401, let w): w != "SESSION_PASSWORD_NEEDED"; case .said(_, "AUTH_KEY_DUPLICATED"), .line(-404): true; default: false } }
    static func time(_ s: Int) -> String { s < 90 ? "\(s) Sekunden" : s < 5400 ? "\((s + 59) / 60) Minuten" : "\((s + 3599) / 3600) Stunden" }
    var errorDescription: String? {
        for w in ["FLOOD_WAIT_", "FLOOD_PREMIUM_WAIT_"] { if let n = number(w) { return "Telegram will eine Pause von \(Self.time(n))" } }; if let n = number("SLOWMODE_WAIT_") { return "In diesem Chat darfst du erst in \(Self.time(n)) wieder schreiben" }; if out { return "Abgemeldet" }
        switch self {
        case .said(_, let w): return Self.words[w] ?? "Telegram lehnt ab"
        case .line(-429): return "Telegram will eine Pause"; case .line, .lost: return "Telegram antwortet nicht"; case .wrong: return "Die Antwort von Telegram ist nicht echt"; case .odd: return "Telegram schickt etwas, das das Ei nicht kennt" }
    }
    private static let words = ["PHONE_NUMBER_INVALID": "Diese Nummer kennt Telegram nicht", "PHONE_NUMBER_BANNED": "Telegram hat diese Nummer gesperrt", "PHONE_NUMBER_FLOOD": "Zu viele Versuche. Warte bis morgen.", "PHONE_PASSWORD_FLOOD": "Zu viele Versuche. Warte bis morgen.", "PHONE_CODE_INVALID": "Der Code stimmt nicht", "PHONE_CODE_EMPTY": "Der Code fehlt", "PHONE_CODE_EXPIRED": "Der Code ist abgelaufen. Lass dir einen neuen schicken.", "CODE_INVALID": "Der Code stimmt nicht",
        "PASSWORD_HASH_INVALID": "Das Passwort stimmt nicht", "API_ID_INVALID": "Die Kennung stimmt nicht", "API_ID_PUBLISHED_FLOOD": "Telegram hat diese Kennung gesperrt", "CHAT_WRITE_FORBIDDEN": "Hier darfst du nicht schreiben", "CHAT_SEND_PLAIN_FORBIDDEN": "Hier darfst du nicht schreiben", "USER_BANNED_IN_CHANNEL": "Telegram hat dein Konto für Gruppen gesperrt", "CHANNEL_PRIVATE": "Dieser Chat ist für dich geschlossen", "USER_IS_BLOCKED": "Nicht gesendet: Du bist dort blockiert", "YOU_BLOCKED_USER": "Du hast diese Person blockiert", "INPUT_USER_DEACTIVATED": "Dieses Konto gibt es nicht mehr", "PEER_FLOOD": "Telegram lässt dich gerade keine Fremden anschreiben", "PRIVACY_PREMIUM_REQUIRED": "Diese Person nimmt nur Nachrichten von Kontakten an", "MESSAGE_TOO_LONG": "Die Nachricht ist zu lang", "REACTION_INVALID": "Diese Reaktion ist hier nicht erlaubt", "FROZEN_METHOD_INVALID": "Telegram hat dein Konto eingefroren"]
}

/// The bytes on their way: a WebSocket, the cipher that Telegram demands around it, and the «intermediate» frame, four bytes of length before each packet.
@MainActor final class TgPipe {
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.urlCache = nil; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCredentialStorage = nil; return URLSession(configuration: c, delegate: Still(), delegateQueue: nil) }()
    private final class Still: NSObject, URLSessionTaskDelegate { func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection h: HTTPURLResponse, newRequest r: URLRequest) async -> URLRequest? { nil } }
    /// The longest packet that is taken. The chat asks for few things at a time; what is longer is a mistake or meant badly.
    static let most = 2_000_000
    private let egg: Egg, task: URLSessionWebSocketTask, out, into: TgMath.Stream; private var have = Data(); private(set) var over = false
    private init(_ e: Egg, _ u: URL) {
        egg = e; var r = URLRequest(url: u, timeoutInterval: 20); r.setValue("binary", forHTTPHeaderField: "Sec-WebSocket-Protocol"); task = Self.session.webSocketTask(with: r); task.maximumMessageSize = Self.most + 64
        var h = Data(); let words = ["HEAD", "POST", "GET ", "OPTI"].map { Data($0.utf8) } + [Data([0x16, 3, 1, 2]), Data(repeating: 0xdd, count: 4), Data(repeating: 0xee, count: 4)]
        repeat { h = TgMath.random(56) + Data(repeating: 0xee, count: 4) + TgMath.random(4) } while h[0] == 0xef || words.contains(h.part(0, 4)) || h.part(4, 4) == Data(count: 4)
        let back = Data(h.reversed()); out = TgMath.Stream(h.part(8, 32), h.part(40, 16))!; into = TgMath.Stream(back.part(8, 32), back.part(40, 16))!; task.resume(); push(h.part(0, 56) + out.run(h).part(56, 8))
    }
    static func open(_ egg: Egg, _ place: TgPlace) async throws -> TgPipe {
        guard let u = URL(string: place.url), ChatWeb.safe(u, "ws") else { throw ChatError.bad("Keine sichere Adresse") }; guard ChatWeb.open(egg) else { throw ChatError.barred }
        try await egg.net.connect(u.host ?? ""); try Task.checkCancellation(); guard ChatWeb.open(egg) else { throw ChatError.barred }; return TgPipe(egg, u)
    }
    func close() { guard !over else { return }; over = true; task.cancel(with: .normalClosure, reason: nil) }
    private func push(_ d: Data) { task.send(.data(d)) { [weak self] e in if e != nil { Task { @MainActor in self?.close() } } } }
    /// Goes out in the order of the calls, as both the cipher and the numbers of the messages need it. Whoever calls has paid for the way.
    func send(_ d: Data) { guard !over else { return }; push(out.run(Data(le: Int32(d.count)) + d)) }
    func next() async throws -> Data {
        while true {
            if have.count >= 4 { let n = Int(have.int(0)); guard n >= 4, n <= Self.most, n % 4 == 0 else { close(); throw TgFault.wrong }
                if have.count >= 4 + n { let d = have.part(4, n); have = have.part(4 + n, have.count - 4 - n); if n == 4 { close(); throw TgFault.line(Int(d.int(0))) }; return d } }
            let m: URLSessionWebSocketTask.Message; do { m = try await task.receive() } catch { close(); throw TgFault.lost }; guard !over, case .data(let d) = m else { close(); throw TgFault.lost }
            do { try await egg.net.pay(d.count + 30) } catch { close(); throw error }; guard ChatWeb.open(egg) else { close(); throw ChatError.barred }; have += into.run(d)
        }
    }
}

/// What the egg shares with one data centre: with this key it is the person.
struct TgKey: Codable, Equatable { var dc: Int, key: Data, salt: Int64, shift: Double
    var id: Data { TgMath.sha1(key).part(12, 8) } }

/// Making a key with a server (core.telegram.org/mtproto/auth_key), with each check of /mtproto/security_guidelines. Whatever does not fit ends it, and nothing of it is kept.
@MainActor enum TgShake {
    private static func off<T: Sendable>(_ f: @escaping @Sendable () -> T) async -> T { await Task.detached(operation: f).value }
    static func run(_ egg: Egg, _ place: TgPlace) async throws -> TgKey {
        let p = try await TgPipe.open(egg, place), late = Task { try await Task.sleep(for: .seconds(60)); p.close() }; defer { late.cancel(); p.close() }; let book = TlBook.shared; var last: Int64 = 0
        func ask(_ q: Tl) async throws -> Tl {
            let b = try book.write(q); try await egg.net.pay(b.count + 60); last = max(last + 4, Int64(Date().timeIntervalSince1970 * 4294967296) & ~3); p.send(Data(count: 8) + Data(le: last) + Data(le: Int32(b.count)) + b); let d = try await p.next()
            guard d.count > 20, d.long(0) == 0, d.long(8) & 1 == 1, Int(d.int(16)) == d.count - 20, let t = try? book.read(d.part(20, d.count - 20), book.result(q)) else { throw TgFault.wrong }; return t
        }
        let nonce = TgMath.random(16); func mine(_ t: Tl, _ s: Data? = nil) -> Bool { t["nonce"]?.data == nonce && (s == nil || t["server_nonce"]?.data == s) }
        let a = try await ask(.thing("req_pq_multi", ["nonce": .bytes(nonce)])); guard mine(a), let server = a["server_nonce"]?.data, let pq = a["pq"]?.data, (1...8).contains(pq.count) else { throw TgFault.wrong }
        let offered = a.items("server_public_key_fingerprints"); guard let lock = place.locks.first(where: { offered.contains(.int($0.id)) }) else { throw TgFault.wrong }
        let product = pq.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }; guard let (x, y) = await off({ TgMath.factor(product) }) else { throw TgFault.wrong }; func short(_ n: UInt64) -> Tl { var b = [UInt8](), n = n; while n > 0 { b.insert(UInt8(n & 255), at: 0); n >>= 8 }; return .bytes(Data(b)) }
        let new = TgMath.random(32), inner = try book.write(.thing("p_q_inner_data_dc", ["pq": .bytes(pq), "p": short(x), "q": short(y), "nonce": .bytes(nonce), "server_nonce": .bytes(server), "new_nonce": .bytes(new), "dc": .int(Int64(place.dc))])); guard let sealed = await off({ TgMath.seal(inner, lock) }) else { throw TgFault.wrong }
        let b = try await ask(.thing("req_DH_params", ["nonce": .bytes(nonce), "server_nonce": .bytes(server), "p": short(x), "q": short(y), "public_key_fingerprint": .int(lock.id), "encrypted_data": .bytes(sealed)])); guard b.name == "server_DH_params_ok", mine(b, server), let secret = b["encrypted_answer"]?.data else { throw TgFault.wrong }
        let h1 = TgMath.sha1(new + server), h2 = TgMath.sha1(server + new), key = h1 + h2.part(0, 12), iv = h2.part(12, 8) + TgMath.sha1(new + new) + new.part(0, 4)
        guard let open = TgMath.ige(secret, key: key, iv: iv, encrypt: false), open.count > 20 else { throw TgFault.wrong }; var r = TlBook.Reader(open.part(20, open.count - 20)); guard let c = try? book.read(&r, .one("Server_DH_inner_data")), r.rest < 16, TgMath.same(open.part(0, 20), TgMath.sha1(open.part(20, r.at))) else { throw TgFault.wrong }
        let g = c.num("g"); guard mine(c, server), let prime = c["dh_prime"]?.data, let ga = c["g_a"]?.data, let time = c.int("server_time"), await off({ TgMath.fits(g: g, p: prime) && TgMath.inside(ga, prime) }) else { throw TgFault.wrong }; let shift = Double(time) - Date().timeIntervalSince1970
        var again: Int64 = 0
        for _ in 0..<5 {
            guard let (gb, auth) = await off({ () -> (Data, Data)? in guard let m = TgMod(prime) else { return nil }; var e = TgMath.random(256), gb = m.power(Data([UInt8(g)]), e); while !TgMath.inside(gb, prime) { e = TgMath.random(256); gb = m.power(Data([UInt8(g)]), e) }; return (gb, m.power(ga, e)) }) else { throw TgFault.wrong }
            let d = try book.write(.thing("client_DH_inner_data", ["nonce": .bytes(nonce), "server_nonce": .bytes(server), "retry_id": .int(again), "g_b": .bytes(gb)])); var full = TgMath.sha1(d) + d; full += TgMath.random((16 - full.count % 16) % 16)
            let e = try await ask(.thing("set_client_DH_params", ["nonce": .bytes(nonce), "server_nonce": .bytes(server), "encrypted_data": .bytes(TgMath.ige(full, key: key, iv: iv, encrypt: true)!)])), aux = TgMath.sha1(auth).part(0, 8); guard mine(e, server) else { throw TgFault.wrong }
            func proof(_ n: UInt8) -> Data { TgMath.sha1(new + Data([n]) + aux).part(4, 16) }
            switch e.name {
            case "dh_gen_ok": guard let h = e["new_nonce_hash1"]?.data, TgMath.same(h, proof(1)) else { throw TgFault.wrong }; return TgKey(dc: place.id, key: auth, salt: TgMath.xor(new.part(0, 8), server.part(0, 8)).long(0), shift: shift)
            case "dh_gen_retry": guard let h = e["new_nonce_hash2"]?.data, TgMath.same(h, proof(2)) else { throw TgFault.wrong }; again = aux.long(0)
            default: throw TgFault.wrong }
        }
        throw TgFault.wrong
    }
}

/// The program's own name at Telegram, which the owner gets on my.telegram.org.
struct TgApp: Codable, Equatable { var id: Int32, hash: String
    static let slot = "telegramApp"
    static var saved: TgApp? { get { Secret.get(slot).flatMap { try? JSONDecoder().decode(TgApp.self, from: Data($0.utf8)) } } set { Secret.set(slot, newValue.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) }) } }
    init?(_ id: String, _ hash: String) { let h = hash.trimmingCharacters(in: .whitespaces).lowercased(); guard let n = Int32(id.trimmingCharacters(in: .whitespaces)), n > 0, h.wholeMatch(of: /[0-9a-f]{32}/) != nil else { return nil }; self.id = n; self.hash = h }
}

/// The encrypted talk with one data centre (MTProto 2.0). Never two lines at once with the same key: Telegram would take the key away.
/// The session goes on when the line breaks, so that the server can send again what was not confirmed.
@MainActor final class TgTalk {
    private final class Wait { let body: Data, kind: TlBook.Kind, name: String, go: CheckedContinuation<Tl, Error>; var tries = 0; init(_ b: Data, _ k: TlBook.Kind, _ n: String, _ g: CheckedContinuation<Tl, Error>) { body = b; kind = k; name = n; go = g } }
    private(set) var key: TgKey; let egg: Egg, app: TgApp
    /// What arrives without being asked for, and the sign that something may have been missed.
    var came: ((Tl) -> Void)?, missed: (() -> Void)?
    /// Why the line ended; nothing while it is open or was closed from here.
    private(set) var fault: Error?
    private var pipe: TgPipe?, opening: Task<Void, Error>?, beat: Task<Void, Never>?, session = TgMath.long(), count: Int64 = 0, last: Int64 = 0, greeted = false, heard = Date()
    private var waits: [Int64: Wait] = [:], sent: [Int64] = [], seen: [Int64] = [], acks: [Int64] = []
    /// Until when which question has to rest. Kept over all lines: opening anew is no way around it.
    static var pause: [String: Date] = [:]
    init(_ k: TgKey, _ a: TgApp, _ e: Egg) { key = k; app = a; egg = e }
    var alive: Bool { pipe?.over == false }
    private var now: Double { Date().timeIntervalSince1970 + key.shift }

    // ---- the line
    func open() async throws {
        if alive { return }; if let opening { return try await opening.value }
        let t = Task { @MainActor in guard let place = TgPlace.of(key.dc) else { throw TgFault.wrong }; let p = try await TgPipe.open(egg, place); pipe?.close(); pipe = p; fault = nil; greeted = false; heard = Date(); listen(p) }; opening = t; defer { opening = nil }; try await t.value
    }
    func close() { opening?.cancel(); drop(nil) }
    private func drop(_ e: Error?) { beat?.cancel(); beat = nil; pipe?.close(); pipe = nil; fault = e; let w = waits; waits = [:]; for x in w.values { x.go.resume(throwing: TgFault.lost) } }
    /// A new beginning with the same key: after a wrong clock or wrong numbers.
    private func anew() { session = TgMath.long(); count = 0; last = 0; seen = []; acks = []; sent = []; greeted = false }
    private func listen(_ p: TgPipe) {
        Task { [weak self] in while let self, self.pipe === p { do { try await self.take(p.next()) } catch { if self.pipe === p { self.drop(error) }; return } } }
        beat = Task { [weak self] in while !Task.isCancelled { try? await Task.sleep(for: .seconds(25)); guard !Task.isCancelled, let self, self.pipe === p else { return }
            if -self.heard.timeIntervalSinceNow > 70 { self.drop(TgFault.lost); return }; guard (try? await self.egg.net.pay(200)) != nil, self.pipe === p else { continue }; self.confirm(); self.service("ping_delay_disconnect", ["ping_id": .int(TgMath.long()), "disconnect_delay": 75]) } }
    }

    // ---- out
    private func service(_ n: String, _ d: [String: Tl]) { if let b = try? TlBook.shared.write(.thing(n, d)) { put(b, n != "msgs_ack") } }
    private func confirm() { guard !acks.isEmpty, alive else { return }; let l = acks.prefix(1000); acks.removeFirst(l.count); service("msgs_ack", ["msg_ids": .list(l.map { .int($0) })]) }
    /// Encrypts and sends, and gives the number of the message. `asks`: it wants a confirmation.
    @discardableResult private func put(_ b: Data, _ asks: Bool) -> Int64 {
        last = max(last + 4, (Int64(now * 4294967296) & ~3) + Int64(TgMath.random(1)[0]) * 4); let seq = Int32(truncatingIfNeeded: count * 2 + (asks ? 1 : 0)); if asks { count += 1 }
        var d = Data(le: key.salt) + Data(le: session) + Data(le: last) + Data(le: seq) + Data(le: Int32(b.count)) + b; d += TgMath.random(12 + (16 - (d.count + 12) % 16) % 16 + Int(TgMath.random(1)[0] & 15) * 16)
        let m = TgMath.mark(key.key, d, 0), (k, iv) = TgMath.keys(key.key, m, 0); pipe?.send(key.id + m + TgMath.ige(d, key: k, iv: iv, encrypt: true)!); sent = Array((sent + [last]).suffix(300)); return last
    }
    /// Asks, and gives the answer. `lost` means that it may have arrived all the same: only what does no harm twice may be asked again.
    func call(_ n: String, _ d: [String: Tl] = [:], within: Double = 30) async throws -> Tl {
        if let t = Self.pause[n] { let s = Int(t.timeIntervalSinceNow.rounded(.up)); if s > 0 { throw TgFault.said(420, "FLOOD_WAIT_\(s)") }; Self.pause[n] = nil }
        guard ChatWeb.open(egg) else { close(); throw ChatError.barred }; try await open(); let q = Tl.thing(n, d), book = TlBook.shared
        let all = greeted ? q : Tl.thing("invokeWithLayer", ["layer": .int(Int64(TlBook.layer)), "query": .thing("initConnection", ["api_id": .int(Int64(app.id)), "device_model": "Zitro Ei", "system_version": "1", "app_version": "0.1", "system_lang_code": "de", "lang_pack": "", "lang_code": "de", "query": q])])
        let b = try book.write(all); try await egg.net.pay(b.count + 120); guard ChatWeb.open(egg) else { close(); throw ChatError.barred }; guard alive else { throw EggError.offline }; var mine: Wait?
        let late = Task { @MainActor [weak self] in try await Task.sleep(for: .seconds(within)); guard let self, let i = self.waits.first(where: { $0.value === mine })?.key else { return }; self.waits.removeValue(forKey: i)?.go.resume(throwing: TgFault.lost) }; defer { late.cancel() }
        do { return try await withCheckedThrowingContinuation { c in confirm(); let w = Wait(b, book.result(q), n, c); mine = w; waits[put(b, true)] = w } }
        catch let e as TgFault { if let s = e.number("FLOOD_WAIT_") ?? e.number("FLOOD_PREMIUM_WAIT_") { Self.pause[n] = Date().addingTimeInterval(Double(min(s, 1_000_000))) }; throw e }
    }

    // ---- in
    private struct Packet: Sendable { let salt, session, id: Int64, seq: Int32, body: Data }
    /// Everything that can be checked without knowing the talk. Each mistake looks the same from outside, whichever it was.
    nonisolated private static func unlock(_ d: Data, _ key: Data, _ id: Data) -> Packet? {
        guard d.count >= 24 + 48, (d.count - 24) % 16 == 0, d.part(0, 8) == id else { return nil }; let m = d.part(8, 16), (k, iv) = TgMath.keys(key, m, 8); guard let p = TgMath.ige(d.part(24, d.count - 24), key: k, iv: iv, encrypt: false), TgMath.same(TgMath.mark(key, p, 8), m) else { return nil }
        let n = Int(p.int(28)); guard n >= 4, n % 4 == 0, n <= p.count - 32, (12...1024).contains(p.count - 32 - n) else { return nil }; return Packet(salt: p.long(0), session: p.long(8), id: p.long(16), seq: p.int(24), body: p.part(32, n))
    }
    private func take(_ d: Data) async throws {
        let k = key.key, id = key.id; guard let p = await Task.detached(operation: { Self.unlock(d, k, id) }).value, p.session == session, p.id > 0, p.id & 1 == 1 else { throw TgFault.wrong }
        let off = Double(p.id >> 32) - now; if off > 30 || off < -300 { clock(p); return }                                   // too old or from the future: as if it had never come, but for what it says about the clock
        heard = Date(); try await read(p.id, p.seq, p.body, top: nil)
    }
    /// Numbers of the last messages; each counts once. What is older than all that are remembered is not looked at, once there are so many that some were forgotten.
    private func first(_ id: Int64) -> Bool { let i = seen.partition(id); if i < seen.count, seen[i] == id { return false }; if i == 0, seen.count >= 500 { return false }; seen.insert(id, at: i); if seen.count > 500 { seen.removeFirst() }; return true }
    /// The server found our clock wrong. Believed only about a message that has just been sent from here.
    private func clock(_ p: Packet) { guard UInt32(bitPattern: p.body.int(0)) == 0xa7eff811 || UInt32(bitPattern: p.body.int(0)) == 0xedab447b, let t = try? TlBook.shared.read(p.body, .any), sent.contains(t.int("bad_msg_id") ?? 0) else { return }; refused(t, p.id) }
    private func read(_ id: Int64, _ seq: Int32, _ body: Data, top: Int64?) async throws {
        guard first(id) else { if seq & 1 == 1 { acks.append(id) }; return }; if seq & 1 == 1 { acks.append(id); if acks.count > 16 { confirm() } }; guard body.count >= 4 else { throw TgFault.wrong }; var r = TlBook.Reader(body); let book = TlBook.shared
        switch r.id {
        case 0x73f1f8dc:                                           // several messages in one, never one such in another
            guard top == nil else { throw TgFault.wrong }; _ = try r.int(); let n = Int(try r.int()); guard (0...1024).contains(n) else { throw TgFault.wrong }; var l: [(Int64, Int32, Data)] = []
            for _ in 0..<n { let i = try r.long(), s = try r.int(), c = Int(try r.int()); guard i & 1 == 1, i < id, c >= 4, c % 4 == 0 else { throw TgFault.wrong }; l.append((i, s, try r.take(c))) }; guard r.rest == 0 else { throw TgFault.wrong }; for (i, s, b) in l { try await read(i, s, b, top: id) }
        case 0xf35c6d01:
            _ = try r.int(); let to = try r.long(); guard let w = waits[to] else { return }; let d = body.part(12, body.count - 12)
            let t: Result<Tl, Error> = await Task.detached { Result { let x = try Self.flat(d); return try UInt32(bitPattern: x.int(0)) == 0x2144ca19 ? book.read(x, .any) : book.read(x, w.kind) } }.value
            guard waits.removeValue(forKey: to) != nil else { return }; switch t { case .failure: w.go.resume(throwing: TgFault.odd); case .success(let t): if t.name == "rpc_error" { w.go.resume(throwing: TgFault.said(t.num("error_code"), String((t.text("error_message") ?? "").prefix(100)))) } else { greeted = true; w.go.resume(returning: t) } }
        case 0x3072cfa1: let x = try Self.flat(body); guard UInt32(bitPattern: x.int(0)) != 0x73f1f8dc else { throw TgFault.wrong }; await news(x)
        default: await news(body, id) }
    }
    nonisolated private static func flat(_ d: Data) throws -> Data { guard d.count >= 4 else { throw TlBad.short }; var r = TlBook.Reader(d); guard r.id == 0x3072cfa1 else { return d }; _ = try r.int(); let z = try r.bytes(); guard r.rest == 0 else { throw TlBad.kind }; let x = try TlBook.unzip(z); guard x.count >= 4, UInt32(bitPattern: x.int(0)) != 0x3072cfa1 else { throw TlBad.kind }; return x }
    private func news(_ d: Data, _ id: Int64 = 0) async {
        guard let t = await Task.detached(operation: { try? TlBook.shared.read(d, .any) }).value else { missed?(); return }          // a kind of a newer layer: the same can be asked for
        switch t.name {
        case "new_session_created": if let s = t.int("server_salt") { key.salt = s }; let from = t.int("first_msg_id") ?? 0; for (i, w) in waits where i < from { waits[i] = nil; w.go.resume(throwing: TgFault.lost) }; missed?()
        case "bad_server_salt", "bad_msg_notification": if sent.contains(t.int("bad_msg_id") ?? 0) { refused(t, id) }
        case "msg_detailed_info", "msg_new_detailed_info": guard let a = t.int("answer_msg_id") else { return }; if seen.contains(a) { acks.append(a) } else { service("msg_resend_req", ["msg_ids": [.int(a)]]) }
        default: if TlBook.shared.byName[t.name]?.type == "Updates" { came?(t) } }
    }
    /// The server has not taken a message, and says why. Such a one has surely done nothing, so it goes out once more by itself, with what was wrong put right.
    private func refused(_ t: Tl, _ id: Int64) {
        let bad = t.int("bad_msg_id") ?? 0, code = t.num("error_code"); var again: [Wait] = waits.removeValue(forKey: bad).map { [$0] } ?? []; if t.name == "bad_server_salt", let s = t.int("new_server_salt") { key.salt = s }
        switch code { case 48: break
        case 16, 17, 32, 33: if code < 32 { key.shift = Double(id >> 32) - Date().timeIntervalSince1970 }; again += waits.values; waits = [:]; anew()                         // new numbers only fit into a new session
        default: for w in again { w.go.resume(throwing: TgFault.lost) }; anew(); drop(TgFault.wrong); return }
        for w in again { w.tries += 1; if w.tries > 3 { w.go.resume(throwing: TgFault.wrong) } else { waits[put(w.body, true)] = w } }
    }
}
private extension Array where Element == Int64 { func partition(_ x: Int64) -> Int { var a = 0, b = count; while a < b { let m = (a + b) / 2; if self[m] < x { a = m + 1 } else { b = m } }; return a } }

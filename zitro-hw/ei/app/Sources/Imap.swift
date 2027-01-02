import Foundation
import Network
import Synchronization

/// What can go wrong between the egg and a mail server, in words for the screen.
enum MailTrouble: LocalizedError, Equatable { case offline, certificate, closed, slow, nonsense, login, needsApp, noPassword, refused, big, gone
    var errorDescription: String? { switch self { case .offline: "Kein Netz"; case .certificate: "Zertifikat ungültig"; case .closed: "Der Server hat aufgelegt"; case .slow: "Der Server antwortet nicht"; case .nonsense: "Antwort unverständlich"; case .login: "Adresse oder Passwort falsch"; case .needsApp: "Braucht ein App-Passwort"; case .noPassword: "Erlaubt kein Passwort"; case .refused: "Der Server lehnt ab"; case .big: "Zu gross für das Ei"; case .gone: "Diese Mail ist weg" } } }

/// One word of an answer: IMAP sends nested lists of atoms, quoted texts and raw bytes.
indirect enum ImapWord: Sendable { case atom(String), text(Data), list([ImapWord]), none
    var string: String? { switch self { case .atom(let s): s; case .text(let d): String(decoding: d, as: UTF8.self); default: nil } }
    var data: Data? { switch self { case .text(let d): d; case .atom(let s): Data(s.utf8); default: nil } }
    var list: [ImapWord]? { if case .list(let l) = self { l } else { nil } }
    var int: Int? { string.flatMap { Int($0) } }
}

/// A mail as the list shows it. `parts` is nil if the server's description of it makes no sense.
struct MailHead: Sendable, Identifiable { var id: UInt32, seq = 0, from = "", address = "", subject = "", date = Date(), unread = false, size = 0, parts: MailPart? }

/// Reads one mailbox over IMAP (RFC 3501), and nothing else: the box is opened with EXAMINE and texts are fetched with BODY.PEEK, so that not even «read» changes on the server.
/// Every answer has a greatest size and a latest time: the server may be broken or hostile.
actor Imap {
    nonisolated let host: String, port: UInt16
    #if DEBUG
    /// Only for tests: no encryption towards this very computer.
    nonisolated static let plain = Mutex(false)
    #endif
    private var line: NWConnection?, buf: [UInt8] = [], at = 0, tag = 0, can: Set<String> = [], busy = false, queue: [CheckedContinuation<Void, Never>] = []
    private(set) var exists = 0, validity = 0, low = 0
    /// Bytes that came and went since the last question, to pay for them on the simulated link.
    private var moved = 0
    /// Longest silence, longest answer, in seconds.
    private let silence: Double, whole: Double
    init(_ host: String, _ port: UInt16 = 993, silence: Double = 20, whole: Double = 90) { self.host = host; self.port = port; self.silence = silence; self.whole = whole }
    func bytes() -> Int { let n = moved; moved = 0; return n }
    var alive: Bool { line != nil }
    /// After dialling again: the newest `n` mails are already known.
    func skip(_ n: Int) { low = max(1, exists + 1 - n) }

    // ---- the line
    private func dial() async throws {
        hang(); buf = []; at = 0; can = []; exists = 0; low = 0
        var open = false
        #if DEBUG
        open = host == "127.0.0.1" && Self.plain.withLock { $0 }
        #endif
        let tls = NWProtocolTLS.Options(); sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)       // the certificate and its name are checked by iOS
        guard let p = NWEndpoint.Port(rawValue: port), !host.isEmpty else { throw MailTrouble.offline }; let c = NWConnection(host: NWEndpoint.Host(host), port: p, using: open ? .tcp : NWParameters(tls: tls)), end = Once(); line = c
        do {
            try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
                c.stateUpdateHandler = { s in
                    switch s {
                    case .ready: if end.first() { k.resume() }
                    case .failed(let e), .waiting(let e): if end.first() { k.resume(throwing: Self.trouble(e)) }                 // waiting for a better network is of no use here
                    case .cancelled: if end.first() { k.resume(throwing: MailTrouble.slow) }
                    default: break }
                }
                c.start(queue: .global(qos: .userInitiated)); DispatchQueue.global().asyncAfter(deadline: .now() + silence) { if end.first() { k.resume(throwing: MailTrouble.slow) } }
            }
        } catch { hang(); throw error }
    }
    /// For a callback that may come more than once.
    private final class Once: Sendable { private let done = Mutex(false); func first() -> Bool { done.withLock { let f = !$0; $0 = true; return f } } }
    private static func trouble(_ e: NWError) -> MailTrouble { if case .tls(let s) = e { return s == errSSLClosedAbort || s == errSSLClosedGraceful || s == errSSLClosedNoNotify ? .closed : .certificate }; if case .posix(let p) = e, p == .ECONNRESET || p == .ECONNREFUSED || p == .ENODATA || p == .ECANCELED { return .closed }; return .offline }
    func hang() { line?.cancel(); line = nil }
    /// A line that nobody cancels stays open until the app ends.
    deinit { line?.cancel() }
    private func send(_ t: String) async throws {
        guard let c = line else { throw MailTrouble.closed }; let d = Data(t.utf8); moved += d.count
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in c.send(content: d, completion: .contentProcessed { e in e == nil ? k.resume() : k.resume(throwing: MailTrouble.closed) }) }
    }
    private func fill(_ until: Date) async throws {
        guard let c = line else { throw MailTrouble.closed }; if at > 0 { buf.removeFirst(at); at = 0 }
        let w = min(silence, until.timeIntervalSinceNow); guard w > 0 else { throw MailTrouble.slow }; let end = Once()
        let d: Data = try await withCheckedThrowingContinuation { k in
            c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { d, _, _, e in guard end.first() else { return }; if let d, !d.isEmpty { k.resume(returning: d) } else { k.resume(throwing: e.map(Self.trouble) ?? MailTrouble.closed) } }
            DispatchQueue.global().asyncAfter(deadline: .now() + w) { if end.first() { k.resume(throwing: MailTrouble.slow) } }
        }
        moved += d.count; buf += d
    }

    // ---- one answer
    private struct Answer { var raw = "", words: [ImapWord] = [] }
    /// A line, and the raw bytes it announces with {12}, and the line after that, and so on.
    private func answer(_ until: Date, _ most: inout Int) async throws -> Answer {
        var r = Reader(), raw: String?
        while true {
            var look = at; while true { if let e = buf[look...].firstIndex(of: 10) { look = e; break }; let seen = buf.count - at; guard seen < 1_000_000, seen < most else { throw MailTrouble.big }; try await fill(until); look = at + seen }
            var l = buf[at..<look]; at = look + 1; most -= l.count + 1; if l.last == 13 { l = l.dropLast() }
            if raw == nil { raw = String(decoding: l.prefix(2000), as: UTF8.self); let w = raw!.split(separator: " ", maxSplits: 2), k = w.count > 1 ? w[1].uppercased() : ""; if l.first == 43 || ["OK", "NO", "BAD", "BYE", "PREAUTH"].contains(k) { return Answer(raw: raw!) } }        // the rest is a sentence for people
            var n: Int?; if l.last == 125, let o = l.lastIndex(of: 123) { let t = String(decoding: l[(o + 1)..<(l.endIndex - 1)], as: UTF8.self); n = Int(t.hasSuffix("+") ? String(t.dropLast()) : t); if n != nil { l = l[..<o] } }
            r.read(l); guard let n else { return Answer(raw: raw!, words: r.end()) }; guard n >= 0, n <= most else { throw MailTrouble.big }; most -= n
            while buf.count - at < n { try await fill(until) }; r.put(.text(Data(buf[at..<(at + n)]))); at += n
        }
    }
    /// Words into nested lists, without recursion: a thousand brackets must not break anything.
    struct Reader {
        private var stack: [[ImapWord]] = [[]], over = 0; static let deep = 60
        init() {}
        mutating func put(_ w: ImapWord) { if over == 0 { stack[stack.count - 1].append(w) } }
        mutating func read(_ l: ArraySlice<UInt8>) {
            var i = l.startIndex; while i < l.endIndex {
                switch l[i] {
                case 32, 9, 13: i += 1
                case 40: if over > 0 || stack.count >= Self.deep { over += 1 } else { stack.append([]) }; i += 1
                case 41: if over > 0 { over -= 1 } else if stack.count > 1 { let x = stack.removeLast(); stack[stack.count - 1].append(.list(x)) }; i += 1
                case 34: var o: [UInt8] = []; i += 1; while i < l.endIndex, l[i] != 34 { if l[i] == 92, i + 1 < l.endIndex { i += 1 }; o.append(l[i]); i += 1 }; i += 1; put(.text(Data(o)))
                default: let a = i; var inside = false; while i < l.endIndex, inside || l[i] != 32 && l[i] != 40 && l[i] != 41 { if l[i] == 91 { inside = true } else if l[i] == 93 { inside = false }; i += 1 }; let s = String(decoding: l[a..<i], as: UTF8.self); put(s.uppercased() == "NIL" ? .none : .atom(s)) }
            }
        }
        mutating func end() -> [ImapWord] { while stack.count > 1 { let x = stack.removeLast(); stack[stack.count - 1].append(.list(x)) }; return stack[0] }
    }

    // ---- questions, one after the other
    private func lock() async { if busy { await withCheckedContinuation { queue.append($0) } } else { busy = true } }
    private func unlock() { if queue.isEmpty { busy = false } else { queue.removeFirst().resume() } }
    private struct Reply { var ok = false, text = "", rows: [[ImapWord]] = [] }
    /// `then`: what follows when the server says «+». What it sends without being asked is taken note of and otherwise ignored.
    private func ask(_ q: String, then: [String] = [], most: Int = 1_000_000) async throws -> Reply {
        do {
            tag += 1; let t = "E\(tag)", until = Date().addingTimeInterval(whole); var left = most, r = Reply(), more = then[...], n = 0; try await send("\(t) \(q)\r\n")
            while true {
                let a = try await answer(until, &left), w = a.raw.split(separator: " ", maxSplits: 2).map(String.init); n += 1; guard n < 20_000 else { throw MailTrouble.big }
                if a.raw.hasPrefix("+") { guard let x = more.popFirst() else { throw MailTrouble.nonsense }; try await send(x + "\r\n"); continue }
                guard w.count > 1 else { continue }; let k = w[1].uppercased(), rest = w.count > 2 ? w[2] : ""
                if w[0] == t { guard ["OK", "NO", "BAD"].contains(k) else { throw MailTrouble.nonsense }; r.ok = k == "OK"; r.text = rest; if r.ok { note(rest) }; return r }
                guard w[0] == "*" else { throw MailTrouble.nonsense }
                if k == "BYE" { throw MailTrouble.closed }; if k == "OK" { note(rest) }; if k == "CAPABILITY" { can = Set(rest.uppercased().split(separator: " ").map(String.init)) }
                if rest.uppercased() == "EXISTS", let x = Int(w[1]) { exists = max(0, min(x, 100_000_000)) }
                if rest.uppercased() == "EXPUNGE", let x = Int(w[1]) { exists = max(0, exists - 1); if x < low { low -= 1 } }
                if !a.words.isEmpty { r.rows.append(a.words) }
            }
        } catch { hang(); throw error }                                                      // after half an answer nothing fits together any more
    }
    private func note(_ t: String) { if let m = t.firstMatch(of: /(?i)\[UIDVALIDITY (\d+)\]/) { validity = Int(m.1) ?? 0 }; if let m = t.firstMatch(of: /(?i)\[CAPABILITY ([^\]]+)\]/) { can = Set(m.1.uppercased().split(separator: " ").map(String.init)) } }
    /// Dials and logs in. The password is only ever sent over a line whose certificate was right.
    func open(_ user: String, _ pass: String) async throws {
        await lock(); defer { unlock() }; if line != nil { return }; guard !(user + pass).unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else { throw MailTrouble.login }; try await dial()
        do {
            var most = 10_000; let hello = try await answer(Date().addingTimeInterval(silence), &most).raw, up = hello.uppercased(); guard up.hasPrefix("* OK") else { throw up.hasPrefix("* BYE") ? MailTrouble.closed : MailTrouble.nonsense }; note(hello)
            if can.isEmpty { _ = try await ask("CAPABILITY") }; let r: Reply
            if can.contains("AUTH=PLAIN") { r = try await ask("AUTHENTICATE PLAIN", then: [Data("\0\(user)\0\(pass)".utf8).base64EncodedString()], most: 100_000) }
            else if can.contains("LOGINDISABLED") { throw MailTrouble.noPassword }
            else if (user + pass).utf8.allSatisfy({ $0 < 127 }) { r = try await ask("LOGIN \(Self.quote(user)) \(Self.quote(pass))", most: 100_000) }
            else { r = try await ask("LOGIN {\(user.utf8.count)}", then: [user + " {\(pass.utf8.count)}", pass], most: 100_000) }
            guard r.ok else { let t = r.text.lowercased(); throw t.contains("application-specific") || t.contains("app password") || t.contains("app-specific") ? MailTrouble.needsApp : t.contains("unavailable") || t.contains("inuse") || t.contains("limit") ? MailTrouble.refused : MailTrouble.login }
        } catch { hang(); throw error }
    }
    /// Whether a mail server with a right certificate answers there. Nobody logs in.
    func greets() async -> Bool { await lock(); defer { unlock() }; do { try await dial(); var n = 10_000; let t = try await answer(Date().addingTimeInterval(silence), &n).raw; hang(); return t.hasPrefix("* OK") } catch { hang(); return false } }
    static func quote(_ s: String) -> String { "\"" + s.replacing("\\", with: "\\\\").replacing("\"", with: "\\\"") + "\"" }
    /// Opens the inbox for reading only and says how many mails are unread.
    func inbox() async throws -> Int? {
        await lock(); defer { unlock() }; var new: Int?                                    // some servers refuse the count: then there is none
        let s = try await ask("STATUS INBOX (UNSEEN)", most: 100_000); for r in s.rows where r.count > 3 && r[1].string?.uppercased() == "STATUS" { if let l = r.last?.list { for i in l.indices.dropLast() where l[i].string?.uppercased() == "UNSEEN" { new = l[i + 1].int.map(Mime.sane) } } }
        exists = 0; guard try await ask("EXAMINE INBOX", most: 300_000).ok else { throw MailTrouble.refused }; low = exists + 1; return new
    }
    private static let head = "UID FLAGS INTERNALDATE RFC822.SIZE BODYSTRUCTURE BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)]<0.8000>"
    /// The next older mails, newest first.
    func older(_ n: Int = 9) async throws -> [MailHead] {
        await lock(); defer { unlock() }; guard low > 1 else { return [] }; let a = max(1, low - n), z = low - 1, l = try await heads("FETCH \(a):\(z)"); low = min(low, a); return l
    }
    /// Mails whose sender or subject contains these words, newest first.
    func search(_ what: String, in field: String, most n: Int = 9) async throws -> [MailHead] {
        await lock(); defer { unlock() }; let t = String(what.unicodeScalars.filter { $0.value > 31 && $0.value != 127 }.map(Character.init).prefix(80)), f = field == "SUBJECT" ? "SUBJECT" : "FROM"; guard !t.isEmpty else { return [] }
        let r = t.utf8.allSatisfy { $0 < 127 } ? try await ask("UID SEARCH \(f) \(Self.quote(t))") : try await ask("UID SEARCH CHARSET UTF-8 \(f) {\(t.utf8.count)}", then: [t]); guard r.ok else { throw MailTrouble.refused }
        let ids = r.rows.filter { $0.count > 1 && $0[1].string?.uppercased() == "SEARCH" }.flatMap { $0.dropFirst(2).compactMap { $0.string.flatMap { UInt32($0) } } }.sorted().suffix(n); return ids.isEmpty ? [] : try await heads("UID FETCH \(ids.map(String.init).joined(separator: ","))")
    }
    private func heads(_ q: String) async throws -> [MailHead] {
        let r = try await ask("\(q) (\(Self.head))", most: 1_500_000), l = Self.items(r.rows).compactMap { Self.head($0.0, $0.1) }; if l.isEmpty, !r.ok { throw MailTrouble.refused }; var seen = Set<UInt32>(); return l.filter { seen.insert($0.id).inserted }.sorted { $0.seq > $1.seq }
    }
    /// The bytes of one part, or of the whole mail if `path` is nil, in pieces, so that other things get their turn on the link and one can stop.
    func load(_ id: UInt32, _ path: String?, from: Int, most: Int) async throws -> Data {
        await lock(); defer { unlock() }; let want = "BODY[\(path ?? "")]", r = try await ask("UID FETCH \(id) (UID BODY.PEEK[\(path ?? "")]<\(from).\(most)>)", most: most + 50_000); guard r.ok else { throw MailTrouble.refused }
        for (_, f) in Self.items(r.rows) where f["UID"]?.int == Int(id) { if let k = f.keys.first(where: { $0.hasPrefix(want) }) { return Data((f[k]?.data ?? Data()).prefix(most)) } }; throw MailTrouble.gone
    }

    // ---- what the answers mean
    static func items(_ rows: [[ImapWord]]) -> [(Int, [String: ImapWord])] {
        rows.compactMap { r in guard r.count > 3, r[2].string?.uppercased() == "FETCH", let n = r[1].int, let l = r[3].list else { return nil }; var f: [String: ImapWord] = [:], i = 0; while i + 1 < l.count { if let k = l[i].string { f[k.uppercased()] = l[i + 1] }; i += 2 }; return (n, f) }
    }
    /// 01-Jan-2027 16:13:09 +0100
    static func day(_ t: String) -> Date? { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "d-MMM-yyyy HH:mm:ss Z"; return f.date(from: t.trimmingCharacters(in: .whitespaces)) }
    /// Nil if it is only news about the marks of some mail, which servers send whenever they like.
    static func head(_ seq: Int, _ f: [String: ImapWord]) -> MailHead? {
        guard let id = f["UID"]?.int, id > 0, id <= Int(UInt32.max), let h = f.first(where: { $0.key.hasPrefix("BODY[HEADER") })?.value.data else { return nil }; let x = Mime.fields(h), (n, a) = Mime.sender(x["from"] ?? ""), s = Mime.line(Mime.words(x["subject"] ?? ""))
        return MailHead(id: UInt32(id), seq: seq, from: n, address: a, subject: s.isEmpty ? "Ohne Betreff" : s, date: f["INTERNALDATE"]?.string.flatMap(day) ?? Date(timeIntervalSince1970: 0), unread: !(f["FLAGS"]?.list ?? []).contains { $0.string?.lowercased() == "\\seen" }, size: Mime.sane(f["RFC822.SIZE"]?.int), parts: f["BODYSTRUCTURE"]?.list.flatMap { part($0, "", 0) })
    }
    /// BODYSTRUCTURE. The numbers of the parts follow RFC 3501: a mail of one part has number 1, and one inside another counts on from there.
    static func part(_ l: [ImapWord], _ path: String, _ deep: Int) -> MailPart? {
        guard deep < 12, let f = l.first else { return nil }; func pairs(_ w: ImapWord?) -> [String: String] { let a = w?.list ?? []; var o: [String: String] = [:], i = 0; while i + 1 < a.count { if let k = a[i].string?.lowercased(), o[k] == nil { o[k] = a[i + 1].data.map { Mime.text($0) } ?? "" }; i += 2 }; return o }
        if f.list != nil {
            let n = l.prefix { $0.list != nil }.count, kids = l.prefix(min(n, 100)).enumerated().compactMap { part($0.element.list!, path.isEmpty ? "\($0.offset + 1)" : "\(path).\($0.offset + 1)", deep + 1) }; guard !kids.isEmpty else { return nil }
            return MailPart(type: "multipart/\(l.count > n ? l[n].string ?? "mixed" : "mixed")", path: path, kids: kids)
        }
        guard l.count > 6, let t = f.string, let s = l[1].string else { return nil }; let type = "\(t)/\(s)".lowercased(), me = path.isEmpty ? "1" : path; var k = 7, kids: [MailPart] = []
        if type == "message/rfc822", l.count > 9, let b = l[8].list { k = 10; if let x = part(b, b.first?.list != nil ? me : me + ".1", deep + 1) { kids = [x] } } else if t.lowercased() == "text" { k = 8 }
        let d = l.count > k + 1 ? l[k + 1].list : nil
        return MailPart(type: type, params: pairs(l[2]), enc: l[5].string ?? "", size: l[6].int ?? 0, path: me, disposition: d?.first?.string ?? "", more: pairs(d.flatMap { $0.count > 1 ? $0[1] : nil }), kids: kids)
    }
}

// ---------------------------------------------------------------- the account
/// Where the mailbox is. The password is not in here but in the Keychain. `user`: only if it is not the address.
struct MailAccount: Codable, Equatable { var address: String, host: String; var user: String?
    nonisolated(unsafe) static var key = "mailPassword"                                     // tests use their own
    static var now: MailAccount? { get { Store.get("mailAccount", nil as MailAccount?) } set { if newValue == nil { Store.box.removeObject(forKey: "mailAccount") } else { Store.set("mailAccount", newValue) } } }
    /// "imap.example.com" or "imap.example.com:1993"
    var name: String { String(host.split(separator: ":").first ?? "") }
    var port: UInt16 { host.split(separator: ":").dropFirst().first.flatMap { UInt16($0) } ?? 993 }
}

/// The mailbox while the app runs: what was read stays in memory only, and goes when the account goes.
@MainActor final class MailBox {
    static var now: MailBox?
    static func open(_ e: Egg) -> MailBox? { guard let a = MailAccount.now, let p = Secret.get(MailAccount.key) else { now = nil; return nil }; if let b = now, b.account == a, b.egg === e { return b }; let b = MailBox(a, p, e); now = b; return b }
    /// The account, its password and everything that was read.
    static func remove() { if let b = now { Task { await b.imap.hang() } }; now = nil; MailAccount.now = nil; Secret.set(MailAccount.key, nil) }
    let account: MailAccount; private let pass: String; private weak var egg: Egg?; private let imap: Imap
    var list: [MailHead] = [], new: Int?, at: Date?, all = false, opened: Set<UInt32> = []; private var letters: [UInt32: MailLetter] = [:], order: [UInt32] = [], validity = 0
    init(_ a: MailAccount, _ p: String, _ e: Egg, silence: Double = 20, whole: Double = 90) { account = a; pass = p; egg = e; imap = Imap(a.name, a.port, silence: silence, whole: whole) }

    /// Connects if needed, asks, and pays for the bytes. A line that fell asleep is dialled once more. `f` is told whether the box was opened just now.
    private func ask<T: Sendable>(listing: Bool = false, _ f: (Imap, Bool) async throws -> T) async throws -> T {
        guard let egg else { throw MailTrouble.closed }
        for again in [false, true] {
            let old = await imap.alive
            do { try await egg.net.connect(account.name)
                if !old { try await imap.open(account.user ?? account.address, pass); new = try await imap.inbox(); let v = await imap.validity; if v != validity { let first = validity == 0; validity = v; list = []; letters = [:]; order = []; opened = []; if !first, !listing { throw MailTrouble.gone } }; await imap.skip(list.count) }     // new numbers for everything: what is open now may be another mail
                let r = try await f(imap, !old); try await egg.net.pay(await imap.bytes()); return r
            } catch let x as MailTrouble { try? await egg.net.pay(await imap.bytes()); if again || !old || ![.closed, .offline, .slow].contains(x) { throw x } } catch EggError.offline { throw MailTrouble.offline }
        }
        throw MailTrouble.closed
    }
    func refresh() async throws {
        let l = try await ask(listing: true) { i, fresh in var n: Int?; if fresh { await i.skip(0) } else { n = try await i.inbox() }; return (fresh, n, try await i.older(), await i.low, await i.validity) }
        if !l.0 { new = l.1 }; if l.4 != validity { validity = l.4; letters = [:]; order = []; opened = [] }; list = l.2; all = l.3 <= 1; at = Date()
    }
    func more() async throws { guard !all else { return }; let l = try await ask { i, _ in (try await i.older(), await i.low) }; list += l.0.filter { n in !list.contains { $0.id == n.id } }; all = l.1 <= 1 }
    func find(_ t: String, subject: Bool) async throws -> [MailHead] { try await ask { i, _ in try await i.search(t, in: subject ? "SUBJECT" : "FROM") } }

    static let mostText = 200_000, mostFile = 10_000_000, piece = 96_000
    /// The text of a mail: only its text parts are loaded. If the server cannot take it apart, the egg does it itself with the beginning of the whole mail.
    func letter(_ h: MailHead) async throws -> MailLetter {
        if let l = letters[h.id] { return l }; var l: [(MailPart, Data)] = [], files: [MailPart] = [], cut = false; let fwd = h.subject.lowercased().firstMatch(of: /^(fwd?|wg|tr|i):/) != nil
        if let s = h.parts?.split, !s.texts.isEmpty || !s.files.isEmpty { files = s.files; var left = Self.mostText; for p in s.texts.prefix(20) where left > 0 { let d = try await bytes(h.id, p.path, most: min(left, max(p.size, 1))); if p.size > d.count { cut = true }; left -= d.count; l.append((p, d)) }; if s.texts.count > 20 { cut = true } }
        else { let d = try await bytes(h.id, nil, most: 2 * Self.mostText), s = await Task.detached { Mime.tree(d).split }.value; files = s.files; cut = h.size > d.count; l = s.texts.map { ($0, $0.data ?? Data()) } }
        let (a, b, c) = (l, files, cut); var r = await Task.detached(priority: .userInitiated) { Mime.letter(a, files: b, cut: c, forwarded: fwd) }.value
        if r.pieces.isEmpty, let t = h.parts?.type, t.contains("encrypted") || t.contains("pkcs7") { r.pieces = [("Diese Mail ist verschlüsselt. Das Ei kann sie nicht öffnen.", false)] }
        letters[h.id] = r; order.append(h.id); if order.count > 20 { letters[order.removeFirst()] = nil }; return r
    }
    /// An attachment, decoded. `progress` gets 0 to 1. The limit counts for what really arrives, whatever the server said before: once as sent, once as decoded.
    func file(_ p: MailPart, of id: UInt32, progress: (Double) -> Void = { _ in }) async throws -> Data {
        guard p.bytes <= Self.mostFile else { throw MailTrouble.big }; let d: Data; if let x = p.data { d = x } else { let most = min(p.enc == "base64" ? Self.mostFile / 57 * 78 : Self.mostFile, p.size > 0 ? p.size / 4 * 5 + 100_000 : Int.max); d = try await bytes(id, p.path, most: most + 1, size: p.size, progress); guard d.count <= most else { throw p.size > 0 && most < Self.mostFile ? MailTrouble.nonsense : MailTrouble.big } }
        let e = p.enc, o = await Task.detached { Mime.bytes(d, e) }.value; guard o.count <= Self.mostFile else { throw MailTrouble.big }; return o
    }
    private func bytes(_ id: UInt32, _ path: String?, most: Int, size: Int = 0, _ progress: (Double) -> Void = { _ in }) async throws -> Data {
        var o = Data(); while o.count < most { try Task.checkCancellation(); let n = min(Self.piece, most - o.count), from = o.count, d = try await ask { i, _ in try await i.load(id, path, from: from, most: n) }; o += d; if size > 0 { progress(min(1, Double(o.count) / Double(size))) }; if d.count < n { break } }; return o
    }
}

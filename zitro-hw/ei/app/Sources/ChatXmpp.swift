import Foundation
import CryptoKit
import CommonCrypto

/// One element of a stream, read by the parser of iOS. Small on purpose: nothing of it is fetched or replaced, and what is too deep or too big is refused whole.
final class Xml: NSObject, XMLParserDelegate {
    private(set) var name = "", ns = "", at: [String: String] = [:], kids: [Xml] = [], text = ""
    private var stack: [Xml] = [], n = 0, root: Xml?
    static func read(_ s: String) -> Xml? {
        guard s.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil, s.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { return nil }
        let b = Xml(), p = XMLParser(data: Data(s.utf8)); p.shouldProcessNamespaces = true; p.shouldResolveExternalEntities = false; p.delegate = b; return p.parse() ? b.root : nil
    }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI u: String?, qualifiedName q: String?, attributes a: [String: String]) {
        n += 1; guard stack.count < 20, n < 5000 else { p.abortParsing(); return }; let x = Xml(); x.name = e; x.ns = u ?? ""; x.at = a; if let t = stack.last { t.kids.append(x) } else { root = x }; stack.append(x)
    }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI u: String?, qualifiedName q: String?) { stack.removeLast() }
    func parser(_ p: XMLParser, foundCharacters s: String) { stack.last?.text += s }
    func kid(_ n: String, _ ns: String? = nil) -> Xml? { kids.first { $0.name == n && (ns == nil || $0.ns == ns) } }
    static func safe(_ s: String) -> String { ChatText.clean(s).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "'", with: "&apos;").replacingOccurrences(of: "\"", with: "&quot;") }
}

/// Signing in so that the password itself never goes over the line, and the server has to show that it knows it, too (RFC 5802, RFC 7677).
/// The arithmetic is the system's own: HMAC from CryptoKit, PBKDF2 from CommonCrypto.
struct Scram {
    /// What is kept instead of the password: good for this account only, until the server changes salt or rounds.
    struct Kept: Codable, Equatable { var strong: Bool, salt: String, rounds: Int, salted: String }
    let user: String, strong: Bool, nonce: String
    var name: String { strong ? "SCRAM-SHA-256" : "SCRAM-SHA-1" }
    private var bare: String { "n=\(user.replacingOccurrences(of: "=", with: "=3D").replacingOccurrences(of: ",", with: "=2C")),r=\(nonce)" }
    var first: String { "n,," + bare }
    private func mac(_ k: Data, _ t: String) -> Data { strong ? Data(HMAC<SHA256>.authenticationCode(for: Data(t.utf8), using: SymmetricKey(data: k))) : Data(HMAC<Insecure.SHA1>.authenticationCode(for: Data(t.utf8), using: SymmetricKey(data: k))) }
    private func hash(_ d: Data) -> Data { strong ? Data(SHA256.hash(data: d)) : Data(Insecure.SHA1.hash(data: d)) }
    static func stretch(_ password: String, _ salt: Data, _ rounds: Int, _ strong: Bool) -> Data? {
        let p = Array(password.precomposedStringWithCompatibilityMapping.utf8), n = strong ? 32 : 20; var out = [UInt8](repeating: 0, count: n)
        let ok = p.withUnsafeBytes { b in salt.withUnsafeBytes { s in CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), b.baseAddress?.assumingMemoryBound(to: CChar.self), p.count, s.baseAddress?.assumingMemoryBound(to: UInt8.self), salt.count, CCPseudoRandomAlgorithm(strong ? kCCPRFHmacAlgSHA256 : kCCPRFHmacAlgSHA1), UInt32(rounds), &out, n) } }
        return ok == kCCSuccess ? Data(out) : nil
    }
    /// The server's first word. Too few rounds would make the password easy to guess, too many would keep the egg busy for minutes.
    struct Ask { let text, nonce, salt: String, rounds: Int }
    func read(_ t: String) -> Ask? {
        var v: [String: String] = [:]; for p in t.split(separator: ",") { let k = p.split(separator: "=", maxSplits: 1).map(String.init); guard k.count == 2, v[k[0]] == nil else { return nil }; v[k[0]] = k[1] }
        guard v["m"] == nil, let r = v["r"], r.hasPrefix(nonce), r.count > nonce.count, r.count < 500, let s = v["s"], let d = Data(base64Encoded: s), (4...256).contains(d.count), let i = v["i"].flatMap(Int.init), (4096...1_000_000).contains(i) else { return nil }; return Ask(text: t, nonce: r, salt: s, rounds: i)
    }
    /// The proof, and what the server must answer.
    func answer(_ a: Ask, _ salted: Data) -> (String, String) {
        let end = "c=biws,r=\(a.nonce)", all = bare + "," + a.text + "," + end, key = mac(salted, "Client Key"), sig = mac(hash(key), all), proof = Data(zip(key, sig).map { $0 ^ $1 }); return ("\(end),p=\(proof.base64EncodedString())", "v=" + mac(mac(salted, "Server Key"), all).base64EncodedString())
    }
}

/// One line to an XMPP server, over WebSocket (RFC 7395): the system does the encryption, and every frame is one whole element.
@MainActor private final class XmppLine {
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.urlCache = nil; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCredentialStorage = nil; return URLSession(configuration: c, delegate: Still(), delegateQueue: nil) }()
    private final class Still: NSObject, URLSessionTaskDelegate { func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection h: HTTPURLResponse, newRequest r: URLRequest) async -> URLRequest? { nil } }
    let egg: Egg, jid: String; private let task: URLSessionWebSocketTask; private var waits: [String: CheckedContinuation<Xml, Error>] = [:]; private(set) var over = false; var came: ((Xml) -> Void)?
    private static let framing = "urn:ietf:params:xml:ns:xmpp-framing", sasl = "urn:ietf:params:xml:ns:xmpp-sasl", bind = "urn:ietf:params:xml:ns:xmpp-bind"
    private init(_ e: Egg, _ j: String, _ u: URL) { egg = e; jid = j; var r = URLRequest(url: u, timeoutInterval: 20); r.setValue("xmpp", forHTTPHeaderField: "Sec-WebSocket-Protocol"); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent"); task = Self.session.webSocketTask(with: r); task.maximumMessageSize = 1_000_000 }
    func close() { guard !over else { return }; over = true; task.cancel(with: .goingAway, reason: nil); let w = waits; waits = [:]; for c in w.values { c.resume(throwing: ChatError.unclear) } }
    func send(_ s: String) async throws { guard !over, ChatWeb.open(egg) else { close(); throw EggError.offline }; try await egg.net.pay(s.utf8.count + 60); do { try await task.send(.string(s)) } catch { close(); throw ChatError.unclear } }
    private func next() async throws -> Xml {
        while true {
            let m: URLSessionWebSocketTask.Message; do { m = try await task.receive() } catch { close(); throw EggError.offline }; guard !over else { throw EggError.offline }; guard case .string(let s) = m else { continue }
            do { try await egg.net.pay(s.utf8.count + 30) } catch { close(); throw error }; guard ChatWeb.open(egg), let x = Xml.read(s), x.name != "close", x.name != "error" else { close(); throw EggError.offline }; return x
        }
    }
    /// Up to the point where messages can go. `salted` gets what the server asks for and gives the stretched password.
    static func open(_ egg: Egg, _ jid: String, _ url: String, _ salted: (Scram.Ask, Bool) async throws -> Data) async throws -> XmppLine {
        guard let u = URL(string: url), ChatWeb.safe(u, "ws") else { throw ChatError.bad("Keine sichere Adresse") }; guard ChatWeb.open(egg) else { throw ChatError.barred }; try await egg.net.connect(u.host ?? ""); guard ChatWeb.open(egg) else { throw ChatError.barred }
        let l = XmppLine(egg, jid, u), late = Task { try await Task.sleep(for: .seconds(40)); l.close() }; defer { late.cancel() }; l.task.resume()
        do {
            let host = String(jid.split(separator: "@").last ?? ""), hello = "<open xmlns='\(framing)' to='\(Xml.safe(host))' version='1.0'/>"; try await l.send(hello); guard try await l.next().name == "open" else { throw ChatError.failed }
            let offer = try await l.next().kid("mechanisms", sasl)?.kids.map(\.text) ?? [], strong = offer.contains("SCRAM-SHA-256"); guard strong || offer.contains("SCRAM-SHA-1") else { throw ChatError.bad("Dieser Server kennt keine sichere Anmeldung (SCRAM)") }          // never the bare password
            let s = Scram(user: String(jid.split(separator: "@")[0]), strong: strong, nonce: Data((0..<24).map { _ in UInt8.random(in: 0...255) }).base64EncodedString())
            try await l.send("<auth xmlns='\(sasl)' mechanism='\(s.name)'>\(Data(s.first.utf8).base64EncodedString())</auth>"); let c = try await l.next(); if c.name == "failure" { throw ChatError.out }
            guard c.name == "challenge", let d = Data(base64Encoded: c.text), let a = s.read(String(decoding: d, as: UTF8.self)) else { throw ChatError.bad("Die Anmeldung des Servers stimmt nicht") }
            let (proof, want) = s.answer(a, try await salted(a, strong)); try await l.send("<response xmlns='\(sasl)'>\(Data(proof.utf8).base64EncodedString())</response>"); let r = try await l.next(); if r.name == "failure" { throw r.kid("temporary-auth-failure") != nil ? ChatError.failed : ChatError.out }
            guard r.name == "success", let v = Data(base64Encoded: r.text), String(decoding: v, as: UTF8.self) == want else { throw ChatError.bad("Der Server kann sich nicht ausweisen") }          // it does not know the password: somebody else's server
            try await l.send(hello); guard try await l.next().name == "open" else { throw ChatError.failed }; _ = try await l.next(); l.listen()
            guard let me = try await l.ask("set", "<bind xmlns='\(bind)'/>").kid("bind", bind)?.kid("jid")?.text, ChatXmpp.bare(me) == jid else { throw ChatError.bad("Der Server hat ein anderes Konto geöffnet") }; return l
        } catch { l.close(); throw error }
    }
    private func listen() {
        Task { [weak self] in while let self, !self.over { guard let x = try? await self.next() else { self.close(); return }
            if x.name == "iq", let t = x.at["type"], t == "result" || t == "error", let c = self.waits.removeValue(forKey: x.at["id"] ?? "") { c.resume(returning: x) } else { self.came?(x) } } }
    }
    /// A question to one's own server; an answer that says «error» comes back as such.
    func ask(_ type: String, _ inner: String, to: String? = nil) async throws -> Xml {
        let id = UUID().uuidString, late = Task { try await Task.sleep(for: .seconds(20)); waits.removeValue(forKey: id)?.resume(throwing: ChatError.unclear) }; defer { late.cancel() }
        return try await withCheckedThrowingContinuation { c in guard !over else { c.resume(throwing: EggError.offline); return }; waits[id] = c
            Task { do { try await send("<iq xmlns='jabber:client' type='\(type)' id='\(id)'\(to.map { " to='\(Xml.safe($0))'" } ?? "")>\(inner)</iq>") } catch { waits.removeValue(forKey: id)?.resume(throwing: error) } } }
    }
}

/// XMPP (RFC 6120, 6121), for talks between two. All messages are read from one place, the archive that the server keeps (XEP-0313): what arrives directly is only
/// a sign to look there. So nothing comes twice, nobody can slip a message in, and no other device of the person misses one because the egg was faster.
@MainActor final class ChatXmpp: ChatAccount {
    /// `partly`: the archive keeps only what contacts wrote.
    struct Key: Codable { var jid, url: String, pass: Scram.Kept, partly: Bool? }
    struct Past: Codable { var last: String?, names: [String: String] = [:], locked: [String] = [] }
    static let slot = "chatXmpp", archive = "urn:xmpp:mam:2"
    static var saved: ChatXmpp? { guard let s = Secret.get(slot), let k = try? JSONDecoder().decode(Key.self, from: Data(s.utf8)) else { return nil }; return ChatXmpp(k) }
    let id = "xmpp", can: ChatAbility = []; var name: String { key.jid }; var partly: Bool { key.partly == true }
    private(set) var problem: String?, fresh = false
    private let key: Key; private var gone = false, task: Task<Void, Never>?, past: Past?, line: XmppLine?, wake = false, looking = false, sending = 0, ending = false, refused: Set<String> = [], found: [String: [Xml]] = [:]; private weak var book: ChatBook?
    init(_ k: Key) { key = k }
    nonisolated static func bare(_ j: String) -> String { String(j.prefix { $0 != "/" }).lowercased() }

    // ---- listening
    func start(_ b: ChatBook, _ egg: Egg) {
        ending = false; guard task == nil, !gone else { return }; book = b; fresh = false; if past == nil { past = b.past[id].flatMap { try? JSONDecoder().decode(Past.self, from: $0) } ?? Past() }
        task = Task { [weak self] in
            var wait = 2.0
            while let self, !self.gone, !Task.isCancelled, ChatWeb.open(egg) {
                do { try await self.run(egg) { wait = 2 } } catch {
                    self.line?.close(); self.line = nil; guard !Task.isCancelled, !self.gone else { return }; self.problem = ChatWeb.brief(error); self.fresh = true; egg.dirty = true; if case ChatError.out = error { return }
                    try? await Task.sleep(for: .seconds(wait)); wait = min(60, wait * 2)
                }
            }
        }
    }
    /// A message that is on its way still gets its answer.
    func stop() { if sending > 0, !gone { ending = true } else { kill() } }
    private func kill() { ending = false; task?.cancel(); task = nil; line?.close(); line = nil }
    private func run(_ egg: Egg, _ well: () -> Void) async throws {
        let k = key.pass; let l = try await XmppLine.open(egg, key.jid, key.url) { a, strong in guard k.strong == strong, k.salt == a.salt, k.rounds == a.rounds, let d = Data(base64Encoded: k.salted) else { throw ChatError.out }; return d }
        guard !gone, !Task.isCancelled else { l.close(); throw CancellationError() }; line = l; l.came = { [weak self] in self?.stanza($0) }
        let r = try await l.ask("get", "<query xmlns='jabber:iq:roster'/>"); guard !gone else { throw CancellationError() }; roster(r)
        _ = try await l.ask("set", "<enable xmlns='urn:xmpp:carbons:2'/>"); try await l.send("<presence xmlns='jabber:client'><priority>-1</priority></presence>")          // below zero: messages keep going to the person's other devices
        while !l.over, !gone, !Task.isCancelled {
            wake = false; try await look(egg); problem = nil; fresh = true; well(); for _ in 0..<40 where !wake && !l.over && !Task.isCancelled { try await Task.sleep(for: .milliseconds(500)) }; try await Task.sleep(for: .milliseconds(300)) }
        throw EggError.offline
    }
    private func stanza(_ x: Xml) {
        guard x.name == "message" else { return }; let from = Self.bare(x.at["from"] ?? key.jid)
        if let r = x.kid("result", Self.archive) { if from == key.jid, let q = r.at["queryid"], found[q] != nil, found[q]!.count < 200 { found[q]!.append(r) }; return }
        if x.at["type"] == "error" { if let i = x.at["id"], refused.count < 50 { refused.insert(from + "|" + i) }; return }; wake = true
    }
    private func roster(_ x: Xml) {
        var p = past ?? Past(); guard let q = x.kid("query", "jabber:iq:roster"), let book else { return }; p.names = [:]
        for i in q.kids.prefix(300) where i.name == "item" && ["both", "to", "from"].contains(i.at["subscription"] ?? "") { let j = Self.bare(i.at["jid"] ?? ""); guard !j.isEmpty, j.utf8.count < 400 else { continue }; p.names[j] = ChatText.name(i.at["name"]) ?? ChatText.name(String(j.prefix { $0 != "@" })) ?? "Unbekannt" }
        past = p; book.merge(id) { for j in p.names.keys { _ = thread(j, p, book) }; return (false, try? JSONEncoder().encode(p)) }
    }
    /// The chat with somebody, made if there is none yet. Whoever is not among the contacts is a stranger, whatever they call themselves.
    private func thread(_ j: String, _ p: Past, _ book: ChatBook) -> Int {
        let i: Int; if let k = book.at("xmpp:" + j) { i = k } else { book.threads.append(ChatThread(id: "xmpp:" + j, name: "", face: "", kind: .stranger, list: [], service: id, by: id, room: j, whom: ChatText.clean(j))); i = book.threads.count - 1 }
        let n = p.names[j]; book.threads[i].name = n ?? ChatText.name(j) ?? "Unbekannt"; book.threads[i].kind = n == nil ? .stranger : .person; book.threads[i].face = "@" + (book.threads[i].name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "#"); if p.locked.contains(j) { book.threads[i].lock = true }; return i
    }
    /// Gets what is new in the archive. One at a time, or two would take the same step twice.
    private func look(_ egg: Egg) async throws {
        while looking { try await Task.sleep(for: .milliseconds(50)) }; looking = true; defer { looking = false }
        for _ in 0..<10 {
            guard let l = line, !gone else { throw EggError.offline }; let q = UUID().uuidString, after = past?.last; found[q] = []; defer { found[q] = nil }
            let r = try await l.ask("set", "<query xmlns='\(Self.archive)' queryid='\(q)'><x xmlns='jabber:x:data' type='submit'><field var='FORM_TYPE' type='hidden'><value>\(Self.archive)</value></field></x><set xmlns='http://jabber.org/protocol/rsm'><max>50</max>\(after.map { "<after>\(Xml.safe($0))</after>" } ?? "<before/>")</set></query>")
            guard !gone, var p = past, let book else { throw CancellationError() }
            if r.at["type"] == "error" { guard after != nil, r.kid("error")?.kid("item-not-found") != nil else { throw ChatError.failed }; past?.last = nil; continue }          // the archive has forgotten the place: begin anew
            guard let fin = r.kid("fin", Self.archive) else { throw ChatError.failed }; let l2 = found[q] ?? []; if let z = fin.kid("set")?.kid("last")?.text, !z.isEmpty, z.utf8.count < 500 { p.last = z } else if let z = l2.last?.at["id"], z.utf8.count < 500 { p.last = z }
            book.merge(id) { var w = false; for x in l2 where message(x, &p, book, old: after == nil) { w = true }; return (w, try? JSONEncoder().encode(p)) }; past = p; egg.dirty = true; if after == nil || fin.at["complete"] == "true" || l2.isEmpty { return }
        }
        wake = true
    }
    private static let hidden: Set<String> = ["eu.siacs.conversations.axolotl", "jabber:x:encrypted", "urn:xmpp:openpgp:0", "urn:xmpp:eme:0"]
    private static func time(_ s: String?) -> Date { guard let s, s.count < 40 else { return Date() }; let f = ISO8601DateFormatter(); var d = f.date(from: s); if d == nil { f.formatOptions.insert(.withFractionalSeconds); d = f.date(from: s) }; return min(Date(), d ?? Date()) }
    private static func secret(_ m: Xml) -> Bool { m.kid("body")?.text.hasPrefix("?OTR") == true || m.kids.contains { hidden.contains($0.ns) || $0.ns.hasPrefix("urn:xmpp:omemo:") } }
    /// The last messages with this one person, looked at once more before each of one's own: a chat that was encrypted long ago is older than what the egg has read.
    private func plain(_ peer: String, _ thread: String) async throws {
        guard let l = line, !gone else { throw EggError.offline }; let q = UUID().uuidString; found[q] = []; defer { found[q] = nil }
        let r = try await l.ask("set", "<query xmlns='\(Self.archive)' queryid='\(q)'><x xmlns='jabber:x:data' type='submit'><field var='FORM_TYPE' type='hidden'><value>\(Self.archive)</value></field><field var='with'><value>\(Xml.safe(peer))</value></field></x><set xmlns='http://jabber.org/protocol/rsm'><max>50</max><before/></set></query>")
        guard !gone, r.at["type"] == "result", r.kid("fin", Self.archive) != nil, var p = past else { throw ChatError.failed }; guard p.locked.contains(peer) || (found[q] ?? []).contains(where: { $0.kid("forwarded", "urn:xmpp:forward:0")?.kid("message").map(Self.secret) == true }) else { return }
        if !p.locked.contains(peer) { p.locked = Array((p.locked + [peer]).suffix(1000)) }; past = p; if let book, let i = book.at(thread) { book.threads[i].lock = true; book.merge(id) { (false, try? JSONEncoder().encode(p)) } }; throw ChatError.secret
    }
    private func message(_ r: Xml, _ p: inout Past, _ book: ChatBook, old: Bool) -> Bool {
        guard let f = r.kid("forwarded", "urn:xmpp:forward:0"), let m = f.kid("message"), let rid = r.at["id"], rid.utf8.count < 500, !["groupchat", "error"].contains(m.at["type"] ?? "") else { return false }
        let from = Self.bare(m.at["from"] ?? key.jid), to = Self.bare(m.at["to"] ?? key.jid), mine = from == key.jid, peer = mine ? to : from; guard mine || to == key.jid, !peer.isEmpty, peer.utf8.count < 400 else { return false }
        let body = ChatText.clean(ChatText.cap(m.kid("body")?.text ?? "", 4000)).trimmingCharacters(in: .whitespaces), secret = Self.secret(m); guard secret || !body.isEmpty else { return false }
        if secret, !p.locked.contains(peer) { p.locked = Array((p.locked + [peer]).suffix(1000)) }; let i = thread(peer, p, book); guard !book.threads[i].list.contains(where: { $0.remote == rid }) else { return false }
        if mine, let u = m.at["id"].flatMap(UUID.init), let j = book.threads[i].list.firstIndex(where: { $0.id == u }) { book.threads[i].list[j].remote = rid; book.threads[i].list[j].state = .sent; return false }
        if mine { for j in book.threads[i].list.indices where !book.threads[i].list[j].mine { book.threads[i].list[j].seen = true } }                 // answered on another device
        let t = Self.time(f.kid("delay", "urn:xmpp:delay")?.at["stamp"]); book.threads[i].list.append(ChatMessage(who: mine ? "" : book.threads[i].name, text: secret ? "" : body, at: t, state: mine ? .sent : nil, seen: !mine && old ? true : nil, remote: rid, from: from, info: secret ? "Verschlüsselt, hier nicht lesbar" : nil))
        if mine { book.threads[i].wrote = max(book.threads[i].wrote ?? .distantPast, t) }; return !mine && !old
    }

    // ---- writing
    /// Looks into the archive first: a message that is tried again may have arrived after all, and the chat may have become an encrypted one. Sent is what stands there afterwards.
    func send(_ o: ChatOut, in t: ChatThread, _ egg: Egg) async throws -> ChatMessage.State {
        guard case .message(let m) = o, let peer = t.room, t.lock != true else { throw ChatError.secret }; sending += 1; defer { sending -= 1; if sending == 0, ending { kill() } }
        func there() -> Bool { book.flatMap { b in b.at(t.id).flatMap { b.threads[$0].list.first { $0.id == m.id }?.remote } } != nil }
        for _ in 0..<40 where line == nil && !gone && problem == nil { try await Task.sleep(for: .milliseconds(200)) }; do { try await look(egg) } catch { throw error is EggError ? error : ChatError.failed }
        if there() { return .sent }; guard let l = line, !gone else { throw EggError.offline }; do { try await plain(peer, t.id) } catch ChatError.unclear { throw ChatError.failed }; guard !l.over else { throw EggError.offline }
        try await l.send("<message xmlns='jabber:client' to='\(Xml.safe(peer))' type='chat' id='\(m.id.uuidString)'><body>\(Xml.safe(m.text))</body><origin-id xmlns='urn:xmpp:sid:0' id='\(m.id.uuidString)'/></message>")
        for _ in 0..<8 { do { try await look(egg) } catch { throw ChatError.unclear }; if there() { return .sent }; if [peer, Self.bare(key.jid), String(peer.split(separator: "@").last ?? "")].contains(where: { refused.remove($0 + "|" + m.id.uuidString) != nil }) { throw ChatError.failed }; try? await Task.sleep(for: .seconds(1)) }
        throw ChatError.unclear
    }

    // ---- signing in and out
    struct Door { let jid, url: String; var host: String { URL(string: url)?.host ?? "" } }
    static func find(_ user: String, _ egg: Egg) async throws -> Door {
        let u = user.trimmingCharacters(in: .whitespaces).lowercased(); guard let m = u.wholeMatch(of: /([^@\/\s<>&'":]{1,200})@([a-z0-9.\-]{1,200}(?::[0-9]{1,5})?)/) else { throw ChatError.bad("So sieht eine Adresse aus: name@server.ch") }
        let r = try await ChatWeb.ask(egg, "GET", ChatWeb.front(String(m.2)) + "/.well-known/host-meta", most: 50_000, follows: true); let links = r.code == 200 ? Xml.read(String(decoding: r.data, as: UTF8.self))?.kids ?? [] : []
        guard let h = links.first(where: { $0.name == "Link" && $0.at["rel"] == "urn:xmpp:alt-connections:websocket" && ($0.at["href"] ?? "").count < 300 && URL(string: $0.at["href"] ?? "").map { ChatWeb.safe($0, "ws") } == true })?.at["href"] else { throw ChatError.bad("Dieser Server nennt keinen Zugang über WebSocket. Einen anderen kann das Ei nicht.") }
        return Door(jid: u, url: h)
    }
    static func enter(_ d: Door, _ password: String, _ book: ChatBook, _ egg: Egg) async throws {
        guard !book.accounts.contains(where: { $0.id == "xmpp" }) else { throw ChatError.bad("Schon angemeldet") }; var kept: Scram.Kept?
        let l: XmppLine; do { l = try await XmppLine.open(egg, d.jid, d.url) { a, strong in
            guard let s = Data(base64Encoded: a.salt), let k = await Task.detached(operation: { Scram.stretch(password, s, a.rounds, strong) }).value else { throw ChatError.failed }; kept = Scram.Kept(strong: strong, salt: a.salt, rounds: a.rounds, salted: k.base64EncodedString()); return k } } catch ChatError.out { throw ChatError.bad("Name oder Passwort stimmt nicht") }
        defer { l.close() }; let i = try await l.ask("get", "<query xmlns='http://jabber.org/protocol/disco#info'/>", to: d.jid); guard i.kid("query")?.kids.contains(where: { $0.name == "feature" && $0.at["var"] == archive }) == true else { throw ChatError.bad("Dieser Server führt kein Archiv. Ohne das kann das Ei nicht mitlesen.") }
        // a server that has an archive need not use it for this person; what it says is only read, never changed
        let keep = try await l.ask("get", "<prefs xmlns='\(archive)'/>").kid("prefs", archive)?.at["default"]; if keep == "never" { throw ChatError.bad("Das Archiv deines Kontos ist ausgeschaltet. Schalte es in einer anderen XMPP-App ein.") }
        guard ChatWeb.open(egg), let kept, !book.accounts.contains(where: { $0.id == "xmpp" }) else { throw ChatError.barred }; let a = ChatXmpp(Key(jid: d.jid, url: d.url, pass: kept, partly: keep == "roster" ? true : nil)); Secret.set(slot, String(data: try JSONEncoder().encode(a.key), encoding: .utf8)); book.add(a)
    }
    /// The server keeps no key for the egg: once this line is closed, there is nothing left to sign out of.
    func leave(_ egg: Egg) async -> Bool { gone = true; kill(); Secret.set(Self.slot, nil); (book ?? .shared).remove(id); past = nil; return true }
}

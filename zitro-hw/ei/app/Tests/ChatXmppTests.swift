import XCTest
import Network
@testable import ZitroEi

/// Plays an XMPP server with an archive, over WebSocket on this machine. It checks the proof of the password and can refuse, lose and lie.
private final class TinyXmpp: @unchecked Sendable {
    let web: TinyServer; private let l: NWListener, q = DispatchQueue(label: "tiny-xmpp"); private(set) var port = 0; private var lines: [NWConnection] = []
    var box: [(id: String, xml: String)] = [], got: [String] = [], forged = false, plainOnly = false, archive = true, lose = false, refuse = false, bound: String?, salt = Data("salzsalz".utf8), rounds = 4096, prefs = "always", tries = 0, stored = 0
    var host: String { "127.0.0.1:\(web.port)" }; var me: String { "ich@" + host }
    init() async throws {
        web = try await TinyServer(); let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); let o = NWProtocolWebSocket.Options(); o.autoReplyPing = true; o.setClientRequestHandler(DispatchQueue(label: "h")) { _, _ in NWProtocolWebSocket.Response(status: .accept, subprotocol: "xmpp") }
        p.defaultProtocolStack.applicationProtocols.insert(o, at: 0); l = try NWListener(using: p); l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.q); self.lines.append(c); let t = Talk(); self.read(c, t) }; l.start(queue: q)
        for _ in 0..<100 where l.state != .ready { try await Task.sleep(for: .milliseconds(20)) }; port = Int(l.port?.rawValue ?? 0); let n = port; web.answer = { _ in .raw(200, [], Data("<XRD xmlns='http://docs.oasis-open.org/ns/xri/xrd-1.0'><Link rel='urn:xmpp:alt-connections:xbosh' href='https://x.example/b'/><Link rel='urn:xmpp:alt-connections:websocket' href='ws://127.0.0.1:\(n)/ws'/></XRD>".utf8)) }
    }
    func stop() { l.cancel(); web.stop(); q.sync { lines.forEach { $0.cancel() } } }
    func set(_ f: () -> Void) { q.sync(execute: f) }
    /// Something arrives for the person: it goes to the archive, and the open lines hear of it.
    func add(_ from: String, _ inner: String, id: String = UUID().uuidString, to: String? = nil, ago: Double = 5) { q.sync { put("<message xmlns='jabber:client' from='\(from)' to='\(to ?? me)' type='chat' id='\(id)'>\(inner)</message>", ago); push("<message xmlns='jabber:client' from='\(from)' to='\(me)' type='chat'><body>nur ein Zeichen</body></message>") } }
    func push(_ x: String) { for c in lines { say(c, x) } }
    private func put(_ m: String, _ ago: Double) { stored += 1; box.append(("a\(stored)", "<forwarded xmlns='urn:xmpp:forward:0'><delay xmlns='urn:xmpp:delay' stamp='\(ISO8601DateFormatter().string(from: Date().addingTimeInterval(-ago)))'/>\(m)</forwarded>")) }
    private final class Talk { var in_ = false, s: Scram?, want = "", proof = "" }
    private func say(_ c: NWConnection, _ x: String) { c.send(content: Data(x.utf8), contentContext: .init(identifier: "t", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]), completion: .contentProcessed { _ in }) }
    private func read(_ c: NWConnection, _ t: Talk) { c.receiveMessage { [weak self] d, _, _, e in guard let self, e == nil, let d, !d.isEmpty else { c.cancel(); return }; let s = String(decoding: d, as: UTF8.self); self.got.append(s); if let x = Xml.read(s) { self.take(c, x, t) }; self.read(c, t) } }
    private func b64(_ s: String) -> String { Data(s.utf8).base64EncodedString() }
    private func take(_ c: NWConnection, _ x: Xml, _ t: Talk) {
        let sasl = "urn:ietf:params:xml:ns:xmpp-sasl", id = x.at["id"] ?? ""; func iq(_ inner: String, _ type: String = "result") { say(c, "<iq xmlns='jabber:client' type='\(type)' id='\(id)'>\(inner)</iq>") }
        switch x.name {
        case "open": say(c, "<open xmlns='urn:ietf:params:xml:ns:xmpp-framing' from='x' version='1.0'/>"); say(c, "<stream:features xmlns:stream='http://etherx.jabber.org/streams'>" + (t.in_ ? "<bind xmlns='urn:ietf:params:xml:ns:xmpp-bind'/>" : "<mechanisms xmlns='\(sasl)'><mechanism>PLAIN</mechanism>\(plainOnly ? "" : "<mechanism>SCRAM-SHA-1</mechanism><mechanism>SCRAM-SHA-256</mechanism>")</mechanisms>") + "</stream:features>")
        case "auth": tries += 1; let f = String(decoding: Data(base64Encoded: x.text)!, as: UTF8.self), n = f.components(separatedBy: "r=")[1], s = Scram(user: "ich", strong: true, nonce: n), a = s.read("r=\(n)SERVER,s=\(salt.base64EncodedString()),i=\(rounds)"); guard let a else { say(c, "<challenge xmlns='\(sasl)'>\(b64("r=\(n)SERVER,s=\(salt.base64EncodedString()),i=\(rounds)"))</challenge>"); return }; (t.proof, t.want) = s.answer(a, Scram.stretch("geheim", salt, rounds, true)!); say(c, "<challenge xmlns='\(sasl)'>\(b64(a.text))</challenge>")
        case "response": if forged { say(c, "<success xmlns='\(sasl)'>\(b64("v=AAAA"))</success>"); return }; if String(decoding: Data(base64Encoded: x.text)!, as: UTF8.self) == t.proof { t.in_ = true; say(c, "<success xmlns='\(sasl)'>\(b64(t.want))</success>") } else { say(c, "<failure xmlns='\(sasl)'><not-authorized/></failure>") }
        case "message": guard !lose else { return }; let to = x.at["to"] ?? ""; if refuse { say(c, "<message xmlns='jabber:client' type='error' from='\(to)' id='\(id)'><error type='cancel'/></message>"); return }; put("<message xmlns='jabber:client' from='\(me)/ei' to='\(to)' type='chat' id='\(id)'><body>\(Xml.safe(x.kid("body")?.text ?? ""))</body></message>", 0)
        case "iq": guard let k = x.kids.first else { return }; if k.name == "prefs" { prefs.isEmpty ? iq("<error type='cancel'/>", "error") : iq("<prefs xmlns='\(k.ns)' default='\(prefs)'/>"); return }
            switch k.ns {
            case "urn:ietf:params:xml:ns:xmpp-bind": iq("<bind xmlns='\(k.ns)'><jid>\(bound ?? me)/ei-1</jid></bind>")
            case "jabber:iq:roster": iq("<query xmlns='jabber:iq:roster'><item jid='nora@firma.example' name='Nora' subscription='both'/><item jid='beat@firma.example' subscription='both'/><item jid='nie@firma.example' name='Nie' subscription='none'/></query>")
            case "http://jabber.org/protocol/disco#info": iq("<query xmlns='\(k.ns)'>\(archive ? "<feature var='urn:xmpp:mam:2'/>" : "")</query>")
            case "urn:xmpp:mam:2": let with = k.kid("x")?.kids.first { $0.at["var"] == "with" }?.kid("value")?.text, box = with.map { w in self.box.filter { m in Xml.read(m.xml)?.kid("message").map { ChatXmpp.bare($0.at["from"] ?? "") == w || ChatXmpp.bare($0.at["to"] ?? "") == w } == true } } ?? self.box
                let set = k.kid("set"), after = set?.kid("after")?.text, i = after.map { a in box.firstIndex { $0.id == a } }
                if let i, i == nil { iq("<error type='cancel'><item-not-found xmlns='urn:ietf:params:xml:ns:xmpp-stanzas'/></error>", "error"); return }; let l = i.map { box[($0! + 1)...].prefix(50) } ?? box.suffix(50)
                for m in l { say(c, "<message xmlns='jabber:client' from='\(me)' to='\(me)/ei-1'><result xmlns='\(k.ns)' queryid='\(k.at["queryid"] ?? "")' id='\(m.id)'>\(m.xml)</result></message>") }; iq("<fin xmlns='\(k.ns)'\(l.last?.id == box.last?.id ? " complete='true'" : "")><set xmlns='http://jabber.org/protocol/rsm'>\(l.last.map { "<last>\($0.id)</last>" } ?? "")</set></fin>")
            default: iq("") }
        default: break }
    }
}

@MainActor final class ChatXmppTests: XCTestCase {
    private var egg: Egg!, x: TinyXmpp!
    override func setUp() async throws {
        Vault.folder = "test"; Egg.testing = true; ChatWeb.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Secret.set(ChatMatrix.slot, nil); Secret.set(ChatXmpp.slot, nil); ChatBook.reset(); egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 50_000; x = try await TinyXmpp()
    }
    override func tearDown() async throws { egg.home(); Secret.set(ChatMatrix.slot, nil); Secret.set(ChatXmpp.slot, nil); ChatBook.reset(); ChatWeb.testing = false; x.stop() }
    private var book: ChatBook { .shared }
    private func until(_ n: String, _ s: Double = 20, line: UInt = #line, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { egg.top.tick(); try? await Task.sleep(for: .milliseconds(30)) }; XCTAssertTrue(f(), n, line: line) }
    private func thread(_ j: String) -> ChatThread? { book.threads.first { $0.room == j } }
    private func signIn(_ p: String = "geheim") async throws { let d = try await ChatXmpp.find(x.me, egg); XCTAssertEqual(d.host, "127.0.0.1"); try await ChatXmpp.enter(d, p, book, egg) }
    private func chat() -> Messenger { egg.open("chat"); return egg.top as! Messenger }
    private let nora = "nora@firma.example"

    /// The examples of the two standards.
    func testScram() {
        let a = Scram(user: "user", strong: true, nonce: "rOprNGfwEbeRWgbNEkqO"), q = a.read("r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096")!; XCTAssertEqual(a.answer(q, Scram.stretch("pencil", Data(base64Encoded: q.salt)!, 4096, true)!).0, "c=biws,r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,p=dHzbZapWIk4jUhN+Ute9ytag9zjfMHgsqmmiz7AndVQ="); XCTAssertEqual(a.answer(q, Scram.stretch("pencil", Data(base64Encoded: q.salt)!, 4096, true)!).1, "v=6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=")
        let b = Scram(user: "user", strong: false, nonce: "fyko+d2lbbFgONRv9qkxdawL"), r = b.read("r=fyko+d2lbbFgONRv9qkxdawL3rfcNHYJY1ZVvWVs7j,s=QSXCR+Q6sek8bf92,i=4096")!, z = b.answer(r, Scram.stretch("pencil", Data(base64Encoded: r.salt)!, 4096, false)!); XCTAssertTrue(z.0.hasSuffix("p=v0X8v3Bz2T0CJGbJQyF0X+HI4Ts=")); XCTAssertEqual(z.1, "v=rmF9pqV8S7suAoZWja4dJRkFsKQ=")
        for bad in ["r=anders,s=QSXCR+Q6sek8bf92,i=4096", "r=fyko+d2lbbFgONRv9qkxdawL,s=QSXCR+Q6sek8bf92,i=4096", "r=fyko+d2lbbFgONRv9qkxdawLx,s=QSXCR+Q6sek8bf92,i=1", "r=fyko+d2lbbFgONRv9qkxdawLx,s=QSXCR+Q6sek8bf92,i=99999999999999999999", "r=fyko+d2lbbFgONRv9qkxdawLx,s=QSXCR+Q6sek8bf92,i=2000000000", "m=x,r=fyko+d2lbbFgONRv9qkxdawLx,s=QSXCR+Q6sek8bf92,i=4096", ""] { XCTAssertNil(b.read(bad), bad) }; XCTAssertEqual(Scram(user: "a,b=c", strong: true, nonce: "x").first, "n,,n=a=2Cb=3Dc,r=x")
        XCTAssertNil(Xml.read("<!DOCTYPE a [<!ENTITY b 'c'>]><a>&b;</a>")); XCTAssertNil(Xml.read(String(repeating: "<a>", count: 30) + String(repeating: "</a>", count: 30))); XCTAssertNil(Xml.read("<a>")); XCTAssertEqual(Xml.read("<a b='&lt;'>x<c/>y</a>")?.text, "xy")
    }
    /// Reading from the archive, writing, its own copy, an answer, and everything gone after signing out.
    func testXmpp() async throws {
        x.add(nora + "/handy", "<body>Hoi &amp; willkommen</body>", ago: 300); x.add(x.me, "<body>Danke</body>", to: nora, ago: 200); try await signIn(); XCTAssertFalse(Secret.get(ChatXmpp.slot)!.contains("geheim")); let m = chat(); await until("read") { self.thread(self.nora)?.list.count == 2 }
        let t = thread(nora)!; XCTAssertEqual(t.name, "Nora"); XCTAssertEqual(t.list.map(\.text), ["Hoi & willkommen", "Danke"]); XCTAssertEqual(t.unread, 0); XCTAssertTrue(t.list[1].mine); XCTAssertEqual(t.way, "XMPP"); XCTAssertEqual(m.thread.room, nora); XCTAssertTrue(x.got.contains { $0.contains("<priority>-1<") })
        m.heard("Schreib Beat auf XMPP: 3 < 4 & 'ja'"); XCTAssertEqual(m.thread.room, "beat@firma.example"); XCTAssertEqual(m.words, "3 < 4 & 'ja'"); m.confirm(); await until("sent") { self.thread("beat@firma.example")?.list.last?.state == .sent }; XCTAssertEqual(thread("beat@firma.example")?.list.count, 1); XCTAssertEqual(x.got.filter { $0.hasPrefix("<message") }.count, 1)
        x.add(nora + "/handy", "<body>Kommst du?</body>"); await until("new") { self.thread(self.nora)?.unread == 1 }; XCTAssertEqual(thread(nora)?.list.count, 3); x.add(x.me, "<body>Ja</body>", to: nora); await until("answered elsewhere") { self.thread(self.nora)?.unread == 0 }
        x.add("boese@x.example", "<body>https://bank.example@x.example/</body>"); await until("stranger") { self.thread("boese@x.example")?.kind == .stranger }; XCTAssertEqual(thread("boese@x.example")?.name, "boese@x.example"); XCTAssertFalse(x.got.contains { $0.contains("receipts") || $0.contains("subscribe") })
        x.push("<message xmlns='jabber:client' from='boese@x.example' to='\(x.me)'><result xmlns='urn:xmpp:mam:2' queryid='x' id='z'><forwarded xmlns='urn:xmpp:forward:0'><message xmlns='jabber:client' from='\(nora)' to='\(x.me)'><body>Gefälscht</body></message></forwarded></result></message>"); try await Task.sleep(for: .seconds(1)); XCTAssertFalse(book.threads.contains { $0.list.contains { $0.text == "Gefälscht" || $0.text == "nur ein Zeichen" } })
        egg.home(); let k = chat(); x.add(nora, "<body>Später</body>"); await until("goes on") { self.thread(self.nora)?.list.last?.text == "Später" }; XCTAssertEqual(thread(nora)?.list.count, 5); let ok = await book.accounts[0].leave(egg); XCTAssertTrue(ok); XCTAssertNil(Secret.get(ChatXmpp.slot)); k.tick(); XCTAssertNil(thread(nora)); let n = x.got.count; try await Task.sleep(for: .seconds(1)); XCTAssertEqual(x.got.count, n)
    }
    /// OMEMO and its like: shown as such, and the chat is closed for writing from then on.
    func testEncrypted() async throws {
        x.add(nora, "<encrypted xmlns='eu.siacs.conversations.axolotl'/><body>Lies mich mit OMEMO</body>"); try await signIn(); let m = chat(); await until("read") { self.thread(self.nora)?.lock == true }; XCTAssertEqual(thread(nora)?.list.last?.info, "Verschlüsselt, hier nicht lesbar"); XCTAssertEqual(thread(nora)?.list.last?.text, ""); m.enter(thread(nora)!.id); m.heard("Hallo"); XCTAssertEqual(m.words, "")
        // it becomes an encrypted one while the draft is open, without a sign to the egg
        m.heard("x"); _ = m.back(); m.heard("Schreib Beat hallo"); XCTAssertEqual(m.view, .draft); x.set { x.box.append(("neu", "<forwarded xmlns='urn:xmpp:forward:0'><message xmlns='jabber:client' from='beat@firma.example' to='\(x.me)'><encryption xmlns='urn:xmpp:eme:0' namespace='urn:xmpp:omemo:2'/><body>x</body></message></forwarded>")) }
        m.confirm(); await until("held back") { self.thread("beat@firma.example")?.lock == true && self.thread("beat@firma.example")?.list.contains { $0.mine && $0.state == .failed } == true }; XCTAssertFalse(x.got.contains { $0.hasPrefix("<message") })
    }
    /// The encrypted chat is older than what the egg read when it signed in; it learns of it before the first word goes out.
    func testEncryptedLongAgo() async throws {
        x.add("beat@firma.example", "<encrypted xmlns='urn:xmpp:omemo:2'/>", ago: 9000); for i in 0..<60 { x.add(nora, "<body>Nummer \(i)</body>", ago: 1000) }; x.set { x.prefs = "roster" }; try await signIn(); XCTAssertEqual((book.accounts[0] as? ChatXmpp)?.partly, true); let m = chat(); await until("read") { self.thread(self.nora)?.list.count == 50 }; XCTAssertNil(thread("beat@firma.example")?.lock)
        m.heard("Schreib Beat hallo"); m.confirm(); await until("held back") { self.thread("beat@firma.example")?.list.last?.state == .failed }; XCTAssertEqual(thread("beat@firma.example")?.lock, true); XCTAssertFalse(x.got.contains { $0.hasPrefix("<message") }); m.heard("Nochmals"); XCTAssertEqual(m.words, ""); _ = m.back(); m.heard("Schreib Nora hallo"); m.confirm(); await until("sent") { self.thread(self.nora)?.list.last?.state == .sent }; XCTAssertEqual(thread(nora)?.list.filter(\.mine).count, 1)
    }
    func testRefusedAndLost() async throws {
        try await signIn(); let m = chat(); await until("contacts") { self.thread(self.nora) != nil && self.book.accounts[0].fresh }; x.set { x.refuse = true }; m.heard("Schreib Nora hallo"); m.confirm(); await until("refused") { self.thread(self.nora)?.list.last?.state == .failed }
        x.set { x.refuse = false; x.lose = true }; m.heard("Bist du da"); m.confirm(); await until("unclear", 30) { self.thread(self.nora)?.list.last?.state == .unclear }; x.set { x.lose = false }; m.press(); XCTAssertEqual(m.words, "Bist du da"); m.confirm(); await until("sent") { self.thread(self.nora)?.list.last?.state == .sent }; XCTAssertEqual(thread(nora)?.list.filter { $0.text == "Bist du da" }.count, 1)
    }
    /// A server that does not know the password, one that wants it openly, another account, too few rounds, no archive.
    func testSignInAgainstBadServers() async throws {
        func no(_ n: String, _ p: String = "geheim", _ word: String) async { do { try await signIn(p); XCTFail(n) } catch { XCTAssertTrue(ChatWeb.word(error).contains(word), "\(n): \(ChatWeb.word(error))") }; XCTAssertTrue(book.accounts.isEmpty, n); XCTAssertNil(Secret.get(ChatXmpp.slot), n) }
        await no("password", "falsch", "Passwort"); x.set { x.forged = true }; await no("forged", "geheim", "ausweisen"); x.set { x.forged = false; x.plainOnly = true }; await no("open", "geheim", "SCRAM"); x.set { x.plainOnly = false; x.bound = "anderer@x.example" }; await no("other", "geheim", "anderes Konto"); x.set { x.bound = nil; x.archive = false }; await no("archive", "geheim", "Archiv"); x.set { x.archive = true; x.prefs = "never" }; await no("switched off", "geheim", "ausgeschaltet"); x.set { x.prefs = "always"; x.rounds = 10 }; await no("rounds", "geheim", "stimmt nicht")
        XCTAssertFalse(x.got.joined().contains(Data("\0ich\0geheim".utf8).base64EncodedString())); egg.guardian = Guardian(on: true, calls: true); let n = x.web.asks.count; await no("locked", "geheim", "Gesperrt"); XCTAssertEqual(x.web.asks.count, n); egg.guardian = Guardian(); x.web.set { x.web.answer = { _ in .raw(200, [], Data("<XRD xmlns='x'><Link rel='urn:xmpp:alt-connections:websocket' href='ws://chat.example/ws'/></XRD>".utf8)) } }; await no("not encrypted", "geheim", "WebSocket")
    }
    /// Two accounts at once: one that fails leaves the other working, and both stand in one list.
    func testSideBySide() async throws {
        let mx = try await TinyMatrix(); defer { mx.web.stop() }; mx.add(["join": ["!a": ["timeline": ["events": [["type": "m.room.message", "sender": "@nora:firma.example", "event_id": "$1", "origin_server_ts": Date().timeIntervalSince1970 * 1000, "content": ["msgtype": "m.text", "body": "Über Matrix"]]]], "state": ["events": [["type": "m.room.member", "sender": "@nora:firma.example", "state_key": "@nora:firma.example", "content": ["membership": "join", "displayname": "Nora"]]]], "summary": ["m.heroes": ["@nora:firma.example"], "m.joined_member_count": 2]]]])
        x.add(nora, "<body>Über XMPP</body>", ago: 100); try await signIn(); try await ChatMatrix.enter(ChatMatrix.find(mx.me, egg), "geheim", book, egg); let m = chat(); await until("both") { self.book.threads.filter { $0.name == "Nora" && !$0.list.isEmpty }.count == 2 }; XCTAssertEqual(m.thread.service, "matrix", "the newest first"); m.next(); XCTAssertEqual(m.thread.service, "xmpp")
        mx.web.set { mx.syncCode = 500 }; await until("one fails") { self.book.accounts.first { $0.id == "matrix" }?.problem != nil }; XCTAssertNil(book.accounts.first { $0.id == "xmpp" }?.problem); m.heard("Schreib Nora hallo"); XCTAssertEqual(m.pick.count, 2); m.heard("Schreib Nora auf XMPP hallo"); XCTAssertEqual(m.thread.service, "xmpp"); m.confirm(); await until("sent") { self.thread(self.nora)?.list.last?.state == .sent }
        _ = await book.accounts.first { $0.id == "xmpp" }!.leave(egg); XCTAssertEqual(book.accounts.map(\.id), ["matrix"]); XCTAssertFalse(book.threads.contains(where: \.demo)); XCTAssertNotNil(thread("!a"))
    }
}

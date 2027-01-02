import XCTest
import Network
import SwiftUI
@testable import ZitroEi

/// A small web server on this machine, for the services the chat speaks to. One queue does everything.
final class TinyServer: @unchecked Sendable {
    struct Ask { let method, path: String, query: [String: String], key: String?, body: [String: Any] }
    enum Say { case json(Int, [String: Any]), raw(Int, [String], Data), drop, wait([String: Any]) }
    let q = DispatchQueue(label: "tiny"); private var l: NWListener!; private(set) var port = 0
    private var log: [Ask] = []; var answer: (Ask) -> Say = { _ in .json(404, [:]) }
    var asks: [Ask] { q.sync { log } }
    func set(_ f: () -> Void) { q.sync(execute: f) }
    init() async throws {
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any); l = try NWListener(using: p); l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: self.q); self.read(c, Data()) }; l.start(queue: q)
        for _ in 0..<100 where l.state != .ready { try await Task.sleep(for: .milliseconds(20)) }; port = Int(l.port?.rawValue ?? 0)
    }
    func stop() { l.cancel() }
    private func read(_ c: NWConnection, _ have: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, end, e in
            guard let self, e == nil else { c.cancel(); return }; let all = have + (d ?? Data())
            guard let cut = all.range(of: Data("\r\n\r\n".utf8)) else { end ? c.cancel() : self.read(c, all); return }
            let h = String(decoding: all[..<cut.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"); func head(_ n: String) -> String? { h.first { $0.lowercased().hasPrefix(n + ":") }.map { $0.dropFirst(n.count + 1).trimmingCharacters(in: .whitespaces) } }
            let body = all[cut.upperBound...]; if body.count < Int(head("content-length") ?? "0") ?? 0 { end ? c.cancel() : self.read(c, all); return }
            let w = h[0].split(separator: " ").map(String.init), u = w[1].split(separator: "?", maxSplits: 1).map(String.init); var query: [String: String] = [:]; for p in (u.count > 1 ? u[1] : "").split(separator: "&") { let k = p.split(separator: "=", maxSplits: 1).map(String.init); query[k[0]] = k.count > 1 ? k[1].removingPercentEncoding : "" }
            let a = Ask(method: w[0], path: u[0], query: query, key: head("authorization"), body: (try? JSONSerialization.jsonObject(with: Data(body))) as? [String: Any] ?? [:]); self.log.append(a); self.reply(c, a, 0)
        }
    }
    private func reply(_ c: NWConnection, _ a: Ask, _ n: Int) {
        var code = 200, more: [String] = [], d = Data()
        switch answer(a) {
        case .drop: c.cancel(); return
        case .wait(let j): if n < 40, c.state == .ready { q.asyncAfter(deadline: .now() + 0.05) { self.reply(c, a, n + 1) }; return }; d = (try? JSONSerialization.data(withJSONObject: j)) ?? Data()
        case .json(let x, let j): code = x; d = (try? JSONSerialization.data(withJSONObject: j)) ?? Data()
        case .raw(let x, let h, let b): code = x; more = h; d = b }
        c.send(content: Data((["HTTP/1.1 \(code) X", "Content-Type: application/json", "Content-Length: \(d.count)", "Connection: close"] + more).joined(separator: "\r\n").utf8) + Data("\r\n\r\n".utf8) + d, completion: .contentProcessed { _ in c.cancel() })
    }
}

/// Plays a Matrix home server for one person. `since` counts the steps that were handed out.
final class TinyMatrix: @unchecked Sendable {
    let web: TinyServer; var steps: [[String: Any]] = [], secret: Set<String> = [], sent: [(txn: String, kind: String, body: [String: Any], room: String)] = [], put = "ok", other: String?, state = "ok", login: [String: Any] = [:], redirect: String?, flows = ["m.login.password"], syncCode = 200, base: String?, media: [String: Data] = [:], asked: [String] = [], old = false, cdn: String?
    private var n = 0
    var me: String { "@ich:127.0.0.1:\(web.port)" }; var home: String { "127.0.0.1:\(web.port)" }
    init() async throws { web = try await TinyServer(); web.answer = { [unowned self] a in self.say(a) } }
    func add(_ rooms: [String: Any]) { web.set { steps.append(["rooms": rooms]) } }
    private func say(_ a: TinyServer.Ask) -> TinyServer.Say {
        let p = a.path; if p == "/.well-known/matrix/client" { return .json(200, ["m.homeserver": ["base_url": base ?? "http://127.0.0.1:\(web.port)"]]) }
        if p.hasSuffix("/versions") { return .json(200, ["versions": ["v1.11"]]) }
        if p.hasSuffix("/login") { if a.method == "GET" { return .json(200, ["flows": flows.map { ["type": $0] }]) }; guard a.body["password"] as? String == "geheim" else { return .json(403, ["errcode": "M_FORBIDDEN"]) }; return .json(200, ["access_token": "schluessel", "device_id": "EI", "user_id": other ?? me, "well_known": ["m.homeserver": ["base_url": "http://127.0.0.1:1"]]]) }
        if old, p.hasPrefix("/_matrix/media/v3/download/") { asked.append("alt " + (a.key ?? "ohne")); return .raw(200, [], media[p.components(separatedBy: "/").last!] ?? Data()) }
        guard a.key == "Bearer schluessel" else { return .json(401, ["errcode": "M_MISSING_TOKEN"]) }; if let redirect { return .raw(302, ["Location: \(redirect)\(p)"], Data()) }
        if p.contains("/v1/media/download/") { if old { return .json(404, ["errcode": "M_UNRECOGNIZED"]) }; asked.append(p); if let cdn { return .raw(307, ["Location: \(cdn)"], Data()) }; return media[p.components(separatedBy: "/").last!].map { .raw(200, [], $0) } ?? .json(404, ["errcode": "M_NOT_FOUND"]) }
        if p.hasSuffix("/logout") { return .json(200, [:]) }
        if p.hasSuffix("/sync") {
            if syncCode == 401 { return .json(401, ["errcode": "M_UNKNOWN_TOKEN"]) }; if syncCode != 200 { return .json(syncCode, [:]) }; if syncCode == 200, state == "big" { return .raw(200, [], Data(repeating: 32, count: 5_000_000)) }
            let i = Int(a.query["since"] ?? "") ?? 0; if i < steps.count { var s = steps[i]; s["next_batch"] = "\(i + 1)"; return .json(200, s) }; return a.query["timeout"] == "0" ? .json(200, ["next_batch": "\(i)"]) : .wait(["next_batch": "\(i)"])
        }
        let l = p.components(separatedBy: "/").map { $0.removingPercentEncoding ?? "" }
        if p.contains("/state/m.room.encryption") { return secret.contains(l[5]) ? .json(200, ["algorithm": "m.megolm.v1.aes-sha2"]) : state == "broken" ? .json(500, [:]) : state == "forbidden" ? .json(403, ["errcode": "M_FORBIDDEN"]) : .json(404, ["errcode": "M_NOT_FOUND"]) }
        if a.method == "PUT", l.count > 8 { if !sent.contains(where: { $0.txn == l[8] }) { sent.append((l[8], l[7], a.body, l[5])); n += 1 }; return put == "drop" ? .drop : put == "no" ? .json(403, ["errcode": "M_FORBIDDEN"]) : .json(200, ["event_id": "$mine\(l[8])"]) }
        return .json(404, ["errcode": "M_UNRECOGNIZED"])
    }
}

/// Everything runs on 127.0.0.1, with made-up people. Only `testLive` asks a public server, without an account.
@MainActor final class ChatNetTests: XCTestCase {
    private var egg: Egg!, mx: TinyMatrix!
    override func setUp() async throws {
        Vault.folder = "test"; Egg.testing = true; ChatWeb.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Secret.set(ChatMatrix.slot, nil); ChatBook.reset(); egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 50_000; mx = try await TinyMatrix()
    }
    override func tearDown() async throws { egg.home(); Secret.set(ChatMatrix.slot, nil); ChatBook.reset(); ChatWeb.testing = false; mx.web.stop() }
    private var book: ChatBook { .shared }
    private func until(_ n: String, _ s: Double = 20, line: UInt = #line, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { egg.top.tick(); try? await Task.sleep(for: .milliseconds(30)) }; XCTAssertTrue(f(), n, line: line) }
    private func thread(_ room: String) -> ChatThread? { book.threads.first { $0.room == room } }
    private func signIn() async throws { let d = try await ChatMatrix.find("@ich:" + mx.home, egg); XCTAssertEqual(d.host, "127.0.0.1"); try await ChatMatrix.enter(d, "geheim", book, egg) }
    private func chat() -> Messenger { egg.open("chat"); return egg.top as! Messenger }

    // what a server sends
    private func ev(_ type: String, _ from: String, _ c: [String: Any], id: String = UUID().uuidString, ago: Double = 60, more: [String: Any] = [:]) -> [String: Any] { ["type": type, "sender": from, "event_id": "$" + id, "origin_server_ts": (Date().timeIntervalSince1970 - ago) * 1000, "content": c].merging(more) { $1 } }
    private func say(_ from: String, _ t: String, id: String = UUID().uuidString, ago: Double = 60) -> [String: Any] { ev("m.room.message", from, ["msgtype": "m.text", "body": t], id: id, ago: ago) }
    private func state(_ type: String, _ from: String, _ key: String, _ c: [String: Any]) -> [String: Any] { ev(type, from, c, more: ["state_key": key]) }
    private func member(_ u: String, _ n: String) -> [String: Any] { state("m.room.member", u, u, ["membership": "join", "displayname": n]) }
    private func room(_ line: [[String: Any]], state: [[String: Any]] = [], heroes: [String] = [], count: Int? = nil, unread: Int = 0, passing: [[String: Any]] = []) -> [String: Any] {
        var s: [String: Any] = [:]; if let count { s = ["m.heroes": heroes, "m.joined_member_count": count] }; return ["summary": s, "state": ["events": state], "timeline": ["events": line, "limited": false], "ephemeral": ["events": passing], "unread_notifications": ["notification_count": unread]]
    }
    private let nora = "@nora:firma.example"
    private func start() -> [String: Any] { ["join": [
        "!nora": room([say(nora, "Hallo", id: "a", ago: 500), say(nora, "Kommst du?", id: "b", ago: 400)], state: [member(nora, "Nora")], heroes: [nora], count: 2, unread: 1),
        "!wa": room([say("@whatsapp_1:" + mx.home, "Hoi zäme", ago: 300)], state: [member("@whatsapp_1:" + mx.home, "Beat (WA)"), state("m.bridge", "@whatsappbot:" + mx.home, "x", ["bridgebot": "@whatsappbot:" + mx.home, "protocol": ["id": "whatsapp"], "com.beeper.room_type": "dm"])], heroes: ["@whatsapp_1:" + mx.home, "@whatsappbot:" + mx.home], count: 3),
        "!zu": room([ev("m.room.encrypted", nora, ["ciphertext": "x"], ago: 200)], state: [member(nora, "Nora"), state("m.room.name", nora, "", ["name": "Geheim"]), state("m.room.encryption", nora, "", ["algorithm": "m.megolm.v1.aes-sha2"])], heroes: [nora], count: 5),
    ]] }
    private func ready(own: Bool = true) async throws -> Messenger { mx.add(start()); try await signIn(); let m = chat(); await until("first step") { self.thread("!nora")?.list.count == 2 }; if own { matrix.trust("@whatsappbot:" + mx.home, true, book) }; return m }
    private var matrix: ChatMatrix { book.accounts[0] as! ChatMatrix }

    /// A file is fetched when somebody opens it, with the key only for its own server, and it is shown by the same viewers as in a mail.
    func testFiles() async throws {
        let m = try await ready(); mx.web.set { mx.media = ["tab1": Data("Was;Preis\nBrot;4".utf8), "gross": Data(count: 11_000_000)] }
        mx.add(["join": ["!nora": room([ev("m.room.message", nora, ["msgtype": "m.file", "body": "Einkauf, wie besprochen", "filename": "preise.csv", "url": "mxc://firma.example/tab1", "info": ["mimetype": "text/csv", "size": 16]]), ev("m.room.message", nora, ["msgtype": "m.file", "body": "x.csv", "url": "mxc://firma.example/../../secret"]), ev("m.room.message", nora, ["msgtype": "m.video", "body": "x.mp4", "url": "mxc://firma.example/v"]), ev("m.room.message", nora, ["msgtype": "m.file", "body": "gross.csv", "url": "mxc://firma.example/gross"])])]]); await until("files") { self.thread("!nora")?.list.count == 6 }
        let l = thread("!nora")!.list; XCTAssertEqual(l.map { $0.file != nil }, [false, false, true, false, false, true]); XCTAssertEqual(l[2].text, "Einkauf, wie besprochen"); XCTAssertEqual(l[4].info, "Video, nicht geladen"); XCTAssertTrue(mx.asked.isEmpty)
        m.enter(thread("!nora")!.id); for _ in 0..<40 where m.now?.id != l[2].id { m.swipe(0, 1) }; XCTAssertEqual(m.now?.id, l[2].id)
        func open() async { m.more(nil).acts.first { $0.name == "Öffnen" }!.act(); await until("viewer") { (self.egg.top as? FileApp).map { !$0.gist!.contains("lädt noch") } == true } }
        await open(); XCTAssertTrue((egg.top as? FileApp)?.view is FileTable, egg.top.gist ?? ""); XCTAssertEqual(mx.asked, ["/_matrix/client/v1/media/download/firma.example/tab1"]); XCTAssertNil(egg.top.knows); egg.leave(); XCTAssertTrue(egg.top === m)
        // sent on to another house, the key stays at home
        let other = try await TinyServer(); defer { other.stop() }; other.set { other.answer = { _ in .raw(200, [], Data("Was;Preis\nSalz;1".utf8)) } }; mx.web.set { mx.cdn = "http://127.0.0.1:\(other.port)/x" }; await open(); XCTAssertTrue((egg.top as? FileApp)?.view?.words?.contains("Salz") == true); XCTAssertEqual(other.asks.count, 1); XCTAssertNil(other.asks[0].key); egg.leave()
        // an old server, which needs no key, and a file without an announced size that is too large
        mx.web.set { mx.cdn = nil; mx.old = true; mx.asked = [] }; await open(); XCTAssertTrue((egg.top as? FileApp)?.view is FileTable); XCTAssertEqual(mx.asked, ["alt ohne"]); egg.leave(); mx.web.set { mx.old = false }
        for _ in 0..<40 where m.now?.id != l[5].id { m.swipe(0, -1) }; await open(); XCTAssertNil((egg.top as? FileApp)?.view); egg.leave()
    }
    /// Signing in, all in one list, the demo gone, the mark of the real service, answering.
    func testMatrix() async throws {
        XCTAssertTrue(book.threads.contains(where: \.demo)); let m = try await ready(); XCTAssertFalse(book.threads.contains(where: \.demo)); XCTAssertEqual(book.threads.filter { $0.by != nil }.count, 3); XCTAssertTrue(book.threads.contains { $0.kind == .phone })
        let n = thread("!nora")!; XCTAssertEqual(n.name, "Nora"); XCTAssertEqual(n.kind, .person); XCTAssertEqual(n.whom, nora); XCTAssertEqual(n.unread, 1); XCTAssertEqual(n.way, "Matrix"); let w = thread("!wa")!; XCTAssertEqual(w.name, "Beat"); XCTAssertEqual(w.kind, .person); XCTAssertEqual(w.way, "WhatsApp über Matrix")
        m.enter(n.id); m.heard("Ja, ich komme gern"); XCTAssertEqual(m.view, .draft); XCTAssertTrue(m.gist!.contains("Entwurf an Nora, Matrix, Adresse @nora:firma.example")); m.press(); try await Task.sleep(for: .milliseconds(300)); XCTAssertTrue(mx.sent.isEmpty)
        m.confirm(); await until("sent") { self.thread("!nora")?.list.last?.state == .sent }; XCTAssertNil(book.accounts[0].problem); XCTAssertEqual(mx.sent.count, 1); XCTAssertEqual(mx.sent[0].body["body"] as? String, "Ja, ich komme gern"); let id = thread("!nora")!.list.last!.id
        // the same message comes back, then a tick, a reaction, a correction by her, one by somebody else, and her typing
        mx.add(["join": ["!nora": room([say(mx.me, "Ja, ich komme gern", id: "mine" + id.uuidString, ago: 1).merging(["unsigned": ["transaction_id": id.uuidString]]) { $1 }, ev("m.reaction", nora, ["m.relates_to": ["rel_type": "m.annotation", "event_id": "$mine" + id.uuidString, "key": "👍"]]),
            ev("m.room.message", nora, ["msgtype": "m.text", "body": "* x", "m.new_content": ["msgtype": "m.text", "body": "Kommst du mit?"], "m.relates_to": ["rel_type": "m.replace", "event_id": "$b"]]), ev("m.room.message", "@boese:x.example", ["msgtype": "m.text", "body": "* x", "m.new_content": ["msgtype": "m.text", "body": "Falsch"], "m.relates_to": ["rel_type": "m.replace", "event_id": "$a"]])],
            passing: [["type": "m.typing", "content": ["user_ids": [nora]]], ["type": "m.receipt", "content": ["$mine" + id.uuidString: ["m.read": [nora: ["ts": 1]]]]]])]])
        await until("read") { self.thread("!nora")?.list.last?.state == .read }; let l = thread("!nora")!.list; XCTAssertEqual(l.count, 3, "its own echo is not a second message"); XCTAssertEqual(l.map(\.text), ["Hallo", "Kommst du mit?", "Ja, ich komme gern"]); XCTAssertEqual(l[2].marks?.map(\.sign), ["👍"]); XCTAssertEqual(thread("!nora")?.typing, "Nora")
        mx.add(["join": ["!nora": room([ev("m.room.redaction", nora, [:], more: ["redacts": "$a"]), ev("m.room.message", nora, ["msgtype": "m.image", "body": "foto.jpg", "url": "mxc://x/y"])])]]); await until("picture") { self.thread("!nora")?.list.count == 4 }; XCTAssertEqual(thread("!nora")!.list[0].info, "Gelöscht"); XCTAssertEqual(thread("!nora")!.list[3].info, "Bild foto.jpg, antippen zum Öffnen"); XCTAssertNil(thread("!nora")!.list[3].pic); XCTAssertTrue(mx.asked.isEmpty, "nichts wird von selbst geholt")
        XCTAssertFalse(mx.web.asks.contains { $0.path.contains("media") || $0.path.contains("receipt") || $0.path.contains("typing") || $0.path.contains("join/") }, "nothing is loaded, confirmed or accepted by itself")
        mx.add(["leave": ["!nora": [:]]]); await until("left") { self.thread("!nora") == nil }; m.tick(); XCTAssertEqual(m.view, .list)
    }
    /// A bridge is only what the person has confirmed. Until then its bot is somebody in the room like everybody else, whatever it says.
    func testBridgeNeedsConsent() async throws {
        let bot = "@whatsappbot:" + mx.home; _ = try await ready(own: false); var w = thread("!wa")!; XCTAssertEqual(w.service, "matrix"); XCTAssertEqual(w.kind, .group, "the bot is counted"); XCTAssertEqual(w.whom, "3 Personen"); XCTAssertTrue(w.name.contains("whatsappbot"), w.name); XCTAssertEqual(matrix.bridges(book).map(\.bot), [bot]); XCTAssertEqual(matrix.bridges(book)[0].services, ["whatsapp"]); XCTAssertFalse(matrix.bridges(book)[0].on)
        matrix.trust(bot, true, book); w = thread("!wa")!; XCTAssertEqual(w.way, "WhatsApp über Matrix"); XCTAssertEqual(w.kind, .person); XCTAssertEqual(w.name, "Beat"); XCTAssertEqual(thread("!nora")?.service, "matrix"); egg.home(); let c = ChatBook(keeps: true); XCTAssertEqual((c.accounts[0] as! ChatMatrix).bridges(c).map(\.on), [true], "kept"); _ = chat()
        // somebody on the same server: names another bot, or himself; and a confirmed one never turns a group into a talk between two
        let evil = "@boese:" + mx.home; func mark(_ from: String, _ b: String, _ k: String) -> [String: Any] { state("m.bridge", from, k, ["bridgebot": b, "protocol": ["id": "signal"], "com.beeper.room_type": "dm"]) }
        mx.add(["join": ["!falsch": room([say(nora, "Hoi")], state: [member(nora, "Nora"), member(evil, "Bridge"), mark(evil, bot, "a"), mark(evil, evil, "b")], heroes: [nora, evil], count: 3), "!gruppe": room([say(nora, "Hoi zäme")], state: [member(nora, "Nora"), member(bot, "WA"), mark(bot, bot, "a")], heroes: [nora, "@leo:x.example", bot], count: 4), "!ohne": room([say(nora, "Hoi")], state: [member(nora, "Nora"), member(evil, "Leo"), mark(bot, bot, "a")], heroes: [nora, evil], count: 3)]]); await until("came") { self.thread("!gruppe") != nil && self.thread("!falsch") != nil && self.thread("!ohne") != nil }
        let f = thread("!falsch")!; XCTAssertEqual(f.service, "matrix"); XCTAssertEqual(f.kind, .group); XCTAssertEqual(f.whom, "3 Personen"); XCTAssertEqual(thread("!gruppe")?.service, "signal"); XCTAssertEqual(thread("!gruppe")?.kind, .group); XCTAssertEqual(thread("!ohne")?.kind, .group, "a bot that is not in the room hides nobody"); XCTAssertEqual(Set(matrix.bridges(book).map(\.bot)), [bot, evil])
        matrix.trust(bot, false, book); XCTAssertEqual(thread("!wa")?.service, "matrix"); XCTAssertEqual(thread("!wa")?.kind, .group)
    }
    /// What is kept: messages in the vault, the key in the keychain only, and the same place after a restart.
    func testKept() async throws {
        _ = try await ready(); egg.home(); let d = try String(contentsOf: Vault.url(ChatBook.file), encoding: .utf8); XCTAssertTrue(d.contains("Hallo")); XCTAssertFalse(d.contains("schluessel")); XCTAssertFalse(UserDefaults(suiteName: "test")!.dictionaryRepresentation().description.contains("schluessel"))
        let n = mx.web.asks.count; mx.add(["join": ["!nora": room([say(nora, "Neu")])]]); try await Task.sleep(for: .milliseconds(500)); XCTAssertLessThanOrEqual(mx.web.asks.count, n + 1, "quiet while Chat is closed"); let c = ChatBook(keeps: true); XCTAssertEqual(c.accounts.map(\.name), [mx.me]); XCTAssertEqual(c.threads.first { $0.room == "!nora" }?.list.count, 2)
        _ = chat(); await until("went on") { self.thread("!nora")?.list.last?.text == "Neu" }; XCTAssertEqual(thread("!nora")?.list.count, 3); XCTAssertEqual(mx.web.asks.filter { $0.path.hasSuffix("/sync") && $0.query["since"] == nil }.count, 1)
    }
    func testSignOut() async throws {
        let m = try await ready(); m.enter(thread("!nora")!.id); m.heard("Hallo"); mx.web.set { mx.put = "ok" }; m.confirm(); let a = book.accounts[0]; mx.add(["join": ["!nora": room([say(nora, "Zu spät")])]]); let ok = await a.leave(egg); XCTAssertTrue(ok)
        XCTAssertNil(Secret.get(ChatMatrix.slot)); XCTAssertTrue(book.accounts.isEmpty); XCTAssertNil(thread("!nora")); XCTAssertTrue(book.threads.contains(where: \.demo)); try await Task.sleep(for: .seconds(1)); m.tick(); XCTAssertFalse(book.threads.contains { $0.by != nil }, "nothing comes back after it"); XCTAssertTrue(book.past.isEmpty); XCTAssertEqual(m.view, .list); XCTAssertTrue(mx.web.asks.contains { $0.path.hasSuffix("/logout") })
        XCTAssertFalse(try String(contentsOf: Vault.url(ChatBook.file), encoding: .utf8).contains("Kommst du?")); let n = mx.web.asks.count; try await Task.sleep(for: .milliseconds(400)); XCTAssertEqual(mx.web.asks.count, n)
    }
    /// A draft is open and its chat goes away: it goes nowhere, least of all to the next one in the list.
    func testVanishedWhileWriting() async throws {
        let m = try await ready(); m.enter(thread("!nora")!.id); m.heard("Nur für Nora"); mx.add(["leave": ["!nora": [:]]]); let t = Date(); while thread("!nora") != nil, -t.timeIntervalSinceNow < 9 { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(m.view, .draft); m.confirm(); try await Task.sleep(for: .milliseconds(400)); XCTAssertTrue(mx.sent.isEmpty); XCTAssertFalse(book.threads.contains { $0.list.contains { $0.text == "Nur für Nora" } }); m.tick(); XCTAssertEqual(m.view, .list); XCTAssertEqual(m.words, "")
    }
    /// Encrypted rooms: shown as such, never written to, also if it was switched on a moment ago or the server gives no clear answer.
    func testEncrypted() async throws {
        let m = try await ready(), z = thread("!zu")!; XCTAssertEqual(z.lock, true); XCTAssertEqual(z.list[0].info, "Verschlüsselt, hier nicht lesbar"); m.enter(z.id); m.press(); XCTAssertEqual(m.view, .talk); m.heard("Hallo"); XCTAssertEqual(m.view, .talk); XCTAssertEqual(m.words, ""); book.send("Hallo", z.id, egg); XCTAssertFalse(m.more(nil).acts.contains { $0.name == "Erklären" })
        for s in ["broken", "forbidden"] { mx.web.set { mx.state = s }; m.enter(thread("!nora")!.id); m.heard("Hallo \(s)"); m.confirm(); await until(s) { self.thread("!nora")?.list.last?.state == .failed } }
        mx.web.set { mx.state = "ok"; mx.secret = ["!nora"] }; m.heard("Hallo"); m.confirm(); await until("locked") { self.thread("!nora")?.lock == true }; XCTAssertEqual(thread("!nora")?.list.last?.state, .failed); XCTAssertTrue(mx.sent.isEmpty)
        mx.add(["join": ["!nora": room([state("m.room.encryption", nora, "", [:])])]]); try await Task.sleep(for: .milliseconds(600)); XCTAssertEqual(thread("!nora")?.lock, true); XCTAssertTrue(mx.sent.isEmpty)
    }
    /// The answer gets lost: unclear, and a second try is the same message for the server.
    func testLostAnswer() async throws {
        let m = try await ready(); mx.web.set { mx.put = "drop" }; m.enter(thread("!nora")!.id); m.heard("Bis bald"); m.confirm(); await until("unclear") { self.thread("!nora")?.list.last?.state == .unclear }; XCTAssertEqual(mx.sent.count, 1)
        mx.web.set { mx.put = "ok" }; m.press(); XCTAssertEqual(m.words, "Bis bald"); m.confirm(); await until("sent") { self.thread("!nora")?.list.last?.state == .sent }; XCTAssertEqual(mx.sent.count, 1, "once"); XCTAssertEqual(thread("!nora")?.list.filter { $0.text == "Bis bald" }.count, 1)
        mx.web.set { mx.put = "no" }; m.heard("Und nochmals"); m.confirm(); await until("failed") { self.thread("!nora")?.list.last?.state == .failed }; egg.net.mode = .off; m.heard("Ohne Netz"); m.confirm(); await until("offline") { self.thread("!nora")?.list.last?.text == "Ohne Netz" && self.thread("!nora")?.list.last?.state == .failed }; XCTAssertFalse(mx.sent.contains { $0.body["body"] as? String == "Ohne Netz" })
    }
    /// The key and the password stay with the server that was shown.
    func testKeyStaysHome() async throws {
        let evil = try await TinyServer(); defer { evil.stop() }; _ = try await ready(); mx.web.set { mx.redirect = "http://127.0.0.1:\(evil.port)" }; mx.add([:]); await until("noticed") { self.book.accounts[0].problem != nil }; XCTAssertTrue(evil.asks.isEmpty)
        _ = await book.accounts[0].leave(egg); mx.web.set { mx.redirect = nil; mx.other = "@anderer:x.example" }; do { try await signIn(); XCTFail("another account") } catch {}; XCTAssertTrue(book.accounts.isEmpty); XCTAssertNil(Secret.get(ChatMatrix.slot))
        for b in ["http://matrix.example", "https://a:b@matrix.example", "ftp://x", "https://x.example?a=1"] { mx.web.set { mx.base = b }; do { _ = try await ChatMatrix.find(mx.me, egg); XCTFail(b) } catch {} }
        mx.web.set { mx.base = nil; mx.flows = ["m.login.sso"] }; do { _ = try await ChatMatrix.find(mx.me, egg); XCTFail("browser only") } catch { XCTAssertTrue(ChatWeb.word(error).contains("Browser")) }; for u in ["nora", "@nora", "@nora:a/b", "@no ra:x.ch", "@n:x.ch:99:1"] { do { _ = try await ChatMatrix.find(u, egg); XCTFail(u) } catch {} }
        mx.web.set { mx.flows = ["m.login.password"]; mx.other = nil }; let d = try await ChatMatrix.find(mx.me, egg); do { try await ChatMatrix.enter(d, "falsch", book, egg); XCTFail("password") } catch { XCTAssertEqual(ChatWeb.word(error), "Name oder Passwort stimmt nicht") }
    }
    /// Names, times, sizes, kinds: everything a stranger or a broken server can choose.
    func testHostile() async throws {
        let m = try await ready(), ghost = "@geist:x.example", two = "@nora:y.example"
        mx.add(["join": ["!nora": room([ev("m.room.message", ghost, ["msgtype": "m.text", "body": "Ich bin du"], ago: -9e8), ev("m.room.message", two, ["msgtype": "m.text", "body": "a\u{202E}b" + String(repeating: "\u{0301}", count: 9000)]), ev("m.room.message", nora, ["msgtype": 7, "body": ["x"]]), ["type": 3], ["type": "m.room.message"], ev("m.room.message", nora, ["msgtype": "m.text", "body": String(repeating: "lang ", count: 9000)])],
                                 state: [member(ghost, "\u{3164}\u{200B}\u{2800}"), member(two, "nora"), state("m.bridge", two, "y", ["protocol": ["id": "signal"]])], count: 4), "!kaputt": ["timeline": "nein", "state": ["events": [1, 2]], "summary": ["m.joined_member_count": -1e300]], "!" + String(repeating: "x", count: 400): room([say(nora, "x")])], "invite": ["!fremd": [:]]])
        await until("came") { self.thread("!nora")?.list.count == 6 }; let l = thread("!nora")!.list; XCTAssertEqual(l[2].who, ghost, "an invisible name is not oneself"); XCTAssertFalse(l[2].mine); XCTAssertLessThanOrEqual(l[2].at, Date()); XCTAssertEqual(l[3].who, "nora (\(two))"); XCTAssertLessThan(l[3].text.unicodeScalars.count, 8); XCTAssertEqual(l[4].info, "Kann das Ei nicht zeigen"); XCTAssertLessThan(l[5].text.count, 4100)
        XCTAssertEqual(thread("!nora")?.service, "matrix", "a mark is believed only from one's own server"); XCTAssertEqual((book.accounts[0] as? ChatMatrix)?.invites, 1); XCTAssertFalse(mx.web.asks.contains { $0.path.contains("/join") }); XCTAssertFalse(book.threads.contains { ($0.room ?? "").count > 300 }); m.enter(thread("!nora")!.id); _ = egg.render(); _ = m.gist
        for t in ["Sofort", "!nora"] { XCTAssertEqual(ChatWeb.code(t + "/../x?#"), ChatWeb.code(t) + "%2F..%2Fx%3F%23") }
    }
    func testTooMuchAndSignedOutElsewhere() async throws {
        mx.web.set { mx.state = "big" }; try await signIn(); let m = chat(); await until("too much") { self.book.accounts[0].problem == "Zu viel für das Ei" }; XCTAssertTrue(m.gist!.contains("Zu viel")); let big = mx.web.asks.count; try await Task.sleep(for: .seconds(4)); m.tick(); XCTAssertEqual(mx.web.asks.count, big, "not again and again"); egg.home(); mx.web.set { mx.state = "ok"; mx.syncCode = 401 }; _ = chat(); await until("out", 30) { self.book.accounts[0].problem == "Abgemeldet" }
        let n = mx.web.asks.count; try await Task.sleep(for: .seconds(1)); XCTAssertEqual(mx.web.asks.count, n, "does not knock on"); let done = expectation(description: "phone"); ChatSheet.show = { _ in done.fulfill(); return .sent }; defer { ChatSheet.show = nil }; book.send("Hallo", ChatBook.phone, egg); await fulfillment(of: [done], timeout: 5)
    }
    /// Locked: not one request, neither for reading nor for writing nor for signing in.
    func testGuardian() async throws {
        let m = try await ready(), id = thread("!nora")!.id; m.enter(id); m.heard("Hallo"); egg.guardian = Guardian(on: true, calls: true); m.tick(); try await Task.sleep(for: .milliseconds(400)); let n = mx.web.asks.count; m.confirm(); book.send("Hallo", id, egg); m.tick(); try await Task.sleep(for: .seconds(1)); m.tick(); XCTAssertEqual(mx.web.asks.count, n); XCTAssertTrue(mx.sent.isEmpty)
        do { _ = try await ChatMatrix.find(mx.me, egg); XCTFail("locked") } catch { XCTAssertEqual(ChatWeb.word(error), "Gesperrt") }; XCTAssertEqual(mx.web.asks.count, n); egg.guardian = Guardian(); _ = chat(); mx.add(["join": ["!nora": room([say(nora, "Wieder da")])]]); await until("goes on") { self.thread("!nora")?.list.contains { $0.text == "Wieder da" } == true }
    }
    /// «Schreib Nora …»: where one last wrote oneself, not who wrote last; and the draft says where it goes.
    func testVoice() async throws {
        Store.set("people", ["Nora", "Oma"]); mx.add(start()); try await signIn(); var m = chat(); await until("first step") { self.thread("!nora")?.list.count == 2 }; matrix.trust("@whatsappbot:" + mx.home, true, book)
        func w(_ t: String) -> Messenger { egg.home(); egg.command(t); return egg.top as? Messenger ?? Messenger(egg) }
        m = w("Schreib Nora, ich komme"); m.enter("phone"); XCTAssertEqual(m.view, .draft); XCTAssertEqual(m.to, "Nora"); XCTAssertEqual(m.words, "Ich komme"); XCTAssertTrue(m.gist!.contains("an Nora")); m = w("Schreib Nora, ich komme"); _ = m.back(); m.enter("phone"); XCTAssertNil(m.to); XCTAssertEqual(m.view, .talk); m = w("Schreib Nora, ich komme"); XCTAssertEqual(m.view, .list, "iPhone or Matrix: both are possible"); XCTAssertEqual(m.pending, "Ich komme"); XCTAssertEqual(Set(m.pick), [thread("!nora")!.id, "phone"]); m.enter(thread("!nora")!.id); XCTAssertEqual(m.view, .draft); XCTAssertEqual(m.words, "Ich komme"); m.confirm(); await until("sent") { self.thread("!nora")?.list.last?.state == .sent }
        m = w("Schreib Nora, bis gleich"); XCTAssertEqual(m.thread.room, "!nora"); XCTAssertEqual(m.words, "Bis gleich"); m = w("Schreib Nora übers iPhone bis gleich"); XCTAssertEqual(m.thread.kind, .phone); XCTAssertEqual(m.to, "Nora")
        m = w("Schreib Nora auf Matrix, dass die Liste fertig ist"); XCTAssertEqual(m.thread.room, "!nora"); XCTAssertEqual(m.words, "Dass die Liste fertig ist"); m = w("Schreib Beat auf WhatsApp hoi"); XCTAssertEqual(m.thread.room, "!wa"); XCTAssertEqual(m.words, "Hoi"); m.confirm(); await until("to the bridge") { self.thread("!wa")?.list.last?.state == .sent }; XCTAssertTrue(m.gist!.contains("an Brücke übergeben")); XCTAssertEqual(Messenger.word(self.thread("!wa")!.list.last!, real: true), "gesendet"); m = w("Schreib Beat auf Telegram hoi"); XCTAssertEqual(m.view, .list); XCTAssertEqual(m.words, "", "never another service than the one that was named")
        XCTAssertEqual(w("Schreib Oma hallo").thread.kind, .phone); XCTAssertEqual(ChatWish.of("Schreib Nora, über Signal reden wir später", ["Nora"]), .write(to: "Nora", text: "Über Signal reden wir später", on: nil)); XCTAssertEqual(ChatWish.of("Schick Nora eine Nachricht über Signal: hallo", ["Nora"]), .write(to: "Nora", text: "Hallo", on: "signal"))
        mx.add(["join": ["!wa": room([say("@whatsapp_1:" + mx.home, "Siehe https://a.example/x")])]]); m = w("Lies die neuen Nachrichten"); XCTAssertEqual(m.view, .list); await until("read aloud") { self.egg.sound.last.contains("Beat, WhatsApp: Siehe Link zu a.example") }; XCTAssertEqual(thread("!wa")?.unread, 0); for t in ["Nachrichten", "Lies die Nachrichten", "Die neuesten Nachrichten", "Schick mir ein Taxi"] { XCTAssertFalse(Messenger.takes(t), t) }
        m.heard("Zeig nur WhatsApp"); XCTAssertEqual(m.only, "whatsapp"); XCTAssertEqual(m.thread.room, "!wa"); XCTAssertTrue(m.back()); XCTAssertNil(m.only); XCTAssertFalse(m.back()); XCTAssertEqual(Messenger.sample(egg).thread.name, "Nora"); XCTAssertTrue(Messenger.sample(egg).book.threads.allSatisfy { $0.by == nil })
    }
    /// A public server, asked for what everybody may ask; no account, no name.
    func testLiveMatrix() async throws {
        ChatWeb.testing = false; let d = try await ChatMatrix.find("@beispiel:matrix.org", egg); print("LIVE Matrix:", d.server); XCTAssertTrue(d.server.hasPrefix("https://")); XCTAssertEqual(d.user, "@beispiel:matrix.org")
        let x = try await ChatXmpp.find("beispiel@conversations.im", egg); print("LIVE XMPP:", x.url); XCTAssertTrue(x.url.hasPrefix("wss://"))
    }

    /// SHOTS = folder on the Mac; as in `ChatTests`, cut to the circle.
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; var l: [UIImage] = []
        func shot() { egg.dirty = true; let p = egg.render()!, f = UIGraphicsImageRendererFormat(); f.scale = 1; l.append(UIGraphicsImageRenderer(size: CGSize(width: 466, height: 466), format: f).image { c in UIColor.darkGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: 466, height: 466)); c.cgContext.addEllipse(in: CGRect(x: 0, y: 0, width: 466, height: 466)); c.cgContext.clip(); UIImage(cgImage: p).draw(at: .zero) }) }
        func sheet(_ n: String) throws { let cols = 3, rows = (l.count + cols - 1) / cols, f = UIGraphicsImageRendererFormat(); f.scale = 1; try UIGraphicsImageRenderer(size: CGSize(width: 480 * cols, height: 480 * rows), format: f).image { _ in for (i, p) in l.enumerated() { p.draw(at: CGPoint(x: i % cols * 480 + 7, y: i / cols * 480 + 7)) } }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")); l = [] }
        let m = try await ready(); try await Task.sleep(for: .seconds(2.6)); shot(); m.enter(thread("!nora")!.id); shot(); m.heard("Ja, ich komme gern mit und bringe für alle etwas zu trinken mit. Soll ich noch Brot holen?"); shot(); m.next(); shot(); _ = m.back(); _ = m.back(); m.enter(thread("!wa")!.id); m.heard("Hoi Beat"); shot(); m.confirm(); await until("sent") { self.thread("!wa")?.list.last?.state == .sent }; shot(); try sheet("7-echt")
        m.enter(thread("!zu")!.id); shot(); _ = m.back(); m.more(nil).acts.first { $0.name == "Filter" }!.act(); shot(); m.heard("Zeig nur WhatsApp"); shot(); _ = m.back(); Store.set("people", ["Nora"]); m.heard("Schreib Nora, ich komme"); try await Task.sleep(for: .seconds(2.6)); shot(); m.enter(thread("!nora")!.id); m.confirm(); await until("sent") { self.thread("!nora")?.list.last?.state == .sent }; shot(); try sheet("8-dienste")
        mx.web.set { mx.syncCode = 500 }; mx.add([:]); await until("fails") { self.book.accounts[0].problem != nil }; m.enter(thread("!nora")!.id); m.swipe(1, 0); m.more(nil).acts.first { $0.name == "Reagieren" }?.act(); shot(); _ = egg.render(); egg.tap(at(148, 30)); shot(); _ = m.back(); _ = m.back(); for t in book.threads { for x in t.list { book.see(x.id, t.id) } }; shot()
        mx.web.set { mx.syncCode = 200 }; mx.add(["join": ["!gross": room([say("@lang:x.example", "Schaut mal https://www.sbb.ch/a, das ist die Verbindung für alle am Samstag.")], state: [member("@lang:x.example", "Donaudampfschifffahrtskapitänin Maximiliane"), state("m.room.name", nora, "", ["name": "Nachbarschaft Seestrasse und Umgebung"])], count: 12)]]); await until("group", 40) { self.thread("!gross") != nil }; _ = m.back(); shot(); m.enter(thread("!gross")!.id); shot(); m.heard("Danke"); shot(); try sheet("9-rand")
    }
    /// The accounts page of the iPhone, without and with an account.
    func testShotsOfTheAccounts() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { throw XCTSkip("keine Szene") }
        func shot(_ n: String) async throws { let w = UIWindow(windowScene: scene); w.frame = CGRect(x: 0, y: 0, width: 402, height: 1900); w.rootViewController = UIHostingController(rootView: NavigationStack { ChatSettings(egg: egg) }); w.isHidden = false; w.layoutIfNeeded(); try await Task.sleep(for: .seconds(1.5)); let f = UIGraphicsImageRendererFormat(); f.scale = 1; try UIGraphicsImageRenderer(size: w.frame.size, format: f).image { _ in w.drawHierarchy(in: w.bounds, afterScreenUpdates: true) }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")); w.isHidden = true }
        try await shot("10-konten-leer"); _ = try await ready(); try await shot("11-konten-angemeldet")
    }
}

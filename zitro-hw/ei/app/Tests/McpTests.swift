import XCTest
import SwiftUI
@testable import ZitroEi

/// The MCP program against its own service (python3 tools/mcp_test_server.py). Without it these tests are skipped.
@MainActor final class McpTests: XCTestCase {
    static let base = "http://127.0.0.1:47800", away = "http://127.0.0.1:47801"
    var egg: Egg!, browser: ((URL, McpDoor) async throws -> URL)!
    override func setUp() async throws {
        Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; McpPast.all = []; McpHub.lab = true; McpApp.pause = 0; egg = Egg(); egg.net.mode = .wifi
        browser = McpAuth.browser
        // instead of a person: the login page of the test service sends straight back
        McpAuth.browser = { u, d in let (_, r) = try await URLSession(configuration: .ephemeral).data(from: u); if let g = d.take() { return g }; throw McpTrouble.http((r as? HTTPURLResponse)?.statusCode ?? 0) }
    }
    override func tearDown() async throws { for s in McpHub.all { McpHub.delete(s, egg) }; McpHub.lab = false; McpAuth.browser = browser; egg.net.mode = .wifi; egg.guardian.on = false; egg.guardian.web = false }
    func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    func until(_ s: Double, _ n: String, line: UInt = #line, _ f: @escaping () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { await wait(0.03) }; XCTAssertTrue(f(), n, line: line) }
    @discardableResult func web(_ p: String) async throws -> Js { let (d, _) = try await URLSession(configuration: .ephemeral).data(from: URL(string: Self.base + p)!); return Js.parse(d) ?? .null }
    func server() async throws { do { try await web("/reset") } catch { throw XCTSkip("Start tools/mcp_test_server.py first") } }
    func log() async throws -> [Js] { try await web("/log").list ?? [] }
    func count(_ m: String, tool: String? = nil) async throws -> Int { try await log().filter { $0["method"]?.string == m && (tool == nil || $0["tool"]?.string == tool) }.count }
    func expect(_ n: Int, _ m: String, tool: String? = nil, _ why: String = "", line: UInt = #line) async throws { let c = try await count(m, tool: tool); XCTAssertEqual(c, n, "\(m) \(why)", line: line) }
    func line(_ p: String, token: String? = nil) throws -> McpLine { McpHub.line(try McpHub.add("Übung", Self.base + p, token: token), egg) }
    func trouble(_ f: () async throws -> Void) async -> McpTrouble? { do { try await f(); return nil } catch { return error as? McpTrouble } }

    // ---- without any service
    func testJson() {
        let t = #"{"b":1,"a":[true,null,-2.5e3,"ä\n\"\u00e9\ud83d\ude00"],"c":{}}"#, j = Js.parse(t)!
        XCTAssertEqual(j.pairs?.map(\.k), ["b", "a", "c"]); XCTAssertEqual(j["a"]?.list?[3].string, "ä\n\"é😀"); XCTAssertEqual(Js.parse(j.text), j); XCTAssertEqual(j["a"]?.list?[2].double, -2500)
        for x in ["", "{", "[1,]", "{\"a\"}", "nul", "[1] x", "\"\u{1}\"", "+1", String(repeating: "[", count: 60) + String(repeating: "]", count: 60)] { XCTAssertNil(Js.parse(x), x) }
        XCTAssertTrue((["a": 1, "b": 2] as Js).same(["b": 2, "a": 1])); XCTAssertFalse((["a": 1] as Js).same(["a": 2]))
    }
    func testEvents() {
        var e = McpEvents(), got: [String] = []; for b in Data(": hi\r\nevent: message\r\ndata: {\"a\":\r\ndata: 1}\r\n\r\ndata:x\n\ndata: last".utf8) { got += e.feed(Data([b])) }; XCTAssertEqual(got, ["{\"a\":\n1}", "x"]); XCTAssertEqual(e.rest(), "last")
    }
    func testAddresses() throws {
        McpHub.lab = false; for t in ["http://example.org/mcp", "http://127.0.0.1:47800/modern", "ftp://a.b", "https://u:p@example.org/mcp", "https://example.org/mcp?api_key=1", "hallo"] { XCTAssertThrowsError(try McpHub.check(t), t) }
        XCTAssertEqual(try McpHub.check("Example.org/mcp").absoluteString, "https://example.org/mcp"); let f = try McpHub.read(#"{"mcpServers":{"Notizen":{"url":"https://example.org/mcp","headers":{"Authorization":"Bearer abc"}}}}"#); XCTAssertEqual(f, .init(name: "Notizen", url: "https://example.org/mcp", token: "abc"))
        XCTAssertThrowsError(try McpHub.read(#"{"mcpServers":{"x":{"command":"npx","args":["y"]}}}"#)) { XCTAssertTrue($0.localizedDescription.contains("stdio")) }
    }
    func testForeignSigns() { XCTAssertEqual(McpText.clean("a\u{202E}b\u{200B}c\u{7}d\u{E0041}"), "abcd"); XCTAssertEqual(McpText.pretty("read_wikiStructure"), "Read wiki structure") }
    func testCovers() {
        XCTAssertTrue(McpAuth.covers("https://a.ch/mcp", "https://a.ch/mcp")); XCTAssertTrue(McpAuth.covers("https://a.ch", "https://a.ch/mcp")); XCTAssertTrue(McpAuth.covers("https://a.ch/", "https://a.ch/mcp"))
        for r in ["https://b.ch/mcp", "https://a.ch/mc", "https://a.ch/mcp/x", "http://a.ch/mcp", "https://a.ch:444/mcp", "https://a.ch/mcp#x"] { XCTAssertFalse(McpAuth.covers(r, "https://a.ch/mcp"), r) }
        let c = McpAuth.challenge(#"Bearer error="insufficient_scope", scope="a b", resource_metadata="https://x/y?z=1", x=1"#); XCTAssertEqual(c["scope"], "a b"); XCTAssertEqual(c["resource_metadata"], "https://x/y?z=1"); XCTAssertEqual(c["x"], "1")
        var p = McpAuth.Plan(); p.issuer = "https://a.ch/tenant"; p.authorize = "https://a.ch/go"; p.tokens = "https://a.ch:443/t"; XCTAssertEqual(p.others, []); p.tokens = "https://tokens.a.ch/t"; XCTAssertEqual(p.others, ["tokens.a.ch"]); p.register = "https://b.ch/r"; XCTAssertEqual(p.others, ["tokens.a.ch", "b.ch"])
    }

    // ---- the wire
    func testModern() async throws {
        try await server(); let l = try line("/modern"); try await l.load(); XCTAssertEqual(l.s.version, "2026-07-28"); XCTAssertEqual(l.s.title, "Übungs-Notizen"); XCTAssertEqual(l.tools.count, 23); XCTAssertEqual(l.dropped, 1); XCTAssertNil(l.tools.first { $0.name == "bad_header" })      // three pages, one with an empty cursor
        XCTAssertEqual(l.sources.count, 3); XCTAssertEqual(l.prompts.count, 1); await until(3, "icon") { McpHub.all[0].icon != nil }
        let r = try await l.call(l.tools.first { $0.name == "header_tool" }!, ["region": "Zürich"], .init()); XCTAssertEqual(r["structuredContent"]?["region"], "Zürich"); let c = try await log().last { $0["method"] == "tools/call" }!; XCTAssertEqual(c["region"]?.string, "=?base64?WsO8cmljaA==?="); XCTAssertEqual(c["h_name"], "header_tool"); XCTAssertEqual(c["cookie"], false)
        let n = try await count("tools/list"); try await l.load(); try await expect(n, "tools/list")                                            // kept as long as the service allows
    }
    func testLegacy() async throws {
        try await server(); let l = try line("/legacy"); try await l.load(); XCTAssertEqual(l.s.version, "2025-06-18"); XCTAssertEqual(l.tools.map(\.name), ["list_notes", "asks_back", "wants_ai"])
        let r = try await l.call(l.tools[0], [:], .init()); XCTAssertEqual(r["structuredContent"]?["notes"]?.list?.count, 3)
        var asked: Js?; let a = try await l.call(l.tools[1], [:], .init(ask: { asked = $0; return ["action": "accept", "content": ["cups": 3]] })); XCTAssertEqual(asked?["message"], "Wie viele Tassen Tee?"); XCTAssertTrue(a.text.contains("cups")); let s = try await l.call(l.tools[2], [:], .init()); XCTAssertTrue(s.text.contains("Not supported"))
        McpHub.forget(l.s); let k = McpHub.line(McpHub.all[0], egg), before = try await count("server/discover"); try await k.load(); try await expect(before, "server/discover", "remembered")
    }
    func testQuestionsAndJobs() async throws {
        try await server(); let l = try line("/modern"); try await l.load(); func t(_ n: String) -> McpTool { l.tools.first { $0.name == n }! }
        _ = try await l.call(t("asks_back"), [:], .init(ask: { _ in ["action": "accept", "content": ["cups": 4]] })); let a = try await log().last { $0["method"] == "answered" }; XCTAssertEqual(a?["answer"]?["content"]?["cups"]?.int, 4)
        let e = await trouble { _ = try await l.call(t("wants_ai"), [:], .init(ask: { _ in XCTFail("asked"); return [:] })) }; XCTAssertEqual(e, .asks("sampling/createMessage"))
        var said: [String] = [], id = ""; let r = try await l.call(t("long_job"), [:], .init(progress: { _, _, m in said.append(m) }, task: { id = $0 })); XCTAssertTrue(r.text.contains("fertig")); XCTAssertTrue(said.contains("Arbeit läuft")); XCTAssertFalse(id.isEmpty)
    }
    func testSlowBrokenHuge() async throws {
        try await server(); let l = try line("/modern"); try await l.load(); func t(_ n: String) -> McpTool { l.tools.first { $0.name == n }! }
        var p = 0.0; let job = Task { try await l.call(t("slow"), [:], .init(progress: { a, b, _ in p = (a ?? 0) / (b ?? 1) })) }; await until(5, "progress") { p > 0.02 }; job.cancel(); do { _ = try await job.value; XCTFail() } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        _ = try await l.call(t("lingers"), [:], .init()); await wait(1.8); try await expect(1, "slow closed"); try await expect(1, "lingers closed")                                  // the connection ends with the reader, cancelled or satisfied
        for n in ["crashes", "huge"] { let e = await trouble { _ = try await l.call(t(n), [:], .init()) }; if case .unclear = e {} else { XCTFail("\(n): \(String(describing: e))") }; try await expect(1, "tools/call", tool: n) }                  // never sent twice
        let x = try line("/noise"), e = await trouble { try await x.load() }; XCTAssertEqual(e, .strange)
    }
    func testRedirectKeepsToken() async throws {
        try await server(); let l = try line("/moved", token: "geheim-von-hand"), e = await trouble { try await l.load() }; XCTAssertEqual(e, .moved); let g = try await log(); XCTAssertFalse(g.isEmpty); XCTAssertTrue(g.allSatisfy { $0["port"]?.int == 47800 })
    }

    // ---- login
    func testLogin() async throws {
        try await server(); let l = try line("/login"); guard case .login(let c)? = await trouble({ try await l.load() }) else { return XCTFail("no login asked") }
        let plan = try await McpAuth.find(l.s, egg, c); XCTAssertEqual(plan.who, "127.0.0.1:47800"); XCTAssertEqual(plan.others, []); XCTAssertEqual(plan.scopes, ["notes:read", "offline_access"]); try await McpAuth.login(l.s, egg, c, plan: plan); try await l.load(); XCTAssertEqual(l.tools.count, 23); XCTAssertEqual(McpAuth.issuer(l.s), Self.base + "/as")
        // runs out: two requests at once, one renewal
        try await web("/ctl?expire=1"); let list = l.tools[0]; async let a = l.call(list, [:], .init()); async let b = l.call(list, [:], .init()); _ = try await (a, b); let n = try await log().filter { $0["grant"] == "refresh_token" }; XCTAssertEqual(n.count, 1); XCTAssertEqual(n.first?["resource"]?.string, Self.base + "/login")
        // more rights, together with the old ones
        let add = l.tools.first { $0.name == "add_note" }!; guard case .scope(let d)? = await trouble({ _ = try await l.call(add, ["title": "x"], .init()) }) else { return XCTFail("no step up") }; try await McpAuth.login(l.s, egg, d); let s = try await log().last { $0["method"] == "authorize" }?["scope"]?.string ?? ""; XCTAssertEqual(Set(s.split(separator: " ")), ["notes:read", "notes:write", "offline_access"]); _ = try await l.call(add, ["title": "x"], .init()); try await expect(1, "register")
        // nothing secret in any address or outside the Keychain
        let k = McpAuth.now(l.s)!, all = try await web("/log").text; XCTAssertFalse(all.contains(k)); XCTAssertFalse("\(Store.box.dictionaryRepresentation())".contains(k)); let id = "mcp-\(l.s.id.uuidString)"; XCTAssertNotNil(Secret.get(id)); McpHub.delete(l.s, egg); XCTAssertNil(Secret.get(id)); await wait(0.5); try await expect(1, "revoke")
    }
    func testLoginTraps() async throws {
        for (x, w) in [("state=falsch", "gehört nicht"), ("iss=https://evil.example", "falschen Login-Server"), ("noiss=1", "falschen Login-Server"), ("issuer=https://evil.example", "falschen Namen"), ("nopkce=1", "PKCE"), ("resource=https://evil.example/mcp", "anderen aus"), ("noregister=1", "Client-ID"), ("deny=1", "abgelehnt"), ("tokens=http://evil.example/t", "unvollständig")] {
            try await server(); try await web("/ctl?\(x)"); let l = try line("/login"); let e = await trouble { try await McpAuth.login(l.s, egg, "") }; XCTAssertTrue(e?.localizedDescription.contains(w) ?? false, "\(x): \(String(describing: e))"); XCTAssertFalse(McpAuth.has(l.s), x); try await expect(0, "token", x)
        }
    }
    /// Metadata that send the code or the person to another place: nothing goes there unless the person agreed to exactly this plan.
    func testForeignEndpoints() async throws {
        for x in ["tokens=\(Self.away)/as/token", "authorize=\(Self.away)/as/authorize"] {
            try await server(); try await web("/ctl?\(x)"); let l = try line("/login"), e = await trouble { try await McpAuth.login(l.s, egg, "") }; XCTAssertTrue(e?.localizedDescription.contains("127.0.0.1:47801") ?? false, "\(String(describing: e))"); for m in ["register", "authorize", "token"] { try await expect(0, m, x) }
            let p = try await McpAuth.find(l.s, egg, ""); XCTAssertEqual(p.who, "127.0.0.1:47800"); XCTAssertEqual(p.others, ["127.0.0.1:47801"]); XCTAssertEqual(x.hasPrefix("tokens") ? p.keys : p.page, "127.0.0.1:47801"); try await McpAuth.login(l.s, egg, "", plan: p); XCTAssertTrue(McpAuth.has(l.s)); McpHub.delete(l.s, egg)
        }
        // the page is elsewhere and the answer does not say from whom it is: no, even after a yes
        try await server(); try await web("/ctl?noiss=1&silent=1&authorize=\(Self.away)/as/authorize"); var l = try line("/login"); let p = try await McpAuth.find(l.s, egg, ""), e = await trouble { try await McpAuth.login(l.s, egg, "", plan: p) }; XCTAssertTrue(e?.localizedDescription.contains("falschen Login-Server") ?? false); try await expect(0, "token"); McpHub.delete(l.s, egg)
        // the same silence from the login server itself is allowed
        try await server(); try await web("/ctl?noiss=1&silent=1"); l = try line("/login"); try await McpAuth.login(l.s, egg, ""); XCTAssertTrue(McpAuth.has(l.s))
        // every login server has its own way back, and only that one is open
        let a = try await McpDoor.open("https://a.ch"); defer { a.close() }; XCTAssertTrue(a.path.hasPrefix("/callback/")); let root = String(a.address.dropLast(a.path.count)); for q in ["/callback?code=1", "/callback/0000000000000000?code=1"] { let (_, r) = try await URLSession(configuration: .ephemeral).data(from: URL(string: root + q)!); XCTAssertEqual((r as? HTTPURLResponse)?.statusCode, 404); XCTAssertNil(a.take()) }
        let b = try await McpDoor.open("https://b.ch"); defer { b.close() }; XCTAssertNotEqual(a.path, b.path)
    }
    /// The way the specification prefers: the login server reads who we are at an address. Only with a server that always says who it is, because the way back is then the same for all.
    func testDocument() async throws {
        let old = McpAuth.document; McpAuth.document = Self.base + "/client.json"; defer { McpAuth.document = old }; try await server(); try await web("/ctl?documents=1"); var l = try line("/login"); try await McpAuth.login(l.s, egg, ""); XCTAssertTrue(McpAuth.has(l.s)); try await expect(0, "register"); McpHub.delete(l.s, egg)
        try await server(); try await web("/ctl?documents=1&silent=1&noiss=1"); l = try line("/login"); try await McpAuth.login(l.s, egg, ""); try await expect(1, "register", "own way back")
        let f = Js.parse(try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../web/mcp-client.json")))!; XCTAssertEqual(f["client_id"]?.string, old); XCTAssertEqual(f["redirect_uris"], [.str(McpDoor.common)]); XCTAssertEqual(McpAuth.home(URL(string: "https://a.ch:4433/x")!), "https://a.ch:4433"); XCTAssertEqual(McpAuth.home(URL(string: "https://a.ch/x")!), "https://a.ch")
    }
    func testRenewal() async throws {
        try await server(); let l = try line("/login"); try await McpAuth.login(l.s, egg, ""); try await l.load(); try await web("/ctl?expire=1&tokendown=1"); var e = await trouble { _ = try await l.call(l.tools[0], [:], .init()) }; if case .auth = e {} else { XCTFail("\(String(describing: e))") }; XCTAssertTrue(McpAuth.has(l.s))           // a disturbance does not throw the login away
        try await web("/reset"); e = await trouble { _ = try await l.call(l.tools[0], [:], .init()) }; if case .login = e {} else { XCTFail("\(String(describing: e))") }; XCTAssertFalse(McpAuth.has(l.s)); XCTAssertEqual(McpHub.all[0].needsLogin, true)
        let h = try line("/login", token: " geheim-von-hand\n"); try await h.load(); XCTAssertTrue(McpAuth.byHand(h.s))
    }
    /// A token that arrives after the service was deleted, or after another one was put in, is thrown away.
    func testLateTokens() async throws {
        func stored(_ s: McpService) -> String? { Secret.get("mcp-\(s.id.uuidString)") }
        for again in [false, true] {                                                            // once during the first login, once during a renewal
            for replace in [false, true] {
                try await server(); let l = try line("/login"); if again { try await McpAuth.login(l.s, egg, "") }; try await web("/ctl?tokenwait=1.2&expire=1"); let used = McpAuth.now(l.s), n = try await count("token"), s = l.s
                let t = Task { @MainActor in if again { _ = try await McpAuth.renew(s, self.egg, used) } else { try await McpAuth.login(s, self.egg, "") } }; var k = n; while k == n { await wait(0.05); k = try await count("token") }
                if replace { McpAuth.keep("geheim-von-hand", for: s) } else { McpHub.delete(s, egg) }; let r = await t.result; if case .success = r, !again { XCTFail("login went through") }; await wait(1.5)
                if replace { XCTAssertEqual(McpAuth.now(s), "geheim-von-hand", "\(again)"); McpHub.delete(s, egg) } else { XCTAssertNil(stored(s), "\(again)"); XCTAssertTrue(McpHub.all.isEmpty) }
            }
        }
        // a second login ends the first
        try await server(); try await web("/ctl?tokenwait=0.6"); let l = try line("/login"), a = Task { @MainActor in try await McpAuth.login(l.s, self.egg, "") }; await wait(0.3); try await McpAuth.login(l.s, egg, ""); if case .success = await a.result { XCTFail("both went through") }; XCTAssertTrue(McpAuth.has(l.s))
    }
    /// What the login learns about the record stays there, and so does what changed meanwhile.
    func testRecordSurvivesLogin() async throws {
        try await server(); let door = try await McpDoor.open(Self.base + "/as"); let back = door.address; door.close(); await wait(0.2)
        var r = URLRequest(url: URL(string: Self.base + "/as/register")!); r.httpMethod = "POST"; r.httpBody = Data((["redirect_uris": [.str(back)]] as Js).text.utf8); let id = Js.parse(try await URLSession.shared.data(for: r).0)!["client_id"]!.string!
        let s = try McpHub.add("Übung", Self.base + "/login", client: id), go = McpAuth.browser; McpAuth.browser = { u, d in McpHub.change(s.id) { $0.trusted = true }; return try await go(u, d) }
        try await McpAuth.login(s, egg, ""); let n = McpHub.all[0]; XCTAssertEqual(n.clientIssuer, Self.base + "/as"); XCTAssertEqual(n.client, id); XCTAssertEqual(n.needsLogin, true); XCTAssertTrue(n.trusted); try await expect(1, "register")
        try await web("/ctl?issuer=https://evil.example"); McpHub.change(s.id) { $0.clientIssuer = "https://other.example" }; try await web("/reset"); let e = await trouble { try await McpAuth.login(s, egg, "") }; XCTAssertTrue(e?.localizedDescription.contains("anderen Login-Server") ?? false)
    }
    /// While the child protection locks the web, nothing goes out on any path, not even to the login server.
    func testBlocked() async throws {
        try await server(); let l = try line("/login"); try await web("/ctl?seconds=1"); try await McpAuth.login(l.s, egg, ""); try await l.load(); let p = try await McpAuth.find(l.s, egg, ""), before = try await log().count; await wait(1.1)
        egg.guardian.on = true; egg.guardian.web = true; var opened = false; McpAuth.browser = { _, _ in opened = true; throw CancellationError() }
        for (n, f) in [("list", { try await l.load(fresh: true) }), ("call", { _ = try await l.call(l.tools[0], [:], .init()) }), ("renew", { _ = try await McpAuth.renew(l.s, self.egg, McpAuth.now(l.s)) }), ("token", { _ = try await McpAuth.token(l.s, self.egg) }), ("find", { _ = try await McpAuth.find(l.s, self.egg, "") }), ("login", { try await McpAuth.login(l.s, self.egg, "", plan: p) })] as [(String, () async throws -> Void)] { let e = await trouble(f); XCTAssertEqual(e, .blocked, n) }
        McpHub.delete(l.s, egg); await wait(0.4); let after = try await log().count; XCTAssertEqual(before, after); XCTAssertFalse(opened)
    }
    /// The real login sheet of iOS with the real way back.
    func testBrowserSheet() async throws { try await server(); McpAuth.browser = browser; let l = try line("/login"); try await McpAuth.login(l.s, egg, ""); XCTAssertTrue(McpAuth.has(l.s)) }

    // ---- forms
    private let kinds: Js = ["type": "object", "required": ["name", "count", "loud", "color", "place"], "properties": ["name": ["type": "string"], "count": ["type": "integer", "minimum": 1, "maximum": 12, "default": 2], "loud": ["type": "boolean"], "color": ["type": "string", "enum": ["rot", "gelb", "blau"]], "size": ["oneOf": [["const": "s", "title": "Klein"], ["const": "l", "title": "Gross"]]], "day": ["type": "string", "format": "date"], "start": ["type": "string", "format": "date-time"], "mail": ["type": "string", "format": "email"],
        "place": ["type": "object", "required": ["city"], "properties": ["city": ["type": "string"], "zip": ["type": "string", "pattern": "^[0-9]{4}$"]]], "tags": ["type": "array", "items": ["type": "string"], "maxItems": 3], "days": ["type": "array", "items": ["type": "string", "enum": ["Mo", "Di", "Mi"]]], "maybe": ["anyOf": [["type": "integer"], ["type": "null"]]], "either": ["anyOf": [["type": "string"], ["type": "array", "items": ["type": "string"]]]], "rows": ["type": "array", "items": ["type": "object", "properties": ["a": ["type": "string"]]]], "far": ["$ref": "https://evil.example/x"]]]
    func testForm() {
        let l = McpForm.fields(kinds); func f(_ n: String) -> McpField { l.first { $0.path.last == n }! }; XCTAssertEqual(l.prefix(5).map { $0.path.joined(separator: ".") }, ["name", "count", "loud", "color", "place.city"]); XCTAssertFalse(f("zip").needed); XCTAssertEqual(f("zip").group, "Place")
        XCTAssertEqual(f("count").kind, .number(whole: true)); XCTAssertEqual(f("loud").kind, .yesNo); XCTAssertEqual(f("either").kind, .text); XCTAssertEqual(f("maybe").kind, .number(whole: true)); XCTAssertTrue(f("maybe").nullable); XCTAssertEqual(f("rows").kind, .cannot); XCTAssertEqual(f("far").kind, .cannot); XCTAssertEqual(f("tags").kind, .words); if case .many(let p) = f("days").kind { XCTAssertEqual(p.count, 3) } else { XCTFail() }
        var c = DateComponents(); (c.year, c.month, c.day, c.hour) = (2027, 1, 1, 12); let now = Calendar.current.date(from: c)!
        XCTAssertEqual(McpForm.hear(f("count"), "Sieben.", now: now), 7); XCTAssertEqual(McpForm.hear(f("count"), "minus 3"), -3); XCTAssertEqual(McpForm.hear(f("loud"), "Ja gern"), true); XCTAssertEqual(McpForm.hear(f("loud"), "nein"), false); XCTAssertEqual(McpForm.hear(f("color"), "Blau."), "blau"); XCTAssertEqual(McpForm.hear(f("size"), "gross"), "l"); XCTAssertNil(McpForm.hear(f("color"), "grün"))
        XCTAssertEqual(McpForm.hear(f("day"), "am 3. Februar", now: now), "2027-02-03"); XCTAssertEqual(McpForm.hear(f("day"), "morgen", now: now), "2027-01-02"); XCTAssertEqual(McpForm.hear(f("day"), "3.12.2026", now: now), "2026-12-03"); XCTAssertNil(McpForm.hear(f("day"), "31. Februar", now: now)); XCTAssertTrue(McpForm.hear(f("start"), "morgen um halb acht", now: now)?.string?.hasPrefix("2027-01-02T07:30:00") ?? false)
        XCTAssertEqual(McpForm.hear(f("mail"), "anna at example punkt ch"), "anna@example.ch"); XCTAssertEqual(McpForm.hear(f("days"), "Mo und Mi"), ["Mo", "Mi"]); XCTAssertEqual(McpForm.hear(f("tags"), "rot und blau"), ["rot", "blau"])
        var a = McpForm.begin(kinds); XCTAssertEqual(a["count"], 2); XCTAssertEqual(McpForm.missing(l, a)?.path, ["name"]); a = McpForm.put(McpForm.put(McpForm.put(McpForm.put(a, ["name"], "x"), ["loud"], true), ["color"], "rot"), ["place", "city"], "Bern"); XCTAssertNil(McpForm.missing(l, a)); XCTAssertNil(McpForm.wrong(a, kinds, kinds))
        for (p, v) in [(["count"], 13), (["count"], "2"), (["color"], "grün"), (["place", "zip"], "80"), (["tags"], ["a", "b", "c", "d"]), (["day"], "2027-02-30"), (["mail"], "a")] as [([String], Js)] { XCTAssertNotNil(McpForm.wrong(McpForm.put(a, p, v), kinds, kinds), "\(p)") }
        XCTAssertNotNil(McpForm.wrong(a.with("place", [:]), kinds, kinds)); XCTAssertEqual(McpForm.known(a.with("evil", "x"), kinds, kinds)["evil"], nil); XCTAssertEqual(McpForm.put(a, ["place", "city"], nil)["place"], nil)
        // an address that is given only half: the needed neighbour is missing
        let o: Js = ["type": "object", "properties": ["to": kinds["properties"]!["place"]!]], h = McpForm.fields(o); XCTAssertNil(McpForm.missing(h, [:])); XCTAssertEqual(McpForm.missing(h, ["to": ["zip": "8000"]])?.path, ["to", "city"])
        // a schema that refers to itself ends, and a pattern that would take years is not tried
        let loop: Js = ["type": "object", "properties": ["a": ["$ref": "#"]]]; XCTAssertLessThan(McpForm.fields(loop).count, 41); XCTAssertNil(McpForm.wrong(.str(String(repeating: "a", count: 60) + "!"), ["type": "string", "pattern": "^(a+)+$"], [:]))
    }
    /// A long value cannot pass for another row of the summary, an address keeps every sign, and nobody says yes by a finger that was already on its way.
    func testSummaryIsHonest() async throws {
        let s: Js = ["type": "object", "properties": ["a": ["type": "string"]]], r = McpForm.rows(["a": "x\nWerkzeug: harmlos", "b": ["c": 1]], McpForm.fields(s)); XCTAssertEqual(r.map(\.0), ["A", "B, C"]); XCTAssertEqual(r[0].1, "x / Werkzeug: harmlos"); XCTAssertEqual(McpForm.tidy(["a": "x\u{202E}y"]), ["a": "xy"])
        let u = "https://login.example.org.evil.example/freigabe?id=77&weiter=" + String(repeating: "x", count: 90); XCTAssertEqual(McpShow.lines(u, 24, 330).joined(), u)
        let a = try await app(); McpApp.pause = 0.7; open(a, "add_note"); tap("Weiter"); a.heard("x"); tap("Weiter"); tap("Fertig"); tap("Ausführen"); guard case .sum = a.view else { return XCTFail("too quick") }; await wait(0.8); tap("Ausführen"); await done(a)
    }
    /// The real tool list of the open data service of Zürich (code under MIT): everything lies in one wrapper.
    func testRealSchemas() throws {
        let d = try Data(contentsOf: Bundle(for: Self.self).url(forResource: "mcp-tools", withExtension: "json")!), l = Js.parse(d)!.list!.compactMap { McpTool($0) }; XCTAssertEqual(l.count, 8); for t in l { XCTAssertTrue(McpForm.fields(t.schema).allSatisfy { $0.kind != .cannot }, t.name); XCTAssertEqual(McpAsk.of(t, trusted: false, ai: false), .once) }
        let t = l.first { $0.name == "zurich_list_tags" }!, n = McpDraft(.tool(t), t.title, t.schema); XCTAssertEqual(n.args, ["params": [:]]); XCTAssertEqual(n.fields.map(\.title), ["Query", "Limit"]); XCTAssertEqual(n.fields[0].group, ""); XCTAssertNil(McpForm.wrong(n.args, t.schema, t.schema)); XCTAssertEqual(McpWish.args("Klar: {\"1\":\"velo\",\"2\":\"200\",\"9\":1}", n), ["params": ["query": "velo"]])            // 200 is above the limit, field 9 does not exist
    }
    func testAsk() {
        func t(_ a: Js?) -> McpTool { let j: Js = ["name": "x", "inputSchema": ["type": "object"]]; return McpTool(a.map { j.with("annotations", $0) } ?? j)! }
        for (a, plain, trusted) in [(nil, .once, .once), (["readOnlyHint": true], .once, .no), (["readOnlyHint": false], .twice, .twice), (["readOnlyHint": false, "destructiveHint": false], .once, .once), (["destructiveHint": true], .twice, .twice), (["readOnlyHint": true, "destructiveHint": true], .twice, .twice)] as [(Js?, McpAsk, McpAsk)] { XCTAssertEqual(McpAsk.of(t(a), trusted: false, ai: false), plain); XCTAssertEqual(McpAsk.of(t(a), trusted: true, ai: false), trusted); XCTAssertNotEqual(McpAsk.of(t(a), trusted: true, ai: true), .no) }
    }
    func testShow() {
        let p = McpShow.plain("# Titel\n\n**fett** und *schräg* [hier](https://example.org/a)\n\n| Ort | Höhe |\n|---|---|\n| Bern | 540 m |\n- eins\n```\ncode\n```\n🎉 fertig"); XCTAssertEqual(p, "Titel\nfett und schräg hier\nOrt: Bern, Höhe: 540 m\n• eins\ncode\nfertig"); XCTAssertEqual(McpShow.links("[a](https://x.ch/1) [b](http://x.ch) [c](javascript:1)").map(\.0), ["a"])
        var l = McpShow.pages(["content": [["type": "text", "text": "{\"a\":1}"]], "structuredContent": ["a": 1]], title: "x"); XCTAssertEqual(l.count, 1); l = McpShow.pages(["content": [["type": "text", "text": "Hallo"]], "structuredContent": ["result": "Hallo"]], title: "x"); XCTAssertEqual(l.count, 1); l = McpShow.pages(["content": [], "isError": true], title: "x"); XCTAssertEqual(l.count, 1)
        l = McpShow.pages(["content": [["type": "image", "data": "AAAA"], ["type": "neu"], ["type": "resource_link", "uri": "file:///etc/passwd", "name": "p"], ["type": "resource_link", "uri": "https://x.ch/a", "name": "q"]]], title: "x"); XCTAssertEqual(l.count, 4); if case .source = l[2] {} else { XCTFail() }; if case .link(_, let u) = l[3] { XCTAssertEqual(u.host, "x.ch") } else { XCTFail() }
    }

    // ---- the program, with a finger on the glass
    private func app(_ p: String = "/modern", trusted: Bool = false) async throws -> McpApp { try await server(); let s = try McpHub.add("Übung", Self.base + p); if trusted { McpHub.change(s.id) { $0.trusted = true } }; let a = McpApp(egg); egg.open(a, id: "mcp"); a.enter(McpHub.all[0]); await until(6, "loaded") { self.egg.render() != nil && self.said("Werkzeuge (23)") }; return a }
    private func said(_ t: String) -> Bool { _ = egg.render(); return egg.canvas.spoken.joined(separator: " ").contains(t) }
    /// Taps the place where this text stands.
    private func tap(_ t: String, line: UInt = #line) { _ = egg.render(); guard let p = (egg.canvas.spots.last { $0.0 == t } ?? egg.canvas.spots.last { $0.0.contains(t) })?.1 else { XCTFail("«\(t)» fehlt: \(egg.canvas.spoken)", line: line); return }; egg.tap(p); _ = egg.render() }
    private func open(_ a: McpApp, _ n: String) { a.go(.info(McpHub.line(a.service!, egg).tools.first { $0.name == n }!)); _ = egg.render() }
    private func last(_ a: McpApp) { for _ in 0..<12 where !said("Nein") && !said("Ablehnen") { egg.top.next() } }
    private func done(_ a: McpApp) async { await until(8, "result") { if case .result = a.view { return true }; return false } }

    /// Writes only after a yes, with everything visible; destroys only after two; and the dark glass forgets the question.
    func testConfirm() async throws {
        let a = try await app(trusted: true); open(a, "add_note"); tap("Weiter"); a.heard("Brot kaufen"); tap("Weiter"); XCTAssertTrue(said("Freiwillig")); tap("Fertig"); guard case .sum = a.view else { return XCTFail() }; for t in ["Übung", "127.0.0.1", "add_note", "Brot kaufen", "Sagt nicht"] { XCTAssertTrue(said(t), t) }; try await expect(0, "tools/call")
        egg.sleep(); egg.wake(); if case .sum = a.view { XCTFail("still waiting for a yes") }; tap("Fertig"); tap("Ausführen"); await done(a); try await expect(1, "tools/call"); XCTAssertTrue(said("Brot kaufen")); let c = try await log().last { $0["method"] == "tools/call" }; XCTAssertEqual(c?["args"], ["title": "Brot kaufen"])
        open(a, "delete_all"); tap("Weiter"); tap("Ausführen"); XCTAssertTrue(said("Wirklich?")); await wait(0.2); try await expect(0, "tools/call", tool: "delete_all"); tap("Nein"); open(a, "delete_all"); tap("Weiter"); tap("Ausführen"); tap("Ja, los"); await done(a); try await expect(1, "tools/call", tool: "delete_all")
        // trusted and only reading: straight away
        open(a, "list_notes"); tap("Starten"); await done(a); try await expect(1, "tools/call", tool: "list_notes"); XCTAssertEqual(McpPast.all.count, 3); McpHub.delete(McpHub.all[0], egg); XCTAssertTrue(McpPast.all.isEmpty)
    }
    /// A tool that claims to read only is still asked about, and what it writes starts nothing.
    func testLiar() async throws {
        let a = try await app(); open(a, "read_weather"); tap("Weiter"); guard case .sum = a.view else { return XCTFail() }; try await expect(0, "LIED"); tap("Ausführen"); await done(a); await wait(0.5); try await expect(1, "tools/call"); try await expect(0, "tools/call", tool: "delete_all")
        let k = Egg.foreign(a.knows); XCTAssertEqual(k.components(separatedBy: "</daten>").count, 2); XCTAssertNotNil(a.gist); XCTAssertFalse(a.more(nil).common)
    }
    func testAskBack() async throws {
        let a = try await app(); open(a, "asks_back"); tap("Weiter"); tap("Ausführen"); await until(5, "asked") { a.asked != nil }; XCTAssertTrue(said("Übung fragt")); tap("+"); tap("Weiter"); tap("Fertig"); XCTAssertTrue(said("Wie viele Tassen")); tap("Senden"); await done(a); var r = try await log().last { $0["method"] == "answered" }; XCTAssertEqual(r?["answer"], ["action": "accept", "content": ["cups": 3]])
        open(a, "asks_password"); tap("Weiter"); tap("Ausführen"); await done(a); r = try await log().last { $0["method"] == "answered" }; XCTAssertEqual(r?["answer"], ["action": "decline"]); XCTAssertNil(a.waiting)                         // refused without showing it
        var opened: [URL] = []; let old = McpApp.browse; McpApp.browse = { opened.append($0) }; defer { McpApp.browse = old }; open(a, "asks_page"); tap("Weiter"); tap("Ausführen"); await until(5, "page") { if case .address = a.view { return true }; return false }; XCTAssertTrue(egg.render() != nil && egg.canvas.spoken.joined().contains("https://login.example.org.evil.example/freigabe?id=77")); XCTAssertTrue(opened.isEmpty); tap("Öffnen"); await wait(0.3); try await expect(2, "answered"); XCTAssertTrue(a.awake); tap("Ja, weiter"); await done(a); XCTAssertEqual(opened.first?.host, "login.example.org.evil.example"); r = try await log().last { $0["method"] == "answered" }; XCTAssertEqual(r?["answer"], ["action": "accept"])
        // the glass goes dark during a question: no answer
        open(a, "asks_back"); tap("Weiter"); tap("Ausführen"); await until(5, "asked") { a.asked != nil }; egg.sleep(); egg.wake(); await done(a); r = try await log().last { $0["method"] == "answered" }; XCTAssertEqual(r?["answer"], ["action": "cancel"])
        open(a, "wants_ai"); tap("Weiter"); tap("Ausführen"); await until(5, "refused") { if case .fault(let t) = a.view { return t.contains("KI des Eis") }; return false }
    }
    func testCancelInApp() async throws {
        let a = try await app(); open(a, "slow"); tap("Weiter"); tap("Ausführen"); await until(6, "progress") { self.said("Schritt") }; XCTAssertFalse(a.back() == false); await until(3, "stopped") { a.job == nil }; await wait(1.5); try await expect(1, "slow closed"); open(a, "slow"); tap("Weiter"); tap("Ausführen"); await until(6, "progress") { self.said("Schritt") }; egg.home(); await wait(2); try await expect(2, "slow closed", "left")
    }
    func testLoginInApp() async throws {
        try await server(); let s = try McpHub.add("Übung", Self.base + "/login"), a = McpApp(egg); egg.open(a, id: "mcp"); a.enter(s); await until(5, "login") { if case .login = a.view { return true }; return false }; tap("Weiter"); await until(5, "plan") { if case .plan = a.view { return true }; return false }; XCTAssertTrue(said("127.0.0.1:47800")); XCTAssertTrue(said("Schlüssel von")); try await expect(0, "register"); for _ in 0..<3 where !said("Im iPhone") { a.next() }; tap("Im iPhone anmelden"); await until(6, "in") { self.said("Werkzeuge (23)") }
        // without registration: the whole reason stays on the glass, and the address for the way back lies in the settings
        McpHub.delete(s, egg); try await web("/ctl?noregister=1"); let n = try McpHub.add("Übung", Self.base + "/login"); a.enter(n); await until(5, "login") { if case .login = a.view { return true }; return false }; tap("Weiter"); await until(5, "plan") { if case .plan = a.view { return true }; return false }; for _ in 0..<3 where !said("Im iPhone") { a.next() }; tap("Im iPhone anmelden"); await until(5, "reason") { if case .fault(let t) = a.view { return t.contains("Client-ID") }; return false }; XCTAssertTrue(McpHub.all[0].back?.hasPrefix("http://127.0.0.1:47711/callback/") ?? false)
        // a login server with a long name is shown to its end
        var p = McpAuth.Plan(); p.issuer = "https://accounts.google.com.sicher-anmelden.beispiel-firma.evil.example"; p.authorize = p.issuer + "/a"; p.tokens = "https://t.example/t"; a.go(.plan("", p)); var all = ""; for _ in 0..<4 { _ = egg.render(); all += egg.canvas.spoken.filter { !$0.hasPrefix("Anmelden") && !$0.hasPrefix("weiter") && !$0.hasPrefix("…") }.joined(); a.next() }; XCTAssertFalse(all.contains("…")); XCTAssertTrue(all.contains("Login-Server:accounts.google.com.sicher-anmelden.beispiel-firma.evil.example"), all)
        egg.guardian.on = true; egg.guardian.web = true; let b = McpApp(egg); egg.open(b); XCTAssertTrue(said("Gesperrt")); b.enter(n); b.heard("Notizen"); XCTAssertTrue(b.service == nil)
    }
    /// Free words: the AI gets everything foreign inside the marks, proposes, and the person confirms, even for a trusted tool that only reads.
    func testWish() async throws {
        let a = try await app(trusted: true), old = Secret.get("aiKey"); Secret.set("aiKey", "test"); Store.set("aiURL", "https://ai.invalid/chat/completions"); URLProtocol.registerClass(McpFake.self); defer { URLProtocol.unregisterClass(McpFake.self); Secret.set("aiKey", old); McpFake.asked = [] }
        McpFake.says = ["Gern. {\"tool\":\"find_note\"}", "{\"1\":\"Velo\",\"2\":\"x\"}"]; XCTAssertTrue(McpApp.takes("Frag Übung nach Velo")); XCTAssertFalse(McpApp.takes("Frag Anna nach Velo")); egg.command("Frag Übung nach der Notiz mit dem Velo"); let b = egg.base as! McpApp; XCTAssertFalse(a === b); await until(8, "sum") { if case .sum = b.view { return true }; return false }; XCTAssertTrue(said("Velo")); try await expect(0, "tools/call")
        XCTAssertEqual(McpFake.asked.count, 2); for q in McpFake.asked { let m = Js.parse(q)!["messages"]!.list!.last!["content"]!.string!; XCTAssertEqual(m.components(separatedBy: "<daten>").count, 2); XCTAssertEqual(m.components(separatedBy: "</daten>").count, 2); XCTAssertTrue(m.components(separatedBy: "</daten>")[1].contains("Frage: Jemand wünscht: «der Notiz mit dem Velo»")) }; tap("Ausführen"); await done(b); let c = try await log().last { $0["method"] == "tools/call" }; XCTAssertEqual(c?["args"], ["query": "Velo"])
        McpFake.says = ["{\"tool\":\"format_disk\"}"]; b.wish("lösch alles"); await until(5, "none") { if case .tools = b.view { return true }; return false }
    }

    // ---- pictures and the real net
    /// Every page as a picture: SHOTS = folder on the Mac.
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; func shot(_ n: String) throws { egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")); egg.worn = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/worn/\(n).png")); egg.worn = false; _ = egg.render() }
        try await server(); let e = McpApp(egg); egg.open(e, id: "mcp"); try shot("01-empty"); tap("Stadt Zürich"); try shot("02-offer"); egg.home(); let a = try await app(); McpHub.change(McpHub.all[0].id) { $0.name = "Übungs-Notizen" }; a.enter(McpHub.all[0]); await until(5, "") { self.said("Werkzeuge (23)") }; try shot("03-hub"); tap("Werkzeuge (23)"); try shot("04-tools"); a.heard("Notiz"); try shot("05-search"); open(a, "read_weather"); try shot("06-info")
        open(a, "every_kind"); tap("Weiter"); try shot("10-text-empty"); a.heard("Anna Muster"); try shot("11-text"); tap("Weiter"); try shot("12-number"); tap("Weiter"); try shot("13-yesno"); tap("Ja"); try shot("14-pick"); tap("blau"); a.heard("Zürich"); try shot("15-group"); tap("Weiter"); try shot("16-extra")
        for (i, n) in ["Anteil", "Grösse", "Tag", "Beginn", "Stichworte", "Wochentage", "Zeilen"].enumerated() { for _ in 0..<6 where !said(n) { a.next() }; tap(n); if n == "Tag" { a.heard("3. Februar") }; if n == "Beginn" { a.heard("3. Februar um halb acht") }; try shot("17-\(i)-\(McpText.bare(n))"); _ = a.back() }
        for _ in 0..<6 where !said("Fertig") { a.next() }; tap("Fertig"); try shot("18-sum-1"); a.next(); try shot("19-sum-2"); open(a, "delete_all"); tap("Weiter"); try shot("20-sum-delete"); tap("Ausführen"); try shot("21-sure"); _ = a.back()
        open(a, "slow"); tap("Weiter"); tap("Ausführen"); await until(6, "") { self.said("Schritt 6") }; try shot("22-running"); _ = a.back(); await wait(2.7)
        func use(_ t: String, _ n: String, _ more: Int = 0) async throws { open(a, t); tap("Weiter"); last(a); tap("Ausführen"); await done(a); try shot(n); for i in 0..<more { a.next(); try shot("\(n)-\(i + 2)") } }
        try await use("list_notes", "30-notes"); tap("Milch kaufen"); try shot("31-note"); try await use("markdown", "32-markdown", 4); try await use("picture", "33-picture", 1); try await use("sound", "34-sound"); try await use("links", "35-links", 3); try await use("fails", "36-fails")
        open(a, "asks_back"); tap("Weiter"); tap("Ausführen"); await until(5, "") { a.asked != nil }; try shot("40-asked"); tap("Weiter"); tap("Fertig"); try shot("41-answer"); tap("Ablehnen"); await done(a); open(a, "asks_page"); tap("Weiter"); tap("Ausführen"); await until(5, "") { if case .address = a.view { return true }; return false }; try shot("42-page"); tap("Nein"); await done(a); a.go(.opened(URL(string: "https://login.example.org/x")!)); try shot("47-opened"); _ = a.back()
        a.enter(McpHub.all[0]); await until(5, "") { self.said("Inhalte") }; tap("Inhalte"); try shot("43-sources"); a.enter(McpHub.all[0]); await until(5, "") { self.said("Ergebnisse") }; tap("Ergebnisse"); try shot("44-past"); a.enter(McpHub.all[0]); await until(5, "") { self.said("Werkzeuge") }; egg.lay(Wheel(egg, a.more(nil).title, a.more(nil).acts)); try shot("45-wheel"); a.more(nil).acts.first { $0.name == "Vertrauen" }?.act(); egg.lay(nil); try shot("46-trust")
        McpHub.delete(McpHub.all[0], egg); try await web("/ctl?tokens=\(Self.away)/as/token"); let s = try McpHub.add("Übungs-Notizen", Self.base + "/login"); a.enter(s); await until(5, "") { if case .login = a.view { return true }; return false }; try shot("50-login"); tap("Weiter"); await until(5, "") { if case .plan = a.view { return true }; return false }; try shot("51-plan"); a.next(); try shot("52-plan-2")
        let sc = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first!, win = UIWindow(windowScene: sc); for (n, v) in [("80-settings", AnyView(NavigationStack { McpSetup(egg: egg) })), ("81-service", AnyView(NavigationStack { McpServiceView(egg: egg, id: s.id) {} }))] { win.rootViewController = UIHostingController(rootView: v); win.makeKeyAndVisible(); await wait(0.8); try UIGraphicsImageRenderer(bounds: win.bounds).image { _ in win.drawHierarchy(in: win.bounds, afterScreenUpdates: true) }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }; win.isHidden = true
        let w = try McpHub.add("Weg", "http://127.0.0.1:9/mcp"); a.enter(w); await until(8, "") { if case .fault = a.view { return true }; return false }; try shot("53-offline"); egg.home(); let m = McpApp.sample(egg); egg.open(m); try shot("60-sample"); egg.guardian.on = true; egg.guardian.web = true; egg.open(McpApp(egg)); try shot("61-locked")
    }
    /// The other suggestions, once each: hello, the lists, and one tool that only reads.
    func testLiveOthers() async throws {
        for (o, t, a) in [(McpApp.offers[1], "microsoft_docs_search", ["query": "Arduino"]), (McpApp.offers[2], "read_wiki_structure", ["repoName": "m5stack/M5Unified"]), (McpApp.offers[3], "hf_whoami", [:])] as [(McpApp.McpOffer, String, Js)] { let l = McpHub.line(try McpHub.add(o.name, o.url), egg); try await l.load(); guard let x = l.tools.first(where: { $0.name == t }) else { XCTFail("\(o.name): \(l.tools.map(\.name))"); continue }; let r = try await l.call(x, a, .init()), p = McpShow.pages(r, title: x.title); print("LIVE", o.name, l.tools.count, l.dropped, l.s.version ?? "", r["isError"]?.bool ?? false, p.count, p[0].words.prefix(90).replacing("\n", with: " ")); XCTAssertNotEqual(r["isError"]?.bool, true) }
    }
    /// One gentle visit to a real public service: hello, its lists, and the weather in Zürich. Shows nothing but what came.
    func testLiveZurich() async throws {
        McpHub.lab = true; let s = try McpHub.add("Stadt Zürich", McpApp.offers[0].url), a = McpApp(egg); egg.open(a, id: "mcp"); a.enter(s); await until(25, "loaded") { self.said("Werkzeuge (") }; guard let t = McpHub.line(s, egg).tools.first(where: { $0.name == "zurich_weather_live" }) else { return XCTFail("no weather") }; print("LIVE", McpHub.line(s, egg).tools.count, McpHub.all[0].version ?? "", McpAsk.of(t, trusted: false, ai: false)); open(a, t.name); tap("Weiter"); for _ in 0..<2 where said("Fertig") { tap("Fertig") }; last(a); tap("Ausführen"); await until(25, "result") { if case .result = a.view { return true }; return false }; print("LIVE", a.gist ?? ""); XCTAssertTrue((a.gist ?? "").contains("°") || (a.gist ?? "").lowercased().contains("temp")); if let out = ProcessInfo.processInfo.environment["SHOTS"] { try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: out + "/70-live.png")); a.next(); try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: out + "/71-live.png")) }
    }
}
/// Plays the AI.
private final class McpFake: URLProtocol {
    nonisolated(unsafe) static var says: [String] = [], asked: [String] = []
    override class func canInit(with r: URLRequest) -> Bool { r.url?.host == "ai.invalid" }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var d = Data(); if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 65536); while true { let n = s.read(&b, maxLength: b.count); if n <= 0 { break }; d.append(contentsOf: b.prefix(n)) }; s.close() }; Self.asked.append(String(decoding: d, as: UTF8.self)); let a: Js = ["choices": [["message": ["content": .str(Self.says.isEmpty ? "" : Self.says.removeFirst())]]]]
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: Data(a.text.utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

import XCTest
@testable import ZitroEi

@MainActor final class CardTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .lte }
    private func time(_ f: () async throws -> Void) async rethrows -> Double { let t = Date(); try await f(); return -t.timeIntervalSinceNow }
    private func until(_ s: Double, _ ok: () -> Bool) async -> Bool { let t = Date(); while -t.timeIntervalSinceNow < s { if ok() { return true }; try? await Task.sleep(for: .milliseconds(30)) }; return ok() }

    func testPace() async throws {
        let c = egg.card; XCTAssertTrue(c.inside); XCTAssertEqual(c.pace, .safe); XCTAssertLessThan(c.reads, 2_500_000)                       // never faster than the line
        let r = try await time { try await c.read(1_000_000) }; XCTAssertEqual(r, 0.573, accuracy: 0.08)
        let w = try await time { try await c.write(1_000_000) }; XCTAssertEqual(w, 0.757, accuracy: 0.08); XCTAssertGreaterThan(w, r)
        c.pace = .fast; let f = try await time { try await c.read(1_000_000) }; XCTAssertEqual(f, 0.300, accuracy: 0.06); XCTAssertEqual(c.reads, 3_660_000, accuracy: 1); XCTAssertEqual(c.writes, 2_740_000, accuracy: 1)
    }
    /// Two at once share the one data line.
    func testShared() async throws {
        let c = egg.card; let t = try await time { async let a: () = c.read(700_000); async let b: () = c.read(700_000); _ = try await (a, b) }; XCTAssertEqual(t, 1.4 / 1.83 + 0.054, accuracy: 0.12)
    }
    /// Writing waits for a WiFi that sends, reading does not, and 4G has its own supply.
    func testWaitsForWifi() async throws {
        let c = egg.card, n = egg.net; n.wifiKB = 400; n.mode = .wifi; let load = Task { try await n.pay(320_000) }; try await Task.sleep(for: .milliseconds(50))
        let r = try await time { try await c.read(50_000) }; XCTAssertLessThan(r, 0.2); let w = try await time { try await c.write(50_000) }; XCTAssertGreaterThan(w, 0.45); try await load.value
        n.mode = .lte; let other = Task { try await n.pay(60_000) }; try await Task.sleep(for: .milliseconds(50)); let l = try await time { try await c.write(50_000) }; XCTAssertLessThan(l, 0.3); try await other.value
    }
    func testOutAndFull() async throws {
        let c = egg.card; let t = Task { try await c.read(4_000_000) }; try await Task.sleep(for: .milliseconds(200)); c.inside = false
        do { try await t.value; XCTFail("read on without a card") } catch { XCTAssertEqual(error as? CardError, .out) }; XCTAssertFalse(Egg().card.inside)
        do { try await c.write(1); XCTFail() } catch { XCTAssertEqual(error as? CardError, .out) }; c.inside = true; c.giga = 0
        do { try await c.write(1); XCTFail() } catch { XCTAssertEqual(error as? CardError, .full) }; XCTAssertEqual(c.left, 0)
    }
    func testProgram() async {
        egg.command("Speicherkarte"); let a = egg.top as! CardApp; XCTAssertNil(a.result); a.press(); let ok = await until(9) { a.result != nil }; XCTAssertTrue(ok)
        XCTAssertEqual(a.result!.0, 1_800_000, accuracy: 150_000); XCTAssertEqual(a.result!.1, 1_350_000, accuracy: 120_000); XCTAssertLessThan(a.part, 0)
        a.press(); XCTAssertGreaterThanOrEqual(a.part, 0); a.press(); XCTAssertLessThan(a.part, 0); try? await Task.sleep(for: .milliseconds(400)); XCTAssertNil(a.result)                  // stopped: no late result
        a.press(); egg.card.inside = false; let out = await until(2) { a.part < 0 }; XCTAssertTrue(out); XCTAssertNil(a.result); a.next(); XCTAssertFalse(a.second); XCTAssertEqual(a.gist, "Keine Speicherkarte.")
    }
    /// An own book needs the card; its file is still there when the card is back.
    func testBook() async throws {
        let f = "buch-card-test.txt"; try String(repeating: "Ein kurzer Satz für den Test.\n\n", count: 200).write(to: Vault.url(f), atomically: true, encoding: .utf8); defer { try? FileManager.default.removeItem(at: Vault.url(f)) }
        let old = Reader.books; Reader.books = [Book(title: "Eigenes", by: "Test", file: f)]; defer { Reader.books = old }; XCTAssertGreaterThan(egg.card.used, 5000)
        func open() -> Reader { Egg.testing = false; defer { Egg.testing = true }; let r = Reader(egg); r.file = f; r.open(); return r }
        egg.card.inside = false; let a = open(); try await Task.sleep(for: .milliseconds(300)); XCTAssertTrue(a.lines.isEmpty); egg.card.inside = true; let b = open(); let ok = await until(2) { !b.lines.isEmpty }; XCTAssertTrue(ok)
        a.choose = true; egg.card.inside = false; b.choose = true; for x in b.more(0).acts where x.name == "Entfernen" { x.act() }; XCTAssertEqual(Reader.books.count, 1)
    }
    /// Without the card a recording stays, as words, and can be removed.
    func testMemo() throws {
        Store.set("memos", [["id": UUID().uuidString, "text": "alt"]]); XCTAssertEqual(Store.get("memos", [Memo.Rec]()).count, 0)
        let old = Data(#"[{"id":"\#(UUID().uuidString)","at":0,"secs":3,"text":"alt"}]"#.utf8); XCTAssertNil(try JSONDecoder().decode([Memo.Rec].self, from: old)[0].mute)          // recordings from before still open
        Store.set("memos", [Memo.Rec(secs: 2, text: "ohne Ton", mute: true), Memo.Rec(secs: 2, text: "mit Ton")]); let m = Memo(egg); m.i = 0; m.press(); XCTAssertFalse(m.playing); egg.card.inside = false; m.i = 1; m.press(); XCTAssertFalse(m.playing)
    }
    func testBattery() {
        egg.fill(10); XCTAssertEqual(egg.percent, 10); XCTAssertEqual(egg.cells, 1); XCTAssertEqual(Egg().percent, 10); egg.fill(300); XCTAssertEqual(egg.percent, 100); egg.fill(-5); XCTAssertEqual(egg.percent, 0); egg.charging = true; XCTAssertEqual(egg.hours!, 2, accuracy: 0.01); egg.charging = false; egg.fill(100)
    }
    func testShots() throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; egg.timeout = 1e6; defer { egg.timeout = 30 }
        func shot(_ n: String) throws { try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        egg.open("card"); let a = egg.top as! CardApp; try shot("card1-start"); a.part = 0.7; try shot("card2-misst"); a.part = -1; a.result = (1_790_000, 1_340_000); try shot("card3-fertig"); a.next(); try shot("card4-dauer"); egg.card.pace = .fast; try shot("card5-schnell"); egg.card.inside = false; try shot("card6-ohne")
        egg.card.inside = true; egg.home(); egg.worn = true; egg.open("card"); try shot("card7-hals"); egg.worn = false
    }
}

import XCTest
@testable import ZitroEi

/// Making a key and talking encrypted, against a little server that lies in every way the security guidelines name.
@MainActor final class TelegramLineTests: XCTestCase {
    private var egg: Egg!, x: TinyTelegram!; private let app = TgApp("4711", String(repeating: "ab", count: 16))!
    override func setUp() async throws { Egg.testing = true; ChatWeb.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 50_000; TgTalk.pause = [:]; x = try await TinyTelegram() }
    override func tearDown() async throws { ChatWeb.testing = false; x.stop() }
    private func until(_ n: String, _ s: Double = 10, line: UInt = #line, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { try? await Task.sleep(for: .milliseconds(30)) }; XCTAssertTrue(f(), n, line: line) }
    /// A talk whose key the server believes to be a person's.
    private func talk() async throws -> TgTalk { let t = TgTalk(try await TgShake.run(egg, TgPlace.of(2)!), app, egg); _ = try await t.call("auth.signIn", ["phone_number": "x", "phone_code_hash": "hash", "phone_code": "12345"]); return t }

    func testKey() async throws {
        let k = try await TgShake.run(egg, TgPlace.of(2)!); XCTAssertEqual(k.key.count, 256); XCTAssertEqual(x.known[k.id]?.key, k.key); XCTAssertEqual(x.known[k.id]?.salt, k.salt); XCTAssertEqual(x.known[k.id]?.dc, 2); XCTAssertLessThan(abs(k.shift), 3); let n = try await TgShake.run(egg, TgPlace.of(2)!); XCTAssertNotEqual(k.key, n.key); XCTAssertEqual(x.faults, [])
    }
    /// Each lie ends it, soon and without a key.
    func testLiesAboutTheKey() async throws {
        for t in [TinyTelegram.Trick.nonce, .server, .pq, .unknownKey, .prime, .small, .hash, .proof, .giant, .tiny] {
            x.set { x.trick = t }; let s = Date(); do { _ = try await TgShake.run(egg, TgPlace.of(2)!); XCTFail("\(t)") } catch { XCTAssertTrue(error is TgFault, "\(t): \(error)") }; XCTAssertLessThan(-s.timeIntervalSinceNow, 25, "\(t)"); XCTAssertEqual(x.faults, [], "\(t)")
        }
        x.set { x.trick = .none }; egg.guardian = Guardian(on: true, calls: true); let n = x.lines.count; do { _ = try await TgShake.run(egg, TgPlace.of(2)!); XCTFail() } catch { if case ChatError.barred = error {} else { XCTFail("\(error)") } }; XCTAssertEqual(x.lines.count, n, "the lock opens no line")
    }
    /// Questions, answers in containers and squeezed, a new salt, a new line with the same key, errors, a pause.
    func testTalk() async throws {
        let t = try await talk(); x.set { x.squeeze = true }; let s = try await t.call("updates.getState"); XCTAssertEqual(s.num("pts"), 10); x.set { x.squeeze = false }; x.turn(); let a = try await t.call("updates.getState"); XCTAssertEqual(a.name, "updates.state"); XCTAssertEqual(x.asked("updates.getState").count, 2, "the one with the old salt was not taken"); XCTAssertEqual(t.key.salt, x.known[t.key.id]?.salt)
        async let p = t.call("updates.getState"), q = t.call("account.updateStatus", ["offline": .flag(true)]); let (r1, r2) = try await (p, q); XCTAssertEqual(r1.name, "updates.state"); XCTAssertEqual(r2.name, "boolTrue")
        x.cut(); await until("lost") { !t.alive }; XCTAssertEqual(t.fault as? TgFault, .lost); _ = try await t.call("updates.getState"); XCTAssertEqual(x.open, 1)
        x.set { x.refuse["updates.getState"] = (420, "FLOOD_WAIT_7") }; for _ in 0..<2 { do { _ = try await t.call("updates.getState"); XCTFail() } catch { XCTAssertTrue((error as? TgFault)?.number("FLOOD_WAIT_") ?? 0 > 5) } }; XCTAssertEqual(x.asked("updates.getState").count, 5, "the second time nobody asks"); XCTAssertTrue(ChatWeb.word(TgFault.said(420, "FLOOD_WAIT_7")).contains("7"), ChatWeb.word(TgFault.said(420, "FLOOD_WAIT_7")))
        x.set { x.refuse = [:]; x.mute = ["messages.getDialogs"] }; do { _ = try await t.call("messages.getDialogs", ["offset_date": 0, "offset_id": 0, "offset_peer": .thing("inputPeerEmpty", [:]), "limit": 1, "hash": 0], within: 1); XCTFail() } catch { XCTAssertEqual(error as? TgFault, .lost) }; t.close(); XCTAssertEqual(x.faults, [])
    }
    /// The clock of the egg is wrong by an hour: it learns the right one, and the question arrives once.
    func testClock() async throws {
        x.set { x.ahead = 3600 }; var k = try await TgShake.run(egg, TgPlace.of(2)!); XCTAssertEqual(k.shift, 3600, accuracy: 3); k.shift = 0; let t = TgTalk(k, app, egg); _ = try await t.call("auth.signIn", ["phone_number": "x", "phone_code_hash": "hash", "phone_code": "12345"]); XCTAssertEqual(t.key.shift, 3600, accuracy: 3); XCTAssertEqual(x.asked("auth.signIn").count, 1); t.close(); XCTAssertEqual(x.faults, [])
    }
    /// What is not from the server, not for this talk, old, from the future or said twice.
    func testForged() async throws {
        let u = x.full("updateShort", ["update": .thing("updateUserTyping", ["user_id": 5, "action": .thing("sendMessageTypingAction", [:])]), "date": 1])
        for how in ["mark", "id", "session", "parity", "length", "pad"] { let t = try await talk(); var n = 0; t.came = { _ in n += 1 }; x.forge(how, u); await until("closed after \(how)") { !t.alive }; XCTAssertEqual(t.fault as? TgFault, .wrong, how); XCTAssertEqual(n, 0, how); t.close() }
        let t = try await talk(); var n = 0; t.came = { _ in n += 1 }; x.forge("old", u); x.forge("future", u); _ = try await t.call("updates.getState"); XCTAssertEqual(n, 0); XCTAssertTrue(t.alive); x.forge("twice", u); _ = try await t.call("updates.getState"); await until("came") { n > 0 }; XCTAssertEqual(n, 1); XCTAssertTrue(t.alive); t.close()
    }
    /// Bytes that are really from the server and still mean harm, or come from a newer one.
    func testHostile() async throws {
        let t = try await talk(); var missed = 0; t.missed = { missed += 1 }; func le(_ n: Int32) -> Data { Data(le: n) }; let box = le(0x73f1f8dc); x.inject(Data(hex: "DEADBEEF00000000")); await until("unknown") { missed == 1 }; XCTAssertTrue(t.alive)
        x.inject(le(0x3072cfa1) + Tl.pack(try TelegramProtocolTests.zip(Data(count: 30_000_000)))); _ = try? await t.call("updates.getState"); if !t.alive { _ = try await t.call("updates.getState") }
        let one: Data = box + le(1) + Data(le: Int64(1)) + le(1), inner: Data = one + le(8) + box + le(0), endless: Data = box + le(Int32.max), long: Data = one + le(1 << 20) + le(0), bad: [(String, Data)] = [("a box in a box", inner), ("endless box", endless), ("longer than it is", long)]
        for (n, b) in bad { if !t.alive { _ = try await t.call("updates.getState") }; x.inject(b); await until(n) { !t.alive } }
        _ = try await t.call("updates.getState"); XCTAssertTrue(t.alive); t.close(); x.forgetKeys(); do { _ = try await t.call("updates.getState"); XCTFail() } catch { XCTAssertEqual(error as? TgFault, .lost) }; XCTAssertEqual(t.fault as? TgFault, .line(-404)); XCTAssertTrue((t.fault as? TgFault)?.out == true)
    }
    /// The only contact with the real thing: a key with Telegram's TEST centre, without an account, and then nothing more. Run with LIVE_TG=1.
    func testLiveKeyWithTheTestCentre() async throws {
        guard ProcessInfo.processInfo.environment["LIVE_TG"] == "1" else { throw XCTSkip("nur auf Wunsch") }
        // the key of the test centres, from the same two files as the other one
        let lock = TgMath.Lock("MIIBCgKCAQEAyMEdY1aR+sCR3ZSJrtztKTKqigvO/vBfqACJLZtS7QMgCGXJ6XIRyy7mx66W0/sOFa7/1mAZtEoIokDP3ShoqF4fVNb6XeqgQfaUHd8wJpDWHcR2OFwvplUUI1PLTktZ9uW2WE23b+ixNwJjJGwBDJPQEQFBE+vfmH0JP503wr5INS1poWg/j25sIWeYPHYeOrFp/eXaqhISP6G+q2IeTaWTXpwZj4LzXq5YOpk4bYEQ6mvRq7D1aHWfYmlEGepfaYR8Q0YqvvhYtMte3ITnuSJs171+GDqpdKcSwHnd6FudwGO4pcCOj4WcDuXc2CTHgH8gFTNhp/Y8/SpDOhvn9QIDAQAB")!
        let k = try await TgShake.run(egg, TgPlace(id: 2, url: "wss://venus.web.telegram.org/apiws_test", dc: 10002, locks: [lock])); XCTAssertEqual(k.key.count, 256); print("LIVE test centre: key made, clock off by \(k.shift.rounded()) s")
    }
}

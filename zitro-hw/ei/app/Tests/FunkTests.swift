import AVFoundation
import CryptoKit
import Network
import XCTest
@testable import ZitroEi

/// The walkie-talkie: keys and packets by themselves, then two eggs in one app that find each other over real Bonjour and talk through real sockets.
@MainActor final class FunkTests: XCTestCase {
    var a: Egg!, b: Egg!, beat: Task<Void, Never>?
    override func setUp() async throws {
        Vault.folder = "test"; Egg.testing = true; let d = UserDefaults(suiteName: "test")!; d.removePersistentDomain(forName: "test"); Store.box = d; Mati.boards = []; Mati.demo = false
        a = Egg(); b = Egg(); for e in [a!, b!] { e.timeout = 1e6; e.funk = Funk(e, FunkBook(memory: true)); e.funk.forced = true }
        beat = Task { [weak self] in while !Task.isCancelled { self?.a?.step(); self?.b?.step(); try? await Task.sleep(for: .milliseconds(25)) } }
    }
    override func tearDown() async throws { beat?.cancel(); for e in [a!, b!] { e.home(); e.funk.stop(); e.funk.forced = false; e.timeout = 30 }; await wait(0.2); a = nil; b = nil }
    private func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    @discardableResult private func until(_ s: Double, _ n: String, _ f: () -> Bool) async -> Bool { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { await wait(0.03) }; XCTAssertTrue(f(), n); return f() }
    private func tap(_ e: Egg, _ k: Key) { e.keyDown(k); e.keyUp(k) }
    private var ca: FunkCall? { a.top as? FunkCall }; private var cb: FunkCall? { b.top as? FunkCall }
    /// Paired without the pages: the same key on both.
    private func pair(_ x: Egg, _ y: Egg, _ nx: String = "Lea", _ ny: String = "Papa", firstX: Bool = true) { let k = SymmetricKey(size: .bits256); XCTAssertTrue(x.funk.book.add(ny, k, first: firstX)); XCTAssertTrue(y.funk.book.add(nx, k, first: !firstX)) }
    private func dial(_ x: Egg, _ n: String) { x.open("calls"); x.top.heard(n) }
    private func talking() async { pair(a, b); dial(a, "Papa"); await until(10, "klingelt") { self.cb?.talk.state == .incoming }; await wait(0.6); tap(b, .a); await until(5, "Weg offen") { self.ca?.talk.open == true && self.cb?.talk.open == true } }
    private func tone(_ n: Int, _ rate: Double = 16000, _ at: Int = 0, hz: Double = 1000) -> AVAudioPCMBuffer { let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!, o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n))!; o.frameLength = o.frameCapacity; for i in 0..<n { o.floatChannelData![0][i] = Float(sin(2 * .pi * hz * Double(i + at) / rate) * 0.4) }; return o }

    // ---- keys
    private func hex(_ s: String) -> Data { var d = Data(), i = s.startIndex; while i < s.endIndex { let j = s.index(i, offsetBy: 2); d.append(UInt8(s[i..<j], radix: 16)!); i = j }; return d }
    /// The published vectors of cacophony for Noise_NNpsk0_25519_ChaChaPoly_SHA256.
    func testNoiseVectors() throws {
        let psk = SymmetricKey(data: hex("54686973206973206d7920417573747269616e20706572737065637469766521")), pro = hex("4a6f686e2047616c74")
        var i = FunkNoise(psk, prologue: pro, e: try .init(rawRepresentation: hex("893e28b9dc6ca8d611ab664754b8ceb7bac5117349a4439a6b0569da977c464a"))), r = FunkNoise(psk, prologue: pro, e: try .init(rawRepresentation: hex("bbdb4cdbd309f1a1f2e1456967fe288cadd6f712d65dc7b7793d5e63da6b375b")))
        let m1 = try i.hello(hex("4c756477696720766f6e204d69736573")); XCTAssertEqual(m1, hex("ca35def5ae56cec33dc2036731ab14896bc4c75dbb07a61f879f8e3afa4c794479b962b8aff8485742ac32f905ba45369e2465fb59e138a93d67a0d1266b6a54"))
        let (m2, p1) = try r.answer(m1, hex("4d757272617920526f746862617264")); XCTAssertEqual(p1, hex("4c756477696720766f6e204d69736573")); XCTAssertEqual(m2, hex("95ebc60d2b1fa672c1f46a8aa265ef51bfe38e7ccb39ec5be34069f144808843d6062704d5a9c422a8e834423f8c1feada7e8d0d910a1a2cd030fb584221e3"))
        XCTAssertEqual(try i.finish(m2), hex("4d757272617920526f746862617264")); XCTAssertEqual(i.h, hex("f4d03dc34495c95729ea6de9e1b59004b59733102488b3e24bc441e0be208eaf")); XCTAssertEqual(r.h, i.h)
        var (o, n) = i.lines(); XCTAssertEqual(try o.seal(hex("462e20412e20486179656b")), hex("e632c3763d7669067383433197a3baddf146e9e70ad4b4e9e59e0f")); XCTAssertEqual(try n.seal(hex("4361726c204d656e676572")), hex("64c6bee32ea91c8474bb4c21d7a700109ad45af77b29764ba5eb1e"))
        XCTAssertEqual(try o.seal(hex("4a65616e2d426170746973746520536179")), hex("e2fa0bed0603b62d3ccac2ecabbf3fe33f3e86514909b323361626266cb2471cc8"))
        let bytes = { (k: SymmetricKey) in k.withUnsafeBytes { Data($0) } }; XCTAssertEqual(bytes(i.sound().0), bytes(r.sound().0)); XCTAssertNotEqual(bytes(i.sound().0), bytes(i.sound().1)); XCTAssertNotEqual(bytes(i.sound().0), bytes(i.lines().0.key))
    }
    func testWrongKeyAndBrokenHandshake() throws {
        let k = SymmetricKey(size: .bits256), n = Funk.random(16); var i = FunkNoise(k, prologue: n); let m = try i.hello(); XCTAssertEqual(m.count, FunkNoise.size)
        for (key, number) in [(SymmetricKey(size: .bits256), n), (k, Funk.random(16))] { var r = FunkNoise(key, prologue: number); XCTAssertThrowsError(try r.answer(m)) }                                    // another pair, or a recording for another day
        for x in [Data(), m.prefix(47), Data(count: 48), Data(count: 32) + m.suffix(16)] { var r = FunkNoise(k, prologue: n); XCTAssertThrowsError(try r.answer(x)) }
        var r = FunkNoise(k, prologue: n); let (a, _) = try r.answer(m); for bit in [0, 200, 300, 383] { var x = a; x[bit / 8] ^= 1 << (bit % 8); var j = i; XCTAssertThrowsError(try j.finish(x)) }
        var (o, _) = i.lines(), s = o; _ = o; let c = try s.seal(Data("x".utf8)); _ = try o.open(c); XCTAssertThrowsError(try o.open(c))                                                                       // the same message twice
    }
    func testDigits() throws {
        let x = FunkMeeting(first: true), y = FunkMeeting(first: false), r = try x.result(y.mine, promise: x.promise), s = try y.result(x.mine, promise: x.promise); XCTAssertEqual(r.code, s.code); XCTAssertEqual(r.code.count, 6); XCTAssertTrue(s.proves(r.yes(true), true)); XCTAssertFalse(s.proves(r.yes(true), false)); XCTAssertFalse(s.proves(Data(count: 32), true))
        let evil = FunkMeeting(first: true); XCTAssertThrowsError(try y.result(evil.mine, promise: x.promise)); XCTAssertThrowsError(try y.result(Data(count: 48), promise: y.promise))                         // another key than the promised one
        let e1 = FunkMeeting(first: false), e2 = FunkMeeting(first: true), l = try x.result(e1.mine, promise: x.promise), m = try y.result(e2.mine, promise: e2.promise); XCTAssertNotEqual(l.code, m.code); XCTAssertFalse(m.proves(l.yes(true), true))         // someone in between: the digits differ
        XCTAssertGreaterThan(Set(try (0..<200).map { _ in let z = FunkMeeting(first: true); return try z.result(y.mine, promise: z.promise).code }).count, 190)
    }
    func testSignsTellNobodyElse() {
        pair(a, b); let n = Funk.random(16), s = a.funk.book.signs(n); XCTAssertEqual(s.count, 96); XCTAssertEqual(b.funk.book.who(n, s)?.name, "Lea"); XCTAssertNil(a.funk.book.who(n, s)); XCTAssertNil(b.funk.book.who(Funk.random(16), s)); XCTAssertNil(FunkBook(memory: true).who(n, s)); XCTAssertNil(b.funk.book.who(n, Data())); XCTAssertNil(b.funk.book.who(Data(), s)); XCTAssertEqual(FunkBook(memory: true).signs(n).count, 96)
        for i in 0..<20 { a.funk.book.add("Kind \(i)", SymmetricKey(size: .bits256), first: true) }; XCTAssertEqual(a.funk.book.all.count, FunkBook.most); a.funk.book.add("papa", SymmetricKey(size: .bits256), first: true); XCTAssertEqual(a.funk.book.all.count, FunkBook.most)                // paired again: the old key is gone
    }
    func testKeychain() {
        let k = FunkBook(); k.add("Test-Funk", SymmetricKey(size: .bits256), first: true); let p = k.named("test-funk")!; XCTAssertNotNil(FunkBook().psk(p)); XCTAssertFalse(String(data: Store.box.data(forKey: "funk")!, encoding: .utf8)!.contains(Secret.get("funk-\(p.id)")!)); k.remove(p); XCTAssertNil(Secret.get("funk-\(p.id)")); XCTAssertNil(FunkBook().psk(p))
    }
    func testWindow() { var w = FunkWindow(); for (n, ok) in [(0, true), (0, false), (3, true), (1, true), (1, false), (100, true), (36, false), (37, true), (37, false), (UInt64.max, true), (100, false), (UInt64.max, false)] as [(UInt64, Bool)] { XCTAssertEqual(w.fresh(n), ok, "\(n)"); if w.fresh(n) { w.mark(n) } } }

    // ---- sound
    func testOpus() throws {
        let c = try XCTUnwrap(FunkCoder()); var out: [Float] = [], size = 0, n = 0; for k in 0..<50 { let t = tone(320, 16000, k * 320, hz: 440), x = Array(UnsafeBufferPointer(start: t.floatChannelData![0], count: 320)); if let d = c.encode(x[...]) { XCTAssertTrue(FunkCoder.fits(d), "\(d.first ?? 0)"); size += d.count; n += 1; out += try XCTUnwrap(c.decode(d)) } }
        XCTAssertGreaterThan(n, 47); XCTAssertEqual(out.count, n * 320, accuracy: 320); let m = Array(out[8000..<12000]), rms = sqrt(m.reduce(0) { $0 + $1 * $1 } / 4000); XCTAssertEqual(rms, 0.283, accuracy: 0.03); let hz = m.withUnsafeBufferPointer { Sound.pitch($0.baseAddress!, 4000, 16000) }; XCTAssertEqual(hz, 440, accuracy: 5); print("LIVE Opus: \(size / n) Byte pro 20 ms, \(hz) Hz")
    }
    func testBrokenSound() throws {
        let c = try XCTUnwrap(FunkCoder()); var g = SystemRandomNumberGenerator(), ok = 0
        for _ in 0..<4000 { var d = Funk.random(Int.random(in: 0...400, using: &g)); if !d.isEmpty, Bool.random(using: &g) { d[0] = [UInt8(1 << 3), 5 << 3, 9 << 3, 13 << 3, 15 << 3, 19 << 3, 31 << 3].randomElement()! }; if let x = c.decode(d) { ok += 1; XCTAssertLessThanOrEqual(x.count, 640); XCTAssertTrue(x.allSatisfy { $0.isFinite && abs($0) <= 1 }) } }
        print("LIVE Zufallspakete, die der Dekoder annahm: \(ok)"); let t = tone(320), x = Array(UnsafeBufferPointer(start: t.floatChannelData![0], count: 320)); var back: [Float]?; for _ in 0..<5 { if let d = c.encode(x[...]) { back = c.decode(d) } }; XCTAssertNotNil(back)
    }
    func testJitter() {
        func p(_ i: Int) -> Data { Data([UInt8(i & 255)]) }; var j = FunkJitter(); XCTAssertEqual(j.take(now: 0), .rest); j.put(0, press: 1, p(0), now: 0); XCTAssertEqual(j.take(now: 0.01), .rest); j.put(2, press: 1, p(2), now: 0.02); j.put(1, press: 1, p(1), now: 0.03)
        for i in 0..<3 { XCTAssertEqual(j.take(now: 0.04), .piece(p(i))) }; j.put(4, press: 1, p(4), now: 0.1); XCTAssertEqual(j.take(now: 0.1), .gap); XCTAssertEqual(j.take(now: 0.1), .piece(p(4))); j.put(3, press: 1, p(3), now: 0.11); XCTAssertEqual(j.late, 1); XCTAssertEqual(j.lost, 1)
        for _ in 0..<3 { XCTAssertEqual(j.take(now: 0.2), .gap) }; XCTAssertEqual(j.take(now: 0.2), .rest); j.put(5, press: 1, p(5), now: 0.3); XCTAssertEqual(j.target, 4); XCTAssertEqual(j.take(now: 0.3), .rest); XCTAssertEqual(j.take(now: 0.4), .piece(p(5)))                          // ran dry: now it waits longer
        j.end(5); XCTAssertEqual(j.take(now: 0.4), .rest); j.put(6, press: 2, p(6), now: 9); j.end(6); XCTAssertEqual(j.target, 4); XCTAssertEqual(j.take(now: 9), .piece(p(6))); XCTAssertEqual(j.take(now: 9), .rest)                      // a short word is played at once
        for i in [Int(UInt32.max), 0, 7, 4_000_000_000] { j.put(i, press: 3, p(i), now: 10) }; for _ in 0..<50 { _ = j.take(now: 11) }; for i in 0..<10_000 { j.put(i * 7, press: UInt8(i & 255), p(i), now: 12) }; XCTAssertLessThanOrEqual(j.count, FunkJitter.most)          // nonsense from a paired egg
        var k = FunkJitter(); for i in 0..<100 { k.put(i, press: 1, p(i), now: 0) }; XCTAssertLessThanOrEqual(k.count, FunkJitter.most); if case .piece = k.take(now: 1) {} else { XCTFail("nichts") }
    }
    func testWords() { for w in [Data(), Data([1, 1]), Data([2, 1]), Data([7, 1]), Data([99]), Data([6, 1]), Data(count: 48)] { XCTAssertNil(FunkLink.Word(w)) }; if case .accept(let p)? = FunkLink.Word(FunkLink.Word.accept(54321).data) { XCTAssertEqual(p, 54321) } else { XCTFail("accept") }; if case .off(let i)? = FunkLink.Word(FunkLink.Word.off(70000).data) { XCTAssertEqual(i, 70000) } else { XCTFail("off") } }

    // ---- pairing through the pages
    private func meetBoth() async { a.open("calls"); (a.top as! Contacts).heard("Papa"); XCTAssertTrue(a.top is FunkStart); tap(a, .a); await wait(0.4); XCTAssertTrue(a.top is FunkPairing); b.open("calls"); b.open(FunkPairing(b, "Lea"), id: "calls"); await until(12, "Zahlen auf beiden") { self.code(self.a) != nil && self.code(self.b) != nil } }
    private func code(_ e: Egg) -> String? { if case .code(let c)? = (e.top as? FunkPairing)?.meet.state { c } else { nil } }
    private func touch(_ e: Egg, _ x: CGFloat, _ y: CGFloat) { _ = e.render(); e.tap(CGPoint(x: x, y: y)) }
    func testPairing() async {
        await meetBoth(); XCTAssertEqual(code(a), code(b)); touch(a, 147, 302); XCTAssertNotNil(code(a)); await wait(1); touch(a, 147, 302); await wait(0.5); XCTAssertTrue(a.funk.book.all.isEmpty); XCTAssertTrue(b.funk.book.all.isEmpty)                            // one yes is not enough
        touch(b, 147, 302); await until(3, "gekoppelt") { self.a.funk.book.all.count == 1 && self.b.funk.book.all.count == 1 }; XCTAssertEqual(a.funk.book.all[0].name, "Papa"); XCTAssertEqual(b.funk.book.all[0].name, "Lea"); XCTAssertNotEqual(a.funk.book.all[0].first, b.funk.book.all[0].first)
        b.home(); tap(a, .a); await wait(0.4); XCTAssertNotNil(ca); await until(10, "ruft nach dem Koppeln an") { self.cb?.talk.state == .incoming }; XCTAssertEqual(cb?.talk.peer.name, "Lea")
    }
    func testWrongCode() async {
        await meetBoth(); await wait(1); touch(a, 147, 302); touch(b, 319, 302); await until(3, "beide abgebrochen") { if case .failed? = (self.a.top as? FunkPairing)?.meet.state, case .failed? = (self.b.top as? FunkPairing)?.meet.state { true } else { false } }; XCTAssertTrue(a.funk.book.all.isEmpty && b.funk.book.all.isEmpty); XCTAssertNil(a.funk.meet)
    }
    func testLeavingThePageEndsPairing() async { await meetBoth(); a.home(); await until(3, "das andere merkt es") { if case .failed? = (self.b.top as? FunkPairing)?.meet.state { true } else { false } }; await wait(0.3); XCTAssertTrue(a.funk.near.isEmpty) }

    // ---- calls
    func testCall() async {
        await talking(); XCTAssertEqual(cb?.talk.peer.name, "Lea"); XCTAssertEqual(a.lamp, C.green); guard let va = ca?.talk.voice, let vb = cb?.talk.voice else { XCTFail("keine Stimme"); return }
        a.keyDown(.a); await wait(0.4); XCTAssertTrue(a.listening); var x: [Float] = [Float](repeating: 0, count: 320)
        for k in 0..<50 { va.speak(tone(960, 48000, k * 960)); vb.pipe.fill(&x, 320); await wait(0.02) }; XCTAssertEqual(cb?.talk.other, .talks)
        b.keyDown(.a); await wait(0.4); XCTAssertFalse(b.listening); b.keyUp(.a)                                                                // the other one speaks: the microphone stays shut
        a.keyUp(.a); await until(2, "hört auf") { self.cb?.talk.other == .quiet }; XCTAssertFalse(a.listening); for _ in 0..<30 { vb.pipe.fill(&x, 320); await wait(0.01) }
        let s = va.count, g = vb.count; XCTAssertGreaterThan(s.sent, 45); XCTAssertEqual(g.got, s.sent); XCTAssertEqual(g.lost, 0); XCTAssertEqual(g.bad, 0); XCTAssertNotNil(vb.pipe.loudAt); XCTAssertNotNil(ca?.talk.rtt)
        b.keyDown(.a); await wait(0.4); XCTAssertTrue(b.listening); for k in 0..<10 { vb.speak(tone(320, 16000, k * 320)); await wait(0.02) }; await until(2, "Gegenrichtung") { self.ca?.talk.other == .talks && va.count.got > 5 }
        tap(a, .c); XCTAssertEqual(ca?.talk.over, .mine); await until(3, "legt beim anderen auf") { self.cb?.talk.over == .theirs }; XCTAssertFalse(b.listening); b.keyUp(.a); tap(b, .a); await wait(0.35); XCTAssertNotNil(cb)                          // hung up while the button was held: letting go does nothing
        await wait(0.5); tap(b, .a); tap(b, .a); await wait(0.45); XCTAssertNil(cb); XCTAssertNil(b.funk.talk)                                                                              // and a double click leaves the page without calling again
    }
    func testMicrophoneStaysShut() async {
        pair(a, b); dial(a, "Papa"); await until(10, "klingelt") { self.cb?.talk.state == .incoming }; a.keyDown(.a); b.keyDown(.a); await wait(0.45); XCTAssertFalse(a.listening); XCTAssertFalse(b.listening); a.keyUp(.a); await wait(0.3); b.keyUp(.a); XCTAssertEqual(cb?.talk.state, .incoming); tap(b, .a)                      // it went down with the page, so it was meant for something else
        await until(3, "angenommen") { self.ca?.talk.open == true }; a.setSlide(true); XCTAssertFalse(a.listening); await wait(0.2); XCTAssertFalse(a.slide); a.keyDown(.a); await wait(0.4); XCTAssertTrue(a.listening); a.lock(); XCTAssertFalse(a.listening); a.keyUp(.a)
        a.top.holdNext(); XCTAssertTrue(a.top is Wheel); a.lay(nil); XCTAssertNotNil(ca?.wire)
    }
    func testDecline() async { pair(a, b); dial(a, "Papa"); await until(10, "klingelt") { self.cb?.talk.state == .incoming }; tap(b, .c); XCTAssertNil(cb); await until(3, "abgelehnt") { self.ca?.talk.over == .declined }; tap(a, .a); XCTAssertNotNil(ca); await wait(0.6); tap(a, .a); await wait(0.1); XCTAssertNil(ca); XCTAssertNil(a.funk.talk) }
    func testCancelAndHome() async { pair(a, b); dial(a, "Papa"); await until(10, "klingelt") { self.cb?.talk.state == .incoming }; a.home(); await until(3, "verpasst") { self.cb?.talk.over == .missed } }
    /// Hanging up into running speech is hanging up, and no broken line.
    func testHangUpWhileSpeaking() async {
        for _ in 0..<2 { a.home(); b.home(); await wait(0.3); await talking(); let va = ca!.talk.voice!; va.talk(true); let feed = Task { for k in 0..<400 { va.speak(self.tone(320, 16000, k * 320)); await self.wait(0.005) } }; await wait(0.5); tap(b, .c); await until(3, "aufgelegt") { self.ca?.talk.over != nil }; XCTAssertEqual(ca?.talk.over, .theirs); await feed.value; XCTAssertEqual(ca?.talk.over, .theirs) }
    }
    /// The test call with its board keeps the microphone as it was: words for a note, no line.
    func testTestCallIsUntouched() async { let c = Call(a, "Mama"); a.open("calls"); a.open(c); c.state = .board; c.spot = CGPoint(x: 100, y: 300); XCTAssertFalse(c.deaf); XCTAssertNil(c.wire); a.keyDown(.a); await until(3, "Mikrofon offen") { self.a.listening }; a.keyUp(.a); XCTAssertFalse(a.listening); XCTAssertNotNil(c.spot); XCTAssertEqual(c.state, .board); XCTAssertNil(a.funk.talk) }
    func testLost() async { await talking(); a.funk.talk!.link!.c.forceCancel(); await until(8, "Verbindung weg") { self.cb?.talk.over == .lost && self.ca?.talk.over == .lost } }
    func testNobodyThere() async { pair(a, b); b.funk.forced = false; dial(a, "Papa"); await until(12, "nicht erreichbar") { self.ca?.talk.over == .away } }
    func testBothCall() async {
        for first in [true, false] { a.home(); b.home(); pair(a, b, firstX: first); await until(10, "sehen sich") { self.a.funk.here(self.a.funk.book.all[0]) && self.b.funk.here(self.b.funk.book.all[0]) }; dial(a, "Papa"); dial(b, "Lea"); await until(8, "ein Gespräch") { self.ca?.talk.open == true && self.cb?.talk.open == true }
            a.keyDown(.a); b.keyDown(.a); await wait(0.5); let va = ca!.talk.voice!, vb = cb!.talk.voice!; for k in 0..<10 { va.speak(tone(320, 16000, k * 320)); vb.speak(tone(320, 16000, k * 320)); await wait(0.02) }; await wait(0.3); XCTAssertNotEqual(a.listening, b.listening); a.keyUp(.a); b.keyUp(.a); tap(a, .c); await wait(0.6) }        // both speak at once: one gives way
    }
    func testSecondCaller() async {
        await talking(); let c = Egg(); c.timeout = 1e6; c.funk = Funk(c, FunkBook(memory: true)); c.funk.forced = true; let k = SymmetricKey(size: .bits256); c.funk.book.add("Papa", k, first: true); b.funk.book.add("Oma", k, first: false); let t = Task { while !Task.isCancelled { c.step(); try? await Task.sleep(for: .milliseconds(25)) } }
        dial(c, "Papa"); await until(12, "besetzt") { (c.top as? FunkCall)?.talk.over == .busy }; XCTAssertEqual(cb?.talk.state, .talk); XCTAssertEqual(ca?.talk.state, .talk); t.cancel(); c.home(); c.funk.stop()
    }
    func testGuardian() async {
        await talking(); var g = Guardian(); g.on = true; g.calls = true; b.guardian = g; await until(3, "Kinderschutz beendet den Anruf") { self.ca?.talk.over == .theirs }; XCTAssertNil(b.funk.talk); await wait(0.3); XCTAssertTrue(b.funk.near.isEmpty); a.home(); dial(a, "Papa"); await until(12, "nicht erreichbar") { self.ca?.talk.over == .away }
        b.guardian = Guardian(); b.net.mode = .off; XCTAssertTrue(b.funk.barred); XCTAssertNotNil(b.funk.call(b.funk.book.all[0]).over); b.net.mode = .lte
    }
    func testSilentAndBusyEgg() async {
        b.silent = true; b.open("tasks"); b.keyDown(.a); await until(3, "Mikrofon offen") { self.b.listening }; pair(a, b); dial(a, "Papa"); await until(10, "ruft") { self.ca?.talk.state == .ringing }; await wait(1); XCTAssertNil(cb); b.keyUp(.a); await until(6, "nach dem Sprechen") { self.cb?.talk.state == .incoming }; XCTAssertNotEqual(ca?.talk.over, .lost)
        b.sleep(); tap(b, .a); await wait(0.6); tap(b, .a); await until(4, "Weg offen") { self.ca?.talk.open == true }; await until(3, "stumm heisst: hört nicht zu") { self.ca?.talk.notThere == true }; b.silent = false; await until(3, "Ton an") { self.ca?.talk.notThere == false }; b.open(MatiBoard(b), id: "mati"); await wait(0.3); XCTAssertEqual(ca?.talk.state, .talk); XCTAssertEqual(b.lamp, C.green); b.keyDown(.a); await until(3, "schreibt am Board") { self.ca?.talk.notThere == true }; b.keyUp(.a); await until(3, "wieder da") { self.ca?.talk.notThere == false }; b.home(); await until(3, "aufgelegt") { self.ca?.talk.over == .theirs }
    }
    /// A microphone that hands over 100 ms at a time, as iOS may do: the other egg waits a little longer, and nothing stutters.
    func testBigChunks() async {
        await talking(); let va = ca!.talk.voice!, vb = cb!.talk.voice!; va.talk(true); let t0 = Date(); let feed = Task { for k in 0..<12 { va.speak(self.tone(4800, 48000, k * 4800)); let w = t0.addingTimeInterval(Double(k + 1) * 0.1).timeIntervalSinceNow; if w > 0 { await self.wait(w) } } }
        let out = Task.detached { () -> Int in var x = [Float](repeating: 0, count: 320), holes = 0, on = false; for i in 0..<70 { let n = vb.pipe.count; if n >= 320 { on = true } else if on, i < 55 { holes += 1 }; x.withUnsafeMutableBufferPointer { vb.pipe.fill($0.baseAddress!, 320) }; let w = t0.addingTimeInterval(Double(i + 1) * 0.02).timeIntervalSinceNow; if w > 0 { try? await Task.sleep(for: .seconds(w)) } }; return holes }
        await feed.value; let holes = await out.value; va.talk(false); await wait(0.2); XCTAssertTrue((7...9).contains(vb.count.wait)); XCTAssertEqual(vb.count.lost, 0); print("LIVE grosse Stücke: \(holes) Lücken, Puffer \(vb.count.wait)"); XCTAssertLessThan(holes, 12)
    }
    /// Lost, broken and repeated packets in the running sound.
    func testBrokenPackets() async {
        await talking(); let va = ca!.talk.voice!, vb = cb!.talk.voice!; var x = [Float](repeating: 0, count: 320); va.drop = 10; va.talk(true); for k in 0..<60 { va.speak(tone(320, 16000, k * 320)); vb.pipe.fill(&x, 320); await wait(0.02) }; va.talk(false); for _ in 0..<30 { vb.pipe.fill(&x, 320); await wait(0.01) }
        let g = vb.count; XCTAssertEqual(g.lost + g.got, va.count.sent, accuracy: 1); XCTAssertEqual(g.lost, va.count.sent / 10, accuracy: 2); va.drop = 0
        var old: Data?; va.garble = { d in let m = Int.random(in: 0..<6); switch m { case 0: return d.prefix(Int.random(in: 1...30)); case 1: var e = d; e[Int.random(in: 0..<e.count)] ^= 64; return e; case 2: return Funk.random(Int.random(in: 1...1400)); case 3: if let o = old { return o }; old = d; return d; default: return d } }; va.talk(true)
        for k in 0..<200 { va.speak(tone(320, 16000, k * 320)); vb.pipe.fill(&x, 320); await wait(0.005) }; va.talk(false); await wait(0.3); XCTAssertGreaterThan(vb.count.bad, 30); XCTAssertEqual(ca?.talk.state, .talk); XCTAssertEqual(cb?.talk.state, .talk); print("LIVE verworfen: \(vb.count.bad), angekommen: \(vb.count.got)")
    }
    /// Someone in the same WiFi who is not paired: gets nothing, and nothing rings.
    func testStrangers() async {
        pair(a, b); await until(10, "sichtbar") { !self.a.funk.near.isEmpty }; let n = a.funk.near.values.first!
        func knock(_ d: Data) async -> Int { let c = NWConnection(to: n.end, using: Funk.way(udp: false)); var got = 0, over = false; c.stateUpdateHandler = { s in if case .ready = s { c.send(content: d, completion: .idempotent) } }; c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { x, _, _, _ in DispatchQueue.main.async { got = x?.count ?? 0; over = true } }; c.start(queue: .main); await until(6, "zugemacht") { over }; c.cancel(); return got }
        var s = FunkNoise(SymmetricKey(size: .bits256), prologue: Data("zitro-funk 1".utf8) + n.number), h = Data(); h = try! s.hello(); let bad = b.funk.strangers
        for d in [Data([1]) + h, Data([2]) + Data(count: 32), Data([9]), Data("GET / HTTP/1.1\r\n\r\n".utf8), Data([1]) + Funk.random(5000)] { let g = await knock(d); XCTAssertEqual(g, 0) }; XCTAssertGreaterThan(b.funk.strangers, bad)
        // the right first message, but taken from a recording: it is answered, and still nothing rings
        var r = FunkNoise(a.funk.book.psk(a.funk.book.all[0])!, prologue: Data("zitro-funk 1".utf8) + n.number); let g = await knock(Data([1]) + (try! r.hello())); XCTAssertEqual(g, 48); await wait(0.5); XCTAssertNil(b.funk.talk); XCTAssertFalse(b.top is FunkCall)
        let c = Egg(); c.funk = Funk(c, FunkBook(memory: true)); c.funk.forced = true; c.funk.book.add("Papa", SymmetricKey(size: .bits256), first: true); c.funk.pulse(); await wait(2); XCTAssertFalse(c.funk.here(c.funk.book.all[0])); c.funk.stop()
    }

    // ---- two simulators on this Mac: TEST_RUNNER_FIRST = the id of the one that calls, TEST_RUNNER_DIR = a folder both can write to, TEST_RUNNER_WAV = something spoken. Neither ever opens a microphone.
    private struct Log: Codable { var starts: [Date] = [], heard: [Date] = [], count = [Int](), rtt: [Double] = [], code = "", end = "" }
    func testLiveTwo() async throws {
        let env = ProcessInfo.processInfo.environment; guard let role = env["FIRST"].map({ $0 == env["SIMULATOR_UDID"] ? "a" : "b" }), let dir = env["DIR"], let wav = env["WAV"] else { throw XCTSkip("braucht zwei Simulatoren") }; let first = role == "a", e = a!, other = first ? "b" : "a"; var log = Log()
        func flag(_ n: String) { FileManager.default.createFile(atPath: "\(dir)/\(role)-\(n)", contents: Data()) }; func has(_ n: String) -> Bool { FileManager.default.fileExists(atPath: "\(dir)/\(other)-\(n)") }
        b.funk.forced = false; let mic = e.sound; XCTAssertFalse(mic.listening); e.open("calls"); e.open(FunkPairing(e, first ? "Papa" : "Lea"), id: "calls"); guard await until(60, "Zahl", { self.code(e) != nil }) else { return }; log.code = code(e)!; await wait(1); touch(e, 147, 302); guard await until(30, "gekoppelt", { !e.funk.book.all.isEmpty }) else { return }; let p = e.funk.book.all[0]; e.home()
        // from here on with the real way out to the loudspeaker, at volume 0; the microphone is never opened, as the spoken file goes in where its sound would
        Egg.testing = false; defer { Egg.testing = true }; e.sound.volume = 0; e.silent = false; e.motor.on = false; e.funk.forced = false
        if first { guard await until(30, "sichtbar", { e.funk.here(p) }) else { return }; let t = Date(); e.open(FunkCall(e, e.funk.call(p)), id: "calls"); guard await until(20, "klingelt", { self.ca?.talk.state == .ringing }) else { return }; print("LIVE Verbindung bis zum Klingeln: \(Int(-t.timeIntervalSinceNow * 1000)) ms") } else { guard await until(60, "Anruf", { e.funk.talk?.state == .incoming }) else { return }; await wait(0.7); e.sound.stopTone(); tap(e, .a) }
        guard await until(10, "Weg offen", { self.ca?.talk.open == true }) else { return }; let c = ca!, v = c.talk.voice!; flag("ready"); await until(20, "anderes bereit") { has("ready") }; let f = try AVAudioFile(forReading: URL(fileURLWithPath: wav)), all = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!; try f.read(into: all); let rate = f.processingFormat.sampleRate, n = Int(rate / 50)
        for k in 0..<8 {
            if (k % 2 == 0) == first {
                await wait(1); v.talk(true); let t0 = Date(); log.starts.append(t0); let all2 = all, len = Int(all.frameLength); let feed = Task.detached { var i = 0; while i * n + n <= len { let b = AVAudioPCMBuffer(pcmFormat: all2.format, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = b.frameCapacity; memcpy(b.floatChannelData![0], all2.floatChannelData![0] + i * n, n * 4); v.speak(b); i += 1; let w = t0.addingTimeInterval(Double(i) / 50).timeIntervalSinceNow; if w > 0 { try? await Task.sleep(for: .seconds(w)) } } }
                _ = await feed.value; v.talk(false); flag("said\(k)"); await until(20, "gehört \(k)") { has("turn\(k)") }
            } else { v.pipe.forget(); await until(60, "gesagt \(k)") { has("said\(k)") }; await wait(1); log.heard.append(v.pipe.loudAt ?? .distantPast); let x = v.count; print("LIVE Runde \(k): gehört, \(x.got) Pakete, \(x.lost) verloren, \(x.late) zu spät, Puffer \(x.wait)"); flag("turn\(k)") }
            if let r = c.talk.rtt { log.rtt.append(r) } }
        let x = v.count; log.count = [x.sent, x.got, x.lost, x.late, x.bad, x.bytes, x.wait]; if first { await wait(1); tap(e, .c) }; await until(10, "aufgelegt") { c.talk.over != nil }; log.end = "\(c.talk.over!)"; XCTAssertFalse(e.sound.taken); XCTAssertFalse(FileManager.default.fileExists(atPath: e.sound.clip.path)); let j = JSONEncoder(); j.dateEncodingStrategy = .secondsSince1970; try j.encode(log).write(to: URL(fileURLWithPath: "\(dir)/\(role).json"))
    }

    // ---- pictures
    func testFunkShots() throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; beat?.cancel(); let e = a!
        func shot(_ n: String, _ x: App) throws { e.home(); e.open(x, id: "calls", look: true); e.dirty = true; try UIImage(cgImage: e.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        e.funk.forced = false; let long = "Grossmutter Annemarie-Elisabeth"; try shot("01-ring", Contacts(e)); try shot("02-start", FunkStart(e, "Papa")); try shot("03-start-lang", FunkStart(e, long)); try shot("04-suchen", FunkPairing(e, "Papa", demo: .seek)); try shot("05-zahl", FunkPairing(e, "Papa", demo: .code("042917"))); try shot("06-warten", FunkPairing(e, "Papa", demo: .wait("042917"))); try shot("07-gekoppelt", FunkPairing(e, long, demo: .done)); try shot("08-verschieden", FunkPairing(e, "Papa", demo: .failed("Verschiedene Zahlen: nicht gekoppelt"))); try shot("09-abbruch", FunkPairing(e, "Papa", demo: .failed("Der Schlüssel liess sich nicht ablegen")))
        try shot("10-sucht", FunkCall.sample(e, .looking)); try shot("11-klingelt", FunkCall.sample(e, .ringing, name: long)); try shot("12-anruf", FunkCall.sample(e, .incoming)); try shot("13-hoert-dich", FunkCall.sample(e, mine: true)); try shot("14-spricht", FunkCall.sample(e)); try shot("15-ruhig", FunkCall.sample(e, heard: false)); e.silent = true; try shot("16-stumm", FunkCall.sample(e)); e.silent = false; let w = FunkCall.sample(e); try shot("17-rad", w); e.lay(Wheel(e, "Mama", w.more(nil).acts)); try UIImage(cgImage: e.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/17-rad.png"))
        for (i, x) in [FunkTalk.End.mine, .theirs, .declined, .busy, .silent, .away, .lost, .missed].enumerated() { try shot("2\(i)-ende", FunkCall.sample(e, .over(x), name: i == 5 ? long : "Mama")) }
        e.funk.book.add("Papa", SymmetricKey(size: .bits256), first: true); e.funk.book.add("Mama", SymmetricKey(size: .bits256), first: true); try shot("30-ring-gekoppelt", Contacts(e)); let c = Contacts(e); e.home(); e.open(c); e.lay(Wheel(e, "Papa", c.more(0).acts)); try UIImage(cgImage: e.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/31-ring-rad.png"))
        let t = Call(e, "Papa"); t.state = .incoming; try shot("32-testanruf", t); let u = Call(e, "Papa"); try shot("33-testanruf-wahl", u); let v = Call(e, "Papa"); v.state = .talk; try shot("34-testanruf-echo", v)
    }
}

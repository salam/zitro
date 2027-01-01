import XCTest
@testable import ZitroEi

@MainActor final class StopwatchTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg() }
    private func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private let zero = Date(timeIntervalSince1970: 1_798_800_000.123)
    private func d(_ s: Double) -> Date { zero.addingTimeInterval(s) }
    private func run(_ laps: [Double], stop: Double? = nil) -> Run { var r = Run(); r.go(zero); for l in laps { XCTAssertTrue(r.lap(d(l))) }; if let stop { r.halt(d(stop)) }; return r }

    // ---- accuracy and laps, with given dates
    func testTimeComesFromDates() {
        var r = run([]); XCTAssertEqual(r.elapsed(d(72.3)), 72.3, accuracy: 1e-5); XCTAssertEqual(Run.tenths(r.elapsed(d(72.3))), 723); XCTAssertEqual(Run.tenths(r.elapsed(d(72.29))), 722)
        for i in 1...2000 { XCTAssertEqual(Run.tenths(r.elapsed(d(Double(i) / 10))), i) }                                        // no tenth gets lost in the dates
        r.halt(d(10.5)); XCTAssertEqual(r.elapsed(d(9999)), 10.5, accuracy: 1e-5); r.go(d(100)); XCTAssertEqual(r.elapsed(d(101.25)), 11.75, accuracy: 1e-5)            // a break does not count
        r.go(d(200)); r.halt(d(102)); XCTAssertEqual(r.sum, 12.5, accuracy: 1e-5)                                                       // starting twice changes nothing
        XCTAssertEqual(run([], stop: 86_400 * 3).sum, 259_200, accuracy: 1e-5)
    }
    func testLapsAddUp() {
        let r = run([31.58, 63.59, 92.07], stop: 121.99), l = r.rows(d(500)); XCTAssertEqual(l.map(\.time), [315, 320, 285, 299]); XCTAssertEqual(l.map(\.total), [315, 635, 920, 1219]); XCTAssertEqual(l.reduce(0) { $0 + $1.time }, l.last!.total)
        XCTAssertEqual(l.map(\.n), [1, 2, 3, 4]); XCTAssertEqual(r.best(zero)!.fast.n, 3); XCTAssertEqual(r.best(zero)!.slow.n, 2)
        let s = run([30, 60], stop: 60.9).rows(zero); XCTAssertEqual(s.map(\.n), [1, 2, nil]); XCTAssertNil(run([30, 60], stop: 60.9).best(zero))                 // lap and then stop at the finish: no third lap
        var o = run([30, 62]); XCTAssertTrue(o.rows(d(63)).last!.open); XCTAssertEqual(o.best(d(63))!.fast.n, 1); XCTAssertEqual(o.done(d(63)).count, 2)                                    // the running lap is not compared
        XCTAssertFalse(o.lap(d(62.01))); XCTAssertFalse(o.lap(d(10))); o.halt(d(61)); XCTAssertEqual(o.sum, 62, accuracy: 1e-5); XCTAssertFalse(o.lap(d(70))); XCTAssertTrue(run([]).rows(d(5)).isEmpty); XCTAssertNil(run([30]).best(d(31)))
    }
    func testSurvives() {
        egg.open("stopwatch"); let a = egg.top as! Stopwatch; a.press(at: Date().addingTimeInterval(-100)); a.w.lap(Date().addingTimeInterval(-40)); a.w.voice.every = 30; egg.sleep(); egg.wake(); egg.home(); XCTAssertTrue(egg.watch.running)
        let other = Egg(); XCTAssertEqual(other.watch.run.elapsed(Date()), 100, accuracy: 0.5); XCTAssertEqual(other.watch.run.laps.count, 1); XCTAssertEqual(other.watch.voice.every, 30)
        other.open("stopwatch"); XCTAssertTrue(other.top.awake); (other.top as! Stopwatch).press(); let t = other.watch.run.sum; XCTAssertEqual(Egg().watch.run.sum, t); XCTAssertFalse(Egg().watch.running)
        XCTAssertEqual(try JSONDecoder().decode(Run.self, from: JSONEncoder().encode(run([1.1], stop: 2.2))), run([1.1], stop: 2.2))
    }

    // ---- buttons
    /// The moment a button goes down counts, not when it is let go, and a firm click does not become a question.
    func testButtons() async {
        egg.open("stopwatch"); let w = egg.watch; func click(_ k: Key, _ s: Double) async -> Date { let t = Date(); egg.keyDown(k); await wait(s); egg.keyUp(k); return t }
        let a = await click(.a, 0.15); XCTAssertTrue(w.running); XCTAssertEqual(w.run.start!.timeIntervalSince(a), 0, accuracy: 0.02); await wait(0.3)
        let b = await click(.b, 0.2); XCTAssertEqual(w.run.laps[0], b.timeIntervalSince(a), accuracy: 0.03); await wait(0.1)
        let c = await click(.a, 0.3); XCTAssertFalse(w.running); XCTAssertFalse(egg.listening); XCTAssertFalse(egg.thinking); XCTAssertEqual(w.run.sum, c.timeIntervalSince(a), accuracy: 0.03)
        _ = await click(.b, 0.05); XCTAssertTrue(w.run.empty); w.bring(); XCTAssertEqual(w.run.laps.count, 1); _ = await click(.a, 0.05); _ = await click(.c, 0.05); XCTAssertTrue(egg.top is Home); XCTAssertTrue(w.running)
        egg.open("stopwatch"); egg.keyDown(.a); await wait(0.6); XCTAssertTrue(egg.listening); egg.keyUp(.a); let t = Date(); while egg.thinking, -t.timeIntervalSinceNow < 3 { await wait(0.05) }; XCTAssertTrue(w.running)       // holding still means speaking
    }
    func testPages() {
        egg.open("stopwatch"); let a = egg.top as! Stopwatch; XCTAssertTrue(a.rush); a.swipe(-1, 0); XCTAssertEqual(a.page, 1); XCTAssertFalse(a.rush); a.swipe(-1, 0); a.next(); XCTAssertEqual(egg.watch.voice.every, 10); a.swipe(-1, 0); XCTAssertEqual(a.page, 2)
        XCTAssertTrue(a.back()); XCTAssertEqual(a.page, 0); XCTAssertFalse(a.back()); a.press(at: Date().addingTimeInterval(-90)); for i in 1...9 { egg.watch.lap(Date().addingTimeInterval(Double(i) * 9 - 90)) }; a.swipe(-1, 0); for _ in 0..<5 { a.swipe(0, -1); _ = egg.render() }
        egg.watch.stop(Date()); a.next(); XCTAssertFalse(egg.watch.run.empty)            // on this page the right button turns over, it does not delete
        XCTAssertLessThanOrEqual(a.more(nil).acts.count, 6)
    }

    // ---- words
    func testWords() {
        func o(_ t: String, _ on: Bool = true) -> Order? { Order.read(t, running: on) }
        for t in ["Start", "Los", "Starten", "Stoppuhr starten", "Starte die Stoppuhr", "weiter", "Stopp Uhr starten"] { XCTAssertEqual(o(t, false), .start, t) }
        for t in ["Stopp", "Stop", "Stoppen", "Halt", "Stoppuhr stoppen", "Stopp die Zeit", "Halte die Stoppuhr an", "Zeit anhalten", "Pause"] { XCTAssertEqual(o(t), .stop, t) }
        XCTAssertEqual(o("Stopp die Zeit", false), .start); XCTAssertEqual(o("Stoppuhr stoppen", false), .stop); XCTAssertEqual(o("Halte die Zeit an", false), .stop)
        for t in ["Runde", "Neue Runde", "Zwischenzeit"] { XCTAssertEqual(o(t), .lap, t) }; for t in ["Zurücksetzen", "Stoppuhr zurücksetzen", "auf null", "Setz die Stoppuhr auf null", "Reset"] { XCTAssertEqual(o(t), .reset, t) }
        for t in ["Zeit?", "Zeit", "Wie lange schon?", "Wie lange läuft die Uhr?", "Wie lange läuft sie schon?", "Wie lange läuft das?", "Sag mir die Zeit", "Wie viel Zeit ist vergangen?"] { XCTAssertEqual(o(t), .time, t) }
        XCTAssertEqual(o("In 3 Sekunden starten"), .count(3)); XCTAssertEqual(o("In drei Sekunden starten"), .count(3)); XCTAssertEqual(o("Starte in 10 Sekunden"), .count(10)); XCTAssertEqual(o("Starte in fünf"), .count(5)); XCTAssertEqual(o("in 5 Sekunden"), .count(5)); XCTAssertEqual(o("Countdown"), .count(3)); XCTAssertEqual(o("Stoppuhr in 1 Minute starten"), .count(60))
        XCTAssertEqual(o("Ansage jede Minute"), .every(60)); XCTAssertEqual(o("Sag die Zeit alle 30 Sekunden"), .every(30)); XCTAssertEqual(o("alle zehn Sekunden"), .every(10)); XCTAssertEqual(o("alle 5 Minuten ansagen"), .every(300)); XCTAssertEqual(o("Ansagen aus"), .every(0)); XCTAssertEqual(o("keine Ansagen"), .every(0))
        XCTAssertEqual(o("Ticken an"), .tick(true)); XCTAssertEqual(o("Ticken aus"), .tick(false)); XCTAssertEqual(o("nicht ticken"), .tick(false)); XCTAssertEqual(o("neu starten"), .again); XCTAssertEqual(o("Zeig die Runden"), .laps)
        XCTAssertEqual(o("Welche Runde war die schnellste?"), .fast); XCTAssertEqual(o("Und die langsamste?"), .slow); XCTAssertEqual(o("Wie viele Runden?"), .number); XCTAssertEqual(o("Wie war die letzte Runde?"), .last); XCTAssertEqual(o("Was ist der Durchschnitt pro Runde?"), .mean)
        for t in ["Stell den Timer auf 5 Minuten", "Timer 5 Minuten", "Starte die Musik", "Stopp die Musik", "Weck mich um 7 Uhr", "Im Grunde genommen", "Wie lange dauert ein Marathon?", "Wie lange läuft das Konzert?", "Wie viele Runden muss ich noch laufen?", "Was ist eine Stoppuhr?", "Wie spät ist es?", "Wer ist die schnellste Frau der Welt?", "Wie wird das Wetter?", "", "Spiel die letzte Folge"] { XCTAssertNil(o(t), t); XCTAssertNil(o(t, false), t) }
    }
    /// Only what can mean nothing else opens the stopwatch from another program.
    func testTakes() {
        for t in ["Stoppuhr starten", "Stopp die Zeit", "Starte die Stoppuhr in 10 Sekunden", "Stoppuhr zurücksetzen"] { XCTAssertTrue(Stopwatch.takes(t), t) }
        let never = ["Stell den Timer auf 5 Minuten", "Stopp", "Stop", "Stopp die Musik", "Start", "Weiter", "Pause", "Zeit?", "alle 10 Sekunden", "Halt", "Wie lange läuft das Konzert?"]; for t in never + ["Runde", "Wie lange schon?", "Welche Runde war die schnellste?"] { XCTAssertFalse(Stopwatch.takes(t), t) }
        egg.watch.start(Date().addingTimeInterval(-60)); for t in never + ["Welche Runde war die schnellste?"] { XCTAssertFalse(Stopwatch.takes(t), t) }; for t in ["Runde", "Wie lange schon?"] { XCTAssertTrue(Stopwatch.takes(t), t) }
        egg.command("Runde"); XCTAssertTrue(egg.top is Stopwatch); XCTAssertEqual(egg.watch.run.laps.count, 1); XCTAssertTrue(Stopwatch.takes("Welche Runde war die schnellste?"))
        egg.home(); egg.command("Stell den Timer auf 5 Minuten"); XCTAssertTrue(egg.top is TimerApp); XCTAssertTrue(egg.watch.running); egg.command("Stopp die Zeit"); XCTAssertFalse(egg.watch.running)
        egg.home(); egg.command("Was ist eine Stoppuhr?"); egg.command("Zeig mir bitte einmal die Stoppuhr")                                      // no going round in circles
    }
    func testAnswers() {
        egg.open("stopwatch"); let a = egg.top as! Stopwatch, w = egg.watch; w.still = zero; a.heard("Welche Runde war die schnellste?"); XCTAssertEqual(egg.sound.last, "Noch keine Runde."); a.heard("Zeit?"); XCTAssertEqual(egg.sound.last, "Die Stoppuhr steht auf null.")
        w.run = run([31.58, 63.59, 92.07]); w.still = d(102.5); a.heard("Welche Runde war die schnellste?"); XCTAssertEqual(egg.sound.last, "Runde drei war die schnellste, mit achtundzwanzig Komma fünf Sekunden."); XCTAssertEqual(a.page, 1); XCTAssertTrue(egg.top === a)
        a.heard("Zeit?"); XCTAssertEqual(egg.sound.last, "eine Minute zweiundvierzig Komma fünf."); a.heard("Durchschnitt pro Runde"); XCTAssertEqual(egg.sound.last, "Im Schnitt dreissig Komma sieben Sekunden pro Runde.")
        XCTAssertEqual(a.gist, "Die Stoppuhr läuft seit einer Minute und zweiundvierzig Sekunden, drei Runden, die schnellste war Runde drei mit achtundzwanzig Komma fünf Sekunden."); XCTAssertTrue(a.knows!.contains("Runde 2: 0:32,0, total 1:03,5.")); XCTAssertTrue(a.knows!.contains("Laufende Runde 4: 0:10,5"))
        w.run = run([31.58, 63.59], stop: 72.3); XCTAssertEqual(a.gist, "Die Stoppuhr zeigt eine Minute zwölf Komma drei, zwei Runden, die schnellste war Runde eins mit einunddreissig Komma fünf Sekunden.")
    }
    func testSpokenNumbers() {
        for (t, s) in [(723, "eine Minute zwölf Komma drei"), (10, "eins Komma null Sekunden"), (4, "null Komma vier Sekunden"), (1215, "zwei Minuten eins Komma fünf"), (36123, "eine Stunde zwölf Komma drei Sekunden"), (76623, "zwei Stunden sieben Minuten zweiundvierzig Komma drei"), (217, "einundzwanzig Komma sieben Sekunden")] { XCTAssertEqual(Said.time(t), s) }
        for (t, s) in [(600, "eine Minute"), (900, "eine Minute dreissig"), (300, "dreissig Sekunden"), (10, "eine Sekunde"), (36000, "eine Stunde"), (37200, "eine Stunde zwei Minuten")] { XCTAssertEqual(Said.time(t, whole: true), s) }
        XCTAssertEqual(Said.since(610), "einer Minute und einer Sekunde"); XCTAssertEqual(Said.since(36050), "einer Stunde und fünf Sekunden"); XCTAssertEqual(Said.show(723), "1:12,3"); XCTAssertEqual(Said.show(36123), "1:00:12,3")
        XCTAssertEqual(Said.lap(run([31.5, 62.4], stop: 62.4).rows(zero)), "Runde zwei: dreissig Komma neun Sekunden, null Komma sechs Sekunden schneller."); XCTAssertEqual(Said.lap(run([30, 60], stop: 60).rows(zero)), "Runde zwei: dreissig Komma null Sekunden, gleich schnell.")
    }

    // ---- sound
    func testAnnouncements() {
        let w = egg.watch; w.voice.every = 60; w.run = run([]); func at(_ s: Double) -> String { egg.sound.say("-"); w.pulse(d(s)); return egg.sound.last }
        XCTAssertEqual(at(0.1), "-"); XCTAssertEqual(at(58), "-"); XCTAssertEqual(at(59.2), "eine Minute."); XCTAssertEqual(at(59.5), "-"); XCTAssertEqual(at(60.1), "-"); XCTAssertEqual(at(125), "-", "zu spät ist vorbei"); XCTAssertEqual(at(180.2), "drei Minuten.")       // prepared before its moment, once, never late
        egg.silent = true; XCTAssertEqual(at(239.5), "-"); egg.silent = false; w.voice.every = 0; XCTAssertEqual(at(299.5), "-")
        w.voice.every = 30; egg.sleep(); XCTAssertEqual(at(329.5), "fünf Minuten dreissig."); egg.wake(); egg.open("tasks"); XCTAssertEqual(at(359.5), "sechs Minuten.")          // dark, and in another program
        egg.sound.say("-"); egg.silent = true; w.lap(d(370)); w.stop(d(380)); XCTAssertEqual(egg.sound.last, "-"); egg.silent = false
    }
    func testCountdown() {
        egg.open("stopwatch"); let a = egg.top as! Stopwatch, w = egg.watch; a.heard("In 3 Sekunden starten"); let s = w.run.start!; XCTAssertEqual(s.timeIntervalSinceNow, 3.4, accuracy: 0.1); XCTAssertEqual(egg.sound.cue.map(\.0), [-3, -2, -1, 0]); XCTAssertEqual(w.run.elapsed(Date()), 0)
        XCTAssertFalse(w.run.lap(Date())); XCTAssertEqual(w.run.elapsed(s.addingTimeInterval(1.5)), 1.5, accuracy: 1e-5); a.press(); XCTAssertTrue(w.run.empty); a.heard("Starte in 20 Minuten"); XCTAssertTrue(w.run.empty)
        a.heard("Starte in 10 Sekunden"); XCTAssertEqual(egg.sound.last, "Start in zehn Sekunden."); let z = w.run.start!; egg.sound.pips([], zero: z); w.pulse(z.addingTimeInterval(-1.5)); XCTAssertEqual(egg.sound.cue.map(\.0), [-1, 0])
    }
    func testFirstSound() {
        XCTAssertEqual(Stopwatch.word(d(-1), d(-2), zero), d(-1)); XCTAssertEqual(Stopwatch.word(nil, d(-2), zero), d(-2)); XCTAssertEqual(Stopwatch.word(d(-200), d(-210), zero), zero, "Schieber: uralt zählt nicht"); XCTAssertEqual(Stopwatch.word(d(5), d(-2), zero), d(-2)); XCTAssertEqual(Stopwatch.word(nil, nil, zero), zero)
        let hush = [Float](repeating: 0.002, count: 12), word: [Float] = [0.03, 0.06, 0.05, 0.02]; XCTAssertEqual(Sound.onset(hush + word + hush), 12); var c = hush; c[2] = 0.05; XCTAssertEqual(Sound.onset(c + word), 12); XCTAssertNil(Sound.onset(hush)); XCTAssertNil(Sound.onset([])) }

    /// Real loudspeaker, real clock: how far ticks and the start tone are from the measured time. No network here.
    func testLiveSoundIsOnTime() async throws {
        Egg.testing = false; defer { Egg.testing = true }; egg = Egg(); egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.sound.volume = 0.05; egg.open("stopwatch"); let w = egg.watch; w.voice = Voice(every: 10, laps: true, tick: true)
        func go(_ s: Double) async { let t = Date(); while -t.timeIntervalSinceNow < s { egg.step(); await wait(0.03) } }
        w.count(3); let s = w.run.start!; await go(2); guard let p = egg.sound.pacedFor else { throw XCTSkip("kein Ton in diesem Simulator") }; let late = AVAudioLatency.out; print("LIVE erster Ton bei \(egg.sound.lead) s"); XCTAssertEqual(egg.sound.lead, -3)
        let a = p - (Date().timeIntervalSince(s) + late); print("LIVE Starttöne daneben: \(Int(a * 1000)) ms, Ausgabe \(Int(late * 1000)) ms"); XCTAssertEqual(a, 0, accuracy: 0.03)
        await go(4); let t = try XCTUnwrap(egg.sound.tickedFor), e = w.run.elapsed(Date()) + late, off = (t - e) - (t - e).rounded(); print("LIVE Ticken daneben: \(Int(off * 1000)) ms"); XCTAssertEqual(off, 0, accuracy: 0.03)
        let before = w.run.start; w.lap(Date()); await go(6); XCTAssertEqual(w.run.start, before); print("LIVE gesagt: \(egg.sound.last)"); XCTAssertEqual(egg.sound.last, "zehn Sekunden."); w.stop(Date()); XCTAssertFalse(egg.sound.ticking); await go(0.5)
        egg.sound.stopTalk(); egg.sound.blip(); await wait(0.6); print("LIVE nach einem Piep: loud \(egg.sound.loud)"); egg.sound.hush()
    }

    func testPictureIsFast() {
        egg.open("stopwatch"); egg.watch.run = Run(start: Date().addingTimeInterval(-72), laps: [31.5]); _ = egg.render(); let t = Date(); for _ in 0..<60 { _ = egg.render() }; let ms = -t.timeIntervalSinceNow / 60 * 1000; print("LIVE ein Bild: \(String(format: "%.1f", ms)) ms"); XCTAssertLessThan(ms, 33) }

    // ---- pictures: TEST_RUNNER_SHOTS = folder on the Mac
    func testShots() throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; egg.timeout = 1e6; defer { egg.timeout = 30 }
        func shot(_ n: String) throws { try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        egg.open("stopwatch"); let a = egg.top as! Stopwatch, w = egg.watch; w.still = d(0); try shot("s01-null"); print("LIVE Emoji-Schrift: \(UIFont(name: "AppleColorEmoji", size: 20)?.fontName ?? "fehlt")")
        w.run = run([31.58, 63.59]); w.still = d(72.3); try shot("s02-laeuft"); w.still = d(90.9); try shot("s03-hand-unten"); a.swipe(-1, 0); try shot("s04-runden")
        w.run = run([31.58, 63.59, 92.07, 124.4, 155, 190.2, 222.1, 3724.6, 3760], stop: 4010.3); try shot("s05-viele"); a.swipe(0, -1); try shot("s06-viele-2"); a.swipe(0, -1); try shot("s07-viele-3"); _ = a.back(); try shot("s08-ueber-1-h")
        w.run = run([30, 60], stop: 60.9); a.swipe(-1, 0); try shot("s09-rest"); w.run = Run(); try shot("s10-keine"); w.run = run([31.5]); w.still = d(40); try shot("s11-eine"); w.run = run([36000.5, 72001.9], stop: 108_003.3); try shot("s12-lang")
        w.run = Run(); a.swipe(-1, 0); w.voice = Voice(every: 60, laps: true, tick: false); try shot("s13-ansagen"); egg.silent = true; try shot("s14-stumm"); egg.silent = false; _ = a.back()
        w.run = Run(start: d(42.3)); w.still = d(40); try shot("s15-countdown"); w.run = run([31.58, 63.59]); w.still = d(72.3); egg.worn = true; try shot("s16-am-hals"); egg.worn = false
        egg.lay(Wheel(egg, a.more(nil).title, a.more(nil).acts)); try shot("s17-rad"); egg.lay(nil); w.run = Run(); egg.lay(Wheel(egg, a.more(nil).title, a.more(nil).acts)); try shot("s18-rad-null"); egg.lay(nil)
        egg.home(); egg.open(Stopwatch.sample(egg)); try shot("s19-beispiel")
    }
}
import AVFoundation
enum AVAudioLatency { static var out: Double { AVAudioSession.sharedInstance().outputLatency } }

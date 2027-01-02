import AVFoundation
import Speech
import XCTest
@testable import ZitroEi

@MainActor final class VoiceTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .lte }
    override func tearDown() async throws { egg.sound.stopTalk(); Egg.testing = true }
    private func until(_ s: Double, _ ok: () -> Bool) async -> Bool { let t = Date(); while -t.timeIntervalSinceNow < s { if ok() { return true }; try? await Task.sleep(for: .milliseconds(30)) }; return ok() }
    /// From the real source, once: later runs find the files. Skipped without a network.
    private func sano() async throws { egg.net.mode = .wifi; egg.net.wifiKB = 20_000; egg.card.pace = .fast; do { try await egg.sano.load() } catch let e as URLError { throw XCTSkip("Sano nicht geladen: \(e.localizedDescription)") }; XCTAssertTrue(egg.sano.ready) }
    private func secs(_ b: AVAudioPCMBuffer) -> Double { Double(b.frameLength) / b.format.sampleRate }
    private func loud(_ b: AVAudioPCMBuffer) -> Float { let p = b.floatChannelData![0], l = (0..<Int(b.frameLength)).map { p[$0] * p[$0] }, k = l.max()! * 0.001, a = l.filter { $0 > k }; return sqrt(a.reduce(0, +) / Float(max(1, a.count))) }
    private let said = ["de": Voices.trial, "en": "Hello, the next train to London leaves at half past two.", "fr": "Bonjour, le prochain train pour Genève part à deux heures et demie.", "it": "Buongiorno, il prossimo treno per Lugano parte alle due e mezza."]

    func testBothOnTheDevice() async throws {
        try await sano()
        let out = ProcessInfo.processInfo.environment["SHOTS"]
        for v in [VoiceKind.pico, .sano] {
            for (l, t) in said.sorted(by: { $0.key < $1.key }) {
                let a = Date(), b = try await Voices.make(t, l, v, egg.net), took = -a.timeIntervalSinceNow; print("LIVE \(v.rawValue) \(l) \(secs(b)) s in \(took) s, loud \(loud(b))")
                XCTAssertGreaterThan(secs(b), 2, "\(v) \(l)"); XCTAssertLessThan(secs(b), 9, "\(v) \(l)"); XCTAssertEqual(loud(b), 0.16, accuracy: 0.09, "\(v) \(l)")
                if let out { let f = try AVAudioFile(forWriting: URL(fileURLWithPath: "\(out)/\(v.rawValue)-\(l).wav"), settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: b.format.sampleRate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16]); try f.write(from: b) }
            } }
    }
    /// Long, strange and empty texts.
    func testOddTexts() async throws {
        try await sano()
        for v in [VoiceKind.pico, .sano] { for t in ["<speed level='20'>Hallo</speed> & <b>", "🍋 Zitro 🎉 wow", "CHF 12.50, 3 % & 24.12.2026 um 14:15 Uhr, max@example.ch", String(repeating: "Und dann fuhr der Zug weiter, ", count: 10), "ÄÖÜ äöü éàè ñ ł 漢字 hallo"] { let b = try await Voices.make(t, "de", v, egg.net); XCTAssertGreaterThan(secs(b), 0.3, "\(v) \(t)") } }
        do { _ = try await Voices.make("漢字", "de", .pico, egg.net) } catch {}; let b = try await Voices.make("Hallo", "de", .pico, egg.net); XCTAssertGreaterThan(secs(b), 0.2)                        // goes on after a fault
    }
    func testSwissSpelling() {
        func p(_ s: String) -> String { Voices.plain(s, "de") }
        XCTAssertEqual(p("Die Bahnhofstrasse ist gross und heiss."), "Die Bahnhofstraße ist groß und heiß."); XCTAssertEqual(p("Draussen, ausserhalb, zu Fuss, dreissig Grüsse, Spass"), "Draußen, außerhalb, zu Fuß, dreißig Grüße, Spaß")
        XCTAssertEqual(p("Schliess das Schloss, süsse Massnahme, gemäss Massstab, er liess los"), "Schließ das Schloß, süße Maßnahme, gemäß Maßstab, er ließ los".replacingOccurrences(of: "Schloß", with: "Schloss"))
        for s in ["Aussteigen, Wasser, Hauspass, Flussufer, Masse, Messe, Kasse, dass, muss, Aussendung, besser, Adresse, Tasse, Klasse, Fluss, Genossen, Interesse, Russland, Schlüssel, Prozess"] { XCTAssertEqual(p(s), s) }
        XCTAssertEqual(Voices.plain("Strasse", "en"), "Strasse"); XCTAssertFalse(p("a<b>c🍋").contains { "<>🍋".contains($0) })
    }
    func testPieces() {
        let t = "Erster Satz. Zweiter Satz! " + String(repeating: "lang ", count: 150) + "Ende. …", l = Voices.pieces(t); XCTAssertEqual(l[0].text, "Erster Satz. "); XCTAssertEqual(l[1].at, 13); XCTAssertTrue(l.allSatisfy { ($0.text as NSString).length <= 300 })
        for p in l { XCTAssertEqual((t as NSString).substring(with: NSRange(location: p.at, length: (p.text as NSString).length)), p.text) }; XCTAssertEqual(l.map(\.text).joined().trimmingCharacters(in: .whitespaces).prefix(700), t.prefix(700)); XCTAssertTrue(Voices.pieces("… 🍋 –").isEmpty)
        XCTAssertEqual(Voices.pieces("Eins. Zwei. Drei.", together: 240).count, 1); let one = Voices.pieces(String(repeating: "ä", count: 900)); XCTAssertEqual(one.map { $0.text.count }, [300, 300, 300])
        let w = Voices.words((10, "Hallo, liebe Welt."), from: 2, secs: 3); XCTAssertEqual(w.map(\.range), [NSRange(location: 10, length: 5), NSRange(location: 17, length: 5), NSRange(location: 23, length: 4)]); XCTAssertEqual(w[0].at, 2); XCTAssertTrue(w[1].at < w[2].at && w[2].at < 5)
    }
    func testChoice() {
        XCTAssertEqual(VoiceKind.choice, .phone); XCTAssertEqual(egg.voice, .phone); VoiceKind.choice = .pico; XCTAssertEqual(Egg().voice, .pico); XCTAssertFalse(VoiceKind.pico.speaks("rm")); XCTAssertTrue(VoiceKind.sano.speaks("en-US"))
    }
    /// Fetched in the background, checked, kept on the card, and gone on with after a break.
    func testFetch() async throws {
        let real = Vault.folder; Vault.folder = "test-sano"; defer { try? FileManager.default.removeItem(at: Vault.dir); Vault.folder = real }; try? FileManager.default.removeItem(at: Vault.dir)
        XCTAssertEqual(SanoFiles.all.count, 29); XCTAssertEqual(Double(SanoFiles.bytes), 12.9e6, accuracy: 1e6); XCTAssertTrue(SanoFiles.all.allSatisfy { !$0.path.contains("..") && !$0.path.hasPrefix("/") && $0.sum.count == 64 }); XCTAssertFalse(SanoFiles.complete)
        egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 50_000; VoiceKind.choice = .sano; XCTAssertEqual(egg.voice, .phone, "not there yet"); XCTAssertEqual(VoiceKind.choice, .sano)
        let good = SanoFiles.all[0], f = egg.sano; var asked: [String] = []
        f.fetch = { asked.append($0); return Data(repeating: 65, count: good.size) }; do { try await f.load(); XCTFail() } catch { XCTAssertEqual(error as? VoiceError, .wrong) }; XCTAssertEqual(asked, [good.path]); XCTAssertFalse(good.here)
        egg.net.mode = .off; do { try await f.load(); XCTFail() } catch { XCTAssertNotNil(error as? EggError) }; egg.net.mode = .wifi; egg.card.inside = false; do { try await f.load(); XCTFail() } catch { XCTAssertEqual(error as? CardError, .out) }; XCTAssertEqual(asked.count, 1); egg.card.inside = true
        f.fetch = { _ in throw EggError.server(503) }; f.begin(); f.begin(); let w = await until(3) { if case .waiting(let t) = f.state { return !t.isEmpty }; return false }; XCTAssertTrue(w); XCTAssertFalse(f.ready)
    }
    func testKeptOnTheCard() async throws {
        try await sano(); VoiceKind.choice = .sano; XCTAssertEqual(egg.voice, .sano); XCTAssertGreaterThan(egg.card.used, 12e6); egg.card.inside = false; XCTAssertEqual(egg.voice, .phone); egg.card.inside = true; XCTAssertEqual(Egg().voice, .sano)
        let n = egg.net.total; egg.sano.fetch = { _ in XCTFail("fetched again"); throw EggError.offline }; try await egg.sano.load(); egg.sano.begin(); XCTAssertEqual(egg.net.total, n)
    }
    /// A service hears only what is nobody's secret.
    func testPrivate() {
        VoiceKind.choice = .remote; XCTAssertEqual(egg.voice, .pico, "Home")
        for id in ["weather", "tour", "events"] { egg.home(); egg.open(id); XCTAssertEqual(egg.voice, .remote, id) }
        for id in ["mail", "chat", "auth", "pay", "calendar", "tasks", "talks", "mati", "mcp", "memo", "food", "bank", "where", "card", "reminder", "ticket", "directions", "calls"] { egg.home(); egg.open(id); if egg.stack.count > 1 { XCTAssertEqual(egg.voice, .pico, id) } else { XCTFail("kein Programm \(id)") } }
        egg.home(); egg.open(Mail(egg)); egg.open(Answer(egg, "Was steht da?", answer: "Geheim")); XCTAssertEqual(egg.voice, .pico); egg.home(); egg.open(Answer(egg, "Wie hoch ist der Säntis?", answer: "2502 Meter.")); XCTAssertEqual(egg.voice, .remote)
        // what was asked before, or what stands on the start picture, can come back in an answer
        func asks(_ a: Answer) -> VoiceKind { egg.home(); egg.open(a); return egg.voice }
        egg.remember("Was schreibt Anna?", "Sie kommt um acht.", open: false); XCTAssertEqual(asks(Answer(egg, "Und wann?", answer: "Um acht.")), .pico); egg.resume([])
        egg.remember("Wie hoch ist der Säntis?", "2502 Meter.", open: true); XCTAssertEqual(asks(Answer(egg, "Und der Tödi?", answer: "3612 Meter.")), .remote); egg.remember("Mein Arzt?", "Morgen.", open: false); XCTAssertEqual(asks(Answer(egg, "Und dann?", answer: "Zug.")), .pico); egg.resume([])
        XCTAssertEqual(asks(Answer(egg, "Erklär mir das kurz.", about: "Auf dem Bildschirm steht: 14:00 Arzt", answer: "Ein Arzttermin.")), .pico); let pic = Answer(egg, "Was ist das?", answer: "Ein Haus."); pic.pics = [UIImage()]; XCTAssertEqual(asks(pic), .pico)
        egg.home(); egg.open("weather"); egg.open(Answer(egg, "Brauche ich einen Schirm?", about: "Regen", answer: "Ja.")); XCTAssertEqual(egg.voice, .remote); egg.home(); egg.open("mati"); egg.open(Answer(egg, "Was steht da?", about: "Board", answer: "Geheim")); XCTAssertEqual(egg.voice, .pico)
        let r = Reader(egg); r.demo = true; egg.home(); egg.open(r); XCTAssertEqual(egg.voice, .remote); let old = Reader.books; defer { Reader.books = old }; Reader.books = [Book(title: "Eigenes", by: "", file: "x.txt")]; r.file = "x.txt"; XCTAssertEqual(egg.voice, .pico)
    }
    func testRequests() throws {
        let az = Secret.get("azKey"), ai = Secret.get("aiKey"), url = Store.get("aiURL", ""); defer { Secret.set("azKey", az); Secret.set("aiKey", ai); _ = url }
        Secret.set("azKey", nil); Secret.set("aiKey", nil); XCTAssertThrowsError(try RemoteVoice.request("Hallo", "de")); XCTAssertFalse(RemoteVoice.ready)
        Secret.set("azKey", "test-key"); var r = try RemoteVoice.request("Brot & <Käse>\u{1}", "de"); XCTAssertEqual(r.url?.absoluteString, "https://switzerlandnorth.tts.speech.microsoft.com/cognitiveservices/v1"); XCTAssertEqual(r.value(forHTTPHeaderField: "Ocp-Apim-Subscription-Key"), "test-key")
        let x = String(decoding: r.httpBody!, as: UTF8.self); XCTAssertTrue(x.contains("Brot &amp; &lt;Käse&gt;</voice>"), x); XCTAssertTrue(XMLParser(data: r.httpBody!).parse())
        Store.set("azRegion", "evil.example/"); XCTAssertThrowsError(try RemoteVoice.request("Hallo", "de")); Store.set("azRegion", RemoteVoice.firstRegion); Store.set("azVoice", "x'/><y"); XCTAssertTrue(RemoteVoice.good(voice: RemoteVoice.voice("de")))
        Store.set("azVoice", "de-CH-LeniNeural"); XCTAssertEqual(RemoteVoice.voice("de"), "de-CH-LeniNeural"); XCTAssertTrue(RemoteVoice.voice("en").hasPrefix("en-"))
        Secret.set("azKey", nil); Secret.set("aiKey", "test-key"); let day = RemoteVoice.end; XCTAssertTrue(RemoteVoice.openAI(day.addingTimeInterval(-60))); XCTAssertFalse(RemoteVoice.openAI(day))
        if Date() < day { r = try RemoteVoice.request("Hallo", "de"); XCTAssertEqual(r.url?.host(), "api.openai.com"); XCTAssertNotNil(try JSONSerialization.jsonObject(with: r.httpBody!)) }
        Store.set("aiURL", "https://example.ch/v1/chat/completions"); XCTAssertFalse(RemoteVoice.openAI(day.addingTimeInterval(-60)), "a key for another service does not go to OpenAI")
    }
    /// Through the egg's speaker: every word is marked once and in order, and `then` comes at the end.
    func testReadsAloud() async throws {
        try await sano()
        Egg.testing = false; let t = "Das ist gross. Und das ist der zweite Satz."
        for v in [VoiceKind.pico, .sano] {
            var l: [NSRange] = [], done = 0, quiet = 0; guard egg.sound.say(t, by: v, range: { l.append($0) }, quiet: { quiet += 1 }, then: { done += 1 }) else { throw XCTSkip("kein Ton in diesem Simulator") }
            let ok = await until(20) { done == 1 }; XCTAssertTrue(ok, "\(v)"); XCTAssertEqual(egg.sound.spoke, v); XCTAssertFalse(egg.sound.speaking); XCTAssertEqual(quiet, 1); XCTAssertEqual(l.map { (t as NSString).substring(with: $0) }, ["Das", "ist", "gross", "Und", "das", "ist", "der", "zweite", "Satz"])
        }
    }
    /// Without a key the iPhone reads, from the sentence that failed on.
    func testFallsBack() async throws {
        let az = Secret.get("azKey"), ai = Secret.get("aiKey"); defer { Secret.set("azKey", az); Secret.set("aiKey", ai) }; Secret.set("azKey", nil); Secret.set("aiKey", nil); Egg.testing = false
        var l: [NSRange] = [], done = 0, quiet = 0; let t = "Ohne Schlüssel liest das iPhone."; guard egg.sound.say(t, by: .remote, range: { l.append($0) }, quiet: { quiet += 1 }, then: { done += 1 }) else { throw XCTSkip("kein Ton in diesem Simulator") }
        let ok = await until(20) { done == 1 }; XCTAssertTrue(ok); XCTAssertEqual(quiet, 1); XCTAssertNil(egg.sound.spoke); 
        let n = l.count; l = []; done = 0; egg.sound.say(t, by: .phone, range: { l.append($0) }, then: { done += 1 }); _ = await until(20) { done == 1 }; XCTAssertEqual(n, l.count, "the same marks as without the detour")
    }
    func testStops() async throws {
        Egg.testing = false; var done = 0, quiet = 0; guard egg.sound.say(String(repeating: "Noch ein Satz zum Vorlesen. ", count: 40), by: .pico, quiet: { quiet += 1 }, then: { done += 1 }) else { throw XCTSkip("kein Ton in diesem Simulator") }
        try await Task.sleep(for: .seconds(1)); egg.sound.stopTalk(); XCTAssertFalse(egg.sound.speaking); XCTAssertEqual(quiet, 1); try await Task.sleep(for: .milliseconds(600)); XCTAssertEqual(done, 0); XCTAssertFalse(egg.sound.speaking)
    }
    /// Can a listener understand it? Only where iOS has its speech recognition on the device.
    func testUnderstood() async throws {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized, let ear = SFSpeechRecognizer(locale: Locale(identifier: "de-DE")), ear.isAvailable else { throw XCTSkip("keine Spracherkennung") }
        try await sano()
        for v in [VoiceKind.pico, .sano] {
            let b = try await Voices.make(Voices.trial, "de", v, egg.net), r = SFSpeechAudioBufferRecognitionRequest(); r.requiresOnDeviceRecognition = ear.supportsOnDeviceRecognition; r.append(b); r.endAudio()
            let t: String = await withCheckedContinuation { c in var once = true; ear.recognitionTask(with: r) { a, e in if once, a?.isFinal == true || e != nil { once = false; c.resume(returning: a?.bestTranscription.formattedString ?? "Fehler \(e!.localizedDescription)") } } }
            print("LIVE \(v.rawValue) verstanden: \(t)"); if !t.hasPrefix("Fehler") { XCTAssertTrue(t.lowercased().contains("zürich"), t) }
        }
    }
}

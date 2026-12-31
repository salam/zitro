import XCTest
@testable import ZitroEi

/// Every public source, asked for real. Needs the internet.
@MainActor final class LiveTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = false; let b = UserDefaults(suiteName: "live")!; b.removePersistentDomain(forName: "live"); Store.box = b; egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 1500 }
    override func tearDown() async throws { egg.home(); egg.sound.stopStream(); egg.sound.stopTalk(); Egg.testing = true }
    private func until(_ s: Double, _ what: String, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { try? await Task.sleep(for: .milliseconds(100)); egg.step() }; XCTAssertTrue(f(), what); print("LIVE \(what): \(f() ? "ok" : "FEHLT") \(String(format: "%.1f", -t.timeIntervalSinceNow)) s") }
    func testTogether() async throws {
        let w = Weather(egg), d = Departures(egg), f = TenorWheel(egg); w.open(); d.open(); f.open()
        await until(25, "Wetter") { (w.d?.temps.count ?? 0) > 3 }; await until(25, "Abfahrten") { !d.rows.isEmpty }; await until(25, "Tenor") { TenorFeed.list.count > 3 }
        let m = MatiFind(egg, "Kapelle"); m.open(); await until(20, "Wikipedia") { !m.fact.isEmpty }
        let r = Reader(egg); r.file = "buch22367.txt"; r.open(); await until(30, "Buch") { r.lines.count > 100 }; r.heard("Fontane"); await until(25, "Büchersuche") { r.choose && Reader.books.count > 3 }
    }
    func testSound() async throws {
        let p = Podcast(egg); egg.open(p, id: "podcast"); await until(30, "Podcast") { egg.sound.playing && egg.sound.position > 0.5 }; egg.home(); egg.sound.stopStream()
        let r = Radio(egg); egg.open(r, id: "radio"); await until(25, "Radio") { egg.sound.playing && egg.sound.position > 0.5 }; r.heard("Radio Energy"); await until(20, "Radiosuche") { Radio.all.count > 8 }; await until(20, "gefundener Sender") { egg.sound.playing && egg.sound.position > 0.5 && !egg.sound.waiting }; egg.home(); egg.sound.stopStream()
        let a = AudioBook(egg); egg.open(a, id: "audiobook"); await until(30, "Hörbuch") { egg.sound.playing && egg.sound.position > 0.5 }; a.heard("Hörbuch Grimm"); await until(30, "Hörbuchsuche") { a.all.count > 1 }
    }
    func testFood() async throws { let n = try await Food.refresh(egg); print("LIVE Preise: \(n), Produkte: \(Food.catalog.count)"); XCTAssertGreaterThan(n, 300); let l = try await Food.search("Nutella", egg); XCTAssertFalse(l.isEmpty); print("LIVE Produktsuche: ok \(l.count)") }
    func testWeb() async throws {
        let p = WebPage(egg, "https://de.wikipedia.org/wiki/Zitrone"); p.mode = .text; egg.open(p, id: "web"); await until(30, "Web als Text") { !p.busy && p.lines.count > 10 }
        let q = WebPage(egg, "https://www.sbb.ch/de"); q.mode = .wide; egg.open(q, id: "web"); await until(40, "Web als Bild") { q.pic != nil }
    }
    /// A spoken sentence from a file (SPOKEN), through the recognition, to the right app. The permission must have been given before.
    func testSpeech() async throws {
        guard let f = ProcessInfo.processInfo.environment["SPOKEN"] else { throw XCTSkip("keine Aufnahme") }
        let t = try await egg.sound.hear(URL(fileURLWithPath: f)); print("LIVE verstanden: \(t)"); XCTAssertTrue(t.lowercased().contains("timer")); egg.command(t); XCTAssertTrue(egg.top is TimerApp); XCTAssertEqual(egg.clock.list.first.map { $0.date.timeIntervalSinceNow } ?? 0, 300, accuracy: 10)
    }
    func testAnswer() async throws { print("LIVE KI vorhanden: \(egg.hasAI)"); let a = try await egg.ask("Wie viele Beine hat eine Spinne?"); print("LIVE Antwort: \(a)"); if egg.hasAI { XCTAssertTrue(a.contains("8") || a.lowercased().contains("acht")) } }
    /// What exactly stops the sound on a device.
    /// The pause of the talk starts only when the answer has been read to its end, or was cut off.
    func testReadingIsNoPause() async throws {
        egg.silent = false; let a = "Eine Spinne hat acht Beine, eine Ameise hat sechs."
        for cut in [false, true] {
            egg.remember("Beine?", a, at: Date(timeIntervalSinceNow: -300)); let t = Date(); egg.tell(a); XCTAssertTrue(egg.telling); XCTAssertFalse(egg.before(Date()).isEmpty)
            if cut { try await Task.sleep(for: .milliseconds(400)); egg.sound.stopTalk() }
            for _ in 0..<200 where egg.telling { try await Task.sleep(for: .milliseconds(100)) }
            print("LIVE Vorlesen: \(-t.timeIntervalSinceNow) s"); XCTAssertFalse(egg.telling); XCTAssertLessThan(-egg.chat.last!.at.timeIntervalSinceNow, 1); XCTAssertEqual(egg.before(Date()).last?.a, a)
        }
    }
/// The model really uses what was said before.
    func testFollowUp() async throws { guard egg.hasAI else { throw XCTSkip("keine KI") }; let a = try await egg.ask("Und wie viele hat sie?", before: [Turn(q: "Ich habe eine Katze, sie heisst Mimi. Wie viele Beine hat eine Spinne?", a: "Eine Spinne hat acht Beine.", at: Date()), Turn(q: "Merke dir: meine Katze hat nur drei Beine.", a: "Verstanden, Mimi hat drei Beine.", at: Date())]); print("LIVE Nachfrage: \(a)"); XCTAssertTrue(a.contains("3") || a.lowercased().contains("drei"), a) }
        func testSoundWhy() async throws {
        print("LIVE aktiv: \(UIApplication.shared.applicationState.rawValue)")
        for u in ["https://stream.srg-ssr.ch/m/drs2/mp3_128", "https://archive.org/download/verwandlung_mw_0811_librivox/verwandlung_01_kafka_64kb.mp3"] {
            egg.sound.stream(u, title: "x"); for _ in 0..<80 where egg.sound.position < 0.5 { try? await Task.sleep(for: .milliseconds(100)) }
            print("LIVE warum: \(egg.sound.report)") }
    }
    func testTenorAudio() async throws {
        Egg.testing = false; defer { Egg.testing = true }; TenorFeed.which = 0; egg.net.mode = .wifi; try await TenorFeed.load(egg); let a = TenorListen(egg); egg.open(a, id: "news"); await until(20, "Aufnahme") { a.way == .tape }; await until(25, "spielt") { egg.sound.position > 3 }
        XCTAssertGreaterThan(egg.sound.length, 30); XCTAssertTrue(egg.sound.tapped, "geht nicht durch den Lautsprecher"); print("LIVE Tenor Audio: \(egg.sound.length) s, Lautsprecher \(egg.sound.tapped)"); a.press(); try await Task.sleep(for: .seconds(0.5)); XCTAssertFalse(egg.sound.playing); a.press(); a.next(); await until(10, "vor") { egg.sound.position > 15 }
        a.heard("nach Themen"); XCTAssertEqual(a.way, .voice); XCTAssertTrue(egg.sound.speaking); egg.home(); XCTAssertFalse(egg.sound.loud)
    }
    /// Against a server that knows no board (MATI_NONE = its address), as MATI will answer later: with and without a password the egg says so, and keeps saying it.
    func testMatiUnknownBoard() async throws {
        Egg.testing = false; let was = Mati.origin; defer { Egg.testing = true; MatiLive.shared?.stop(); MatiLive.shared = nil; Mati.forget("aaa-bbb-ccc"); Mati.join = ""; Mati.origin = was }
        guard let u = ProcessInfo.processInfo.environment["MATI_NONE"] else { throw XCTSkip("kein Server ohne Boards") }; egg.net.mode = .wifi; Mati.origin = u; Mati.join = "aaa-bbb-ccc"
        for word in [nil, "geheim"] as [String?] { MatiLive.shared?.stop(); MatiLive.shared = nil; Secret.set(Mati.key("aaa-bbb-ccc", u), word); let l = MatiLive.now(egg)!; await until(15, "unbekanntes Board") { l.state == "Dieses Board gibt es nicht" }; try await Task.sleep(for: .seconds(2)); XCTAssertEqual(l.state, "Dieses Board gibt es nicht"); XCTAssertFalse(l.ready) }
    }
    /// Against a local MATI server (MATI = its address); two clients see each other's note.
    func testMati() async throws {
        Egg.testing = false; defer { Egg.testing = true }
        guard let u = ProcessInfo.processInfo.environment["MATI"] else { throw XCTSkip("kein lokaler Server") }
        var r = URLRequest(url: URL(string: u + "/api/rooms")!); r.httpMethod = "POST"; let (d, _) = try await URLSession.shared.data(for: r), code = (try JSONSerialization.jsonObject(with: d) as! [String: Any])["code"] as! String
        Mati.origin = u; Mati.join = code; let a = MatiLive.now(egg)!; await until(20, "MATI beitreten") { a.ready }
        MatiLive.shared = nil; let b = MatiLive.now(egg)!; await until(20, "MATI zweites Gerät") { b.ready && !a.peers.isEmpty }
        b.pin("Plakate bis Freitag drucken"); await until(10, "MATI Notiz kommt an") { a.items.contains { $0.body == "Plakate bis Freitag drucken" } }
        let id = a.items.first { $0.body.hasPrefix("Plakate") }!.id; await until(5, "MATI Neues") { a.new == [id] }; XCTAssertTrue(b.new.isEmpty)
        a.body(id, "Einkaufen\n- [ ] Brot\n- [x] Milch"); await until(10, "MATI ändern") { b.items.first { $0.id == id }?.body.contains("Brot") == true && b.new == [id] }
        b.tick(id, 1); await until(10, "MATI abhaken") { a.items.first { $0.id == id }?.body == "Einkaufen\n- [x] Brot\n- [x] Milch" }
        a.paint(id, "#bfe0ff"); a.move(id, CGPoint(x: 700, y: 50)); await until(10, "MATI Farbe und Platz") { b.items.first { $0.id == id }.map { $0.r.minX == 700 && $0.color == MatiLive.colour("#bfe0ff") } == true }
        a.pin("Skizze", Sketch.picture([Stroke(c: 0, p: [CGPoint(x: 100, y: 100), CGPoint(x: 300, y: 300)])])); await until(10, "MATI Bild") { b.items.contains { $0.body == "Skizze" && b.stills[$0.id] != nil } }
        a.write("Treffpunkt 8 Uhr"); b.write("Tor 3"); await until(10, "MATI Notizblock") { a.lane == b.lane && a.lane.contains("Tor 3") && a.lane.contains("Treffpunkt") }
        b.remove(id); await until(10, "MATI löschen") { !a.items.contains { $0.id == id } }; XCTAssertTrue(b.canUndo); b.back(); await until(10, "MATI zurückholen") { a.items.contains { $0.id == id } }
        let live = MatiLiveBoard(egg); egg.open(live); XCTAssertNotNil(egg.render()); XCTAssertFalse(live.more(nil).acts.isEmpty); live.next(); _ = egg.render(); XCTAssertFalse(live.more(nil).acts.isEmpty); egg.home()
        // everybody leaves: the server forgets the board, the egg has a copy and brings it back only when asked
        try await Task.sleep(for: .seconds(4)); XCTAssertNotNil(Mati.copy(code)); a.stop(); b.stop(); MatiLive.shared = nil; try await Task.sleep(for: .seconds(2))
        let c = MatiLive.now(egg)!; await until(20, "MATI Kopie") { c.ready && c.copyDay != nil }; XCTAssertTrue(c.items.isEmpty)
        // a new note before anybody has decided about the copy: both stay
        c.pin("Neu dazu"); await until(10, "MATI Notiz neben Kopie") { c.items.contains { $0.body == "Neu dazu" } }; try await Task.sleep(for: .seconds(4)); XCTAssertNotNil(c.copyDay); c.stop(); MatiLive.shared = nil; try await Task.sleep(for: .seconds(1.5))
        Mati.waiting = [("Eins", nil), ("Zwei", nil)]; let e = MatiLive.now(egg)!; await until(20, "MATI wartende Notizen") { e.ready && e.copyDay != nil && e.items.filter { $0.type == "postit" && $0.z < 1e6 }.count == 2 }; XCTAssertFalse(e.items[0].r.intersects(e.items[1].r)); try await Task.sleep(for: .seconds(4))
        // the page is killed by iOS: it comes back by itself
        e.webViewWebContentProcessDidTerminate(e.page!); XCTAssertFalse(e.ready); await until(20, "MATI nach Abbruch") { e.ready }; await until(5, "MATI Kopie nochmals") { e.copyDay != nil }
        e.restore(); await until(10, "MATI wieder da") { Set(["Skizze", "Neu dazu", "Eins", "Zwei"]).isSubset(of: Set(e.items.map(\.body))) && e.lane.contains("Tor 3") }; await until(3, "MATI Kopie erledigt") { e.copyDay == nil }; try await Task.sleep(for: .seconds(1)); XCTAssertNil(e.copyDay)
        // somebody else deleted a note while we were away and the board lived on: no copy is offered
        MatiLive.shared = nil; let f = MatiLive.now(egg)!; await until(20, "MATI Mitleser") { f.ready && f.items.count == e.items.count }; let gone = e.items.first { $0.body == "Eins" }!.id; e.stop(); try await Task.sleep(for: .seconds(1)); f.remove(gone); try await Task.sleep(for: .seconds(1)); MatiLive.shared = nil; let g = MatiLive.now(egg)!; await until(20, "MATI lebt weiter") { g.ready && !g.items.isEmpty }; XCTAssertNil(g.copyDay); f.stop(); g.stop(); MatiLive.shared = nil; try await Mati.create(egg); XCTAssertNotEqual(Mati.join, code); let n = MatiLive.now(egg)!; await until(20, "MATI neues Board") { n.ready }; n.stop(); MatiLive.shared = nil; Mati.join = ""
    }
    /// The shop game with real speech: ORDERS = folder with recordings (say -v Daniel -o …), named place-number, beside each a .txt with what is said. Then a guest really speaks.
    func testShopSpeech() async throws {
        guard let dir = ProcessInfo.processInfo.environment["ORDERS"] else { throw XCTSkip("keine Aufnahmen") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.timeout = 1e6; egg.net.mode = .wifi; egg.sound.volume = 0.2
        egg.open("shop"); let a = egg.top as! ShopGame; var good = 0, all = 0, british = (0, 0)
        for f in try FileManager.default.contentsOfDirectory(atPath: dir).filter({ $0.hasSuffix(".wav") }).sorted() {
            a.place = [Shop.Place.cafe, .bakery, .market][Int(f.prefix(1))!]; a.stage = .play; egg.sound.tongue = a.tongue; egg.sound.hints = a.hints; let want = try String(contentsOfFile: "\(dir)/\(f.dropLast(4)).txt", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), raw = try await egg.sound.hear(URL(fileURLWithPath: "\(dir)/\(f)")), t = Shop.likeliest(egg.sound.guesses.isEmpty ? [raw] : egg.sound.guesses, a.place), ok = Shop.hear(t).lines == Shop.hear(want).lines
            all += 1; good += ok ? 1 : 0; print("LIVE \(ok ? "ok  " : "NEIN") \(f): «\(want)» -> «\(t)» (erste von \(egg.sound.guesses.count): «\(raw)»)"); if f.contains("Daniel") { british.0 += 1; british.1 += ok ? 1 : 0 }
        }
        print("LIVE Bestellungen richtig gehört: \(good) von \(all)"); XCTAssertGreaterThanOrEqual(british.1 * 10, british.0 * 7)
        for w in [true, false] { print("LIVE Stimme \(w ? "Frau" : "Mann"): \(Sound.voice(Speaker(woman: w)).map { "\($0.name) \($0.language)" } ?? "keine")"); XCTAssertEqual(Sound.voice(Speaker(woman: w))?.gender, w ? .female : .male) }
        a.choose(.cafe, true); a.begin(); XCTAssertTrue(egg.sound.speaking); XCTAssertEqual(a.bubble, .dots); let t0 = Date(); while egg.sound.speaking, -t0.timeIntervalSinceNow < 12 { egg.step(); try await Task.sleep(for: .milliseconds(40)) }; XCTAssertFalse(egg.sound.speaking); print("LIVE Gast sprach \(Date().timeIntervalSince(t0)) s: \(a.sentence)")
        a.help(); XCTAssertTrue(egg.sound.speaking); egg.home(); XCTAssertFalse(egg.sound.speaking)                             // leaving in the middle of a sentence is quiet at once
    }
}

import XCTest
import CoreLocation
@testable import ZitroEi

@MainActor final class TourTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "testtour"; try? FileManager.default.removeItem(at: Vault.url("tour.json")); Egg.testing = true; let b = UserDefaults(suiteName: "testtour")!; b.removePersistentDomain(forName: "testtour"); Store.box = b; egg = Egg() }
    override func tearDown() async throws { egg.home(); Egg.testing = true }

    private func sight(_ n: String, _ la: Double, _ lo: Double, _ links: Int = 12, _ kind: String = "burg", voy: Bool = false) -> Sight { Sight(id: "Q" + n, name: n, lat: la, lon: lo, links: links, kind: kind, art: n, voy: voy) }
    private func area(_ l: [Sight], _ la: Double = 47.39, _ lo: Double = 8.04) -> Area { Area(lat: la, lon: lo, at: Date(), list: l) }
    /// A car that drives east from Aarau, `v` metres a second.
    private func car(_ t: Double, v: Double = 30, course: Double = 90, at start: Date = Date(timeIntervalSince1970: 1_800_000_000)) -> CLLocation {
        let d = t * v, c = course * .pi / 180; return CLLocation(coordinate: .init(latitude: 47.39 + d * cos(c) / 110_574, longitude: 8.0 + d * sin(c) / 75_360), altitude: 400, horizontalAccuracy: 8, verticalAccuracy: 8, course: course, speed: v, timestamp: start.addingTimeInterval(t))
    }
    private func tour(_ l: [Sight]) -> Tour { let t = Tour(egg, asked: true); t.given = true; t.know(area(l)); egg.open(t, id: "tour"); return t }

    // ---- the sources
    func testGuide() {
        let text = """
        '''Musterstadt''' liegt schön.
        == Sehenswürdigkeiten ==
        === Kirchen ===
        * {{vCard|type=church |name=Hofkirche |wikidata=Q665447|lat=|long=|hours= |description=
        }}
        * Die {{Marker|name=Kapellbrücke|type=bridge|wikidata=Q25225|lat=47.051398|long=8.307311}} mit dem Turm.
        * {{vCard | type = museum | name = [[w:Bourbaki Panorama|Bourbaki Panorama]] | lat = 47.05696 | long = 8.3102 | hours = Mo–So {{nowrap|10:00–18:00}} | price = 15 CHF | description = Ein '''grosses''' [[Gemälde]], sehr groß. }}
        == Unterkunft ==
        * {{vCard|type=hotel|name=Schloss Hotel|lat=47.1|long=8.3}}
        """
        let l = TourData.cards(text, page: "Musterstadt"); XCTAssertEqual(l.map(\.name), ["Hofkirche", "Kapellbrücke", "Bourbaki Panorama"]); XCTAssertEqual(l[0].id, "Q665447"); XCTAssertNil(l[0].lat); XCTAssertNil(l[0].hours); XCTAssertEqual(l[1].lat, 47.051398); XCTAssertEqual(l[2].price, "15 CHF"); XCTAssertEqual(l[2].about, "Ein grosses Gemälde, sehr gross.")
        XCTAssertTrue(TourData.cards("{{vCard|name=ohne Ende", page: "").count <= 1); XCTAssertTrue(TourData.cards("", page: "").isEmpty)
    }
    /// Foreign text stays short, in every field and altogether.
    func testLimits() {
        let x = String(repeating: "lang ", count: 400), c = TourData.cards("== Sehenswürdigkeiten ==\n* {{vCard|type=museum|name=\(x)|hours=\(x)|price=\(x)|description=\(x)|lat=47.39|long=8.05}}", page: x)[0]; XCTAssertEqual([c.name.count, c.page.count, c.hours!.count, c.price!.count], [80, 80, 120, 120])
        let t = tour((0..<5).map { Sight(id: "v:\($0)", name: "\($0)\(c.name)", lat: 47.39, lon: 8.02 + Double($0) * 0.01, links: 9, kind: ["burg", "museum", "kirche", "zoo", "bruecke"][$0], voy: true, town: c.page, hours: c.hours, price: c.price, about: c.about) }); t.moved(to: car(0)); XCTAssertEqual(t.five.count, 5); XCTAssertLessThan(t.knows!.count, 4000); XCTAssertNotNil(egg.render())
    }
    /// Apple answers only so often: then the list is made once more later, and an empty one does not say that there is nothing.
    func testNoTimesFromApple() {
        let t = tour([sight("A", 47.39, 8.05)]); let a = car(0); t.moved(to: a, now: a.timestamp); XCTAssertEqual(t.five.count, 1); t.patchy = true; let c = Date()
        t.moved(to: car(1), now: c.addingTimeInterval(100)); XCTAssertTrue(t.patchy, "nicht gleich"); t.moved(to: car(2), now: c.addingTimeInterval(130)); XCTAssertFalse(t.patchy)
        let e = tour([]); e.moved(to: a); XCTAssertTrue(e.five.isEmpty); let nothing = egg.render()!; e.patchy = true; XCTAssertNotEqual(nothing.dataProvider!.data! as Data, egg.render()!.dataProvider!.data! as Data)
    }
    func testIndexAndJoin() throws {
        func row(_ s: String) -> [String: Any] { ["r": ["value": s]] }
        let j: [String: Any] = ["results": ["bindings": [row("665447|47.0556|8.3142|13|16970|Hofkirche_(Luzern)|St. Leodegar im Hof"), row("665447|47.0556|8.3142|13|16970|Hofkirche_(Luzern)|doppelt"), row("1|47.1|8.1|50|4946461 570116|Bad_S%C3%A4ckingen|Bad Säckingen"), row("2|47.05|8.3|9|99999999|Firma|Firma"), row("3|47.05|8.31|4|99999999||Panorama X"), row("kaputt"), row("4|47.47|8.22|18|839954|Vindonissa, keltisches Oppidum und Legionslager|x"), row("25225|47.0514|8.3073|33|1825472|Kapellbr%C3%BCcke|Kappelbrücke")]]]
        let r = TourData.rows(j); XCTAssertEqual(r.map(\.0.name), ["Hofkirche", "Bad Säckingen", "Firma", "Panorama X", "Vindonissa", "Kapellbrücke"]); XCTAssertEqual(r.map(\.1), [true, false, false, false, true, true])
        let l = TourData.join(r, [.init(name: "Hofkirche", type: "church", id: "Q665447", hours: "täglich", page: "Luzern"), .init(name: "Panorama X", type: "museum", id: "Q3", page: "Luzern"), .init(name: "Kapellbrücke", type: "bridge", lat: 47.0514, lon: 8.3073, page: "Luzern"), .init(name: "Aussicht Y", type: "viewpoint", lat: 47.0, lon: 8.2, page: "Luzern"), .init(name: "Ohne Ort", type: "museum", page: "Luzern"), .init(name: "Firma", type: "police", id: "Q2", page: "Luzern")])
        XCTAssertEqual(Set(l.map(\.name)), ["Hofkirche", "Panorama X", "Vindonissa", "Kapellbrücke", "Aussicht Y"], "Firma und Kurort bleiben draussen"); let h = try XCTUnwrap(l.first { $0.name == "Hofkirche" }); XCTAssertTrue(h.voy); XCTAssertEqual(h.hours, "täglich"); XCTAssertEqual(l.first { $0.name == "Panorama X" }?.kind, "museum"); XCTAssertTrue(l.first { $0.name == "Kapellbrücke" }!.voy)
    }
    func testWords() {
        XCTAssertEqual(TourData.tidy("Die Schöllenen (rätoromanisch ) ist eine Schlucht. Am 10. August 1792 fiel St. Peter. Ende groß."), "Die Schöllenen ist eine Schlucht. Am 10. August 1792 fiel St. Peter. Ende gross."); XCTAssertEqual(TourData.sentences("Am 10. August war es heiss. Danach nicht."), ["Am 10. August war es heiss.", "Danach nicht."]); XCTAssertEqual(TourData.tidy("Kurz ist gut. Lang ist schlecht.", most: 15), "Kurz ist gut.")
        XCTAssertEqual(TourData.credit(["Artist": ["value": "<a href=\"x\">Roland Zumbühl</a>"], "LicenseShortName": ["value": "CC BY-SA 3.0"]]), "Roland Zumbühl, CC BY-SA 3.0"); XCTAssertNil(TourData.credit(["Artist": ["value": "X"]])); XCTAssertNil(TourData.credit(["LicenseShortName": ["value": "CC0"]])); XCTAssertNil(TourData.credit(["Artist": ["value": "X"], "LicenseShortName": ["value": "All rights reserved"]])); XCTAssertEqual(TourData.credit(["Artist": ["value": "X"], "LicenseShortName": ["value": "Public domain"]]), "X, gemeinfrei")
        let j: [String: Any] = ["query": ["redirects": [["from": "Teufelsbrücke", "to": "Schöllenen"]], "pages": [["title": "Schöllenen", "extract": "Eine Schlucht.", "pageimage": "A.jpg"]]]]; let d = TourData.read(j, ["a": "Teufelsbrücke", "b": "Fehlt"], "de"); XCTAssertEqual(d["a"]?.text, "Eine Schlucht."); XCTAssertEqual(d["a"]?.file, "A.jpg"); XCTAssertNil(d["b"])
    }

    // ---- choosing
    func testRank() {
        let p = CLLocation(latitude: 47.39, longitude: 8.0), w = Way(mins: 10, km: 8), east = sight("Ost", 47.39, 8.1), west = sight("West", 47.39, 7.9); func v(_ s: Sight, _ c: Double?) -> Double { TourRank.score(s, w, from: p, course: c, wish: [], month: 7) }
        XCTAssertEqual(v(east, nil), v(west, nil), accuracy: 1e-9); XCTAssertGreaterThan(v(east, 90), v(west, 90) + 0.8); XCTAssertEqual(TourRank.turn(350, 10), 20, accuracy: 1e-9); XCTAssertEqual(TourRank.turn(10, 350), -20, accuracy: 1e-9); XCTAssertEqual(TourRank.bearing(p, west.place), 270, accuracy: 0.1)
        XCTAssertGreaterThan(TourRank.score(sight("Pass", 47.39, 8.1, 30, "pass"), w, from: p, course: nil, wish: [], month: 7), TourRank.score(sight("Pass", 47.39, 8.1, 30, "pass"), w, from: p, course: nil, wish: [], month: 1) + 1)
        let l = [(sight("K1", 47, 8, 1, "kirche"), 3.0), (sight("K2", 47.1, 8, 1, "kirche"), 2.9), (sight("K3", 47.2, 8, 1, "kirche"), 2.8), (sight("K4", 47.3, 8, 1, "kirche"), 2.7), (sight("B", 47.4, 8, 1, "burg"), 2.0), (sight("M", 47.5, 8, 1, "museum"), 1.9)]
        XCTAssertEqual(TourRank.best(l, 4, wish: []).map(\.name), ["K1", "K2", "B", "M"]); XCTAssertEqual(TourRank.best(l.filter { TourRank.fits($0.0, ["kirche"]) }, 4, wish: ["kirche"]).map(\.name), ["K1", "K2", "K3", "K4"])
        let high = (0..<5).map { (sight("P\($0)", 47 + Double($0) * 0.1, 8, 1, "pass"), 3.0 - Double($0) * 0.05) } + [(sight("T", 47.8, 8, 1, "turm"), 2.3)]; XCTAssertTrue(TourRank.best(high, 5, wish: ["aussicht"]).contains { $0.name == "T" }, "nicht fünf Pässe"); XCTAssertTrue(TourRank.best(l, 0, wish: []).isEmpty)
        XCTAssertTrue(TourRank.best([], 5, wish: []).isEmpty)
        XCTAssertFalse(TourRank.fits(sight("R", 47, 8, 1, "lokal"), [])); XCTAssertTrue(TourRank.fits(sight("R", 47, 8, 1, "lokal"), ["essen"]))
    }
    /// Twenty minutes along a road: the list follows, but seldom, and never while it is being read.
    func testDrive() {
        let road = (0..<28).map { sight("Ort \($0)", 47.39 + ($0 % 2 == 0 ? 0.01 : -0.01), 8.0 + Double($0) * 0.03, 10 + $0) }, t = tour(road), zero = Date(timeIntervalSince1970: 1_800_000_000); var changes = 0, last: [String] = [], calls: [String] = []
        for i in stride(from: 0.0, to: 1200, by: 5) { let l = car(i); t.moved(to: l, now: zero.addingTimeInterval(i)); let n = t.five.map(\.id); if n != last { changes += 1; last = n }; if let c = t.call(zero.addingTimeInterval(i)) { calls.append(c) } }
        XCTAssertEqual(t.five.count, 5); XCTAssertGreaterThan(changes, 3); XCTAssertLessThan(changes, 15, "nicht öfter als alle 2,5 km"); let here = car(1195); XCTAssertGreaterThanOrEqual(t.five.filter { $0.lon > here.coordinate.longitude - 0.02 }.count, 4, "voraus geht vor"); XCTAssertEqual(t.five.map { t.ways[$0.id]!.mins }, t.five.map { t.ways[$0.id]!.mins }.sorted())
        print("Ansagen:", calls); XCTAssertLessThanOrEqual(calls.count, 5, "höchstens alle vier Minuten"); XCTAssertGreaterThan(calls.count, 2); XCTAssertEqual(Set(calls).count, calls.count); XCTAssertTrue(calls.contains { $0.contains("rechts") || $0.contains("links") })
        // on the page of a sight nothing changes, however far the car goes
        t.page = 2; let open = t.open1?.id, l = t.five; for i in stride(from: 1200.0, to: 1500, by: 5) { t.moved(to: car(i), now: zero.addingTimeInterval(i)) }; XCTAssertEqual(t.open1?.id, open); XCTAssertEqual(t.five, l); t.page = 0; t.moved(to: car(1520), now: zero.addingTimeInterval(1520)); XCTAssertNotEqual(t.five, l)
        // and after a touch there are eight seconds of rest
        let m = t.five; t.next(); _ = t.back(); t.moved(to: car(1900), now: Date()); XCTAssertEqual(t.five, m)
    }
    /// A side is only named when the road was straight, and it is the right one.
    func testSides() {
        let zero = Date(timeIntervalSince1970: 1_800_000_000); func first(_ la: Double, bend: Bool = false, course: Double = 90) -> String? { let t = tour([sight("Burg Nord", la, 8.1, 20)]); for i in stride(from: 0.0, to: 300, by: 5) { var l = car(i, course: course); if bend { l = CLLocation(coordinate: l.coordinate, altitude: 0, horizontalAccuracy: 8, verticalAccuracy: 8, course: 90 + 40 * sin(i / 12), speed: 30, timestamp: l.timestamp) }; t.moved(to: l, now: zero.addingTimeInterval(i)); if let c = t.call(zero.addingTimeInterval(i)) { return c } }; return nil }
        let a = first(47.40) ?? "", b = first(47.38) ?? "", c = first(47.40, bend: true) ?? ""; print(a, b, c); XCTAssertTrue(a.contains(" links: Burg Nord")); XCTAssertTrue(a.hasPrefix("In ") && a.contains("Minuten")); XCTAssertTrue(b.contains(" rechts: ")); XCTAssertFalse(c.contains("links") || c.contains("rechts")); XCTAssertNil(first(47.45), "zu weit weg von der Strecke"); XCTAssertNil(first(47.40, course: 270), "liegt hinten")
    }
    /// Without GPS: a rough place, no course, no side, and no new list for a move smaller than the doubt.
    func testRough() {
        let t = tour([sight("A", 47.39, 8.05, 20), sight("B", 47.45, 8.05, 20)]); func p(_ lo: Double, _ acc: Double) -> CLLocation { CLLocation(coordinate: .init(latitude: 47.39, longitude: lo), altitude: 0, horizontalAccuracy: acc, verticalAccuracy: -1, timestamp: Date()) }
        t.moved(to: p(8.0, 4000), now: Date()); XCTAssertNil(t.course); XCTAssertTrue(t.gist!.contains("Ungefähr")); let was = t.ways["QA"]!.mins; t.moved(to: p(8.045, 4000), now: Date().addingTimeInterval(200)); XCTAssertEqual(t.ways["QA"]!.mins, was); t.moved(to: p(8.10, 4000), now: Date().addingTimeInterval(400)); XCTAssertNotEqual(t.ways["QA"]!.mins, was)
        let c = t.call(Date()) ?? ""; XCTAssertTrue(c.hasPrefix("Ungefähr in dieser Gegend")); XCTAssertFalse(c.contains("Minute") || c.contains("rechts") || c.contains("links")); XCTAssertNil(t.call(Date()))
    }
    func testCallsAreOffFirst() {
        let t = tour([sight("Burg", 47.392, 8.06, 30)]), zero = Date(timeIntervalSince1970: 1_800_000_000); XCTAssertFalse(t.awake); for i in stride(from: 0.0, to: 100, by: 5) { t.moved(to: car(i), now: zero.addingTimeInterval(i)) }; XCTAssertEqual(egg.sound.last, "")
        t.heard("Ansagen ein"); XCTAssertTrue(t.awake); for i in stride(from: 100.0, to: 120, by: 5) { t.moved(to: car(i), now: zero.addingTimeInterval(i)) }; XCTAssertTrue(egg.sound.last.contains("Burg")); t.heard("Stopp"); XCTAssertFalse(t.awake); t.heard("Ansagen ein"); _ = egg.render(); egg.tap(CGPoint(x: 233, y: 48)); XCTAssertFalse(t.calls)
    }

    // ---- voice
    func testTakes() {
        let mine = ["Zeig mir Burgen in der Nähe", "Was gibt es hier zu sehen?", "etwas für Kinder", "Zeig mir etwas für die Kinder", "Sehenswürdigkeiten", "Welche Museen gibt es hier?", "Gibt es hier eine schöne Aussicht?", "Such ein Schloss", "Was kann man hier besichtigen?", "Zeig mir Restaurants in der Nähe", "Ausflugsziele in der Umgebung", "Zeig mir Wasserfälle", "Gibt es Seen in der Gegend?"]
        for t in mine { XCTAssertTrue(Tour.takes(t), t); egg.home(); egg.command(t); XCTAssertTrue(egg.top is Tour, t); egg.command(t); XCTAssertTrue(egg.top is Tour, t) }        // the second time from within, which must not go round in circles
        let others = ["Wo bin ich?", "Zeig mir die Weltkugel", "Zeig mir den Saturn", "Wie ist das Wetter in Burgdorf?", "Wetter in Schlossrued", "Zug nach Burgdorf", "Wie komme ich zum Schloss Lenzburg?", "Verbindung von Aarau nach Bern", "Timer 5 Minuten", "Was ist ein Schloss?", "Wie alt ist die Burg?", "Zeig mir die Einkaufsliste", "Was kostet Butter?", "Zeig mir Konzerte in der Nähe", "Gibt es heute eine Veranstaltung im Museum?", "Erinnere mich morgen um 8 an das Museum", "Ruf die Kirche an", "Nachrichten", "Burger auf die Einkaufsliste", "das zweite", "erzähl mir mehr", "fahr mich hin", "weiter weg", "Ich will Bäckerei spielen", "Zeig mir den Kalender", "Zeig mir etwas zum Essen", "Kinderbuch", "Zeig mir den See", "Wie sind die Aussichten für morgen?", "Wetteraussichten", "Wie warm ist der See?", "Wetter in den Bergen", "Regnet es auf dem Pass?", "Stoppuhr starten", "Zeig mir meine Mails", "Schreib Anna eine Nachricht", "Was läuft heute Abend in der Nähe?", "Gibt es ein Konzert im Park?", "Welche Veranstaltungen für Kinder gibt es am Wochenende?", "Flohmarkt in der Nähe", "Zeig mir Ausstellungen in der Nähe", "Was läuft im Museum?", "Was gibt es am Wochenende zu sehen?", "Zeig mir die Karte", ""]
        for t in others { XCTAssertFalse(Tour.takes(t), t) }
        for t in ["Zeig mir Ausstellungen in der Nähe", "Gibt es ein Konzert im Park?", "Welche Veranstaltungen für Kinder gibt es am Wochenende?"] { egg.home(); egg.command(t); XCTAssertTrue(egg.top is Events, t) }
        for t in others where !t.isEmpty && !["das zweite", "erzähl mir mehr", "fahr mich hin", "weiter weg"].contains(t) { egg.home(); egg.command(t); XCTAssertFalse(egg.top is Tour, t) }
    }
    func testVoice() {
        let l = [sight("Schlössli", 47.392, 8.045, 20), sight("Schloss Lenzburg", 47.3876, 8.1855, 30), sight("Hofkirche", 47.40, 8.10, 20, "kirche"), sight("Kunsthaus", 47.391, 8.05, 20, "museum"), sight("Tierpark Rüti", 47.41, 8.02, 20, "zoo"), sight("Fernburg", 47.60, 8.30, 40)], t = tour(l); t.moved(to: car(0)); XCTAssertEqual(t.five.count, 5)
        t.heard("das zweite"); XCTAssertEqual(t.page, 3); let two = t.five[1]; t.heard("erzähl mir mehr"); XCTAssertEqual(t.open1?.id, two.id); XCTAssertTrue(egg.sound.last.contains(two.name)); t.heard("fahr mich hin"); XCTAssertEqual(t.drove, two.id); t.heard("Fahr mich zum Schloss Lenzburg"); XCTAssertEqual(t.drove, "QSchloss Lenzburg")
        t.heard("Hofkirche"); XCTAssertEqual(t.open1?.name, "Hofkirche"); t.heard("merk dir das"); XCTAssertEqual(t.keep.map(\.name), ["Hofkirche"]); t.heard("Zeig mir die Karte"); XCTAssertEqual(t.page, 1); t.heard("Liste"); XCTAssertEqual(t.page, 0)
        t.heard("Zeig mir Burgen in der Nähe"); XCTAssertEqual(t.wish, ["burg"]); XCTAssertTrue(t.five.allSatisfy { $0.type.tags.contains("burg") }); XCTAssertFalse(t.five.isEmpty); t.heard("und Kirchen"); XCTAssertEqual(t.wish, ["burg", "kirche"]); t.heard("etwas für Kinder"); XCTAssertEqual(t.wish, ["kinder"]); XCTAssertEqual(t.five.map(\.name), ["Tierpark Rüti"]); t.heard("Technik"); XCTAssertTrue(t.five.isEmpty); _ = egg.render(); XCTAssertTrue(egg.canvas.said.joined().contains("nichts"))
        t.heard("Was gibt es hier zu sehen?"); XCTAssertEqual(t.wish, []); XCTAssertEqual(t.five.count, 5); t.heard("weiter weg"); XCTAssertTrue(t.five.contains { $0.name == "Fernburg" }); XCTAssertFalse(t.five.contains { $0.name == "Schlössli" }); t.heard("näher"); XCTAssertEqual(t.five.count, 5); XCTAssertEqual(Tour(egg).wish, [], "gemerkt"); t.heard("Burgen"); XCTAssertEqual(Tour(egg).wish, ["burg"])
        t.heard("Gemerkte"); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Hofkirche")); XCTAssertTrue(t.back()); t.heard("Wie alt ist das Schloss?"); XCTAssertFalse(egg.top is Tour, "das ist eine Frage"); egg.leave(); XCTAssertTrue(egg.top === t)
    }

    // ---- pages and fingers
    /// The small (i) leads to the sources and every key leads back; a touch beside it still opens the text.
    func testSources() {
        let t = Tour.sample(egg); egg.open(t, look: true); t.demo = false; t.page = 4; XCTAssertNotNil(egg.render()); egg.tap(CGPoint(x: 424, y: 170)); XCTAssertEqual(t.sheet, .source); XCTAssertNotNil(egg.render())
        XCTAssertTrue(t.back()); XCTAssertEqual(t.sheet, .none); XCTAssertEqual(t.page, 4); egg.dirty = true; _ = egg.render(); egg.tap(CGPoint(x: 424, y: 170)); XCTAssertEqual(t.sheet, .source); t.next(); XCTAssertEqual(t.sheet, .none); XCTAssertEqual(t.page, 4)
        egg.dirty = true; _ = egg.render(); egg.tap(CGPoint(x: 233, y: 150)); XCTAssertEqual(t.sheet, .read)
    }
    func testPages() {
        let t = tour([]); t.heard("Alles"); XCTAssertTrue(egg.top === t); XCTAssertNotNil(t.gist); t.next(); XCTAssertEqual(t.page, 0, "ohne Liste gibt es keine Seiten"); t.know(area([sight("Eins", 47.39, 8.05), sight("Zwei", 47.395, 8.06, 12, "museum"), sight("Drei", 47.3901, 8.0502, 12, "kirche")])); t.moved(to: car(0)); XCTAssertEqual(t.five.count, 3)
        for p in [1, 2, 3, 4, 0] { t.next(); XCTAssertEqual(t.page, p); _ = egg.render() }; t.swipe(1, 0); XCTAssertEqual(t.page, 4); t.swipe(-1, 0); XCTAssertEqual(t.page, 0); XCTAssertFalse(t.back())
        t.page = 1; _ = egg.render(); XCTAssertEqual(t.pins.count, 3); for i in 0..<3 { for j in 0..<i { XCTAssertGreaterThan(hypot(t.pins[i].x - t.pins[j].x, t.pins[i].y - t.pins[j].y), 38, "die Nadeln liegen nebeneinander") }; XCTAssertLessThan(hypot(t.pins[i].x - 233, t.pins[i].y - 233), 200) }
        egg.tap(t.pins[2]); XCTAssertEqual(t.page, 4); _ = egg.render(); egg.tap(CGPoint(x: 233, y: 384)); XCTAssertEqual(t.drove, t.five[2].id); egg.tap(CGPoint(x: 333, y: 374)); XCTAssertEqual(t.keep.count, 1); _ = egg.render(); egg.tap(CGPoint(x: 333, y: 374)); XCTAssertEqual(t.keep.count, 0); egg.tap(CGPoint(x: 133, y: 374)); XCTAssertTrue(egg.sound.last.contains(t.five[2].name)); egg.tap(CGPoint(x: 233, y: 300)); XCTAssertEqual(t.sheet, .read); XCTAssertTrue(t.back()); XCTAssertEqual(t.sheet, .none); XCTAssertTrue(t.back()); XCTAssertEqual(t.page, 0)
        _ = egg.render(); egg.tap(CGPoint(x: 233, y: 404)); XCTAssertEqual(t.sheet, .ask); _ = egg.render(); egg.tap(CGPoint(x: 133, y: 137)); _ = egg.render(); egg.tap(CGPoint(x: 133, y: 221)); XCTAssertEqual(t.wish, [], "erst mit «Zeigen»"); t.press(); XCTAssertEqual(t.sheet, .none); XCTAssertEqual(t.wish.count, 2)
        XCTAssertTrue(t.knows!.contains("Eins")); XCTAssertTrue(t.more(0).acts.contains { $0.name == "Hinfahren" }); XCTAssertEqual(t.more(nil).acts.count, 6)
    }
    /// No network: it says so, and a region that is known still shows.
    func testOffline() async throws {
        Egg.testing = false; egg.net.mode = .off; egg.silent = true; let t = Tour(egg, asked: true); t.given = true; egg.open(t, id: "tour"); t.moved(to: car(0)); for _ in 0..<100 where t.wrong.isEmpty { try await Task.sleep(for: .milliseconds(50)) }; XCTAssertEqual(t.wrong, "Kein Netz"); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Kein Netz")); XCTAssertEqual(t.gist, "Kein Netz")
    }
    func testOldStore() throws { let old = #"{"id":"Q1","name":"A","lat":47,"lon":8,"links":3,"kind":"burg","voy":false}"#; XCTAssertEqual(try JSONDecoder().decode(Sight.self, from: Data(old.utf8)).name, "A") }
    func testSample() { let t = Tour.sample(egg); egg.open(t, look: true); for _ in 0..<7 { XCTAssertNotNil(egg.render()); t.next() }; XCTAssertTrue(t.gist!.contains("Schloss Lenzburg")) }

    // ---- pictures, and the real network
    private func save(_ l: [CGImage], _ n: String, _ cols: Int = 4) throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { return }; let w = 466, rows = (l.count + cols - 1) / cols, f = UIGraphicsImageRendererFormat(); f.scale = 1
        try UIGraphicsImageRenderer(size: CGSize(width: w * cols, height: w * rows), format: f).image { c in UIColor.darkGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: w * cols, height: w * rows)); for (i, p) in l.enumerated() { let r = CGRect(x: i % cols * w + 3, y: i / cols * w + 3, width: w - 6, height: w - 6); c.cgContext.saveGState(); c.cgContext.addEllipse(in: r); c.cgContext.clip(); UIImage(cgImage: p).draw(in: r); c.cgContext.restoreGState() } }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png"))
    }
    private func pic() -> CGImage { egg.dirty = true; return egg.render()! }
    /// Every page with the example, the empty and the long ones; SHOTS: the folder.
    func testPictures() async throws {
        var l: [CGImage] = []; let t = Tour.sample(egg); egg.open(t, look: true); l.append(pic()); for _ in 0..<4 { t.next(); l.append(pic()) }; t.sheet = .read; l.append(pic()); t.sheet = .ask; l.append(pic()); egg.tap(CGPoint(x: 133, y: 137)); l.append(pic()); _ = t.back(); egg.lay(Wheel(egg, "Ausflug", t.more(nil).acts)); l.append(pic()); egg.lay(Wheel(egg, "Schloss Lenzburg", t.more(2).acts)); l.append(pic()); egg.lay(nil); egg.home()
        let long = tour([sight("Kultur- und Kongresszentrum am Vierwaldstättersee", 47.39, 8.02, 50, "museum"), sight("Standseilbahn Schwyz–Stoos", 47.40, 8.03, 20, "bahn")]); l.append(pic()); long.moved(to: car(0)); l.append(pic()); long.next(); l.append(pic()); long.next(); l.append(pic()); long.page = 0; long.heard("Technik"); l.append(pic()); long.heard("Kinder"); l.append(pic()); long.heard("Museen"); long.heard("Kirchen"); l.append(pic()); long.heard("Gemerkte"); l.append(pic())
        long.heard("Alles"); egg.worn = true; l.append(pic()); egg.worn = false; try save(l, "ausflug-beispiel", 5)
    }
    func testLiveSpeed() async throws {
        Egg.testing = false; egg.net.mode = .wifi; egg.net.wifiKB = 3000; func t<T>(_ n: String, _ f: () async throws -> T) async rethrows -> T { let a = Date(); let r = try await f(); print("LIVE \(n): \(String(format: "%.2f", -a.timeIntervalSinceNow)) s"); return r }
        let u = "https://de.wikivoyage.org/w/api.php?action=query&generator=search&gsrsearch=nearcoord%3A30km%2C47.39%2C8.04&gsrlimit=50&gsrnamespace=0&prop=revisions&rvprop=content&rvslots=main&format=json&formatversion=2"
        let d = try await t("laden") { try await URLSession.shared.data(from: URL(string: u)!).0 }; let j = try await t("json") { try JSONSerialization.jsonObject(with: d) as! [String: Any] }
        let x = ((j["query"] as! [String: Any])["pages"] as! [[String: Any]]).map { ((($0["revisions"] as! [[String: Any]])[0]["slots"] as! [String: Any])["main"] as! [String: Any])["content"] as! String }; let c = await t("lesen") { x.flatMap { TourData.cards($0, page: "x") } }; print("LIVE Karten: \(c.count)")
        let q = TourData.around(47.39, 8.04, wide: false).addingPercentEncoding(withAllowedCharacters: .alphanumerics)!; let i = try await t("Index") { try await self.egg.net.json("https://query.wikidata.org/sparql?format=json&query=" + q) }; let r = await t("Zeilen") { TourData.rows(i) }; _ = await t("join") { TourData.join(r, c) }; _ = try await t("alles") { try await TourData.load(CLLocation(latitude: 47.39, longitude: 8.04), wide: false, self.egg) }
    }
    /// Further away, and where to eat: the two lists that are made differently.
    func testLiveOthers() async throws {
        Egg.testing = false; egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .wifi; egg.net.wifiKB = 3000; egg.silent = true; let t = Tour(egg, asked: true); t.given = true; egg.open(t, id: "tour"); t.moved(to: CLLocation(latitude: 47.391, longitude: 8.044))
        for q in (ProcessInfo.processInfo.environment["ASK"]?.split(separator: ",").map(String.init) ?? ["", "weiter weg", "näher", "Zeig mir Restaurants in der Nähe", "Zeig mir Burgen in der Nähe", "etwas für Kinder", "Technik", "Kurios", "Aussicht"]) { if !q.isEmpty { t.heard(q) }; let at = Date(); repeat { try await Task.sleep(for: .milliseconds(200)) } while t.busy != "" && -at.timeIntervalSinceNow < 60; print("LIVE \(q) (\(String(format: "%.1f", -at.timeIntervalSinceNow)) s): " + (t.patchy ? "[lückenhaft] " : "") + (t.wrong.isEmpty ? t.five.map { "\($0.name) \(Int(t.ways[$0.id]!.mins)) min\(t.ways[$0.id]!.guess ? "≈" : "")" }.joined(separator: " | ") : t.wrong)); XCTAssertTrue(!t.five.isEmpty || t.patchy, q) }
    }
    /// The simulator drives (xcrun simctl location … start): the real way of the position into the program. DRIVE=1
    func testLiveRoad() async throws {
        guard ProcessInfo.processInfo.environment["DRIVE"] != nil else { throw XCTSkip("keine Fahrt") }
        Egg.testing = false; egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .wifi; egg.silent = true; egg.place.gps = true; let t = Tour(egg, asked: true); egg.open(t, id: "tour"); t.heard("Ansagen ein"); let at = Date(); var lists: [[String]] = [], said = ""
        while -at.timeIntervalSinceNow < 130 { egg.step(); try await Task.sleep(for: .milliseconds(50)); let n = t.five.map(\.name); if !n.isEmpty, n != lists.last { lists.append(n); print("LIVE \(Int(-at.timeIntervalSinceNow)) s: \(n)") }; if egg.sound.last != said { said = egg.sound.last; print("LIVE \(Int(-at.timeIntervalSinceNow)) s: Ansage «\(said)»") } }
        print("LIVE Kurs \(t.course ?? -1), Tempo \(t.me?.speed ?? -1)"); XCTAssertNotNil(t.course); XCTAssertFalse(lists.isEmpty); XCTAssertLessThan(lists.count, 5); egg.home(); egg.place.gps = false
    }
    /// A drive from Aarau to Lenzburg over the real network, with every page.
    func testLivePictures() async throws {
        Egg.testing = false; egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .lte; egg.silent = true; var l: [CGImage] = []; func calm(_ t: Tour, _ s: Double = 40, _ f: () -> Bool) async { let at = Date(); while !f(), -at.timeIntervalSinceNow < s { egg.step(); try? await Task.sleep(for: .milliseconds(50)) } }
        for (la, lo) in [(47.391, 8.044), (47.050, 8.309)] { let t = Tour(egg, asked: true); t.given = true; egg.open(t, id: "tour"); l.append(pic()); t.moved(to: CLLocation(coordinate: .init(latitude: la, longitude: lo), altitude: 0, horizontalAccuracy: 900, verticalAccuracy: -1, timestamp: Date())); let at = Date(); await calm(t) { t.five.count == 5 && t.busy.isEmpty }; print("LIVE Liste nach \(-at.timeIntervalSinceNow) s über 4G"); XCTAssertEqual(t.five.count, 5); l.append(pic())
            t.next(); await calm(t) { t.plan != nil }; XCTAssertNotNil(t.plan); l.append(pic()); for s in t.five { t.next(); await calm(t, 15) { t.stories[s.id]?.pic != nil }; print("LIVE Bild \(s.name): \(t.stories[s.id]?.credit ?? "keines")"); l.append(pic()) }; t.sheet = .source; l.append(pic()); t.sheet = .none; t.sheet = .read; for _ in 0..<2 { l.append(pic()); t.swipe(0, -1) }; print("LIVE", t.gist ?? "", t.knows?.count ?? 0); egg.home() }
        XCTAssertGreaterThan(l.count, 15); try save(l, "ausflug-echt", 5)
    }
    /// The top five of real places: would a local nod? SHOTS: a folder for the pictures. TOUR: only this place.
    func testLiveFive() async throws {
        Egg.testing = false; egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .wifi; egg.net.wifiKB = 3000; egg.silent = true; let env = ProcessInfo.processInfo.environment
        for (n, la, lo) in [("Aarau", 47.391, 8.044), ("Zürich", 47.377, 8.541), ("Luzern", 47.050, 8.309), ("Gotthard-Autobahn bei Erstfeld", 46.826, 8.644), ("Göschenen", 46.668, 8.587), ("Colmar", 48.079, 7.358)] where env["TOUR"].map(n.contains) ?? true {
            let t = Tour(egg, asked: true); t.given = true; egg.open(t, id: "tour"); t.moved(to: CLLocation(latitude: la, longitude: lo)); let at = Date(); var was = ""; while t.busy != "" || t.five.isEmpty && t.wrong == "", -at.timeIntervalSinceNow < 90 { if t.busy != was { was = t.busy; print("LIVE  ", was, String(format: "%.1f", -at.timeIntervalSinceNow)) }; try await Task.sleep(for: .milliseconds(100)) }
            print("LIVE == \(n), \(t.area?.list.count ?? 0) Orte, \(String(format: "%.1f", -at.timeIntervalSinceNow)) s \(t.wrong)"); for s in t.five { let w = t.ways[s.id]!; print("LIVE   \(s.type.emoji) \(s.name) | \(Int(w.mins.rounded())) min, \(String(format: "%.1f", w.km)) km, Lücke \(Int(w.gap)) m\(w.guess ? ", geschätzt" : "") | \(s.links) \(s.voy ? "Wikivoyage" : "") | \(t.stories[s.id]?.text.prefix(70) ?? "-")") }
            XCTAssertEqual(t.five.count, 5, n); egg.home()
        }
    }
}

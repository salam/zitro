import XCTest
import CoreLocation
@testable import ZitroEi

@MainActor final class TaxiTests: XCTestCase {
    var egg: Egg!, asked: [String] = [], rung: [URL] = []
    override func setUp() async throws { Vault.folder = "test"; try? FileManager.default.removeItem(at: Vault.url("taxis.json")); Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .wifi; asked = []; rung = []; Taxi.dialer = { [unowned self] in rung.append($0) } }
    override func tearDown() async throws { Taxi.wire = nil; Taxi.dialer = nil; Egg.testing = true }
    private func until(_ n: String, _ s: Double = 5, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { try? await Task.sleep(for: .milliseconds(20)) }; XCTAssertTrue(f(), n) }
    private func item(_ a: Double, _ o: Double, _ t: [String: String], way: Bool = false) -> [String: Any] { let c: [String: Any] = ["lat": a, "lon": o]; return (way ? ["type": "way", "center": c] : ["type": "node"].merging(c) { $1 }).merging(["tags": ["amenity": "taxi"].merging(t) { $1 }]) { $1 } }
    private var town: [[String: Any]] { [item(47.400, 8.55, ["name": "Taxi Fern", "phone": "+41 44 111 22 33", "opening_hours": "Mo-Su 06:00-22:00"]), item(47.378, 8.541, ["name": "Tixi Zürich", "phone": "+41 44 111 22 44"]), item(47.380, 8.545, ["operator": "Taxi Nah", "contact:phone": "+41 (0)844 111 222; +41 79 1", "opening_hours": "24/7"], way: true),
        item(47.390, 8.545, ["name": "Taxi Nah, Filiale", "phone": "+41844111222"]), item(47.379, 8.542, [:]), item(47.3775, 8.5418, ["name": "Limmatquai"])] }
    private func serve(_ l: [[String: Any]]) { Taxi.wire = { [unowned self] u in asked.append(u); return ["elements": l] } }

    func testNumbers() {
        for (a, b, c) in [("+41 44 404 13 80", "+41444041380", "044 404 13 80"), ("+41 844 814 814", "+41844814814", "0844 814 814"), ("+41 800 111 222", "+41800111222", "0800 111 222"), ("+41 848 848 583", "+41848848583", "0848 848 583"), ("+41 81 111 22 33", "+41811112233", "081 111 22 33"), ("+41 (0)79/123.45-67", "+41791234567", "079 123 45 67"),
            ("kaputt; +49 7741 670 670", "+497741670670", "+49 7741 670 670"), ("+41 900 123 456; +41 44 111 22 33", "+41441112233", "044 111 22 33"), ("+4237880088", "+4237880088", "+4237880088"), ("+43 676 91 92 900", "+436769192900", "+43 676 91 92 900"), ("+39 333 8420444", "+393338420444", "+39 333 8420444"), ("+33 9 51 52 26 19;+33 7 81 95 70 93", "+33951522619", "+33 9 51 52 26 19"), ("+49 7751 1234", "+4977511234", "+49 7751 1234"), ("+41444041380,,1#", "+41444041380", "044 404 13 80")] {
            let n = Cabs.number(a); XCTAssertEqual(n?.dial, b, a); XCTAssertEqual(n?.shown, c, a); XCTAssertEqual(Cabs.link(n?.dial)?.absoluteString, "tel:\(b)", a) }
        // refused: what costs extra, what is short, what belongs to another country, and what is no number
        let no = ["144", "1811", "0900123456", "0444041380", "+41900123456", "+41901123456", "+41906123456", "+41878123456", "+41860791234567", "+41740123456", "+4118118", "+41444041", "+410444041380", "+4144404138012", "+499001234567", "+491375123456", "+4918051234567", "+49700123456", "+43900123456", "+43930123456", "+43810123456", "+33899123456", "+33812345678", "+39899123456", "+39166123456", "+4239001234", "+442079460000", "+12025550100", "+8821612345678", "+97912345678", "+37112345678", "*21*+41791234567#", "+41444041380;123", "+41 444041380", "tel:+41444041380", "+4144404138０", "+٤١٤٤٤٠٤١٣٨٠", "", "+"]
        for x in no { XCTAssertNil(Cabs.link(x), x); if !x.contains(where: { " ;".contains($0) }) { XCTAssertNil(Cabs.number(x)?.dial, x) } }; XCTAssertNil(Cabs.link(nil)); XCTAssertEqual(Cabs.number("+44 20 7946 0000")?.shown, "+44 20 7946 0000"); XCTAssertNil(Cabs.number("kaputt"))
    }
    /// A dear number is shown but never dialled, also when an older version of the app has kept it as good.
    func testDearNumbersStayButDoNotRing() async throws {
        let l = try Cabs.parse(["elements": [item(47.378, 8.541, ["name": "Teuer", "phone": "+41 900 123 456"]), item(47.390, 8.541, ["name": "London", "phone": "+44 20 7946 0000"]), item(47.380, 8.545, [:])]]); XCTAssertEqual(l.map(\.phone), [nil, nil, nil]); let (c, o, s) = Cabs.sort(l, from: Place.zurich); XCTAssertTrue(c.isEmpty); XCTAssertEqual(o.map(\.name), ["Teuer", "London"]); XCTAssertEqual(s.count, 1)
        Vault.set("taxis.json", [Taxi.Kept(lat: 47.38, lon: 8.54, at: Date(), list: [Cab(name: "Alt", phone: "+41900123456", shown: "0900 123 456", lat: 47.378, lon: 8.541)])]); serve([]); egg.open("ride"); let a = egg.top as! Taxi; await until("aus dem Gedächtnis") { !a.odd.isEmpty }; XCTAssertTrue(a.call.isEmpty); XCTAssertTrue(asked.isEmpty)
        a.press(); XCTAssertTrue(a.page == .list); a.pick = a.odd[0]; a.page = .call; _ = egg.render(); a.press(); egg.tap(CGPoint(x: 233, y: 292)); XCTAssertFalse(a.more(nil).acts.contains { $0.name == "Anrufen" }); XCTAssertTrue(a.gist!.contains("wähle ich nicht")); XCTAssertTrue(rung.isEmpty)
    }
    func testRegister() throws {
        let l = try Cabs.parse(["elements": town + [["type": "node", "lat": 1.0, "lon": 1.0, "tags": ["amenity": "bar"]], ["tags": ["amenity": "taxi"]]]]); XCTAssertEqual(l.count, 6)
        let (c, _, s) = Cabs.sort(l, from: Place.zurich); XCTAssertEqual(c.map(\.name), ["Taxi Nah", "Taxi Fern", "Tixi Zürich"]); XCTAssertEqual(c[0].hours, "Tag und Nacht"); XCTAssertEqual(c[1].hours, "Mo-So 06:00-22:00"); XCTAssertEqual(c[2].care, true); XCTAssertEqual(s.map(\.name), ["Limmatquai", "Taxistand"])
        XCTAssertThrowsError(try Cabs.parse(["elements": [Any](), "remark": "runtime error: Query timed out"])); XCTAssertThrowsError(try Cabs.parse([:])); XCTAssertTrue(try Cabs.parse(["elements": [Any]()]).isEmpty)
        XCTAssertEqual(Cabs.tidy("A\u{0}B\nC\u{202e}"), "ABC"); XCTAssertTrue(Cabs.query(47.376912, 8.541712).contains("47.38,8.54"))
    }
    func testWhatIsSaid() {
        for t in ["Taxi", "Ruf ein Taxi", "Ruf mir bitte ein Taxi", "Taxi in Bern", "Ich brauche ein Taxi nach Oerlikon", "Taxi zum Bahnhof", "Wo ist der nächste Taxistand?", "Taxizentrale"] { XCTAssertTrue(Taxi.takes(t), t) }
        for t in ["Aufgabe Taxi bestellen", "Was kostet ein Taxi", "Erinnere mich in 10 Minuten ans Taxi", "Wer hat das Taxi erfunden", "Ruf Mama an", "Taxidermie"] { XCTAssertFalse(Taxi.takes(t), t) }
        XCTAssertEqual(Taxi.town("Taxi in Bern"), "Bern"); XCTAssertEqual(Taxi.town("Ruf ein Taxi in La Chaux-de-Fonds bitte"), "La Chaux-de-Fonds"); for t in ["Taxi in 10 Minuten", "Taxi in der Nähe", "Taxi nach Bern", "Ein Taxi"] { XCTAssertNil(Taxi.town(t), t) }
        egg.command("Ruf ein Taxi"); XCTAssertTrue(egg.top is Taxi); XCTAssertEqual(egg.openID, "ride"); egg.command("Ruf Mama an"); XCTAssertFalse(egg.top is Taxi); egg.command("Aufgabe Taxi bestellen"); XCTAssertTrue(egg.top is Tasks)
    }
    /// Opening, words and the list never ring; the button does, and only with a clean number.
    func testCallingNeedsAPress() async {
        serve(town); egg.command("Ruf ein Taxi"); let a = egg.top as! Taxi; await until("geladen") { !a.call.isEmpty }; XCTAssertEqual(asked.count, 1); XCTAssertTrue(asked[0].hasPrefix(Cabs.servers[0]))
        a.heard("Ja"); a.heard("anrufen"); a.next(); a.next(); _ = egg.render(); XCTAssertTrue(rung.isEmpty); a.page = .call; a.pick = nil
        egg.keyDown(.a); egg.keyUp(.a); await until("gewählt") { !rung.isEmpty }; XCTAssertEqual(rung.map(\.absoluteString), ["tel:+41844111222"])
        egg.keyDown(.a); egg.keyUp(.a); egg.keyDown(.a); egg.keyUp(.a); try? await Task.sleep(for: .milliseconds(450)); XCTAssertEqual(rung.count, 1); XCTAssertTrue(egg.sound.last.contains("0844 111 222"), egg.sound.last)        // twice reads
        egg.guardian.on = true; egg.guardian.calls = true; egg.command("Taxi"); let b = egg.top as! Taxi; await until("aus dem Gedächtnis") { !b.call.isEmpty }; XCTAssertEqual(asked.count, 1); b.press(); XCTAssertEqual(rung.count, 1); egg.guardian.on = false; egg.guardian.calls = false
    }
    func testAnotherTown() async {
        serve([item(46.95, 7.44, ["name": "Bärentaxi", "phone": "+41 31 111 22 33"])]); egg.command("Taxi in Bern"); let a = egg.top as! Taxi; await until("Bern") { a.call.count == 1 }; XCTAssertEqual(asked.count, 1); XCTAssertTrue(asked[0].removingPercentEncoding!.contains("46.95,7.45")); XCTAssertTrue(a.gist!.contains("vom Zentrum")); XCTAssertFalse(a.gist!.contains("Du bist"))
    }
    /// An address from yesterday is never given out as the present one.
    func testOldPlace() {
        let n = Date(); XCTAssertEqual([0, 200, 400, 7300, 90_000, 400_000].map { Taxi.old(n.addingTimeInterval(-$0), n) }, ["", "", "vor 6 min", "vor 2 h", "vor 25 h", "vor 4 Tagen"])
        let a = Taxi.sample(egg); XCTAssertTrue(a.gist!.contains("Du bist hier: Musterstrasse 12")); a.seen = n.addingTimeInterval(-7300); XCTAssertFalse(a.gist!.contains("Du bist hier")); XCTAssertTrue(a.gist!.contains("Zuletzt, vor 2 h")); a.heard("Taxi in Bern"); a.heard("hier"); XCTAssertFalse(a.busy)
    }
    func testServerTrouble() async {
        Taxi.wire = { [unowned self] u in asked.append(u); if asked.count == 1 { throw EggError.server(504) }; return ["elements": [[String: Any]]()] }
        egg.command("Taxi"); let a = egg.top as! Taxi; await until("Fehler") { !a.trouble.isEmpty }; XCTAssertEqual(asked.count, 2); XCTAssertNil(a.at)          // the second server's «nothing» proves nothing
        asked = ["x"]; let l = town; Taxi.wire = { [unowned self] u in asked.append(u); if u.hasPrefix(Cabs.servers[0]) { throw EggError.server(429) }; return ["elements": l] }; a.press(); await until("zweiter Server") { a.call.count == 3 }
        Taxi.wire = { _ in throw EggError.offline }; egg.home(); egg.open("ride"); let b = egg.top as! Taxi; await until("gemerkt") { b.call.count == 3 }
        try? FileManager.default.removeItem(at: Vault.url("taxis.json")); serve([]); egg.home(); egg.open("ride"); let c = egg.top as! Taxi; await until("leer") { c.at != nil }; XCTAssertEqual(c.gist, "Kein Taxi eingetragen.")
    }
    func testTaps() async {
        serve(town); egg.open("ride"); let a = egg.top as! Taxi; await until("geladen") { !a.call.isEmpty }; a.next(); _ = egg.render(); XCTAssertTrue(a.page == .list); egg.tap(CGPoint(x: 233, y: 200)); XCTAssertEqual(a.pick?.name, "Taxi Fern"); XCTAssertTrue(a.page == .call); XCTAssertTrue(rung.isEmpty)
        XCTAssertTrue(a.back()); XCTAssertTrue(a.page == .list); a.next(); _ = egg.render(); egg.tap(CGPoint(x: 233, y: 132)); XCTAssertTrue(a.page == .map); XCTAssertEqual(a.pick?.name, "Taxistand"); _ = egg.render(); a.press(); XCTAssertTrue(a.page == .call); a.press(); XCTAssertTrue(rung.isEmpty)
    }
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        func shot(_ n: String) throws { egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/taxi-\(n).png")) }
        func fill(_ l: [[String: Any]], _ rough: Double = 400, _ f: (Taxi) throws -> Void) throws { let a = Taxi(egg); a.demo = true; a.me = Place.zurich; a.rough = rough; a.street = "Bahnhofstrasse 43"; a.town = "Zürich"; a.show(try Cabs.parse(["elements": l]), Date()); a.demo = false; egg.home(); egg.open(a, id: "ride"); try f(a); egg.home() }
        try fill(town) { a in try shot("1-anrufen"); a.next(); try shot("2-liste"); a.next(); try shot("3-liste2"); a.pick = a.call.last; a.page = .call; try shot("4-tixi") }
        try fill([item(47.40, 8.55, ["name": "Seemobil Personenbeförderung und Flughafentransfer Zürichsee", "phone": "+49 7531 8130308", "opening_hours": "Mo-Fr 06:00-22:00; Sa,Su 08:00-24:00; PH off"])], 30) { a in a.street = "Untere Zollikerstrasse 127a"; a.town = "Herrliberg-Feldmeilen"; try shot("5-lang"); a.next(); try shot("6-einer") }
        try fill([item(47.379, 8.542, [:])]) { a in try shot("7-nur-stand"); a.next(); a.next(); try shot("8-karte-ohne-bild") }; try fill([]) { _ in try shot("9-nichts") }; try fill([item(47.378, 8.541, ["name": "Tixi Zürich", "phone": "+41 44 111 22 44"])]) { _ in try shot("10-nur-tixi") }
        for (k, v) in [("11-sucht", ""), ("12-offline", "Kein Netz."), ("13-ort", "Ich weiss nicht, wo du bist. Sag zum Beispiel «Taxi in Bern».")] { let a = Taxi(egg); a.busy = v.isEmpty; a.trouble = v; egg.open(a); try shot(k); egg.home() }
        try fill([item(47.378, 8.541, ["name": "Taxi Teuer", "phone": "+41 900 123 456"]), item(47.3775, 8.5418, [:])]) { a in try shot("16-teuer-start"); a.next(); try shot("17-teuer-liste"); a.pick = a.odd[0]; a.page = .call; try shot("18-teuer") }
        try fill(town) { a in a.seen = Date().addingTimeInterval(-7300); try shot("19-alter-ort"); egg.worn = true; a.seen = Date(); try shot("20-hals"); a.next(); try shot("21-hals-liste"); a.page = .list; a.sheet = 9; a.next(); try shot("22-hals-karte"); egg.worn = false }
        egg.open(Taxi.sample(egg)); try shot("14-beispiel"); egg.home(); let a = Taxi(egg); a.spot = .init(name: "La Chaux-de-Fonds", region: "Neuenburg", lat: 47.1, lon: 6.83); a.demo = true; a.me = CLLocation(latitude: 47.1, longitude: 6.83); a.show([Cab(name: "Taxi Bleu", phone: "+41321112233", shown: "032 111 22 33", lat: 47.11, lon: 6.84)], Date().addingTimeInterval(-5 * 86400)); a.demo = false; egg.open(a); try shot("15-andere-stadt")
    }
    /// The real register, once for Zürich and once for Bern; nothing is dialled.
    func testLiveTaxis() async throws {
        Egg.testing = false; defer { Egg.testing = true }; egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .wifi; egg.silent = true
        let a = Taxi(egg); egg.open(a, id: "ride"); await until("echte Taxis", 45) { a.at != nil || !a.trouble.isEmpty }; print("LIVE Taxi: \(a.trouble) \(a.call.count) mit Nummer, \(a.stands.count) Stände; \(a.call.prefix(3).map { "\($0.name) \($0.shown ?? "")" }); ± \(Int(a.rough)) m"); XCTAssertNotNil(a.at, a.trouble); XCTAssertFalse(a.call.isEmpty)
        for _ in 0..<30 where a.town.isEmpty { try await Task.sleep(for: .milliseconds(200)) }; let out = ProcessInfo.processInfo.environment["SHOTS"]; func shot(_ n: String) throws { if let out { egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/taxi-live-\(n).png")) } }
        try shot("1"); a.next(); try shot("2"); a.page = .list; a.sheet = 9; a.next(); let t = Date(); while -t.timeIntervalSinceNow < 12, a.zoom.shots.isEmpty || a.zoom.moving || a.zoom.loading { egg.step(); try await Task.sleep(for: .milliseconds(50)) }; try shot("3-karte")
        egg.command("Taxi in Bern"); let b = egg.top as! Taxi; await until("Bern", 45) { b.at != nil || !b.trouble.isEmpty }; print("LIVE Bern: \(b.trouble) \(b.call.map { "\($0.name) \($0.shown ?? "")" }), \(b.stands.count) Stände"); XCTAssertNotNil(b.at, b.trouble); try shot("4-bern"); XCTAssertTrue(rung.isEmpty); egg.home()
    }
}

import CoreLocation
import XCTest
@testable import ZitroEi

@MainActor final class MapTests: XCTestCase {
    var egg: Egg!; let mid = CGPoint(x: 233, y: 233), here = CLLocationCoordinate2D(latitude: 47.377, longitude: 8.5417)
    override func setUp() async throws { Vault.folder = "test"; Vault.set("find-help.json", [String]()); Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .wifi }
    override func tearDown() async throws { Nearest.wire = nil; Nearest.dialer = nil }
    private func until(_ s: Double, _ ok: () -> Bool) async -> Bool { let t = Date(); while -t.timeIntervalSinceNow < s { if ok() { return true }; try? await Task.sleep(for: .milliseconds(30)) }; return ok() }
    private func pin(_ id: String, _ la: Double, _ lo: Double) -> Pin { Pin(id: id, lat: la, lon: lo, name: "Ort \(id)", line: "100 m") }
    private func draw() { egg.dirty = true; XCTAssertNotNil(egg.render()) }
    private func touch(_ p: CGPoint, _ q: CGPoint? = nil) { egg.touch(.began(p)); if let q { for i in 1...10 { let k = CGFloat(i) / 10; egg.touch(.moved(CGPoint(x: p.x + (q.x - p.x) * k, y: p.y + (q.y - p.y) * k))) } }; egg.touch(.ended(q ?? p)) }

    /// One finger that stays picks, one that moves shifts the map; the field and a second touch open.
    func testFingers() {
        var opened: [String] = []; let a = MapPage(egg, "Probe", [pin("a", 47.379, 8.5417), pin("b", 47.375, 8.5440)], me: here) { opened.append($0) }; egg.open(a); draw(); XCTAssertEqual(a.map.drawn.count, 2); for p in a.map.drawn { XCTAssertLessThan(hypot(p.x - 233, p.y - 233), 200); XCTAssertLessThan(p.y, 318, "nothing lies under the field") }
        touch(a.map.drawn[1]); XCTAssertEqual(a.map.pick, "b"); XCTAssertEqual(opened, []); draw(); XCTAssertTrue(egg.canvas.said.contains("Ort b")); touch(CGPoint(x: 233, y: 360)); XCTAssertEqual(opened, ["b"]); touch(a.map.drawn[1]); XCTAssertEqual(opened, ["b", "b"])
        let lon = a.map.zoom.cam.lon; touch(mid, CGPoint(x: 333, y: 233)); XCTAssertLessThan(a.map.zoom.cam.lon, lon); XCTAssertEqual(opened.count, 2); XCTAssertEqual(a.map.pick, "b"); let was = a.map.zoom.cam.lon
        a.map.show([pin("a", 47.379, 8.5417), pin("c", 47.3, 8.5)], me: here); XCTAssertEqual(a.map.zoom.cam.lon, was, "somebody looks elsewhere"); XCTAssertNil(a.map.pick, "what is gone is not chosen")
        let z = a.map.zoom.cam.z; XCTAssertTrue(egg.pinch(.began(mid, 300))); _ = egg.pinch(.moved(mid, 30)); _ = egg.pinch(.ended); XCTAssertGreaterThan(a.map.zoom.cam.z, z); for _ in 0..<9 { _ = egg.pinch(.began(mid, 300)); _ = egg.pinch(.moved(mid, 30)); _ = egg.pinch(.ended) }; XCTAssertEqual(a.map.zoom.cam.z, MapView.most, accuracy: 0.01, "out to the globe, and no further"); draw(); XCTAssertLessThan(a.map.zoom.gaze.r, 233)
        egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top === a, "first back to the view"); XCTAssertFalse(a.map.zoom.away); XCTAssertTrue(a.map.heard("Zoom raus")); XCTAssertTrue(a.map.zoom.away); XCTAssertFalse(a.map.heard("Wie spät ist es?")); XCTAssertTrue(a.back()); egg.keyDown(.c); egg.keyUp(.c); XCTAssertFalse(egg.top === a)
    }
    /// Two fingers zoom in and out in every program that has a map, and «back» leads to the view before it leaves the page.
    func testZoomEverywhere() {
        func both(_ n: String, _ m: MapView?) { guard let m else { XCTFail(n); return }; draw(); let z = m.zoom.cam.z; XCTAssertTrue(egg.pinch(.began(mid, 100)), n); _ = egg.pinch(.moved(mid, 200)); _ = egg.pinch(.ended); XCTAssertLessThan(m.zoom.cam.z, z, n); for _ in 0..<12 { _ = egg.pinch(.began(mid, 300)); _ = egg.pinch(.moved(mid, 60)); _ = egg.pinch(.ended) }; XCTAssertEqual(m.zoom.cam.z, MapView.most, accuracy: 0.01, n); draw(); XCTAssertTrue(egg.top.back(), n); XCTAssertEqual(m.zoom.cam.z, z, accuracy: 0.01, n); XCTAssertNotNil(egg.top.mapView, n) }
        let f = Nearest.sample(egg); egg.open(f); f.heard("Karte"); both("Finden", f.mapView); egg.home(); let t = Taxi.sample(egg); egg.open(t); t.heard("Karte"); both("Taxi", t.mapView); egg.home(); let u = Tour.sample(egg); egg.open(u, look: true); u.page = 1; both("Ausflug", u.mapView); egg.home(); let e = Events.sample(egg); egg.open(e); e.chart(nil); both("Anlässe", egg.top.mapView)
    }
    /// The button goes from pin to pin, and a list in a new order does not change the choice.
    func testOrder() {
        let m = MapView(egg), l = [pin("a", 47.379, 8.54), pin("b", 47.375, 8.55), pin("c", 47.37, 8.53)]; m.show(l, me: here); m.next(); XCTAssertEqual(m.pick, "a"); m.next(); XCTAssertEqual(m.pick, "b"); let c = m.zoom.cam; m.show(l.reversed(), me: here); XCTAssertEqual(m.chosen?.name, "Ort b"); XCTAssertEqual(m.zoom.cam.lat, c.lat); m.next(); XCTAssertEqual(m.pick, "a")
        m.show([], me: nil); XCTAssertNil(m.chosen); m.next(); m.choose("x"); XCTAssertNil(m.pick)
    }
    /// Twelve at the same spot, and places from Geneva to St. Moritz.
    func testCrowdAndCountry() {
        let a = MapPage(egg, "Viele", (0..<12).map { pin("\($0)", 47.377, 8.5417) }, me: here); egg.open(a); draw(); let d = a.map.drawn; XCTAssertEqual(d.count, 12); for i in d.indices { for j in 0..<i { XCTAssertGreaterThan(hypot(d[i].x - d[j].x, d[i].y - d[j].y), 20, "\(i) \(j)") } }
        egg.leave(); let b = MapPage(egg, "Schweiz", [pin("g", 46.2, 6.14), pin("m", 46.5, 9.84), pin("b", 47.56, 7.59)]); egg.open(b); draw(); XCTAssertEqual(b.map.drawn.count, 3); for p in b.map.drawn { XCTAssertLessThan(hypot(p.x - 233, p.y - 233), 215) }
        egg.worn = true; b.map.step(); draw(); for p in b.map.drawn { XCTAssertGreaterThan(p.y, 130, "around the neck the field is at the top") }; egg.worn = false
    }
    /// What may be read by a service or known to an AI is up to the program that opens the map.
    func testPrivate() {
        XCTAssertFalse(MapPage(egg, "x", []).shares); XCTAssertTrue(MapPage(egg, "x", [], shares: true).shares); let s = MapPage(egg, "x", [pin("a", 47, 8)], shares: true, sealed: true); XCTAssertFalse(s.shares); XCTAssertTrue(s.sealed); XCTAssertNil(s.knows); XCTAssertTrue(s.more(nil).secret)
    }
    /// Events in one town share a pin; a touch lists them, one alone opens.
    func testEvents() {
        let e = Events.sample(egg); egg.open(e); e.chart(nil); let m = egg.top as! MapPage; draw(); XCTAssertLessThan(m.map.pins.count, e.rows.count); let many = m.map.pins.first { $0.line.hasSuffix("Anlässe") }!, one = m.map.pins.first { !$0.line.hasSuffix("Anlässe") }!; XCTAssertEqual(m.map.note, "Beispiel"); XCTAssertTrue(m.shares)
        m.map.choose(many.id); m.press(); XCTAssertTrue(egg.top === e); XCTAssertEqual(e.stage, .list); draw(); _ = e.back(); XCTAssertEqual(e.stage, .overview); e.heard("Karte"); let n = egg.top as! MapPage; n.map.choose(one.id); n.press(); XCTAssertEqual(e.stage, .detail); XCTAssertEqual(e.sel?.title, one.name); XCTAssertTrue(e.more(nil).acts.contains { $0.name == "Auf der Karte" })
    }

    // ---- toilets, fountains, help
    private func el(_ la: Double, _ t: [String: String]) -> [String: Any] { ["lat": la, "lon": 8.5417, "tags": t] }
    func testHelpWords() {
        for (t, k) in [("Wo ist das nächste WC?", "WC"), ("öffentliche Toiletten", "WC"), ("Ich muss dringend aufs WC", "WC"), ("Toilette", "WC"), ("Brunnen in der Nähe", "Brunnen"), ("Wo gibt es hier Trinkwasser?", "Trinkwasser"), ("Polizei", "Polizei"), ("Wo ist die nächste Polizeistation?", "Polizei"), ("Spital", "Spital"), ("Notfall", "Spital"), ("Ich brauche einen Arzt", "Arzt"), ("medizinische Versorgung in der Nähe", "Arzt"), ("Ich brauche einen Zahnarzt", "Zahnarzt"), ("Notfallsammelpunkte", "Notfalltreffpunkt"), ("Wo ist der nächste Notfalltreffpunkt?", "Notfalltreffpunkt"), ("Sammelplatz in der Nähe", "Notfalltreffpunkt"), ("Wo hat es hier einen Defibrillator?", "Defibrillator"), ("Glascontainer in der Nähe", "Sammelstelle"), ("Kinderarzt", "Kinderarzt")] { XCTAssertTrue(Wish.takes(t), t); XCTAssertEqual(Wish(t)?.what.name, k, t); XCTAssertEqual(Wish(t)?.streets, [], t) }
        for t in ["Arzt anrufen", "Erinnere mich an den Arzt", "Termin beim Zahnarzt", "Was macht die Polizei?", "Ich muss morgen zum Arzt", "Wie funktioniert ein Defibrillator?", "Aufgabe Altglas entsorgen", "Ich brauche Brot"] { XCTAssertFalse(Wish.takes(t), t) }
        for l in Nearest.picks { for x in l { XCTAssertEqual(Wish("\(x.0) in der Nähe")?.what.name, x.0) } }
    }
    func testFacts() {
        func f(_ t: [String: String]) -> String { Nearby.facts(t) }
        XCTAssertEqual(f(["amenity": "toilets", "fee": "no", "wheelchair": "yes"]), "gratis, rollstuhlgängig"); XCTAssertEqual(f(["amenity": "toilets", "fee": "yes", "charge": "1 CHF"]), "1 CHF"); XCTAssertEqual(f(["amenity": "fountain"]), "ob trinkbar, unbekannt"); XCTAssertEqual(f(["amenity": "fountain", "drinking_water": "yes"]), "Trinkwasser"); XCTAssertEqual(f(["amenity": "drinking_water", "drinking_water": "no"]), "nicht trinkbar")
        XCTAssertEqual(f(["amenity": "hospital"]), "Notfall unbekannt"); XCTAssertEqual(f(["amenity": "hospital", "emergency": "yes"]), "mit Notfall"); XCTAssertEqual(f(["emergency": "assembly_point"]), "Sammelplatz für Evakuation")
    }
    /// Only water that is known to be good; near before known hours; and without a network the last answer with its date.
    func testHelp() async {
        let water = ["elements": [el(47.3771, ["amenity": "fountain"]), el(47.3780, ["amenity": "fountain", "drinking_water": "no"]), el(47.3790, ["amenity": "fountain", "drinking_water": "yes", "name": "Gut"])]]; Nearest.wire = { _ in water }
        egg.command("Wo gibt es hier Trinkwasser?"); let a = egg.top as! Nearest; var ok = await until(4) { a.step.isEmpty && !a.all.isEmpty }; XCTAssertTrue(ok); XCTAssertEqual(a.all.map(\.name), ["Gut"]); a.look("Brunnen in der Nähe"); ok = await until(4) { a.step.isEmpty && a.all.count == 3 }; XCTAssertTrue(ok); draw()
        let wc = ["elements": [el(47.3771, ["amenity": "toilets", "fee": "no"]), el(47.3785, ["amenity": "toilets", "opening_hours": "24/7"]), el(47.3770, ["amenity": "toilets", "access": "private"]), el(47.3762, ["amenity": "toilets", "opening_hours": "Mo-Su off"])]]; Nearest.wire = { _ in wc }
        a.look("WC"); ok = await until(4) { a.step.isEmpty && !a.all.isEmpty }; XCTAssertTrue(ok); XCTAssertEqual(a.all.map(\.lat), [47.3771, 47.3785, 47.3762]); XCTAssertNil(a.all[0].price)
        a.next(); XCTAssertEqual(a.page, .map); draw(); XCTAssertNotNil(a.mapView); a.next(); XCTAssertEqual(a.i, 0); a.next(); XCTAssertEqual(a.i, 1); a.press(); XCTAssertEqual(a.page, .one); XCTAssertNil(a.mapView); a.page = .list; Nearest.wire = { _ in throw EggError.offline }; a.look("WC"); ok = await until(4) { a.step.isEmpty }; XCTAssertTrue(ok); XCTAssertEqual(a.all.count, 3); XCTAssertTrue(a.gist!.contains("Kein Netz, Stand")); draw(); a.look("Polizei"); ok = await until(4) { a.step.isEmpty }; XCTAssertEqual(a.trouble, "Kein Netz")
    }
    /// The second, wider question fails: the one place that is near stays.
    func testNearStays() async {
        let l = ["elements": [el(47.3771, ["amenity": "toilets"])]]; Nearest.wire = { if $0.contains("500%2C") && !$0.contains("1500") { return l }; throw EggError.server(504) }; egg.command("WC"); let a = egg.top as! Nearest; let ok = await until(4) { a.step.isEmpty }; XCTAssertTrue(ok); XCTAssertEqual(a.all.count, 1); XCTAssertEqual(a.trouble, "")
    }
    /// The number is said first, and only a touch on it calls.
    func testUrgent() async {
        var rung: [URL] = []; Nearest.dialer = { rung.append($0) }; let l = ["elements": [el(47.40, ["amenity": "hospital", "emergency": "yes", "name": "Spital Muster"])]]; Nearest.wire = { _ in l }; egg.command("Spital"); let a = egg.top as! Nearest; let ok = await until(4) { a.step.isEmpty && !a.all.isEmpty }; XCTAssertTrue(ok); XCTAssertTrue(a.gist!.hasPrefix("Im Notfall: 144 oder 112. Spital Muster, mit Notfall")); draw(); XCTAssertTrue(rung.isEmpty)
        a.press(); a.next(); a.next(); a.press(); XCTAssertTrue(rung.isEmpty); let c = a.more(nil).acts[0]; XCTAssertEqual(c.name, "144"); c.act(); XCTAssertEqual(rung, [URL(string: "tel:144")!])
    }
    /// The empty page: what one needs most often, to touch.
    func testPicks() async {
        let l = ["elements": [el(47.3771, ["amenity": "toilets"])]]; var asked = ""; Nearest.wire = { asked = $0.removingPercentEncoding!; return l }; egg.open("find"); let a = egg.top as! Nearest; draw(); a.next(); XCTAssertEqual(a.sheet, 1); a.next(); draw(); egg.tap(CGPoint(x: 133, y: 221)); let ok = await until(4) { !a.all.isEmpty }; XCTAssertTrue(ok); XCTAssertEqual(a.wish?.what.name, "WC"); XCTAssertTrue(asked.contains("toilets")); XCTAssertTrue(a.back()); XCTAssertNil(a.wish); XCTAssertFalse(a.back())
    }
    /// The real register around Zürich; nothing but the place and the kind goes there.
    func testLive() async throws {
        var found = 0
        for t in ["WC", "Trinkwasser", "Brunnen", "Polizei", "Spital", "Arzt", "Kinderarzt", "Zahnarzt", "Tierarzt", "Defibrillator", "Notfalltreffpunkt", "Sammelstelle"] {
            let w = Wish("\(t) in der Nähe")!, p = CLLocation(latitude: 47.3815, longitude: 8.5315); var l: [Place1] = [], reach = 0
            for r in w.what.reach { reach = r; let j: [String: Any]; try await Task.sleep(for: .seconds(3)); do { let q = Nearby.query(w, 47.3815 + (t == "Brunnen" ? 0.001 : 0), 8.5315, r).addingPercentEncoding(withAllowedCharacters: .alphanumerics)!; if let a = try? await egg.net.json(Cabs.servers[1] + q) { j = a } else { j = try await egg.net.json(Cabs.servers[0] + q) } } catch { print("LIVE \(t): \(error)"); continue }; l = Nearby.sort(try Nearby.parse(j, w), w, from: p, at: Date()); if l.filter({ Nearby.fits($0, w) }).count >= 3 { break } }
            print("LIVE \(t) (\(reach) m): \(l.count), " + l.prefix(4).map { "\($0.name) \(Int($0.spot.distance(from: p))) m [\($0.about)]" }.joined(separator: " | ")); if l.isEmpty { print("LIVE leer: \(t)") } else { found += 1 }
        }
        if found == 0 { throw XCTSkip("kein Netz") }; XCTAssertGreaterThan(found, 8)
    }
    /// SHOTS: the folder. The real maps under the examples of the four programs.
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; egg.timeout = 1e6; egg.silent = true; defer { Egg.testing = true }
        func map(_ n: String, _ a: App) async throws { Egg.testing = false; let t = Date(); while -t.timeIntervalSinceNow < 20, let m = egg.top.mapView, m.zoom.shots.isEmpty || m.zoom.moving || m.zoom.loading { egg.step(); try await Task.sleep(for: .milliseconds(50)) }; Egg.testing = true; egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/karte-\(n)\(egg.worn ? "-hals" : "").png")) }
        for w in [false, true] { egg.worn = w
            egg.home(); let f = Nearest.sample(egg); egg.open(f); f.heard("Karte"); try await map("finden", f); f.next(); try await map("finden-eins", f); egg.home(); let t = Taxi.sample(egg); egg.open(t); t.page = .list; t.sheet = 9; t.next(); try await map("taxi", t)
            egg.home(); let u = Tour.sample(egg); egg.open(u, look: true); u.page = 1; draw(); try await map("ausflug", u); egg.home(); let e = Events.sample(egg); egg.open(e); e.chart(nil); try await map("anlaesse", e); egg.home(); let n = Nearest(egg); egg.open(n); try await map("auswahl", n); n.next(); try await map("auswahl2", n); for k in ["WC", "Spital", "Notfalltreffpunkt"] { egg.home(); let h = Nearest.help(egg, k); egg.open(h); try await map("hilfe-\(k)", h); h.page = .one; try await map("hilfe-\(k)-eins", h); h.page = .list; h.heard("Karte"); try await map("hilfe-\(k)-karte", h) } }
        egg.worn = false
    }
}

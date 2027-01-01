import XCTest
import CoreLocation
@testable import ZitroEi

/// Answers instead of the image service and the chat.
private final class Fake: URLProtocol {
    nonisolated(unsafe) static var status = 200, reply = Data(), asked: (URLRequest, Data)?, chats = false
    override class func canInit(with r: URLRequest) -> Bool { r.url?.path.hasSuffix("images/edits") == true || chats && r.url?.path.hasSuffix("chat/completions") == true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var d = Data(); if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 65536); while true { let n = s.read(&b, maxLength: b.count); if n <= 0 { break }; d.append(contentsOf: b.prefix(n)) }; s.close() }
        Self.asked = (request, d); client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: Self.reply); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor final class FlowTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Bank.tx = []; Mati.waiting = []; Mati.boards = []; Mati.demo = false; egg = Egg() }
    private func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private func until(_ s: Double, _ n: String, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { await wait(0.05) }; XCTAssertTrue(f(), n) }
    private func hold(_ p: CGPoint = CGPoint(x: 233, y: 233)) async { _ = egg.render(); egg.touch(.began(p)); await wait(egg.top.patience + 0.1); egg.step() }

    /// Every button wakes the dark egg, and that press does nothing else, however the fingers follow each other.
    func testEveryButtonWakes() async {
        for k in [Key.a, .b, .c] { egg.open("tasks"); egg.sleep(); egg.keyDown(k); XCTAssertFalse(egg.asleep); await wait(0.6); egg.keyUp(k); XCTAssertTrue(egg.top is Tasks); XCTAssertFalse(egg.listening) }
        egg.sleep(); egg.keyDown(.b); egg.keyDown(.c); await wait(0.7); egg.keyUp(.b); egg.keyUp(.c); XCTAssertFalse(egg.asleep); XCTAssertTrue(egg.top is Tasks)
        egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top is Home)                                                   // afterwards they work as always
    }
    /// Twice on the front button reads the screen; once still does what it always did, only a moment later, and never in another program.
    func testFrontButtonTwice() async {
        func tap() { egg.keyDown(.a); egg.keyUp(.a) }
        egg.open("tasks"); let a = egg.top as! Tasks; a.list = [Item(t: "Alt", done: true), Item(t: "Neu")]
        _ = egg.render(); tap(); tap(); await wait(0.4); XCTAssertEqual(a.list.count, 2); XCTAssertEqual(egg.sound.last, "Eine Aufgabe: Neu.")          // read, nothing cleared
        tap(); XCTAssertEqual(a.list.count, 2); await wait(0.45); XCTAssertEqual(a.list.map(\.t), ["Neu"])
        a.list = [Item(t: "Alt", done: true)]; tap(); egg.open("timer"); await wait(0.45); XCTAssertEqual(a.list.count, 1); XCTAssertTrue(egg.clock.list.isEmpty)
        egg.open("tasks"); let b = egg.top as! Tasks; b.list = [Item(t: "Alt", done: true)]; tap(); egg.keyDown(.b); XCTAssertTrue(b.list.isEmpty); egg.keyUp(.b)     // another button does not overtake it
        egg.open("auth"); _ = egg.render(); tap(); tap(); await wait(0.4); XCTAssertEqual(egg.sound.last, "Eine Aufgabe: Neu.")          // codes stay silent
        egg.home(); tap(); egg.keyDown(.a); await wait(0.5); XCTAssertTrue(egg.listening); egg.keyUp(.a); await until(3, "zugehört") { !egg.thinking }
    }
    /// The second of two clicks never reaches what lies below the thing the first one ended.
    func testSecondClickFallsNowhere() async {
        func tap() { egg.keyDown(.a); egg.keyUp(.a) }
        egg.open("tasks"); let a = egg.top as! Tasks; a.list = [Item(t: "Alt", done: true), Item(t: "Neu")]
        egg.sleep(); tap(); XCTAssertFalse(egg.asleep); tap(); await wait(0.45); XCTAssertEqual(a.list.count, 2); XCTAssertEqual(egg.sound.last, "Eine Aufgabe: Neu.")          // out of the dark: wakes, then reads
        egg.lay(Wheel(egg, "Rad", [Act("✅", "Eins") {}])); tap(); XCTAssertTrue(egg.top === a); tap(); await wait(0.45); XCTAssertEqual(a.list.count, 2)
        egg.open("calls"); let c = Call(egg, "Mama"); c.demo = true; c.state = .end; egg.open(c); tap(); tap(); await wait(0.45); XCTAssertTrue(egg.top is Contacts)          // not called again
        egg.open("tasks"); let b = egg.top as! Tasks; b.list = [Item(t: "Alt", done: true), Item(t: "Neu")]; _ = egg.render(); tap(); egg.touch(.began(CGPoint(x: 233, y: 233))); XCTAssertEqual(b.list.count, 1); egg.touch(.ended(CGPoint(x: 233, y: 233)))      // the glass does not overtake a click
        egg.home(); tap(); egg.sleep(); await wait(0.45); XCTAssertTrue(egg.asleep)
    }
    func testWhatIsSaidTwice() {
        egg.open("timer"); XCTAssertEqual(egg.top.gist, "5 Minuten. Einmal drücken startet den Timer."); (egg.top as! TimerApp).start(61, "Ei"); XCTAssertTrue(["Ei: noch eine Minute eine Sekunde.", "Ei: noch eine Minute."].contains(egg.top.gist)); egg.clock.list = []
        egg.open("alarm"); (egg.top as! AlarmApp).add(6, 45, [1, 2, 3, 4, 5]); XCTAssertEqual(egg.top.gist, "Wecker um 06:45 Uhr, an, jeden Werktag."); egg.clock.list = []
        Mati.boards = [.init(code: "eins-zwei-drei", origin: "http://127.0.0.1:8")]; egg.open("mati"); XCTAssertFalse(egg.top.gist?.contains("zwei") ?? true); Mati.boards = []
        XCTAssertEqual([0, 1, 60, 3600, 7380].map(Words.lasts), ["0 Sekunden", "eine Sekunde", "eine Minute", "eine Stunde", "2 Stunden 3 Minuten"])
    }
    // ---- the case turned round and worn
    private func view(_ s: Side) -> EggView { let v = EggView(egg), w = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874)); v.frame = CGRect(x: 0, y: 110, width: 402, height: 600); w.addSubview(v); w.isHidden = false; v.show(s, still: true); v.layoutIfNeeded(); return v }
    private func spot(_ v: EggView, _ s: Scenery, _ n: String, _ k: CGFloat) -> CGPoint { let p = s.keys[n]!; return CGPoint(x: v.bounds.midX + p[0] * k, y: v.bounds.midY - p[1] * k) }
    func testEveryPictureIsThere() {
        for n in ["front", "back", "neck"] + stride(from: Scenery.step, to: 360, by: Scenery.step).filter({ $0 != 180 }).map({ String(format: "turn%03d", $0) }) {
            XCTAssertNotNil(Scenery.all[n], n); XCTAssertNotNil(Plate.shared.picture(n, dark: false, lamp: nil, down: ""), n); XCTAssertNotNil(Plate.shared.picture(n, dark: true, lamp: .red, down: ""), n) }
        for (n, l) in [("front", "abcs"), ("back", "bcs"), ("neck", "abcs")] { for k in l { for d in ["day", "night"] { XCTAssertNotNil(Bundle.main.url(forResource: (n == "front" ? "" : n + "-") + d + "_\(k)", withExtension: "png"), "\(n) \(k)") } } }
    }
    func testQuadThereAndBack() {
        let q = Quad([CGPoint(x: 10, y: 20), CGPoint(x: 210, y: 35), CGPoint(x: 190, y: 160), CGPoint(x: 30, y: 150)])
        for (u, p) in [(CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 20)), (CGPoint(x: 1, y: 0), CGPoint(x: 210, y: 35)), (CGPoint(x: 1, y: 1), CGPoint(x: 190, y: 160)), (CGPoint(x: 0, y: 1), CGPoint(x: 30, y: 150))] { let r = q.out(u); XCTAssertEqual(r.x, p.x, accuracy: 1e-6); XCTAssertEqual(r.y, p.y, accuracy: 1e-6) }
        let l = CALayer(), h = CALayer(); h.addSublayer(l); l.anchorPoint = .zero; l.bounds = CGRect(x: 0, y: 0, width: 466, height: 466); l.transform = q.transform(466)
        for u in [CGPoint(x: 0.3, y: 0.8), CGPoint(x: 0.9, y: 0.1)] { let b = q.into(q.out(u)), c = l.convert(CGPoint(x: u.x * 466, y: u.y * 466), to: h), e = q.out(u); XCTAssertEqual(b.x, u.x, accuracy: 1e-6); XCTAssertEqual(b.y, u.y, accuracy: 1e-6); XCTAssertEqual(c.x, e.x, accuracy: 0.01); XCTAssertEqual(c.y, e.y, accuracy: 0.01) }
    }
    func testButtonsFromBehindAndOnTheNeck() {
        let f = view(.front); f.mm = 6; for (n, r) in [("a", EggView.Role.key(.a)), ("b", .key(.b)), ("c", .key(.c)), ("s", .slide)] { XCTAssertEqual(f.role(spot(f, Scenery.all["front"]!, n, 6)), r, n) }; XCTAssertFalse(egg.worn)
        let b = view(.back); b.mm = 6; let s = Scenery.all["back"]!; XCTAssertLessThan(s.keys["b"]![0], 0); for (n, r) in [("b", EggView.Role.key(.b)), ("c", .key(.c)), ("s", .slide)] { XCTAssertEqual(b.role(spot(b, s, n, 6)), r, n) }
        XCTAssertEqual(b.role(CGPoint(x: b.bounds.midX, y: b.bounds.midY)), .none); XCTAssertTrue(b.glass.isHidden)
        // worn: the case stands on its head, so its left button is at the wearer's right, and the picture's upper edge is at the front button
        let w = view(.neck), z = Scenery.all["neck"]!; XCTAssertTrue(egg.worn); let p = z.screen!.map { CGPoint(x: $0[0], y: $0[1]) }; XCTAssertLessThan(p[0].y, p[3].y); XCTAssertGreaterThan(p[0].x, p[1].x)
        let k = w.shell.frame.width / 80; XCTAssertGreaterThanOrEqual(w.shell.frame.width, 402); XCTAssertLessThanOrEqual(w.convert(w.shell.frame, to: nil).minY, 0); XCTAssertGreaterThanOrEqual(w.convert(w.shell.frame, to: nil).maxY, 874)
        XCTAssertGreaterThan(z.keys["c"]![0], 0); for (n, r) in [("a", EggView.Role.key(.a)), ("b", .key(.c)), ("c", .key(.b)), ("s", .slide)] { XCTAssertEqual(w.role(spot(w, z, n, k)), r, n) }
        w.show(.front, still: true); XCTAssertFalse(egg.worn)
    }

    // ---- where the towers say one is
    func testCellsGiveAnHonestCircle() throws {
        let u = try XCTUnwrap(Bundle(for: FlowTests.self).url(forResource: "masts", withExtension: "json")), (n, l) = Cells.masts(try Data(contentsOf: u), "Swisscom"); XCTAssertGreaterThan(n, 60); XCTAssertGreaterThan(l.count, 15); XCTAssertLessThan(l.count, n)
        var inside = 0, all = 0, off: [Double] = []
        for i in -8...8 { for j in -8...8 { let p = CLLocation(latitude: 47.391 + Double(i) * 0.0012, longitude: 8.045 + Double(j) * 0.0018), c = Cells.hear(p, l); guard let f = Cells.locate(c) else { continue }; all += 1; let d = p.distance(from: f.place); off.append(d); if d <= f.radius { inside += 1 }
            XCTAssertLessThanOrEqual(c.count, 6); XCTAssertEqual(c.map(\.dBm), c.map(\.dBm).sorted(by: >)); XCTAssertEqual(Cells.hear(p, l).map(\.dBm), c.map(\.dBm)) } }
        let part = Double(inside) / Double(all); print("LIVE Funkzellen Aarau: \(all) Orte, Mitte \(Int(off.sorted()[all / 2])) m daneben, im Kreis \(Int(part * 100)) %"); XCTAssertEqual(all, 289); XCTAssertGreaterThan(part, 0.65); XCTAssertLessThan(part, 0.97); XCTAssertNil(Cells.locate([]))
    }
    func testWhereAmI() {
        egg.command("Wo bin ich?"); let w = egg.top as! Where; _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains { $0.contains("Noch kein Ort") })
        let m = [Mast(lat: 47.39, lon: 8.05, power: 64), Mast(lat: 47.40, lon: 8.04, power: 64)]; w.fix = Cells.locate(Cells.hear(CLLocation(latitude: 47.391, longitude: 8.045), m)); w.town = "Aarau"; w.stops = ["Aarau, Bahnhof", "Aarau, Kunsthaus"]
        _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Aarau")); w.next(); w.next(); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Eigene")); XCTAssertTrue(egg.canvas.said.contains(w.middle))
        XCTAssertEqual(Where.street("Bahnhofstrasse 43, Aarau", "Aarau"), "Bahnhofstrasse 43"); XCTAssertEqual(Where.street("Aarau", "Aarau"), ""); XCTAssertEqual(Where.street(nil, "Aarau"), "")
        w.street = "Bahnhofstrasse 43"; w.fix!.radius = 450; XCTAssertEqual(w.address, "nahe Bahnhofstrasse 43"); w.fix!.radius = 12; XCTAssertEqual(w.address, "Bahnhofstrasse 43"); w.next(); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Aarau, Kunsthaus"))
    }

    // ---- buttons and long touches
    func testBothUpperButtons() async {
        egg.open("tasks"); egg.keyDown(.b); egg.keyDown(.c); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.top is Quick); XCTAssertTrue(egg.base is Tasks); _ = egg.render()
        egg.keyDown(.c); egg.keyDown(.b); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.top is Tasks)                    // again: closes it, and neither button acts alone
        egg.keyDown(.b); egg.keyDown(.c); await wait(0.75); XCTAssertTrue(egg.asleep); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.asleep); XCTAssertTrue(egg.base is Tasks)
        egg.keyDown(.b); egg.keyUp(.b); XCTAssertFalse(egg.asleep); XCTAssertTrue(egg.top is Tasks); egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top is Home)
    }
    func testLongTouchOpensTheWheel() async {
        egg.open("weather"); await hold(); XCTAssertTrue(egg.top is Wheel); XCTAssertTrue(egg.base is Weather); egg.touch(.ended(CGPoint(x: 233, y: 233))); XCTAssertTrue(egg.top is Wheel)
        _ = egg.render(); egg.touch(.began(CGPoint(x: 233, y: 233))); egg.touch(.ended(CGPoint(x: 233, y: 233))); XCTAssertTrue(egg.top is Weather)
        egg.touch(.began(CGPoint(x: 100, y: 233))); egg.touch(.moved(CGPoint(x: 300, y: 233))); await wait(0.7); egg.step(); XCTAssertTrue(egg.top is Weather); egg.touch(.ended(CGPoint(x: 300, y: 233)))      // a swipe is not a long touch
    }
    /// Every program and every picture of the study answers a long touch, and no field of the answer crashes.
    func testEveryViewOffersSomething() {
        func check(_ n: String, _ make: () -> Void) {
            egg.home(); make(); _ = egg.render(); let ids = Set(egg.canvas.hits.compactMap(\.id)); var any = false
            for i in [nil] + ids.map(Optional.some) { let m = egg.base.more(i); any = any || !m.acts.isEmpty || m.common; for k in m.acts.indices { egg.home(); make(); _ = egg.render(); let l = egg.base.more(i).acts; if k < l.count { l[k].act(); _ = egg.render() }; egg.lay(nil) }; egg.home(); make(); _ = egg.render() }
            XCTAssertTrue(any, "nichts bei \(n)")
        }
        for e in Catalog.all { check(e.id) { egg.open(e.id) } }; for f in Study.all { check(f.id) { egg.open(f.make(egg), id: f.app) } }
        egg.sound.stopTalk(); egg.sound.stopStream(); egg.sound.stopTone(); egg.sound.stopBed()
    }
    func testStatusIsAPictureNotAPercentage() { for (c, n) in [(480.0, 3), (240, 2), (40, 1)] { Store.set("mAh", c); let e = Egg(); XCTAssertEqual(e.cells, n); _ = e.render(); XCTAssertFalse(e.canvas.said.contains { $0.contains("%") || $0.contains("schwach") }, "\(e.canvas.said)") } }
    func testCodesStayOnTheEgg() { egg.open("auth"); _ = egg.render(); let m = egg.base.more(nil); XCTAssertTrue(m.secret || !m.common) }

    // ---- what an older version wrote
    func testOldDataStaysReadable() throws {
        func read<T: Decodable>(_ t: T.Type, _ s: String) throws -> T { try JSONDecoder().decode(t, from: Data(s.utf8)) }
        XCTAssertEqual(try read([Page].self, "[{\"s\":[{\"c\":1,\"p\":[[10,20],[30,40]]}],\"words\":\"Haus\",\"at\":700000000}]")[0].words, "Haus")
        XCTAssertEqual(try read([Food.Row].self, "[{\"name\":\"Milch\",\"done\":true,\"at\":700000000}]")[0].name, "Milch")
        XCTAssertEqual(try read([RealPrice].self, "[{\"code\":\"\",\"name\":\"Butter\",\"unit\":\"500 g\",\"shop\":\"Migros\",\"chf\":5.1,\"day\":\"2026-12-01\",\"own\":true}]")[0].chf, 5.1)
        XCTAssertEqual(try read(Weather.Data.self, "{\"town\":\"Bern\",\"now\":3,\"code\":1,\"hours\":[\"12\"],\"temps\":[4],\"days\":[[1,2]],\"at\":700000000}").town, "Bern")
        XCTAssertEqual(try read([Topic].self, "[{\"emoji\":\"⚽️\",\"name\":\"Sport\",\"text\":\"x\",\"from\":\"y\"}]")[0].name, "Sport")
    }

    // ---- the chat remembers
    func testChatTakesTheLastFourAlong() async throws {
        let old = Secret.get("aiKey"); Fake.chats = true; URLProtocol.registerClass(Fake.self); Secret.set("aiKey", "test"); egg.net.mode = .wifi; egg.silent = true; defer { Fake.chats = false; URLProtocol.unregisterClass(Fake.self); Secret.set("aiKey", old) }
        func ask(_ q: String, about: String = "") async throws -> [String] {
            Fake.status = 200; Fake.reply = try JSONSerialization.data(withJSONObject: ["choices": [["message": ["content": "Antwort auf \(q)"]]]]); Fake.asked = nil; let a = Answer(egg, q, about: about); egg.open(a, id: "ask"); await until(8, q) { !a.a.isEmpty }
            let j = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(Fake.asked).1) as? [String: Any]); return (j["messages"] as! [[String: Any]]).dropFirst().map { "\(($0["role"] as! String).prefix(1)):\($0["content"] as! String)" }
        }
        let one = try await ask("F1"); XCTAssertEqual(one, ["u:F1"]); let two = try await ask("F2"); XCTAssertEqual(two, ["u:F1", "a:Antwort auf F1", "u:F2"])
        let board = try await ask("B", about: "Board"); XCTAssertEqual(board, ["u:F1", "a:Antwort auf F1", "u:F2", "a:Antwort auf F2", "u:Board\n\nFrage: B"])      // questions about something belong to the talk
        let three = try await ask("F3"); XCTAssertEqual(three.suffix(3), ["u:Board\n\nFrage: B", "a:Antwort auf B", "u:F3"])
        for i in 4...5 { _ = try await ask("F\(i)") }; let six = try await ask("F6"); XCTAssertEqual(six.count, 9); XCTAssertEqual(six.first, "u:Board\n\nFrage: B"); XCTAssertEqual(six.last, "u:F6")
        // the pause begins when the reading of the last answer ends
        let l = egg.chat.last!, t = l.at; egg.told("etwas anderes", at: t + 500); XCTAssertEqual(egg.chat.last!.at, t); egg.told(l.a, at: t + 60); XCTAssertEqual(egg.before(t + 149).count, 4); XCTAssertEqual(egg.before(t + 151).count, 0); XCTAssertEqual(egg.before(t + 1).count, 0)
        egg.remember("a", "b"); var g = egg.guardian; g.on.toggle(); egg.guardian = g; XCTAssertTrue(egg.chat.isEmpty)
    }

    // ---- sketches
    private func sketch() -> Sketch { egg.open("sketch"); let s = egg.top as! Sketch; for d in [Drag.began(CGPoint(x: 120, y: 150)), .moved(CGPoint(x: 300, y: 260)), .moved(CGPoint(x: 320, y: 300)), .ended(CGPoint(x: 320, y: 300))] { egg.touch(d) }; return s }
    func testSketchBecomesAPicture() async throws {
        Egg.testing = false; defer { Egg.testing = true; Secret.set("aiKey", nil); URLProtocol.unregisterClass(Fake.self) }; let old = Secret.get("aiKey"); defer { if let old { Secret.set("aiKey", old) } }
        URLProtocol.registerClass(Fake.self); Secret.set("aiKey", nil); let s = sketch(); s.heard("als Foto"); XCTAssertTrue(s.working.isEmpty)      // without a key it says so and does nothing
        Secret.set("aiKey", "test"); egg.net.mode = .wifi; let red = UIGraphicsImageRenderer(size: CGSize(width: 1024, height: 1024)).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024)) }
        Fake.status = 200; Fake.reply = try JSONSerialization.data(withJSONObject: ["data": [["b64_json": red.jpegData(compressionQuality: 0.8)!.base64EncodedString()]]])
        s.heard("Mach daraus ein Aquarell"); XCTAssertEqual(s.working, "Aquarell"); await until(8, "Bild") { s.working.isEmpty }; XCTAssertEqual(s.view, .made)
        let (r, b) = try XCTUnwrap(Fake.asked), j = try XCTUnwrap(JSONSerialization.jsonObject(with: b) as? [String: Any]); XCTAssertEqual(r.url?.absoluteString, "https://api.openai.com/v1/images/edits"); XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), "Bearer test"); XCTAssertEqual(j["model"] as? String, "gpt-image-2.6-flare"); XCTAssertEqual(j["output_format"] as? String, "jpeg")
        XCTAssertTrue((j["prompt"] as! String).contains("watercolour")); let u = ((j["images"] as! [[String: Any]])[0]["image_url"] as! String); XCTAssertTrue(u.hasPrefix("data:image/png;base64,")); XCTAssertEqual(UIImage(data: Data(base64Encoded: String(u.dropFirst(22)))!)?.size.width, 1024)
        let kept: [Page] = Store.get("pages", []), f = try XCTUnwrap(kept.first { $0.made != nil }?.made?.first); XCTAssertEqual(Atelier.load(f)?.size.width, 466); XCTAssertNotNil(egg.render()); XCTAssertFalse(s.more(nil).acts.isEmpty)
        Fake.status = 400; Fake.reply = Data("{\"error\":{\"code\":\"moderation_blocked\"}}".utf8); s.heard("als Comic"); await until(8, "Absage") { s.working.isEmpty }; XCTAssertEqual((Store.get("pages", []) as [Page]).first { $0.made != nil }?.made?.count, 1)
    }
    func testStylesByVoice() { for (t, n) in [("als foto", "Foto"), ("mach daraus einen comic", "Comic"), ("symbol", "Symbol"), ("als bauplan", "Bauplan")] { XCTAssertEqual(Atelier.style(t)?.name, n, t) }; XCTAssertNil(Atelier.style("was ist auf dem foto zu sehen")) }
    func testLongTouchLeavesNoStroke() async { let s = sketch(); let n = s.pages[s.i].s.count; await hold(CGPoint(x: 200, y: 200)); XCTAssertTrue(egg.top is Wheel); XCTAssertEqual(s.pages[s.i].s.count, n); egg.touch(.ended(CGPoint(x: 200, y: 200))) }

    // ---- MATI without a network
    func testNotesWithBoxes() {
        let t = "Fest\n- [ ] *Brot* holen\n[x] Musik\nkein Punkt"; let b = MatiLive.boxes(t); XCTAssertEqual(b.map(\.2), ["Brot holen", "Musik"]); XCTAssertEqual(b.map(\.1), [false, true]); XCTAssertEqual(MatiLive.ticked(t, 1), "Fest\n- [x] *Brot* holen\n[x] Musik\nkein Punkt"); XCTAssertEqual(MatiLive.ticked(t, 2), "Fest\n- [ ] *Brot* holen\n[ ] Musik\nkein Punkt")
        XCTAssertEqual(MatiLive.plain("*fett* und _schräg_, 3*4*5, a_b_c"), "fett und schräg, 3*4*5, a_b_c"); XCTAssertEqual(MatiLive.sum("a"), MatiLive.sum("a")); XCTAssertNotEqual(MatiLive.sum("a"), MatiLive.sum("b"))
        Mati.tasks(t, egg); XCTAssertEqual((Store.get("tasks", []) as [Item]).first?.t, "Brot holen"); XCTAssertNotNil(Mati.qr("https://mati.sala.ch/r/a-b-c"))
    }
    func testWithoutABoardANoteWaits() async { Egg.testing = false; defer { Egg.testing = true }; Mati.join = ""; egg.open("mati"); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Neues Board")); XCTAssertFalse(egg.canvas.said.contains("Nora")); Mati.pin("Hallo", egg); XCTAssertEqual(Mati.waiting.count, 1); XCTAssertEqual(Mati.notes.count, 3); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("1 Notiz wartet")) }

    func testPasswordStaysWithItsServer() {
        let c = "eins-zwei-drei", a = "https://a.example", b = "https://b.example"; defer { for o in [a, b] { Secret.set(Mati.key(c, o), nil) }; Mati.boards = [] }
        func old() { for o in [a, b] { Secret.set(Mati.key(c, o), nil); try? FileManager.default.removeItem(at: Vault.url(Mati.key(c, o) + ".json")) }; Secret.set("mati-" + c, "geheim"); Vault.set("mati-\(c).json", Mati.Copy(data: "{}", at: Date())) }
        // from before: one server is certain, two are not
        old(); Mati.boards = Mati.moved([.init(code: c, origin: a)]); XCTAssertEqual(Secret.get(Mati.key(c, a)), "geheim"); XCTAssertNil(Secret.get(Mati.key(c, b))); XCTAssertNil(Secret.get("mati-" + c)); XCTAssertNotNil(Mati.copy(c, at: a)); XCTAssertNil(Mati.copy(c, at: b))
        Mati.forget(c, at: b); XCTAssertNotNil(Secret.get(Mati.key(c, a))); Mati.forget(c, at: a); XCTAssertNil(Secret.get(Mati.key(c, a))); XCTAssertNil(Mati.copy(c, at: a))
        old(); _ = Mati.moved([.init(code: c, origin: b), .init(code: c, origin: a, n: 3)]); for o in [a, b] { XCTAssertNil(Secret.get(Mati.key(c, o))) }; XCTAssertNil(Secret.get("mati-" + c)); XCTAssertNotNil(Mati.copy(c, at: a)); Mati.forget(c, at: a)
    }
    func testABoardOpensOnItsOwnServer() {
        let was = Mati.origin; Egg.testing = false; defer { Egg.testing = true; MatiLive.shared?.stop(); MatiLive.shared = nil; Mati.join = ""; Mati.origin = was; Mati.boards = [] }
        Mati.join = ""; Mati.origin = "http://127.0.0.1:9"; Mati.boards = [.init(code: "eins-zwei-drei", origin: "http://127.0.0.1:8")]; egg.open("mati"); egg.top.press(); XCTAssertEqual(MatiLive.shared?.origin, "http://127.0.0.1:8"); XCTAssertEqual(MatiLive.shared?.code, "eins-zwei-drei")
    }
    func testAnswerYesLeadsToTheBoards() async {
        Egg.testing = false; defer { Egg.testing = true }; Mati.join = ""; egg.open("weather"); egg.open(MatiNote(egg, "Milch kaufen")); egg.keyDown(.a); egg.keyUp(.a); await wait(0.45); XCTAssertTrue(egg.top is MatiBoard); XCTAssertEqual(Mati.waiting.map(\.0), ["Milch kaufen"]); XCTAssertEqual(egg.stack.filter { $0 is MatiBoard }.count, 1)
        egg.home(); egg.open("mati"); egg.open(MatiNote(egg, "Zwei")); egg.top.press(); XCTAssertEqual(egg.stack.filter { $0 is MatiBoard }.count, 1); XCTAssertEqual(Mati.waiting.count, 2)
        egg.home(); egg.open(MatiBoard(egg), id: "mati", look: true); XCTAssertTrue(Mati.isDemo(egg)); egg.home(); XCTAssertFalse(Mati.isDemo(egg))         // a picture of the study leaves nothing behind
    }
    func testCopiesAreMerged() throws { let m = MatiLive.merged("{\"notes\":[{\"id\":\"a\",\"body\":\"alt\"},{\"id\":\"b\"}],\"lane\":\"eins\"}", "{\"notes\":[{\"id\":\"a\",\"body\":\"neu\"},{\"id\":\"c\"}],\"lane\":\"zwei\"}"), j = try JSONSerialization.jsonObject(with: Data(m.utf8)) as! [String: Any], n = j["notes"] as! [[String: Any]]; XCTAssertEqual(Set(n.map { $0["id"] as! String }), ["a", "b", "c"]); XCTAssertEqual(n.first { $0["id"] as? String == "a" }?["body"] as? String, "neu"); XCTAssertEqual(j["lane"] as? String, "eins\nzwei") }

    // ---- FoodAlly, on real answers of 27 December 2026
    func testPricesAreForTheAmountOnTheList() throws {
        let u = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "foodally", withExtension: "json")), j = try JSONSerialization.jsonObject(with: Data(contentsOf: u)) as! [String: [[String: Any]]]
        for (n, lo, hi) in [("Butter", 4.0, 12.0), ("Milch", 0.8, 3.0)] { let o = FoodAlly.pick(j[n]!, FoodAlly.rules[n]!, usual: 0); print("LIVE \(n): \(o.map { "\($0.shop) \($0.chf) (\($0.name), \($0.size))" })"); XCTAssertGreaterThan(o.count, 1, n); XCTAssertEqual(Set(o.map(\.shop)).count, o.count); for x in o { XCTAssertTrue((lo...hi).contains(x.chf), "\(x)"); XCTAssertFalse(x.name.lowercased().contains("buttermilch")) } }
    }
    func testSumsCompareTheSameGoods() { let r = Food.compare([["Migros": 2, "Coop": 3], ["Migros": 5, "Coop": 4], ["Migros": 1]]); XCTAssertFalse(r.demo); XCTAssertEqual(r.items + r.missing, 3); if r.rows.count == 2 { XCTAssertEqual(r.items, 2); XCTAssertEqual(r.rows.map(\.1), [7, 7]) } }
    func testOffersRunOut() { FoodAlly.reset(); defer { FoodAlly.reset() }; let p = { (n: String, to: String, k: Double) in Promo(shop: "Coop", name: n, size: "", chf: 1, was: 2, pct: k, to: to, cat: "Milchprodukte") }; FoodAlly.promos = [p("Butter", "2026-12-26", 50), p("Joghurt", "2026-12-28", 30), p("Vollmilch", "2026-12-28", 20)]; let o = FoodAlly.offers(["Milch"], today: "2026-12-27"); XCTAssertEqual(o.map(\.0.name), ["Vollmilch", "Joghurt"]); XCTAssertEqual(o.map(\.1), [true, false]) }
    func testOddDiscountsAreNotShown() { let x: [String: Any] = ["national": true, "vendorDisplay": "Lidl", "name": "Tomaten", "promoPrice": 1.69, "regularPrice": 12.0, "discountPct": 86.0, "validTo": "2026-12-29"]; XCTAssertNil(FoodAlly.promo(x)?.pct); XCTAssertNil(FoodAlly.promo(x)?.was); XCTAssertEqual(FoodAlly.promo(x.merging(["discountPct": 30.0]) { $1 })?.pct, 30) }
    func testMapKeyComesInAsText() throws { let old = Secret.get("eggKey"); defer { Secret.set("eggKey", old) }; let k = String(repeating: "a1", count: 24); _ = try Importer.take(text: "EGG_KEY=\(k)\n"); XCTAssertEqual(Plan.key, k); XCTAssertThrowsError(try Importer.take(text: "EGG_KEY=short")) }
    func testKeyComesInAsText() throws { let old = Secret.get("foodallyKey"); defer { Secret.set("foodallyKey", old) }; XCTAssertEqual(try Importer.take(text: "# FoodAlly\nFOODALLY_KEY=abc_123\n"), "FoodAlly-Schlüssel gespeichert"); XCTAssertEqual(Secret.get("foodallyKey"), "abc_123") }

    // ---- news, money, trips
    func testTenorLines() {
        let t = TenorFeed.parse("⚽️ Fussball: Der FCB gewinnt 2:1. (Blick, SRF)", [("Blick", "https://a"), ("SRF", "https://b")]); XCTAssertEqual(t?.name, "Fussball"); XCTAssertEqual(t?.text.contains("SRF"), false); XCTAssertEqual(t?.text.hasPrefix("Der FCB gewinnt 2:1"), true); XCTAssertEqual(t?.from, "Blick, SRF"); XCTAssertEqual(t?.links, ["https://a", "https://b"])
        let s = "Tor ⚽️ für Basel"; XCTAssertEqual(TenorFeed.spoken(s).utf16.count, s.utf16.count); XCTAssertFalse(TenorFeed.spoken(s).contains("⚽️"))
    }
    func testNewsAreReadAloud() async { TenorFeed.drawn = [Topic(emoji: "⚽️", name: "Sport", text: "Der FCB gewinnt.", from: "SRF"), Topic(emoji: "🌦️", name: "Wetter", text: "Regen.", from: "SRF")]; defer { TenorFeed.drawn = [] }; egg.command("Lies die Nachrichten"); XCTAssertTrue(egg.stack.contains { $0 is TenorWheel || $0 is TenorListen }); egg.home(); egg.open(TenorWheel(egg), id: "news"); _ = egg.render(); egg.keyDown(.a); egg.keyUp(.a); await wait(0.45); XCTAssertTrue(egg.top is TenorListen); _ = egg.render(); egg.home(); XCTAssertFalse(egg.sound.speaking) }
    func testRecordingOfTenor() { XCTAssertEqual(TenorFeed.tape("audio/mpeg", "inline; filename=\"audio-202612271746.mp3\""), "Stand 27.12. 17:46"); XCTAssertNil(TenorFeed.tape("text/html", "")); TenorFeed.which = 0; XCTAssertEqual(TenorFeed.audio, "https://tenor.news/api/audio.php"); TenorFeed.which = 3; XCTAssertEqual(TenorFeed.audio, "https://tenor.news/fcbasel/api/audio.php"); TenorFeed.which = 0 }
    func testMoney() { for (t, v, a, b) in [("50 Franken in Euro", 50.0, "CHF", "EUR"), ("20 Dollar in Franken", 20, "USD", "CHF"), ("Was sind 100 Euro in Franken", 100, "EUR", "CHF")] { let m = Money.said(t); XCTAssertEqual(m?.0, v, t); XCTAssertEqual(m?.1, a, t); XCTAssertEqual(m?.2, b, t) }; XCTAssertNil(Money.said("Was kostet Butter")) }

    // ---- the shop game
    private func shop(_ p: Shop.Place = .cafe, sells: Bool = true) -> ShopGame { egg.home(); egg.open("shop"); let a = egg.top as! ShopGame; a.choose(p, sells); a.press(); return a }
    private func l(_ x: (String, Int)...) -> [Shop.Line] { x.map { Shop.Line($0.0, $0.1) } }
    func testShopStartsByVoice() {
        egg.command("Ich will Bäckerei spielen, ich bin die Kundin"); let a = egg.top as! ShopGame; XCTAssertEqual(a.stage, .start); XCTAssertEqual(a.place, .bakery); XCTAssertFalse(a.sells); XCTAssertEqual(a.tongue, "de"); a.heard("im Laden, ich verkaufe"); XCTAssertEqual(a.place, .market); XCTAssertTrue(a.sells)
        egg.home(); egg.command("Verkäuferlis"); XCTAssertEqual((egg.top as! ShopGame).place, .market)                           // place and side are remembered
        (egg.top as! ShopGame).heard("Timer 5 Minuten"); XCTAssertTrue(egg.top is TimerApp); egg.command("Wann hat die Bäckerei offen"); XCTAssertFalse(egg.top is ShopGame)
    }
    /// A whole round as the seller, with the finger only.
    func testShopSellingByTouch() {
        let a = shop(); for k in 0..<5 { XCTAssertEqual(a.stage, .play); XCTAssertEqual(a.turn, k); for x in a.order { for _ in 0..<x.n { a.tap(x.good) } }; XCTAssertEqual(a.counter, a.order); a.press(); XCTAssertTrue(a.served); XCTAssertEqual(a.bubble, .heart); a.press() }
        XCTAssertEqual(a.stage, .done); XCTAssertEqual(a.stars, [1, 1, 1, 1, 1]); a.press(); XCTAssertEqual(a.stage, .play); XCTAssertEqual(a.stars, [0, 0, 0, 0, 0])
        a.meet(l(("tea", 1))); a.tap(Shop.Good.of("tea")); a.tap(Shop.Good.of("tea")); a.takeBack(Shop.Good.of("tea")); XCTAssertEqual(a.counter, l(("tea", 1))); a.takeBack(Shop.Good.of("tea")); XCTAssertTrue(a.counter.isEmpty); a.press(); XCTAssertFalse(a.served); XCTAssertEqual(a.tries, 0)
        // every field really lies where it is drawn, also for the wearer
        for w in [false, true] { egg.worn = w; a.meet(l(("tea", 1), ("water", 1))); for g in a.place.goods { _ = egg.render(); let i = a.place.goods.firstIndex(of: g)!, (c, r) = a.spot(i); a.counter = []; egg.tap(c); XCTAssertEqual(a.counter.first?.good, g, g.id)
            XCTAssertLessThan(hypot(c.x - 233, c.y - 233) + r, w ? 197 : 233, "unter der Marke"); if !w, i > 3 { XCTAssertGreaterThan(hypot(c.x - 233, c.y - 466), 36 + r - 4) } } }; egg.worn = false
    }
    func testShopSellingByVoice() {
        let a = shop(); a.meet(l(("lemonade", 2), ("cookie", 1))); XCTAssertEqual(a.bubble, .dots); XCTAssertTrue(a.sentence.contains("two lemonades and a cookie") || a.sentence.contains("Two lemonades and a cookie"))
        a.heard("Hallo"); XCTAssertEqual(a.line, "Sorry?"); XCTAssertEqual(a.note, "Gehört: «Hallo»"); XCTAssertEqual(a.tries, 0)
        a.heard("Here you are, two lemonades"); XCTAssertEqual(a.line, "And a cookie, please!"); XCTAssertEqual(a.tries, 0); XCTAssertEqual(a.bubble, .dots); a.heard("a cookie"); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[0], 1); XCTAssertEqual(a.counter, a.order)
        a.advance(); a.meet(l(("tea", 1))); a.heard("three cups of tea"); XCTAssertEqual(a.line, "Just one cup of tea, please."); XCTAssertEqual(a.bubble, .pictures); a.heard("a cookie"); XCTAssertEqual(a.line, "And a cup of tea, please!"); a.heard("two teas"); XCTAssertEqual(a.line, "Never mind. Thank you! Bye!"); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[1], 2); XCTAssertEqual(a.counter, a.order)
        a.advance(); a.meet(l(("water", 2))); a.help(); XCTAssertEqual(a.bubble, .dots); a.help(); XCTAssertEqual(a.bubble, .pictures); a.heard("two glasses of water"); XCTAssertEqual(a.stars[2], 2)              // seen in pictures: no heart
        a.advance(); a.meet(l(("tea", 1), ("water", 2))); a.tap(Shop.Good.of("tea")); a.heard("and two glasses of water"); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[3], 1)                                // finger and voice together
    }
    func testShopShopping() {
        let a = shop(.market, sells: false); a.meet(l(("apple", 3), ("milk", 1))); XCTAssertEqual(a.tongue, "en"); XCTAssertTrue(a.hints.contains("three apples"))
        a.tap(Shop.Good.of("apple")); XCTAssertTrue(a.counter.isEmpty); XCTAssertEqual(a.note, "an apple"); a.press(); XCTAssertFalse(a.served)                   // pointing says the word, it does not order
        a.heard("apples and a bottle of milk"); XCTAssertEqual(a.line, "How many apples?"); a.heard("three"); XCTAssertTrue(a.served); XCTAssertEqual(a.marks, [true, true]); XCTAssertEqual(a.stars[0], 2)
        a.advance(); a.meet(l(("apple", 3), ("milk", 1))); a.heard("three apples please"); XCTAssertEqual(a.line, "Three apples. Anything else?"); XCTAssertEqual(a.marks, [true, false]); a.heard("a bottle of milk"); XCTAssertEqual(a.line, "Of course! Here you are: three apples and a bottle of milk."); XCTAssertEqual(a.stars[1], 1)
        a.advance(); a.meet(l(("egg", 2))); a.help(); XCTAssertEqual(a.note, "egg"); a.help(); XCTAssertEqual(a.note, "two eggs, please."); for _ in 0..<3 { a.heard("four carrots") }; XCTAssertEqual(a.line, "Ah, two eggs. Here you are!"); XCTAssertEqual(a.marks, [true])
    }
    /// No sound: what is asked for shows at once. Leaving, sleeping and other languages.
    func testShopAround() async {
        egg.silent = true; let a = shop(); a.meet(l(("tea", 2))); XCTAssertEqual(a.bubble, .pictures); a.heard("a tea"); XCTAssertEqual(a.note, "I'd like two cups of tea, please."); egg.silent = false
        a.meet(l(("tea", 2))); egg.sleep(); egg.wake(); XCTAssertTrue(egg.top === a); XCTAssertEqual(a.order, l(("tea", 2))); let t = a.turn; egg.open(Calc(egg)); egg.leave(); XCTAssertTrue(egg.top === a); XCTAssertEqual(a.turn, t); XCTAssertEqual(a.stage, .play)
        egg.keyDown(.a); await wait(0.45); XCTAssertTrue(egg.listening); XCTAssertEqual(egg.sound.tongue, "en"); egg.keyUp(.a); await until(3, "zugehört") { !egg.thinking }
        egg.keyDown(.c); egg.keyUp(.c); XCTAssertEqual(a.stage, .start); egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top is Home)
        egg.keyDown(.a); await wait(0.45); XCTAssertEqual(egg.sound.tongue, "de"); XCTAssertTrue(egg.sound.hints.isEmpty); egg.keyUp(.a); await until(3, "zugehört") { !egg.thinking }
        let b = shop(); egg.keyDown(.b); egg.keyUp(.b); XCTAssertEqual(b.helps, 1); XCTAssertFalse(b.more(nil).common); b.more(nil).acts[0].act(); XCTAssertFalse(b.sells); XCTAssertEqual(b.stage, .start); let p = b.place; b.next(); XCTAssertNotEqual(b.place, p); b.swipe(1, 0); XCTAssertEqual(b.place, p)
    }

    // ---- two fingers on the map
    /// The antennas behind the estimate are dots on the map, and gone once the map is too small for them.
    func testAntennasOnTheMap() {
        let egg = Egg(); egg.open("where"); let w = egg.top as! Where, own = Mast(lat: 47.372, lon: 8.54, power: 64), other = Mast(lat: 47.368, lon: 8.537, power: 64), c = [Cell4G(mast: own, dBm: -80), Cell4G(mast: other, dBm: -90)]
        func at(_ l: [Cell4G], _ m: Mast) -> UIColor { w.found(Fix(lat: 47.37, lon: 8.54, radius: 450, at: Date(), cells: l)); egg.dirty = true; let g = egg.render()!, p = w.zoom.gaze.screen(m.lat, m.lon)!; XCTAssertLessThan(hypot(p.x - 233, p.y - 233), 233)
            var b = [UInt8](repeating: 0, count: 4); let x = CGContext(data: &b, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!, k = CGFloat(g.width) / 466; x.draw(g, in: CGRect(x: -p.x * k, y: p.y * k - CGFloat(g.height) + 1, width: CGFloat(g.width), height: CGFloat(g.height))); return rgb(Int(b[0]), Int(b[1]), Int(b[2])) }
        func near(_ a: UIColor, _ b: UIColor) -> Bool { func p(_ c: UIColor) -> [CGFloat] { c.cgColor.components! }; return zip(p(a), p(b)).allSatisfy { abs($0 - $1) < 0.06 } }
        XCTAssertTrue(near(at(c, own), C.acc)); XCTAssertTrue(near(at(c, other), Where.mast)); XCTAssertFalse(near(at([], own), C.acc)); XCTAssertFalse(near(at([], other), Where.mast))
    }
    private func place(_ e: Egg) -> Where { e.open("where"); let w = e.top as! Where; w.found(Fix(lat: 47.37, lon: 8.54, radius: 450, at: Date(), cells: [])); w.street = "Teststrasse 1"; w.town = "Zürich"; _ = e.render(); return w }
    func testPinchFromTheStreetToThePlanets() {
        let egg = Egg(), w = place(egg), z0 = w.zoom.cam.z; XCTAssertFalse(w.zoom.away); XCTAssertTrue(egg.canvas.said.contains("nahe Teststrasse 1"))
        egg.touch(.began(CGPoint(x: 150, y: 233))); let m = CGPoint(x: 233, y: 233); XCTAssertTrue(egg.pinch(.began(m, 300))); _ = egg.pinch(.moved(m, 75)); XCTAssertEqual(w.zoom.cam.z, z0 + 3.2, accuracy: 0.01); _ = egg.pinch(.ended)
        XCTAssertTrue(w.zoom.away); for _ in 0..<8 { _ = egg.pinch(.began(m, 300)); _ = egg.pinch(.moved(m, 75)); _ = egg.pinch(.ended) }; XCTAssertEqual(w.zoom.cam.z, 24); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Planeten heute"))
        let p = w.zoom.spot(.jupiter); egg.touch(.began(p)); egg.touch(.ended(p)); XCTAssertEqual(w.zoom.cam.body, .jupiter); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Jupiter"))
        egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top === w); XCTAssertFalse(w.zoom.away); XCTAssertEqual(w.zoom.cam.z, z0, accuracy: 0.01); egg.keyDown(.c); egg.keyUp(.c); XCTAssertFalse(egg.top === w)
    }
    /// The first finger of a pinch neither taps nor opens the wheel, and a program without a zoom does not notice the second.
    func testPinchIsNoTouch() async throws {
        let egg = Egg(), w = place(egg); egg.touch(.began(CGPoint(x: 233, y: 150))); XCTAssertTrue(egg.pinch(.began(CGPoint(x: 233, y: 200), 100))); try await Task.sleep(for: .milliseconds(700)); egg.step(); XCTAssertTrue(egg.top === w); _ = egg.pinch(.ended)
        egg.open("calc"); XCTAssertFalse(egg.pinch(.began(CGPoint(x: 233, y: 200), 100)))
    }
    func testOneFingerOnTheMap() {
        let egg = Egg(), w = place(egg), z0 = w.zoom.cam.z, o = w.zoom.cam; egg.touch(.began(CGPoint(x: 233, y: 233))); for i in 1...10 { egg.touch(.moved(CGPoint(x: 233 + i * 10, y: 233))) }; egg.touch(.ended(CGPoint(x: 333, y: 233))); XCTAssertLessThan(w.zoom.cam.lon, o.lon); XCTAssertTrue(w.zoom.away); XCTAssertTrue(egg.top === w)
        XCTAssertTrue(w.back()); for _ in 0..<2 { egg.touch(.began(CGPoint(x: 200, y: 200))); egg.touch(.ended(CGPoint(x: 200, y: 200))) }; XCTAssertEqual(w.zoom.cam.z, z0 - 2, accuracy: 0.01)
        let far = at(214, 124), near = at(214, 72); egg.touch(.began(near)); egg.touch(.moved(far)); egg.touch(.ended(far)); XCTAssertEqual(w.zoom.cam.z, 24, accuracy: 0.2); egg.touch(.began(far)); egg.touch(.moved(near)); egg.touch(.ended(near)); XCTAssertEqual(w.zoom.cam.z, 0, accuracy: 0.2); XCTAssertEqual(w.zoom.cam.body, .earth)
        w.page = 3; w.stops = ["Bahnhof"]; _ = egg.render(); egg.touch(.began(CGPoint(x: 233, y: 150))); egg.touch(.ended(CGPoint(x: 233, y: 150))); XCTAssertTrue(egg.top is Departures)
    }
    func testSpaceByVoice() {
        let egg = Egg(); egg.command("Zeig mir den Saturn"); var w = egg.top as! Where; XCTAssertEqual(w.zoom.cam.body, .saturn); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Saturn")); w.heard("weiter weg"); w.heard("Weltkugel"); XCTAssertEqual(w.zoom.cam.body, .earth); XCTAssertEqual(w.zoom.cam.z, Zoom.whole)
        w.found(Fix(lat: 47.37, lon: 8.54, radius: 450, at: Date(), cells: [])); XCTAssertEqual(w.zoom.cam.z, Zoom.whole); w.heard("Zu mir"); XCTAssertFalse(w.zoom.away)
        egg.command("Planeten"); w = egg.top as! Where; XCTAssertEqual(w.zoom.cam.z, 24); egg.command("Wo bin ich?"); XCTAssertTrue(egg.top is Where)
    }
}

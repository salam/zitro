import XCTest
@testable import ZitroEi

/// Answers instead of the image service.
private final class Fake: URLProtocol {
    nonisolated(unsafe) static var status = 200, reply = Data(), asked: (URLRequest, Data)?
    override class func canInit(with r: URLRequest) -> Bool { r.url?.path.hasSuffix("images/edits") == true }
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

    // ---- buttons and long touches
    func testBothUpperButtons() async {
        egg.open("tasks"); egg.keyDown(.b); egg.keyDown(.c); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.top is Quick); XCTAssertTrue(egg.base is Tasks); _ = egg.render()
        egg.keyDown(.c); egg.keyDown(.b); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.top is Tasks)                    // again: closes it, and neither button acts alone
        egg.keyDown(.b); egg.keyDown(.c); await wait(0.75); XCTAssertTrue(egg.asleep); egg.keyUp(.b); egg.keyUp(.c); XCTAssertTrue(egg.asleep); XCTAssertTrue(egg.base is Tasks)
        egg.keyDown(.b); egg.keyUp(.b); XCTAssertTrue(egg.asleep); egg.keyDown(.a); egg.keyUp(.a); XCTAssertFalse(egg.asleep); XCTAssertTrue(egg.top is Tasks); egg.keyDown(.c); egg.keyUp(.c); XCTAssertTrue(egg.top is Home)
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
    func testWithoutABoardANoteWaits() { Egg.testing = false; defer { Egg.testing = true }; Mati.join = ""; egg.open("mati"); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("Neues Board")); XCTAssertFalse(egg.canvas.said.contains("Nora")); Mati.pin("Hallo", egg); XCTAssertEqual(Mati.waiting.count, 1); XCTAssertEqual(Mati.notes.count, 3); _ = egg.render(); XCTAssertTrue(egg.canvas.said.contains("1 Notiz wartet")) }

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
    func testAnswerYesLeadsToTheBoards() {
        Egg.testing = false; defer { Egg.testing = true }; Mati.join = ""; egg.open("weather"); egg.open(MatiNote(egg, "Milch kaufen")); egg.keyDown(.a); egg.keyUp(.a); XCTAssertTrue(egg.top is MatiBoard); XCTAssertEqual(Mati.waiting.map(\.0), ["Milch kaufen"]); XCTAssertEqual(egg.stack.filter { $0 is MatiBoard }.count, 1)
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
    func testKeyComesInAsText() throws { let old = Secret.get("foodallyKey"); defer { Secret.set("foodallyKey", old) }; XCTAssertEqual(try Importer.take(text: "# FoodAlly\nFOODALLY_KEY=abc_123\n"), "FoodAlly-Schlüssel gespeichert"); XCTAssertEqual(Secret.get("foodallyKey"), "abc_123") }

    // ---- news, money, trips
    func testTenorLines() {
        let t = TenorFeed.parse("⚽️ Fussball: Der FCB gewinnt 2:1. (Blick, SRF)", [("Blick", "https://a"), ("SRF", "https://b")]); XCTAssertEqual(t?.name, "Fussball"); XCTAssertEqual(t?.text.contains("SRF"), false); XCTAssertEqual(t?.text.hasPrefix("Der FCB gewinnt 2:1"), true); XCTAssertEqual(t?.from, "Blick, SRF"); XCTAssertEqual(t?.links, ["https://a", "https://b"])
        let s = "Tor ⚽️ für Basel"; XCTAssertEqual(TenorFeed.spoken(s).utf16.count, s.utf16.count); XCTAssertFalse(TenorFeed.spoken(s).contains("⚽️"))
    }
    func testNewsAreReadAloud() { TenorFeed.drawn = [Topic(emoji: "⚽️", name: "Sport", text: "Der FCB gewinnt.", from: "SRF"), Topic(emoji: "🌦️", name: "Wetter", text: "Regen.", from: "SRF")]; defer { TenorFeed.drawn = [] }; egg.command("Lies die Nachrichten"); XCTAssertTrue(egg.stack.contains { $0 is TenorWheel || $0 is TenorListen }); egg.home(); egg.open(TenorWheel(egg), id: "news"); _ = egg.render(); egg.keyDown(.a); egg.keyUp(.a); XCTAssertTrue(egg.top is TenorListen); _ = egg.render(); egg.home(); XCTAssertFalse(egg.sound.speaking) }
    func testRecordingOfTenor() { XCTAssertEqual(TenorFeed.tape("audio/mpeg", "inline; filename=\"audio-202612271746.mp3\""), "Stand 27.12. 17:46"); XCTAssertNil(TenorFeed.tape("text/html", "")); TenorFeed.which = 0; XCTAssertEqual(TenorFeed.audio, "https://tenor.news/api/audio.php"); TenorFeed.which = 3; XCTAssertEqual(TenorFeed.audio, "https://tenor.news/fcbasel/api/audio.php"); TenorFeed.which = 0 }
    func testMoney() { for (t, v, a, b) in [("50 Franken in Euro", 50.0, "CHF", "EUR"), ("20 Dollar in Franken", 20, "USD", "CHF"), ("Was sind 100 Euro in Franken", 100, "EUR", "CHF")] { let m = Money.said(t); XCTAssertEqual(m?.0, v, t); XCTAssertEqual(m?.1, a, t); XCTAssertEqual(m?.2, b, t) }; XCTAssertNil(Money.said("Was kostet Butter")) }
}

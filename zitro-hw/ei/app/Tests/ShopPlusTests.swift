import XCTest
import Speech
@testable import ZitroEi

/// «Verkäuferlis» in German and with money. The English game without money is in LogicTests and FlowTests, unchanged.
@MainActor final class ShopPlusTests: XCTestCase {
    private var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg() }
    private func l(_ x: (String, Int)...) -> [Shop.Line] { x.map { Shop.Line($0.0, $0.1) } }
    private func game(_ p: Shop.Place = .bakery, sells: Bool = true, german: Bool = true, _ m: Shop.Money = .none) -> ShopGame { egg.home(); egg.open("shop"); let a = egg.top as! ShopGame; a.choose(p, sells, (german, m)); a.press(); return a }
    private let de = Shop.Tongue.de

    func testEnglishWithoutMoneyIsTheDefault() { egg.open("shop"); let a = egg.top as! ShopGame; XCTAssertFalse(a.german); XCTAssertEqual(a.money, .none); a.press(); XCTAssertEqual(a.tongue, "en"); XCTAssertFalse(a.paying) }
    func testChosenByVoiceAndKept() {
        egg.command("Lass uns Verkäuferlis auf Deutsch mit Rückgeld spielen"); var a = egg.top as! ShopGame; XCTAssertTrue(a.german); XCTAssertEqual(a.money, .rappen); XCTAssertEqual(a.stage, .start); a.heard("ohne Geld"); XCTAssertEqual(a.money, .none); a.heard("auf Englisch mit Geld"); XCTAssertFalse(a.german); XCTAssertEqual(a.money, .francs)
        a.heard("Deutsch"); egg.home(); egg.open("shop"); a = egg.top as! ShopGame; XCTAssertTrue(a.german); XCTAssertEqual(a.money, .francs); a.heard("Timer 5 Minuten"); XCTAssertTrue(egg.top is TimerApp); egg.clock.list = []
        for t in ["Was heisst Bäckerei auf Englisch", "Sprich Deutsch", "50 Franken in Euro", "Ohne Geld einkaufen ist schwer"] { XCTAssertNil(Shop.wish(t), t) }
        a = game(); XCTAssertEqual(a.tongue, "de"); XCTAssertTrue(a.hints.contains("zwei Brötli")); XCTAssertEqual(a.more(nil).acts.count, 6); a.more(nil).acts.first { $0.name == "Englisch" }!.act(); XCTAssertFalse(a.german); XCTAssertEqual(a.stage, .start); _ = egg.render(); egg.tap(CGPoint(x: 157, y: 350)); XCTAssertTrue(a.german); egg.tap(CGPoint(x: 309, y: 350)); XCTAssertEqual(a.money, .francs); egg.tap(CGPoint(x: 233, y: 400)); XCTAssertEqual(a.stage, .play)
    }

    // ---- German
    func testGermanGoods() {
        for g in Shop.Good.all { let n = Shop.De.of(g); XCTAssertFalse((n.word + n.one + n.many).contains("ß")); for k in 1...3 { XCTAssertEqual(de.hear(de.phrase(g, k)).lines, [Shop.Line(g, k)], de.phrase(g, k)) } }; XCTAssertEqual(Set(Shop.De.names.keys), Set(Shop.Good.all.map(\.id)))
        for (g, n, t) in [("coffee", 1, "einen Kaffee"), ("coffee", 2, "zwei Kaffee"), ("roll", 1, "ein Brötli"), ("carrot", 3, "drei Rüebli"), ("milk", 1, "eine Flasche Milch"), ("cake", 1, "ein Stück Kuchen"), ("cheese", 2, "zwei Stück Käse"), ("water", 1, "ein Glas Wasser"), ("apple", 2, "zwei Äpfel"), ("icecream", 1, "eine Glace"), ("hotchocolate", 2, "zwei heisse Schokoladen")] { XCTAssertEqual(de.phrase(Shop.Good.of(g), n), t) }
        for (g, t) in [("coffee", "keinen Kaffee"), ("roll", "keine Brötli"), ("cake", "keinen Kuchen"), ("milk", "keine Milch"), ("bread", "kein Brot"), ("banana", "keine Bananen")] { XCTAssertEqual(Shop.De.none(Shop.Good.of(g)), t) }
    }
    func testGermanHearing() {
        for (t, want) in [("Zwei Brötchen und ein Croissant bitte", l(("roll", 2), ("croissant", 1))), ("Ich hätte gern 3 Karotten", l(("carrot", 3))), ("eine heiße Schokolade", l(("hotchocolate", 1))), ("zwei, nein, drei Gipfeli", l(("croissant", 3))), ("ein Gizli bitte", l(("cookie", 1))), ("zwei Glas Wasser", l(("water", 2))), ("ein Kaffee, noch ein Kaffee", l(("coffee", 2))), ("ein Kaffee und noch zwei Tee", l(("coffee", 1), ("tea", 2))), ("zwo Flaschen Milch", l(("milk", 2))), ("Tomaten bitte", l(("tomato", -1))), ("Zwei Stück Käsekuchen", []), ("Ein Glas Apfelsaft", l(("applejuice", 1))), ("Guten Tag", []), ("Zwei Muffins und Brot", l(("cupcake", 2), ("bread", 1)))] { XCTAssertEqual(de.hear(t).lines, want, t) }
        XCTAssertTrue(de.hear("zwei Tee, bitte").please); XCTAssertEqual(de.bare("eins"), 1); XCTAssertEqual(de.bare("Drei bitte"), 3); XCTAssertEqual(de.bare("zwei Tee"), 0); XCTAssertEqual(de.likeliest(["zwei Brüder", "zwei Brötli"], .bakery), "zwei Brötli")
        for p in Shop.Place.allCases { for _ in 0..<60 { for k in 0..<5 { let o = Shop.order(p, k), t = de.sentence(o); XCTAssertEqual(Shop.compare(o, de.hear(t), p).0, .exact, t) } } }
    }
    func testGermanSelling() {
        let a = game(); a.meet(l(("roll", 2), ("bread", 1))); XCTAssertTrue(a.sentence.lowercased().contains("zwei brötli und ein brot"), a.sentence); a.heard("Hallo"); XCTAssertEqual(a.line, "Wie bitte?"); a.heard("zwei Brötli"); XCTAssertEqual(a.line, "Und ein Brot, bitte!"); a.heard("ein Brot"); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[0], 1)
        a.advance(); a.meet(l(("croissant", 1))); a.heard("zwei Gipfeli"); XCTAssertEqual(a.line, "Nur ein Gipfeli, bitte."); a.heard("ein Gipfeli und ein Stück Kuchen"); XCTAssertEqual(a.line, "Ich habe keinen Kuchen bestellt."); a.heard("drei Gipfeli"); XCTAssertEqual(a.line, "Macht nichts. Danke! Tschüss!"); XCTAssertEqual(a.stars[1], 2)
    }
    func testGermanShopping() {
        let a = game(.market, sells: false); a.meet(l(("carrot", 3), ("milk", 1))); XCTAssertTrue(a.line.contains("möchtest") || a.line.contains("darf")); a.tap(Shop.Good.of("carrot")); XCTAssertEqual(a.note, "ein Rüebli"); a.help(); XCTAssertEqual(a.note, "Rüebli, Milch"); a.heard("drei Rüebli bitte"); XCTAssertEqual(a.line, "Drei Rüebli. Noch etwas?")
        a.heard("eine Flasche Milch"); XCTAssertEqual(a.line, "Gern! Bitte schön: drei Rüebli und eine Flasche Milch."); a.advance(); a.meet(l(("tomato", 2))); a.heard("Tomaten"); XCTAssertEqual(a.line, "Wie viele Tomaten?"); a.heard("zwei"); XCTAssertTrue(a.served); a.advance(); a.meet(l(("egg", 1))); a.heard("einen Kaffee"); XCTAssertEqual(a.line, "Wir haben leider keinen Kaffee.")
    }

    // ---- money
    /// For every amount that can come up, the change is possible with the coins shown, and fits on the counter.
    func testChangeIsAlwaysPossible() {
        for m in [Shop.Money.francs, .rappen] { let step = m == .francs ? 100 : 10
            for t in stride(from: step, to: m.most, by: step) { let n = Shop.note(t, m), c = Shop.split(n - t, m.pieces(true)); XCTAssertGreaterThan(n, t); XCTAssertLessThanOrEqual(n, m.most); XCTAssertEqual(c?.reduce(0) { $0 + $1.key * $1.value }, n - t, "\(t)"); XCTAssertTrue(c?.values.allSatisfy { $0 <= 9 } ?? false) }
            for t in stride(from: step, through: m.most, by: step) { XCTAssertNotNil(Shop.split(t, m.pieces(false)), "\(t)") } }
        XCTAssertNil(Shop.split(50, Shop.Money.francs.pieces(true)))
    }
    func testOrdersStayAffordable() {
        for m in [Shop.Money.francs, .rappen] { for g in Shop.Good.all where g.place != nil { let p = Shop.price(g, m); XCTAssertGreaterThan(p, 0, g.id); XCTAssertEqual(p % (m == .francs ? 100 : 10), 0, g.id) }
            for p in Shop.Place.allCases { for sells in [true, false] { for k in 0..<5 { for _ in 0..<150 { let o = Shop.order(p, k, m, sells: sells), t = Shop.total(o, m); XCTAssertFalse(o.isEmpty); XCTAssertGreaterThan(t, 0); XCTAssertEqual(t % (m == .francs ? 100 : 10), 0); sells ? XCTAssertLessThan(t, m.most) : XCTAssertLessThanOrEqual(t, m.most) } } } } }
    }
    func testAmountsInWords() {
        for (v, t, d, e) in [(750, "7.50", "7 Franken 50", "7 francs 50"), (700, "7.–", "7 Franken", "seven francs"), (100, "1.–", "ein Franken", "one franc"), (50, "–.50", "50 Rappen", "50 rappen"), (120, "1.20", "ein Franken 20", "1 franc 20"), (2000, "20.–", "20 Franken", "twenty francs")] { XCTAssertEqual(Shop.tag(v), t); XCTAssertEqual(Shop.francs(v, .de), d); XCTAssertEqual(Shop.francs(v, .en), e) }
        XCTAssertEqual(de.off(-250), "Es fehlen noch 2 Franken 50."); XCTAssertEqual(de.off(-100), "Es fehlt noch ein Franken."); XCTAssertEqual(de.off(50), "50 Rappen zu viel."); XCTAssertEqual(Shop.Tongue.en.off(-120), "1 franc 20 more, please."); XCTAssertEqual(Shop.Tongue.en.off(100), "One franc too much."); XCTAssertEqual(de.pays(100, 1000), "Das macht einen Franken, gell? Hier sind 10 Franken.")
    }
    /// A whole guest, with the finger: goods, then change.
    func testSellingWithChange() {
        let a = game(.bakery, .rappen); a.meet(l(("roll", 2), ("croissant", 1))); a.heard("zwei Brötli und ein Gipfeli"); XCTAssertTrue(a.paying); XCTAssertFalse(a.served); XCTAssertEqual(a.due, 330); XCTAssertEqual(a.given, 1000); XCTAssertEqual(a.goal, 670); XCTAssertEqual(a.stars[0], 0)
        a.press(); XCTAssertEqual(a.payTries, 0, "nothing laid is no try"); for v in [500, 100, 50] { a.lay(v) }; a.press(); XCTAssertFalse(a.served); XCTAssertEqual(a.line, "Es fehlen noch 20 Rappen."); a.lay(20); a.lay(10); a.press(); XCTAssertEqual(a.line, "10 Rappen zu viel."); a.pick(10); XCTAssertEqual(a.sum, 670); a.press(); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[0], 2); XCTAssertEqual(a.bubble, .heart)
        a.press(); XCTAssertEqual(a.turn, 1); XCTAssertFalse(a.paying); XCTAssertTrue(a.laid.isEmpty); a.meet(l(("bread", 1))); a.heard("ein Brot"); for (v, n) in Shop.split(a.goal, a.money.pieces(true))! { for _ in 0..<n { a.lay(v) } }; a.heard("fertig"); XCTAssertEqual(a.stars[1], 1)
    }
    func testShoppingWithMoneyInEnglish() {
        let a = game(.cafe, sells: false, german: false, .francs); a.meet(l(("tea", 2), ("cookie", 1))); a.heard("two cups of tea and a cookie"); XCTAssertEqual(a.line, "Here you are: two cups of tea and a cookie. That's seven francs, please."); XCTAssertEqual(a.goal, 700); a.lay(500); XCTAssertEqual(a.line, "five"); a.lay(200); XCTAssertEqual(a.line, "seven"); a.press(); XCTAssertTrue(a.served); XCTAssertEqual(a.stars[0], 1); XCTAssertEqual(a.line, "That's right! Thank you! Bye!")
    }
    func testCountingUpAndHints() {
        let a = game(.market, .francs); a.meet(l(("cheese", 1), ("milk", 1))); a.heard("ein Stück Käse und eine Flasche Milch"); XCTAssertEqual(a.due, 700); a.lay(200); XCTAssertEqual(a.line, "neun"); a.lay(100); XCTAssertEqual(a.line, "zehn", "from the price up to the note"); a.pick(200); a.pick(100); XCTAssertEqual(a.sum, 0)
        a.help(); XCTAssertEqual(a.line, "Das macht 7 Franken, gell? Hier sind 10 Franken."); a.help(); XCTAssertEqual(a.line, "Ich bekomme 3 Franken."); a.help(); XCTAssertEqual(a.sum, 300); XCTAssertFalse(a.served); a.press(); XCTAssertEqual(a.stars[0], 2)
        for _ in 0..<12 { a.press(); if a.stage != .play { break }; for x in a.order { for _ in 0..<x.n { a.tap(x.good) } }; a.press(); XCTAssertTrue(a.paying); for (v, n) in Shop.split(a.goal, a.money.pieces(true))! { for _ in 0..<n { a.lay(v) } }; a.press(); XCTAssertTrue(a.served) }; XCTAssertEqual(a.stage, .done); XCTAssertEqual(a.stars, [2, 1, 1, 1, 1])
        egg.silent = true; let b = game(.market, .francs); b.meet(l(("cheese", 1))); b.heard("Käse"); XCTAssertTrue(b.paying); XCTAssertEqual(b.note, ""); b.lay(100); b.press(); XCTAssertEqual(b.note, "Es fehlen noch 4 Franken."); egg.silent = false
    }
    /// Every piece lies where it is drawn and inside the circle, on the table and worn.
    func testPiecesCanBeTapped() {
        for w in [false, true] { egg.worn = w; for (sells, m) in [(true, Shop.Money.francs), (false, .francs), (true, .rappen), (false, .rappen)] { let a = game(.bakery, sells: sells, m); a.meet(l(("roll", 1))); a.heard("ein Brötli"); XCTAssertTrue(a.paying); let p = m.pieces(sells)
            for (i, v) in p.enumerated() { _ = egg.render(); let (c, r) = a.slot(i); XCTAssertLessThan(hypot(c.x - 233, c.y - 233) + r, w ? 198 : 233, "\(w) \(v)"); let n = a.laid[v] ?? 0; egg.tap(c); XCTAssertEqual(a.laid[v], n + 1, "\(w) \(sells) \(v)"); if i > 0 { let q = a.slot(i - 1); if q.0.y == c.y { XCTAssertGreaterThan(c.x - q.0.x, 50) } } }
            _ = egg.render(); let before = a.sum; egg.tap(CGPoint(x: 204, y: 276)); XCTAssertLessThan(a.sum, before, "a piece on the counter goes back") } }; egg.worn = false
    }

    /// Every page as a picture: SHOTS = folder on the Mac.
    func testShopPlusShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        for w in [false, true] { egg.worn = w; var s: [CGImage] = []; func pic() { egg.dirty = true; s.append(egg.render()!) }; func calm() async throws { try await Task.sleep(for: .milliseconds(850)) }
            var a = game(.bakery, .rappen); a.choose(nil, nil); pic(); a.choose(.cafe, false, (false, Shop.Money.none)); pic(); a = game(.bakery, .rappen); a.meet(l(("roll", 2), ("croissant", 1))); try await calm(); a.heard("zwei Brötli"); pic(); a.heard("ein Gipfeli"); try await calm(); pic(); for v in [500, 100, 50] { a.lay(v) }; pic(); a.press(); pic(); a.help(); a.help(); a.help(); pic(); a.press(); try await calm(); pic()
            a = game(.market, .francs); a.meet(l(("cheese", 1), ("milk", 1))); try await calm(); a.heard("Käse und Milch"); try await calm(); pic(); a.lay(200); pic(); a.lay(200); a.press(); pic()
            a = game(.cafe, sells: false, german: false, .rappen); a.meet(l(("orangejuice", 3), ("cookie", 1))); try await calm(); pic(); a.heard("three orange juices and a cookie"); try await calm(); pic(); for v in a.money.pieces(false) { a.lay(v) }; pic(); a.lay(10); a.press(); pic(); a = game(.cafe, sells: false, .francs); a.meet(l(("tea", 2))); a.heard("zwei Tee"); try await calm(); a.lay(1000); pic(); a.pick(1000); a.lay(500); a.lay(100); a.press(); try await calm(); pic()
            egg.lay(Wheel(egg, "Café", a.more(nil).acts)); pic(); egg.lay(nil); try sheet(s, "\(out)/shop-plus\(w ? "-worn" : "").png", 5) }
    }
    /// What iOS really hears in German: ORDERS = folder with recordings (say -v Anna -o …), named place-number, beside each a .txt with what is said. Then a guest speaks German.
    /// Every sentence about a wrong amount fits into its line without getting smaller than 22 px.
    func testHintsStayReadable() {
        for t in [Shop.Tongue.de, .en] { for v in stride(from: 10, through: 4000, by: 10) { for s in [t.off(v), t.off(-min(v, 2000)), t.target(min(v, 2000), true), t.target(min(v, 2000), false)] { XCTAssertLessThanOrEqual(Canvas.width(s, 22, 500), 314, s) } } }
        XCTAssertEqual(Shop.Tongue.en.off(2090), "20 francs 90 too much."); XCTAssertEqual(Shop.Tongue.de.off(100), "Ein Franken zu viel.")
    }
    func testLiveGermanSpeech() async throws {
        guard let dir = ProcessInfo.processInfo.environment["ORDERS"] else { throw XCTSkip("keine Aufnahmen") }
        Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.timeout = 1e6; egg.net.mode = .wifi; egg.sound.volume = 0.1; egg.open("shop"); let a = egg.top as! ShopGame; a.choose(.cafe, true, (true, Shop.Money.none)); var good = 0, all = 0
        let ears = SFSpeechRecognizer(locale: Locale(identifier: "de-CH")) ?? SFSpeechRecognizer(locale: Locale(identifier: "de-DE")); print("LIVE Spracherkennung: erlaubt \(SFSpeechRecognizer.authorizationStatus().rawValue == 3), auf dem Gerät \(ears?.supportsOnDeviceRecognition ?? false), da \(ears?.isAvailable ?? false)")
        for f in try FileManager.default.contentsOfDirectory(atPath: dir).filter({ $0.hasSuffix(".wav") }).sorted() {
            a.place = [Shop.Place.cafe, .bakery, .market][Int(f.prefix(1))!]; a.stage = .play; egg.sound.tongue = a.tongue; egg.sound.hints = a.hints; let want = try String(contentsOfFile: "\(dir)/\(f.dropLast(4)).txt", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines), raw = try await egg.sound.hear(URL(fileURLWithPath: "\(dir)/\(f)")), t = de.likeliest(egg.sound.guesses.isEmpty ? [raw] : egg.sound.guesses, a.place), ok = de.hear(t).lines == de.hear(want).lines
            all += 1; good += ok ? 1 : 0; print("LIVE \(ok ? "ok  " : "NEIN") \(f): «\(want)» -> «\(t)»") }
        print("LIVE richtig gehört: \(good) von \(all)"); XCTAssertGreaterThanOrEqual(good * 10, all * 7)
        for w in [true, false] { let v = Sound.voice(Speaker(woman: w), "de") ?? Sound.best("de"); print("LIVE deutsche Stimme \(w ? "Frau" : "Mann"): \(v.map { "\($0.name) \($0.language)" } ?? "keine")"); XCTAssertEqual(v?.language.hasPrefix("de"), true) }
        a.choose(.cafe, true); a.begin(); XCTAssertTrue(egg.sound.speaking); let t0 = Date(); while egg.sound.speaking, -t0.timeIntervalSinceNow < 12 { egg.step(); try await Task.sleep(for: .milliseconds(40)) }; XCTAssertFalse(egg.sound.speaking); print("LIVE Gast sprach \(Date().timeIntervalSince(t0)) s: \(a.sentence)")
    }
}
extension ShopPlusTests { private func game(_ p: Shop.Place, _ m: Shop.Money) -> ShopGame { game(p, sells: true, german: true, m) } }

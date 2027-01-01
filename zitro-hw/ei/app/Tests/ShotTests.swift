import XCTest
@testable import ZitroEi

/// Pictures to look at, with live data: SHOTS = folder on the Mac.
@MainActor final class ShotTests: XCTestCase {
    func testShots() async throws {
        let env = ProcessInfo.processInfo.environment; guard let out = env["SHOTS"] else { throw XCTSkip("kein Ordner") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.timeout = 1e6; defer { egg.timeout = 30 }; egg.net.mode = .wifi; egg.sound.volume = 0.1
        func shot(_ n: String) throws { if egg.asleep { egg.wake() }; egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        func wait(_ s: Double) async { let t = Date(); while -t.timeIntervalSinceNow < s { egg.step(); try? await Task.sleep(for: .milliseconds(40)) } }
        func go(_ n: String, _ s: Double, _ f: () -> Void) async throws { egg.home(); f(); await wait(s); try shot(n); egg.sound.stopTalk() }
        if let k = env["FOODALLY_KEY"] { Secret.set("foodallyKey", k) }
        try shot("a1-home-wifi"); egg.net.mode = .weak; Store.set("mAh", 60.0); try shot("a2-home-schwach"); egg.net.mode = .lte; egg.charging = true; egg.silent = true; try shot("a3-home-4g-laden"); egg.silent = false; egg.charging = false; egg.net.mode = .off; try shot("a4-home-aus"); egg.net.mode = .wifi
        egg.keyDown(.b); await wait(0.35); try shot("a5-halten"); egg.keyUp(.b); egg.home(); egg.keyDown(.b); egg.keyDown(.c); await wait(0.35); try shot("a6-beide-halten"); egg.keyUp(.b); egg.keyUp(.c); try shot("a7-schnell"); egg.lay(nil)
        try await go("b1-wetter", 3) { egg.open("weather") }; egg.touch(.began(CGPoint(x: 233, y: 233))); await wait(0.4); try shot("b2-lang"); await wait(0.4); try shot("b3-rad"); egg.touch(.ended(CGPoint(x: 233, y: 233))); egg.lay(nil)
        try await go("c1-tenor", 2.5) { egg.open("tenor") }; try await go("c2-tenor-audio", 6) { let a = TenorListen(egg); egg.open(a, id: "news") }
        try await go("d1-geld", 2) { egg.command("50 Franken in Euro") }; try await go("d2-feiertage", 2.5) { egg.command("Wann sind Schulferien in Zürich") }; try await go("d3-weg", 7) { egg.command("Wie komme ich nach Bern") }
        try await go("e1-liste", 1) { Food.list = []; for n in ["Butter", "Milch", "Rüebli", "Brot"] { Food.add(n, egg) }; egg.open("food") }; try await go("e2-preis", 6) { egg.command("Was kostet Butter") }; try await go("e3-aktionen", 27) { egg.command("Aktionen") }
        egg.home(); egg.open("sketch"); let s = egg.top as! Sketch; for l in [[(120, 300), (120, 200), (230, 120), (340, 200), (340, 300), (120, 300)], [(200, 300), (200, 240), (250, 240), (250, 300)]] { egg.touch(.began(CGPoint(x: l[0].0, y: l[0].1))); for p in l.dropFirst() { egg.touch(.moved(CGPoint(x: p.0, y: p.1))) }; egg.touch(.ended(CGPoint(x: l.last!.0, y: l.last!.1))) }
        try shot("f1-skizze"); s.press(); await wait(2); try shot("f2-gelesen"); s.view = .draw; s.working = "Aquarell"; try shot("f3-entsteht"); s.working = ""; egg.lay(Wheel(egg, "Umwandeln in", Atelier.styles.map { Act($0.emoji, $0.name) {} })); try shot("f4-arten"); egg.lay(nil)
        try await go("g1-mati-start", 0.2) { egg.open("mati") }
        if let u = env["MATI"] {
            Mati.origin = u; try await Mati.create(egg); await wait(2); try shot("g2-mati-allein"); let l = MatiLive.now(egg)!; l.pin("Plakate bis Freitag drucken"); await wait(0.8); l.pin("Einkaufen\n- [ ] Brot\n- [x] Milch\n- [ ] Kerzen"); await wait(0.8); l.pin("Haus", Sketch.picture(s.pages[0])); await wait(1); l.pin("Wer hat den Schlüssel zum Saal?"); await wait(1); l.paint(l.items[0].id, "#bfe0ff"); await wait(3)
            let v = MatiLiveBoard(egg); egg.open(v); await wait(0.5); try shot("g3-board"); for k in 0..<4 { v.next(); await wait(0.2); try shot("g4-ding\(k)") }; egg.lay(Wheel(egg, "Notiz", v.more(nil).acts)); try shot("g5-rad"); egg.lay(nil); egg.open(MatiInvite(egg)); try shot("g6-einladen"); egg.leave(); l.write("Treffpunkt 8 Uhr beim Tor 3"); egg.open(MatiPad(egg)); await wait(1); try shot("g7-block"); Mati.join = ""; _ = MatiLive.now(egg); try await go("g8-start-mit-boards", 0.2) { egg.open("mati") }
        }
        egg.home()
    }
    /// Every page of the menu, as the wearer finds it.
    func testMenu() throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.menu()
        for i in 0..<12 { guard let m = egg.top as? Launcher, i == 0 || m.page > 0 else { break }; egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: String(format: "%@/menu-%02d.png", out, i))); m.next() }
    }
    /// The place from cell towers with live data, and the screens as the wearer sees them on the neck: one sheet each.
    func testPlaceAndNeck() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.timeout = 1e6; egg.net.mode = .lte; egg.silent = true; let old = Secret.get("eggKey"), key = ProcessInfo.processInfo.environment["EGG_KEY"]; Secret.set("eggKey", key); defer { Secret.set("eggKey", old) }
        func sheet(_ l: [CGImage], _ n: String, _ cols: Int) throws { let w = 330.0, rows = (l.count + cols - 1) / cols, f = UIGraphicsImageRendererFormat(); f.scale = 1
            let im = UIGraphicsImageRenderer(size: CGSize(width: w * Double(cols), height: w * Double(rows)), format: f).image { c in UIColor.darkGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: w * Double(cols), height: w * Double(rows))); for (i, p) in l.enumerated() { let r = CGRect(x: Double(i % cols) * w + 5, y: Double(i / cols) * w + 5, width: w - 10, height: w - 10); c.cgContext.saveGState(); c.cgContext.addEllipse(in: r); c.cgContext.clip(); UIImage(cgImage: p).draw(in: r); c.cgContext.restoreGState() } }
            try im.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        func pic() -> CGImage { egg.dirty = true; return egg.render()! }
        egg.command("Wo bin ich"); let w = egg.top as! Where; for _ in 0..<200 where w.fix == nil || w.busy { egg.step(); try await Task.sleep(for: .milliseconds(100)) }; print("LIVE Ort: \(w.line), \(w.fix?.cells.count ?? 0) Zellen, daneben \(egg.place.off.map { Where.far($0) } ?? "?"), \(w.stops.prefix(3))"); XCTAssertNotNil(w.fix)
        func map() async throws { for _ in 0..<100 { egg.step(); try await Task.sleep(for: .milliseconds(100)); if !w.zoom.moving, !w.zoom.loading, let p = w.plan, abs(p.metres / w.zoom.metres - 1) < 0.1 { return } } }
        try await map(); print("LIVE Zentrum: \(w.middle), Karte: \(w.plan.map { "\($0.at) \($0.metres) m" } ?? "keine")"); XCTAssertEqual(w.plan?.swiss, key != nil); XCTAssertTrue(w.street.contains { $0.isNumber }, w.street)
        var l = [pic()]; for _ in 0..<3 { w.next(); l.append(pic()) }; w.page = 0; egg.worn = true; try await map(); l.append(pic()); egg.worn = false; try await map()
        for r in [2000.0, 12, 450] { w.fix!.radius = r; w.found(w.fix!); try await map(); l.append(pic()) }; try sheet(l, "p1-ort", 4)
        egg.worn = true; Egg.testing = true; l = []; for id in ["Home", "calc", "weather", "departures", "timer", "tasks", "radio", "book", "auth", "chess", "tenor", "food"] { egg.home(); if id != "Home" { egg.open(id) }; l.append(pic()) }
        egg.home(); egg.lay(Quick(egg)); l.append(pic()); egg.lay(nil); egg.open("weather"); egg.keyDown(.b); try await Task.sleep(for: .milliseconds(380)); l.append(pic()); egg.keyUp(.b); egg.keyDown(.c); try await Task.sleep(for: .milliseconds(380)); l.append(pic()); egg.keyUp(.c); egg.lay(Wheel(egg, "Wetter", [Act("🔄", "Neu") {}, Act("📅", "Fünf Tage") {}, Act("🏠", "Start") {}])); l.append(pic()); try sheet(l, "p2-hals", 4)
    }
    /// The way from the street to the planets and each of them.
    func testZoom() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = false; defer { Egg.testing = true }; let egg = Egg(); egg.timeout = 1e6; egg.net.mode = .lte; egg.silent = true; let old = Secret.get("eggKey"), key = ProcessInfo.processInfo.environment["EGG_KEY"]; Secret.set("eggKey", key); defer { Secret.set("eggKey", old) }
        func sheet(_ l: [CGImage], _ n: String, _ cols: Int) throws { let w = 330.0, rows = (l.count + cols - 1) / cols, f = UIGraphicsImageRendererFormat(); f.scale = 1
            let im = UIGraphicsImageRenderer(size: CGSize(width: w * Double(cols), height: w * Double(rows)), format: f).image { c in UIColor.darkGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: w * Double(cols), height: w * Double(rows))); for (i, p) in l.enumerated() { let r = CGRect(x: Double(i % cols) * w + 5, y: Double(i / cols) * w + 5, width: w - 10, height: w - 10); c.cgContext.saveGState(); c.cgContext.addEllipse(in: r); c.cgContext.clip(); UIImage(cgImage: p).draw(in: r); c.cgContext.restoreGState() } }
            try im.pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
        func pic() -> CGImage { egg.dirty = true; return egg.render()! }
        egg.command("Wo bin ich"); let w = egg.top as! Where; for _ in 0..<200 where w.fix == nil || w.busy { egg.step(); try await Task.sleep(for: .milliseconds(100)) }; XCTAssertNotNil(w.fix); w.fix!.radius = 450; w.found(w.fix!)
        func map() async throws { for _ in 0..<60 { egg.step(); try await Task.sleep(for: .milliseconds(100)); if !w.zoom.moving, !w.zoom.loading, let p = w.plan, abs(p.metres / w.zoom.metres - 1) < 0.1 { return } } }
        // the whole way out, both sides of every change of picture
        let first = w.start.z; var l: [CGImage] = []; for z in [first, 5.5, 7, 8.2, 8.6, 8.9, 9.5, 11, 12, 13, 13.8, 14.6, 15.4, 16.2, 17, 17.8, 18.6, 19.4, 20.3, 21, 21.7, 22.5, 23.2, 24] { var c = w.start; c.z = z; w.zoom.fly(c); w.zoom.step(late: 9); w.zoom.touch(false); if w.zoom.street { try await map() }; l.append(pic()) }; try sheet(l, "p3-zoom", 6)
        l = []; for b in Body.allCases { w.zoom.fly(.body(b)); for _ in 0..<3 { w.zoom.step(late: 9) }; l.append(pic()) }; egg.worn = true; l.append(pic()); w.zoom.fly(.planets); w.zoom.step(late: 9); l.append(pic()); egg.worn = false; try sheet(l, "p4-planeten", 6); _ = w.back()
    }
    /// The shop game: every place and side, on the table and worn, and all its goods and guests.
    func testShop() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        Vault.folder = "test"; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Egg.testing = true; let egg = Egg(); var l: [CGImage] = []
        func pic() { egg.dirty = true; l.append(egg.render()!) }; func o(_ x: (String, Int)...) -> [Shop.Line] { x.map { Shop.Line($0.0, $0.1) } }; func calm() async throws { try await Task.sleep(for: .milliseconds(850)) }
        for w in [false, true] { egg.worn = w; l = []; egg.home(); egg.open("shop"); let a = egg.top as! ShopGame
            a.choose(.cafe, true); try await calm(); pic(); a.begin(); a.meet(o(("lemonade", 2), ("cookie", 1), ("hotchocolate", 3))); try await calm(); pic(); a.help(); a.help(); pic(); a.tap(Shop.Good.of("lemonade")); a.tap(Shop.Good.of("lemonade")); a.tap(Shop.Good.of("cookie")); pic(); a.heard("three hot chocolates"); try await calm(); pic()
            a.choose(.bakery, true); pic(); a.begin(); a.meet(o(("roll", 1), ("cake", 2))); try await calm(); a.heard("two rolls and a pretzel"); try await calm(); pic(); a.heard("Hallo"); try await calm(); pic(); a.choose(.bakery, false); a.begin(); a.meet(o(("croissant", 2), ("bread", 1))); try await calm(); pic(); a.heard("a croissant and a loaf of bread"); try await calm(); pic()
            a.choose(.market, false); pic(); a.begin(); a.meet(o(("apple", 3), ("milk", 1), ("carrot", 2))); try await calm(); pic(); a.help(); pic(); a.heard("three apples, a bottle of milk and two carrots"); try await calm(); pic(); a.stars = [1, 1, 2, 1, 2]; a.stage = .done; pic(); a.choose(.cafe, false); a.begin(); try await calm(); pic()
            egg.keyDown(.b); try await Task.sleep(for: .milliseconds(380)); pic(); egg.keyUp(.b); egg.lay(Wheel(egg, "Café", a.more(nil).acts)); pic(); egg.lay(nil); egg.open(Launcher(egg)); pic()
            let c = 5, z = 466, f = UIGraphicsImageRendererFormat(); f.scale = 1; let rows = (l.count + c - 1) / c
            try UIGraphicsImageRenderer(size: CGSize(width: c * z, height: rows * z), format: f).image { x in UIColor.darkGray.setFill(); x.fill(CGRect(x: 0, y: 0, width: c * z, height: rows * z)); for (i, p) in l.enumerated() { let r = CGRect(x: i % c * z + 3, y: i / c * z + 3, width: z - 6, height: z - 6); x.cgContext.saveGState(); x.cgContext.addEllipse(in: r); x.cgContext.clip(); UIImage(cgImage: p).draw(in: r); x.cgContext.restoreGState() } }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/shop\(w ? "-worn" : "").png")) }
        egg.home(); egg.worn = false
    }
}

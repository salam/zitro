import XCTest

/// Real touches on the drawn case, and an alarm while the app is closed.
@MainActor final class TouchTests: XCTestCase {
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private func allow() { for _ in 0..<4 { let b = home.alerts.buttons.matching(NSPredicate(format: "label IN {'Allow','Allow While Using App','Erlauben','Allow Full Access','OK'}")).firstMatch; if b.waitForExistence(timeout: 3) { b.tap() } else { return } } }
    private func shot(_ n: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a); if let d = ProcessInfo.processInfo.environment["SHOTS"] { try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(d)/ui-\(n).png")) } }
    /// Millimetres on the case, seen from its middle, at actual size (460 ppi, scale 3).
    private func at(_ a: XCUIApplication, _ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { let k: CGFloat = 460 / 25.4 / 3; return a.descendants(matching: .any)["egg"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).withOffset(CGVector(dx: x * k, dy: -y * k)) }

    func testButtonsAndGlass() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "calc"]; a.launch(); allow(); let e = a.descendants(matching: .any)["egg"]
        func now(_ v: String, _ w: String) { let p = NSPredicate(format: "value == %@", v); XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: p, object: e)], timeout: 4), .completed, "\(w): \(e.value ?? "")") }
        let right = at(a, 17, 19), left = at(a, -16.5, 19)
        now("Calc", "offen"); right.press(forDuration: 0.9); now("Launcher", "rechts halten"); shot("3-menue"); left.press(forDuration: 0.9); now("Home", "links halten")
        right.press(forDuration: 0.9); now("Launcher", "Menü"); left.tap(); now("Home", "links klicken")
        a.terminate(); a.launchArguments = ["-real", "YES", "-app", "food"]; a.launch(); now("FoodList", "Einkaufen")
        right.tap(); now("FoodBasket", "rechts klicken"); left.tap(); now("FoodList", "zurück"); at(a, 0, -18).tap(); now("FoodAdd", "Knopf A"); at(a, 0, 18).tap(); now("FoodUsual", "Glas oben"); shot("4-glas")
    }
    /// The battery above the egg can be set by hand, and the card pulled in the settings.
    func testBatteryAndCard() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "card"]; a.launch(); allow()
        func battery(_ n: Int) -> XCUIElement { a.buttons["Akku \(n) Prozent"] }; let any = a.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Akku '")).firstMatch
        XCTAssertTrue(any.waitForExistence(timeout: 5)); any.tap(); XCTAssertTrue(a.buttons["10 %"].waitForExistence(timeout: 4)); a.buttons["10 %"].tap(); shot("5-akku"); a.switches["Am Kabel"].switches.firstMatch.tap(); XCTAssertTrue(a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS '240 mA' OR value CONTAINS '240 mA'")).firstMatch.waitForExistence(timeout: 3), "lädt nicht"); shot("5-akku-kabel"); a.switches["Am Kabel"].switches.firstMatch.tap()
        at(a, 0, -40).tap(); XCTAssertTrue(battery(10).waitForExistence(timeout: 4)); shot("5-akku-zehn"); battery(10).tap(); a.buttons["100 %"].tap(); at(a, 0, -40).tap(); XCTAssertTrue(battery(100).waitForExistence(timeout: 4))
        a.buttons["Einstellungen"].firstMatch.tap(); let s = a.switches["Karte eingesteckt"]; for _ in 0..<4 where !s.isHittable { a.swipeUp(velocity: .slow) }; shot("6-karte"); s.switches.firstMatch.tap(); XCTAssertEqual(s.value as? String, "0"); s.switches.firstMatch.tap(); XCTAssertEqual(s.value as? String, "1")
    }
    /// Who reads aloud is chosen in the settings; only the service asks for a key.
    func testVoices() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "calc"]; a.launch(); allow(); a.buttons["Einstellungen"].firstMatch.tap(); let s = a.buttons["Stimme"]; XCTAssertTrue(s.waitForExistence(timeout: 4)); s.tap()
        func row(_ n: String) -> XCUIElement { a.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", n)).firstMatch }
        XCTAssertTrue(row("Pico").waitForExistence(timeout: 4)); row("Pico").tap(); XCTAssertTrue(row("Pico").isSelected); a.buttons["Probe hören"].tap(); shot("7-stimme-pico"); XCTAssertFalse(a.secureTextFields.firstMatch.exists)
        XCTAssertTrue(row("Sano").exists); shot("7-stimme-sano"); row("Remote").tap(); XCTAssertTrue(a.secureTextFields.firstMatch.waitForExistence(timeout: 3)); shot("7-stimme-remote"); row("iPhone").tap(); XCTAssertTrue(row("iPhone").isSelected); XCTAssertFalse(a.secureTextFields.firstMatch.exists)
    }
    /// A real finger that stays on the glass opens the wheel; a tap on its middle closes it.
    func testLongTouchOnTheGlass() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "calc"]; a.launch(); allow(); let e = a.descendants(matching: .any)["egg"]
        func now(_ v: String, _ w: String) { XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", v), object: e)], timeout: 4), .completed, "\(w): \(e.value ?? "")") }
        now("Calc", "offen"); let m = at(a, 0, 5.5); m.press(forDuration: 1); now("Wheel", "lang"); m.tap(); now("Calc", "zurück")
    }
    /// A finger beside the case turns it round; behind, the buttons are mirrored; on the neck they stand on their head with the picture.
    func testTurnAndWear() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "calc"]; a.launch(); allow(); let e = a.descendants(matching: .any)["egg"]
        func now(_ v: String, _ w: String, _ key: String = "value") { XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "\(key) == %@", v), object: e)], timeout: 5), .completed, "\(w): \(e.label) \(e.value ?? "")") }
        now("Calc", "offen"); at(a, -26, -29).press(forDuration: 0.05, thenDragTo: at(a, -14, -29)); now("Zitro Ei, Vorne", "wenig gedreht", "label"); sleep(1)
        at(a, -26, -29).press(forDuration: 0.05, thenDragTo: at(a, 24, -29)); now("Zitro Ei, Hinten", "gedreht", "label"); sleep(1); shot("t1-hinten"); at(a, 0, 5).tap(); now("Calc", "Rückseite hat kein Glas")
        at(a, -17.5, 19.4).press(forDuration: 0.9); now("Launcher", "B von hinten"); at(a, 16.7, 20.8).tap(); now("Home", "C von hinten")
        a.buttons["Am Hals"].tap(); now("Zitro Ei, Am Hals", "Hals", "label"); sleep(1); shot("t2-hals"); at(a, 15.8, -12.8).press(forDuration: 0.9); now("Launcher", "rechts unten halten"); shot("t3-hals-menue"); at(a, -16.6, -11.8).tap(); now("Home", "links unten")
        a.buttons["Vorne"].tap(); now("Zitro Ei, Vorne", "zurück", "label"); at(a, 17, 19).press(forDuration: 0.9); now("Launcher", "vorne wie immer")
    }
    /// Hold A: the microphone opens and closes again, the egg is ready afterwards.
    func testHoldAndSpeak() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "tasks"]; a.launch(); let e = a.descendants(matching: .any)["egg"], A = at(a, 0, -18); A.press(forDuration: 1.5); allow(); sleep(2)
        A.press(forDuration: 2.5, thenDragTo: A); XCTAssertEqual(a.state, .runningForeground); shot("6-gesprochen"); sleep(4); XCTAssertEqual(e.value as? String, "Tasks"); shot("7-danach")
    }
    /// What comes in on the import page is still there after going back and closing the settings.
    func testImportsSurviveTheSettings() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "calc"]; a.launch(); allow(); let who = "Nora\(Int.random(in: 100...999))"
        func settings() { a.buttons["Einstellungen"].firstMatch.tap(); XCTAssertTrue(a.navigationBars["Einstellungen"].waitForExistence(timeout: 5)) }
        func find(_ e: XCUIElement) -> Bool { for _ in 0..<8 { if e.exists { return true }; a.swipeUp(velocity: .slow) }; return e.exists }
        settings(); a.staticTexts["Daten holen und verbinden"].tap(); let paste = a.buttons.matching(NSPredicate(format: "label IN {'Paste','Einsetzen','Einfügen'}")).firstMatch
        for (t, r) in [("BEGIN:VCARD\r\nFN:\(who)\r\nEND:VCARD", "1 Kontakte"), ("otpauth://totp/\(who)?secret=GEZDGNBVGY3TQOJQ", "1 Konto")] { UIPasteboard.general.string = t; sleep(1); XCTAssertTrue(paste.waitForExistence(timeout: 5)); paste.tap(); XCTAssertTrue(a.staticTexts[r].waitForExistence(timeout: 5), r) }
        a.navigationBars.buttons.firstMatch.tap(); XCTAssertTrue(a.navigationBars["Einstellungen"].waitForExistence(timeout: 5)); a.buttons["Fertig"].tap(); sleep(1); settings()
        XCTAssertTrue(find(a.textFields.matching(NSPredicate(format: "value CONTAINS %@", who)).firstMatch), "Kontakt fehlt"); XCTAssertTrue(find(a.staticTexts[who].firstMatch), "Konto fehlt"); shot("9-einstellungen")
    }
    func testTimerRingsWhileTheAppIsClosed() {
        let a = XCUIApplication(); a.launchArguments = ["-app", "timer", "-due", "45"]; a.launch(); allow(); XCUIDevice.shared.press(.home); sleep(2)
        let t = home.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Testtimer'")).firstMatch; XCTAssertTrue(t.waitForExistence(timeout: 60), "nichts hat geklingelt"); shot("5-klingelt"); sleep(14); a.activate(); sleep(3); shot("8-wieder-offen"); XCTAssertNotEqual(a.descendants(matching: .any)["egg"].value as? String, "klingelt")
    }

    /// Two real fingers: afterwards the left button first leads back to the own place, and only then out of the program. Needs a simulated place.
    func testPinchTheMap() {
        let a = XCUIApplication(); a.launchArguments = ["-real", "YES", "-app", "where"]; a.launch(); allow(); let e = a.descendants(matching: .any)["egg"], left = at(a, -16.5, 19)
        func now(_ v: String, _ w: String) { XCTAssertEqual(XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", v), object: e)], timeout: 4), .completed, "\(w): \(e.value ?? "")") }
        sleep(9); shot("z1-karte"); for i in 2...5 { e.pinch(withScale: 0.35, velocity: -1.5); sleep(1); shot("z\(i)") }; now("Where", "kein Rad, kein Tippen"); left.tap(); now("Where", "erst zurück zum Ort"); sleep(3); shot("z6-zurueck"); left.tap(); now("Home", "dann hinaus")
    }
}

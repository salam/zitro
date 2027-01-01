import XCTest
@testable import ZitroEi

/// «Gespräche»: what is kept, what never is, and who gets to see it.
@MainActor final class TalksTests: XCTestCase {
    private var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Mati.waiting = []; Mati.boards = []; Mati.demo = false; Mati.join = ""; Codes.reset(); TalkBook.wipe(); egg = Egg(); egg.net.mode = .wifi }
    override func tearDown() async throws { Codes.reset(); TalkBook.wipe(); Mati.boards = []; Mati.join = "" }
    private var kept: [TalkBook.Said] { TalkBook.read() ?? [] }
    private func pin(_ t: Talks, _ p: String = "1234") { for c in p { t.type(String(c)) } }
    private func on() -> Talks { egg.open("talks"); let t = egg.top as! Talks; t.press(); XCTAssertEqual(t.view, .pin); pin(t); pin(t); XCTAssertEqual(t.view, .days); XCTAssertTrue(TalkBook.on); return t }
    private func put(_ l: [(Double, String, String)]) { var last = Date.distantPast, id = UUID(); let now = Date(); TalkBook.write(l.map { d, q, a in let at = now.addingTimeInterval(-d * 86400); if at.timeIntervalSince(last) > 3600 { id = UUID() }; last = at; return TalkBook.Said(talk: id, at: at, q: q, a: a) }) }
    private func until(_ n: String, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < 8 { try? await Task.sleep(for: .milliseconds(30)) }; XCTAssertTrue(f(), n) }
    private func has(_ t: String) -> Bool { _ = egg.render(); return egg.canvas.said.contains { $0.contains(t) } }

    // ---- what is kept
    func testOffByDefaultAndOnlyWithAPin() {
        XCTAssertFalse(TalkBook.on); egg.remember("Frage", "Antwort", keep: "Frage"); XCTAssertTrue(kept.isEmpty); XCTAssertEqual(egg.chat.count, 1)
        egg.open("talks"); let t = egg.top as! Talks; XCTAssertTrue(has("Gespräche: aus")); XCTAssertTrue(has("wer das Ei findet")); t.press(); pin(t, "1234"); pin(t, "9999"); XCTAssertFalse(TalkBook.on, "two different PINs"); pin(t); pin(t); XCTAssertTrue(TalkBook.on); XCTAssertTrue(has("Noch nichts da"))
        egg.remember("Material\n\nFrage: Wie?", "So.", keep: "Wie?"); XCTAssertEqual(kept.map(\.q), ["Wie?"]); egg.remember("Und?", "Auch.", keep: "Und?"); XCTAssertEqual(kept.count, 2); XCTAssertEqual(Set(kept.map(\.talk)).count, 1)
        egg.remember("Von einem anderen Programm", "x"); XCTAssertEqual(kept.count, 2, "only who says so is kept")
        let raw = try? String(contentsOf: Vault.url(TalkBook.file), encoding: .utf8); XCTAssertFalse(raw?.contains("Material") ?? true); XCTAssertNil(Store.box.data(forKey: "talks"))
    }
    /// The rules of the running talk stay: 90 seconds, four turns. They only decide where a kept talk ends.
    func testPauseBeginsANewTalk() {
        _ = on(); let t = Date(); egg.remember("a", "b", at: t, keep: "a"); XCTAssertEqual(egg.before(t + 80).count, 1); egg.remember("c", "d", at: t + 82, keep: "c"); XCTAssertEqual(Set(kept.map(\.talk)).count, 1)
        XCTAssertEqual(egg.before(t + 180).count, 0); egg.remember("e", "f", at: t + 181, keep: "e"); XCTAssertEqual(Set(kept.map(\.talk)).count, 2); for i in 0..<6 { egg.remember("q\(i)", "a", at: t + 182, keep: "q\(i)") }; XCTAssertEqual(egg.chat.count, 4); XCTAssertEqual(kept.count, 9)
    }
    /// What is left out counts only as long as the AI still hears it, and being switched off is no secret.
    func testLeftOutOnlyInItsOwnTalk() {
        egg.remember("vorher", "x", keep: "vorher"); _ = on(); egg.remember("gleich danach", "x", keep: "gleich danach"); XCTAssertEqual(kept.map(\.q), ["gleich danach"], "asked before it was switched on")
        let t = Date(); egg.remember("Ein Board", "x", at: t); egg.remember("dazu", "x", at: t + 20, keep: "dazu"); XCTAssertEqual(kept.count, 1)
        XCTAssertTrue(egg.before(t + 120).isEmpty); egg.remember("später", "x", at: t + 122, keep: "später"); egg.remember("und weiter", "x", at: t + 140, keep: "und weiter"); XCTAssertEqual(kept.map(\.q), ["gleich danach", "später", "und weiter"])
    }
    func testChildProtection() async {
        _ = on(); egg.remember("gross", "x", keep: "gross"); egg.guardian = Guardian(on: true); XCTAssertTrue(egg.chat.isEmpty); egg.remember("klein", "x", keep: "klein"); XCTAssertEqual(kept.map(\.q), ["gross"]); XCTAssertFalse(TalkBook.open(egg))
        egg.open("talks"); XCTAssertTrue(egg.top is Home); egg.command("Was hast du gestern gesagt?"); XCTAssertTrue(egg.top is Home)
        let t = Talks(egg); egg.open(t); t.press(); XCTAssertEqual(t.view, .front, "also when another program leads here"); t.heard("Was hast du gestern gesagt?"); XCTAssertEqual(t.view, .front)
        egg.guardian = Guardian(); egg.remember("wieder gross", "x", keep: "wieder gross"); XCTAssertEqual(kept.map(\.q), ["gross", "wieder gross"]); XCTAssertEqual(Set(kept.map(\.talk)).count, 2)
    }
    func testSecretsStayOut() {
        _ = on(); Mati.boards = [.init(code: "eins-zwei-drei", origin: "http://127.0.0.1:8")]; Secret.set("payLock", "ABCD-EFGH-JKLM")
        for s in ["Meine PIN ist 9876", "Das Passwort lautet Sommer", "Der Code ist 492 018", "Meine Karte ist 4242 4242 4242 4242", "CH93 0076 2011 6238 5295 7", "Das Board heisst eins zwei drei", "Komm aufs Board Eins-Zwei-Drei", "Nimm 1234", "abcd efgh jklm", "iban bitte"] { XCTAssertTrue(TalkBook.secret(s), s) }
        for s in ["Wie weit ist der Mond weg? Etwa 384 000 Kilometer.", "Was ist der Zipcode", "Eins, zwei, vier", "Wann war die Schlacht 1815?", "Was ist eine Pinie?", "Ruf 044 123 45 67 an", "Wie viele Einwohner hat Bern? 134 794"] { XCTAssertFalse(TalkBook.secret(s), s) }
        egg.remember("a", "b", keep: "a"); egg.remember("Meine PIN ist 9876", "Gut.", keep: "Meine PIN ist 9876"); egg.remember("Und wie war die Zahl?", "Neun acht sieben sechs.", keep: "Und wie war die Zahl?"); XCTAssertEqual(kept.map(\.q), ["a"], "nor what is asked because of it")
        egg.told("Neun acht sieben sechs."); XCTAssertTrue(egg.chat.last!.shut == false && egg.chat[1].shut); egg.told("b"); Secret.set("payLock", nil)
    }
    /// Decided when the question is asked: a board, codes, payments and the bank keep nothing, and neither does «Erklären» on top of them.
    func testProgramsWithSecrets() {
        _ = on(); XCTAssertTrue(TalkBook.open(egg)); for a in [MatiBoard(egg), MatiPad(egg), Auth(egg), Wallet.sample(egg), BankMonth(egg), McpApp(egg), Messenger(egg), Mail(egg)] as [App] { egg.home(); egg.open(a); egg.open(Answer(egg, "Was?", about: "x", answer: "y")); XCTAssertFalse(TalkBook.open(egg), "\(type(of: a))") }
        egg.home(); egg.open(Answer(egg, "Wer?", about: Mati.context("Plakate"), answer: "y")); XCTAssertFalse(TalkBook.open(egg)); egg.home(); egg.open("weather"); XCTAssertTrue(TalkBook.open(egg))
    }
    func testThirtyDaysAndNoMore() {
        _ = on(); put([(40, "alt", "x"), (31, "auch alt", "x"), (29, "jung", "x")]); XCTAssertEqual(kept.count, 3); _ = Egg(); XCTAssertEqual(kept.map(\.q), ["jung"], "gone from the disk when the egg starts")
        TalkBook.write((0..<600).map { TalkBook.Said(talk: UUID(), at: Date(), q: "\($0)", a: "x") }); TalkBook.prune(); XCTAssertEqual(kept.count, 500); XCTAssertEqual(kept.last?.q, "599"); XCTAssertEqual(kept.first?.q, "100")
        TalkBook.add("lang", String(repeating: "x", count: 9000)); XCTAssertEqual(kept.last?.a.count, 1500)
    }
    /// A file that cannot be read now is not an empty one.
    func testUnreadableIsNotEmpty() throws {
        _ = on(); put([(1, "wichtig", "x")]); let u = Vault.url(TalkBook.file), fm = FileManager.default; try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: u.path); defer { try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path) }
        XCTAssertNil(TalkBook.read()); TalkBook.add("neu", "y"); XCTAssertNil(TalkBook.prune()); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: u.path); XCTAssertEqual(kept.map(\.q), ["wichtig"])
    }

    // ---- who sees it
    func testPinAndLock() {
        var t = on(); put([(1, "Wie weit ist der Mond weg?", "Weit.")]); egg.home(); egg.open("talks"); t = egg.top as! Talks; XCTAssertFalse(has("Mond")); t.press(); pin(t, "1111"); XCTAssertEqual(t.view, .pin); XCTAssertFalse(has("Mond")); pin(t); XCTAssertEqual(t.view, .days); XCTAssertTrue(has("Gestern"))
        for f in [{ self.egg.sleep(); self.egg.wake() }, { self.egg.open(Calc(self.egg)); self.egg.leave() }, { self.egg.lock() }] as [() -> Void] { t.press(); if t.view == .pin { pin(t) }; XCTAssertEqual(t.view, .days); f(); XCTAssertEqual(t.view, .front); XCTAssertTrue(t.rows.isEmpty); XCTAssertFalse(t.unlocked); XCTAssertNil(t.knows); XCTAssertFalse(t.gist!.contains("Mond")) }
        XCTAssertTrue(t.more(nil).secret); XCTAssertFalse(t.more(nil).common)
    }
    /// Somebody who finds the egg and chooses a new PIN must not read the old talks.
    func testForgottenPinTakesTheTalksAlong() { _ = on(); put([(1, "privat", "x")]); Codes.reset(); XCTAssertTrue(kept.isEmpty); XCTAssertFalse(TalkBook.on) }
    func testOffAsksAboutDeleting() {
        let t = on(); put([(1, "a", "x")]); func tap(_ x: CGFloat, _ y: CGFloat) { _ = egg.render(); egg.tap(CGPoint(x: x, y: y)) }
        _ = t.back(); tap(155, 390); XCTAssertEqual(t.view, .off); XCTAssertTrue(TalkBook.on); _ = t.back(); XCTAssertEqual(t.view, .front); XCTAssertTrue(TalkBook.on); tap(155, 390); tap(233, 370); XCTAssertFalse(TalkBook.on); XCTAssertEqual(kept.count, 1); XCTAssertEqual(t.view, .front)
        egg.remember("b", "x", keep: "b"); XCTAssertEqual(kept.count, 1); XCTAssertTrue(has("Einschalten")); tap(155, 390); XCTAssertEqual(t.view, .days, "what was left can still be read"); _ = t.back(); tap(233, 328); XCTAssertTrue(TalkBook.on); _ = t.back()
        tap(155, 390); tap(233, 300); XCTAssertFalse(TalkBook.on); XCTAssertTrue(kept.isEmpty); t.press(); XCTAssertTrue(TalkBook.on); put([(1, "a", "x")]); _ = t.back(); tap(311, 390); XCTAssertEqual(t.view, .wipe); tap(233, 300); XCTAssertTrue(kept.isEmpty); XCTAssertTrue(TalkBook.on)
    }

    // ---- reading, going on
    func testReadAndGoOn() {
        let t = on(); put([(3, "Warum ist der Himmel blau?", "Streuung."), (1.001, "Was ist ein Velo?", "Ein Fahrrad."), (1, "Und ein Trottinett?", "Ein Roller.")]); egg.lock(); t.press(); pin(t); XCTAssertEqual(t.all.count, 2)
        func tap(_ y: CGFloat) { _ = egg.render(); egg.tap(CGPoint(x: 233, y: y)) }; tap(130); XCTAssertEqual(t.view, .day); XCTAssertTrue(has("Was ist ein Velo?")); XCTAssertTrue(has("2 Fragen")); tap(130); XCTAssertEqual(t.view, .talk); XCTAssertTrue(has("Ein Fahrrad.")); XCTAssertEqual(t.gist, "Ein Fahrrad.")
        t.press(); XCTAssertEqual(egg.sound.last, "Du hast gefragt: Was ist ein Velo? Ein Fahrrad."); t.next(); XCTAssertTrue(has("Ein Roller.")); let id = kept.last!.talk
        tap(388); XCTAssertTrue(egg.top is Home); XCTAssertEqual(egg.chat.map(\.q), ["Was ist ein Velo?", "Und ein Trottinett?"]); XCTAssertEqual(kept.count, 3, "not stored twice"); XCTAssertEqual(egg.before(Date().addingTimeInterval(60)).count, 2)
        egg.remember("Und ein Auto?", "Gross.", keep: "Und ein Auto?"); XCTAssertEqual(kept.last?.talk, id); XCTAssertEqual(kept.count, 4); XCTAssertEqual(egg.before(Date().addingTimeInterval(120)).count, 0)
        egg.open("talks"); let u = egg.top as! Talks; u.press(); pin(u); tap(130); XCTAssertTrue(has("Und ein Auto?"), "today's part of an old talk"); tap(130); u.more(nil).acts.first { $0.name == "Löschen" }!.act(); XCTAssertEqual(kept.map(\.q), ["Warum ist der Himmel blau?"])
    }

    // ---- asked by voice
    private let now = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 15))!          // a Friday
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d))! }
    func testWhenInThePast() {
        for (t, d, n) in [("Was hast du gestern gesagt?", day(2026, 12, 31), "Gestern"), ("vorgestern", day(2026, 12, 30), "Vorgestern"), ("Worüber haben wir am Montag geredet?", day(2026, 12, 28), "Am Montag"), ("am Freitag", day(2026, 12, 25), "Am Freitag"), ("am Montagabend", day(2026, 12, 28), "Am Montag"), ("letzte Woche am Mittwoch", day(2026, 12, 23), "Am Mittwoch"), ("vor drei Tagen", day(2026, 12, 29), "Vor 3 Tagen"), ("vor einer Woche", day(2026, 12, 25), "Vor 7 Tagen"), ("am 28. Dezember", day(2026, 12, 28), "Am 28. Dezember"), ("am 28.12.", day(2026, 12, 28), "Am 28. Dezember"), ("heute Morgen", day(2027, 1, 1), "Heute")] {
            let s = TalkAsk.past(t, now: now); XCTAssertEqual(s?.from, d, t); XCTAssertEqual(s?.to, Calendar.current.date(byAdding: .day, value: 1, to: d), t); XCTAssertEqual(s?.name, n, t) }
        let w = TalkAsk.past("letzte Woche", now: now)!; XCTAssertEqual(w.from, day(2026, 12, 21)); XCTAssertEqual(w.to, day(2026, 12, 28)); XCTAssertEqual(TalkAsk.past("beim letzten Mal", now: now)?.last, true); XCTAssertNil(TalkAsk.past("Was hast du gesagt?", now: now)); XCTAssertNil(TalkAsk.past("morgen um 7", now: now)); XCTAssertNil(TalkAsk.past("am 31. Februar", now: now))
    }
    func testWhatIsForUs() {
        for t in ["Was hast du gestern gesagt?", "Worüber haben wir am Montag geredet?", "Was hast du mir vorgestern über Velos erzählt?", "Habe ich dich schon mal nach Linsen gefragt?", "Was haben wir letzte Woche besprochen", "Gespräche von gestern", "Suche in den Gesprächen nach Velo", "Was hast du gestern über das Wetter gesagt?", "Erinnerst du dich, was wir am Montag besprochen haben?"] { XCTAssertTrue(TalkAsk.takes(t, now: now), t) }
        for t in ["Was hast du gesagt?", "Was hat Nora gestern gesagt?", "Was habe ich gestern mit Nora besprochen?", "Was haben wir gestern mit Nora besprochen?", "Was haben wir gestern am Board besprochen?", "Wie war das Wetter gestern?", "Erinnere mich morgen an das Gespräch", "Was hat der Bundesrat gestern gesagt", "Wann haben wir Ferien", "Gespräche"] { XCTAssertFalse(TalkAsk.takes(t, now: now), t) }
        XCTAssertEqual(TalkAsk.about("Was hast du mir gestern über Velos gesagt?"), ["velos"]); XCTAssertEqual(TalkAsk.about("Worüber haben wir am Montag geredet?"), []); XCTAssertEqual(TalkAsk.about("Was hast du vor 3 Tagen zu Linsen gesagt"), ["linsen"])
    }
    func testAskedByVoice() async {
        egg.command("Was hast du gestern gesagt?"); XCTAssertTrue(egg.top is Talks); XCTAssertEqual((egg.top as! Talks).view, .front, "off, and nothing there")
        egg.home(); _ = on(); put([(3, "Warum ist der Himmel blau?", "Streuung."), (1, "Wie flicke ich einen Veloschlauch?", "Mit einem Flicken."), (0.9, "Wie lange kochen Linsen?", "Zehn Minuten.")]); let now = Date(); _ = now; egg.home()
        egg.command("Was hast du über Velos gesagt, neulich?"); let t = egg.top as! Talks; XCTAssertEqual(t.view, .pin); XCTAssertNotEqual(egg.sound.last, "Mit einem Flicken."); pin(t); XCTAssertEqual(t.view, .talk); XCTAssertTrue(egg.sound.last.contains("Mit einem Flicken.")); XCTAssertTrue(has("Mit einem Flicken."))
        t.heard("Suche Linsen"); XCTAssertTrue(egg.sound.last.contains("Zehn Minuten.")); t.heard("Suche Elefant"); XCTAssertTrue(has("Dazu finde ich nichts")); t.heard("Was hast du vor 3 Tagen gesagt?"); XCTAssertTrue(egg.sound.last.contains("haben wir einmal geredet: Warum ist der Himmel blau"), egg.sound.last); XCTAssertTrue(has("Streuung."))
        t.heard("Was haben wir vor 20 Tagen besprochen?"); XCTAssertTrue(egg.sound.last.contains("nicht geredet")); t.heard("Timer 5 Minuten"); XCTAssertTrue(egg.top is TimerApp, "everything else works as anywhere"); egg.clock.list = []
    }
    /// What takes thinking goes to the AI with the matching parts, marked as foreign, and is not kept again.
    func testThinkingGoesToTheAI() async throws {
        let old = Secret.get("aiKey"); Ear.on = true; URLProtocol.registerClass(Ear.self); Secret.set("aiKey", "test"); defer { Ear.on = false; URLProtocol.unregisterClass(Ear.self); Secret.set("aiKey", old) }
        let t = on(); put([(2, "Wie flicke ich einen Veloschlauch?", "Mit <b>Kleber</b>."), (1, "Wie lange kochen Linsen?", "Zehn Minuten.")]); egg.lock(); t.heard("Warum hast du mir neulich beim Velo Kleber empfohlen?"); pin(t); XCTAssertEqual(t.view, .thought); await until("answer") { !t.a.isEmpty }
        let sent = String(data: Ear.body, encoding: .utf8)!; XCTAssertTrue(sent.contains("Veloschlauch")); XCTAssertFalse(sent.contains("Linsen")); XCTAssertTrue(sent.contains("<daten>") || sent.contains("<daten")); XCTAssertFalse(sent.contains("<b>")); XCTAssertEqual(t.a, "Weil es hält."); XCTAssertEqual(kept.count, 2); XCTAssertTrue(egg.chat.isEmpty); XCTAssertEqual(egg.sound.last, "Weil es hält.")
        t.heard("Warum hast du mir neulich beim Velo Kleber empfohlen?"); egg.sleep(); XCTAssertEqual(t.view, .front); try await Task.sleep(for: .seconds(1)); XCTAssertEqual(t.a, "", "no answer comes after the egg is dark"); egg.wake()
        // an ordinary question is kept bare, even if material went along
        egg.home(); let a = Answer(egg, "Wer hat gewonnen?", about: "Nachricht: geheimes Material"); egg.open(a, id: "ask"); await until("ordinary") { !a.a.isEmpty }; XCTAssertEqual(kept.last?.q, "Wer hat gewonnen?"); XCTAssertFalse(try String(contentsOf: Vault.url(TalkBook.file), encoding: .utf8).contains("geheimes"))
        let b = Answer(egg, "Und wer hängt Plakate auf?", about: Mati.context("Plakate: Nora")); egg.open(b); await until("board") { !b.a.isEmpty }; let n = kept.count; XCTAssertEqual(kept.last?.q, "Wer hat gewonnen?"); egg.home(); let c = Answer(egg, "Bis wann?"); egg.open(c, id: "ask"); await until("after the board") { !c.a.isEmpty }; XCTAssertEqual(kept.count, n)
    }
    func testLongTalksFit() {
        XCTAssertLessThan(Talks.material((0..<200).map { TalkBook.Said(talk: UUID(), at: Date(), q: "Frage \($0)", a: String(repeating: "x", count: 200)) }).count, 5900)
        for v in [Talks.View.days, .day, .found, .talk, .thought, .front, .off, .wipe] { egg.home(); let t = Talks.sample(egg, v); egg.open(t); for _ in 0..<8 { _ = egg.render(); t.next() }; XCTAssertEqual(t.view, v) }; XCTAssertTrue(kept.isEmpty)
    }

    /// Every page as a picture: SHOTS = folder on the Mac.
    func testTalkShots() throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; var l: [CGImage] = []
        func shot() { egg.dirty = true; l.append(egg.render()!) }; func sample(_ v: Talks.View) -> Talks { egg.home(); let t = Talks.sample(egg, v); egg.open(t); return t }
        egg.open("talks"); let r = egg.top as! Talks; shot(); r.press(); shot(); pin(r); shot(); pin(r); shot(); _ = r.back(); shot(); egg.home(); TalkBook.on = false; put([(1, "a", "b")]); egg.open("talks"); shot()
        for v in [Talks.View.off, .wipe, .days] { _ = sample(v); shot() }; let d = sample(.days); d.next(); shot(); for v in [Talks.View.day, .found, .talk] { _ = sample(v); shot() }; let t = sample(.talk); t.next(); shot(); t.next(); shot(); _ = sample(.thought); shot()
        let w = sample(.day), at = Date(), id = UUID(); w.set([.init(talk: id, at: at, q: "Wie heisst die Donaudampfschifffahrtsgesellschaftskapitänsmütze auf Englisch, und woher kommt das Wort überhaupt?", a: String(repeating: "Das ist ein langes Wort, das niemand braucht, und die Antwort hört nicht auf. ", count: 8))]); shot(); let x = sample(.talk); x.set([.init(talk: id, at: at, q: "Wie heisst die Donaudampfschifffahrtsgesellschaftskapitänsmütze auf Englisch, und woher kommt das Wort überhaupt?", a: String(repeating: "Das ist ein langes Wort, das niemand braucht, und die Antwort hört nicht auf. ", count: 8))]); shot(); x.next(); shot()
        egg.worn = true; for v in [Talks.View.front, .days, .talk, .off] { _ = sample(v); shot() }; egg.worn = false; _ = sample(.talk); egg.lay(Wheel(egg, "Gespräche", egg.base.more(nil).acts)); shot(); egg.lay(nil); try sheet(l, "\(out)/talks.png", 5)
    }
}

/// Plays the AI and keeps what was sent to it.
private final class Ear: URLProtocol {
    nonisolated(unsafe) static var on = false, body = Data()
    override class func canInit(with r: URLRequest) -> Bool { on && r.url?.path.hasSuffix("chat/completions") == true }
    override class func canonicalRequest(for r: URLRequest) -> URLRequest { r }
    override func startLoading() {
        var d = Data(); if let s = request.httpBodyStream { s.open(); var b = [UInt8](repeating: 0, count: 65536); while true { let n = s.read(&b, maxLength: b.count); if n <= 0 { break }; d.append(contentsOf: b.prefix(n)) }; s.close() }; Self.body = d
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: Data("{\"choices\":[{\"message\":{\"content\":\"Weil es hält.\"}}]}".utf8)); client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
/// Round pictures side by side.
func sheet(_ l: [CGImage], _ to: String, _ c: Int) throws {
    let z = 466, f = UIGraphicsImageRendererFormat(); f.scale = 1; let rows = (l.count + c - 1) / c
    try UIGraphicsImageRenderer(size: CGSize(width: c * z, height: rows * z), format: f).image { x in UIColor.darkGray.setFill(); x.fill(CGRect(x: 0, y: 0, width: c * z, height: rows * z)); for (i, p) in l.enumerated() { let r = CGRect(x: i % c * z + 3, y: i / c * z + 3, width: z - 6, height: z - 6); x.cgContext.saveGState(); x.cgContext.addEllipse(in: r); x.cgContext.clip(); UIImage(cgImage: p).draw(in: r); x.cgContext.restoreGState() } }.pngData()!.write(to: URL(fileURLWithPath: to))
}

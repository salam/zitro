import XCTest
import CoreLocation
import SafariServices
import EventKit
@testable import ZitroEi

@MainActor final class EventsTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test-events"; try? FileManager.default.removeItem(at: Vault.dir); Egg.testing = true; let b = UserDefaults(suiteName: "test-events")!; b.removePersistentDomain(forName: "test-events"); Store.box = b; egg = Egg() }
    private let cal = Calendar.current
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ n: Int = 0) -> Date { cal.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: n))! }
    private func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private func sample() -> Events { let a = Events.sample(egg); egg.open(a, id: "events"); return a }
    private func tap(_ x: CGFloat, _ y: CGFloat) async { _ = egg.render(); egg.touch(.began(CGPoint(x: x, y: y))); egg.touch(.ended(CGPoint(x: x, y: y))); await wait(0.35) }

    // ---- which sentences are for this program
    func testTakes() {
        for t in ["Gibt es am Wochenende etwas für Kinder?", "Konzerte in Zürich am Samstag", "Was läuft heute Abend in Aarau?", "Welche Veranstaltungen gibt es in der Nähe?", "Was ist am Wochenende los?", "Zeig mir Events", "Such ein Theater in Bern", "Gibt es heute gratis Konzerte?", "Flohmarkt am Sonntag", "Was kann man am Sonntag mit den Kindern machen?", "Wo gibt es einen Jazz-Abend?", "Party am Freitag in Basel"] { XCTAssertTrue(Events.takes(t), t) }
        for t in ["Welche Termine habe ich am Samstag?", "Zeig meine Termine am Wochenende", "Was steht heute im Kalender?", "Trag das Konzert am Samstag ein", "Wie komme ich zum Konzert?", "Wann fährt der Zug nach Zürich?", "Zug nach Zürich am Samstag", "Nächster Bus nach Aarau", "Verbindung nach Bern zum Theater", "Regnet es am Wochenende?", "Wie warm wird es am Samstag in Zürich?", "Zeig mein Ticket", "Zeig mir mein Konzertticket", "Spiel Musik", "Spiel Musik von heute", "Was läuft im Radio?", "Was läuft im Fernsehen?", "Was kostet Brot?", "Erinnere mich am Samstag ans Konzert", "Weck mich morgen um 7", "Brot und Milch auf die Liste", "Wann ist der nächste Feiertag?", "50 Franken in Euro", "Wer war Mozart?", "Ruf Mama an", "Was gibt es heute zum Essen?", "Neue Aufgabe Theaterbillette kaufen", "Was ist Musik?", "Stell den Timer auf 10 Minuten", "Wo bin ich?", "Welche Band hat Yesterday gesungen?", "Welcher Film hat den Oscar gewonnen?", "Wer hat heute im Fussball gewonnen?", "Wo ist das Kunsthaus?", "Wie finde ich Musik schön?"] { XCTAssertFalse(Events.takes(t), t) }
    }
    /// From anywhere a question opens the program; what is not for it goes on to the others and never comes back in a circle.
    func testRouting() {
        egg.command("Gibt es am Wochenende etwas für Kinder?"); XCTAssertTrue(egg.top is Events); XCTAssertEqual((egg.top as! Events).wish?.topics, [.kids])
        let a = egg.top as! Events; a.heard("Welche Termine habe ich am Samstag?"); XCTAssertFalse(egg.top is Events)
        egg.home(); let b = sample(); b.heard("Wie komme ich nach Bern?"); XCTAssertFalse(egg.top === b)
    }
    func testWish() {
        let now = date(2027, 1, 6, 10)                                                          // a Wednesday
        func w(_ t: String) -> EventWish { EventWish(t, now: now) }
        let a = w("Gibt es am Wochenende etwas für Kinder?"); XCTAssertEqual(a.topics, [.kids]); XCTAssertEqual(a.days?.from, date(2027, 1, 8, 17)); XCTAssertEqual(a.days?.to, date(2027, 1, 11)); XCTAssertNil(a.town)
        let b = w("Konzerte in Zürich am Samstag"); XCTAssertEqual(b.topics, [.music]); XCTAssertEqual(b.town, "Zürich"); XCTAssertEqual(b.days?.from, date(2027, 1, 9)); XCTAssertEqual(b.days?.phrase, "Am Samstag")
        XCTAssertEqual(w("Was läuft heute Abend").days?.from, date(2027, 1, 6, 17)); XCTAssertEqual(w("am 15. Januar").days?.from, date(2027, 1, 15)); XCTAssertEqual(w("am 2. Januar").days?.from, date(2028, 1, 2)); XCTAssertEqual(w("nächste Woche").days?.from, date(2027, 1, 11))
        XCTAssertEqual(w("Theater in St. Gallen").town, "St. Gallen"); XCTAssertEqual(w("Sport in Genf").town, "Genf"); XCTAssertEqual(w("rund um Biel").town, "Biel"); XCTAssertEqual(w("in La Chaux-de-Fonds").town, "La Chaux-de-Fonds"); XCTAssertNil(w("ein Spaziergang im Wald").town); XCTAssertNil(w("in der Nähe").town); XCTAssertTrue(w("etwas, das nichts kostet, gratis").free); XCTAssertEqual(w("Sonntagmorgen").days?.name, "Sonntag"); XCTAssertEqual(w("morgen").days?.from, date(2027, 1, 7))
        let c = w("Und am Sonntag?").after(b); XCTAssertEqual(c.topics, [.music]); XCTAssertEqual(c.town, "Zürich"); XCTAssertEqual(c.days?.from, date(2027, 1, 10))
        XCTAssertEqual(EventDays.weekend(date(2027, 1, 10, 9)).from, date(2027, 1, 10, 9)); XCTAssertEqual(EventDays.weekend(date(2027, 1, 10, 9)).to, date(2027, 1, 11))    // on Sunday only what is left
    }
    func testTowns() {
        XCTAssertEqual(EventTowns.at("5000")?.0, "Aarau"); XCTAssertNotNil(EventTowns.at("3000")); XCTAssertNotNil(EventTowns.at("8201")); XCTAssertNil(EventTowns.at("99")); XCTAssertEqual(EventTowns.near(CLLocation(latitude: 47.391, longitude: 8.046)), "Aarau"); XCTAssertEqual(EventTowns.near(Place.zurich), "Zürich")
    }

    // ---- sources, in the shape they really have
    func testPetzi() throws {
        func tile(_ id: Int, _ slug: String, _ title: String, _ place: String, _ d: String, _ said: String, _ sold: Bool) -> String { "<a href=\"/de/events/\(id)-\(slug)/\" class=\"masonry-grid__item\n tile tile--image\"\n style=\"background-image: url('x')\"\n title=\"Mehr Infos\(sold ? " und Tickets" : "") / \(title) / \(place)\"\n >\n <time class=\"tile__date\" datetime=\"\(d)\">\(said)</time>\n <h2 class=\"tile__title\">\(title)</h2>\n <div class=\"tile__place\">\(place)</div>\n </a>" }
        let t = tile(1, "serie", "La B.O", "Chat Noir", "2026-10-07", "07.10-02.06.2027", false) + tile(2, "kiff-band", "Band &amp; Freunde", "KiFF", "2027-01-07", "07.01.2027", true) + tile(3, "x-dj", "DJ Chivi", "Unbekannter Ort", "2027-01-08", "08.01.2027", false)
        XCTAssertEqual(EventSource.petziTiles(t), 3); let l = EventSource.petzi(t, from: date(2027, 1, 2)); XCTAssertEqual(l.map(\.title), ["Band & Freunde", "DJ Chivi"])        // a series whose days are not named is not shown
        XCTAssertEqual(l[0].buy, "https://www.petzi.ch/de/events/2-kiff-band/tickets/"); XCTAssertEqual(l[0].town, "Aarau"); XCTAssertEqual(l[0].seller, "PETZI"); XCTAssertFalse(l[0].timed); XCTAssertNil(l[1].buy); XCTAssertEqual(l[1].topics, [.party]); XCTAssertNil(l[1].lat)
        let m = EventSource.petziMore("BEGIN:VEVENT\r\nDTSTART;TZID=Europe/Zurich:20270108T220000\r\nDTEND;TZID=Europe/Zurich:20270109T040000\r\nLOCATION:Unbekannter Ort\\, Tellistrasse 118\\,\r\n  5000 Aarau\r\nEND:VEVENT", l[1])
        XCTAssertEqual(m.start, date(2027, 1, 8, 22)); XCTAssertEqual(m.end, date(2027, 1, 9, 4)); XCTAssertEqual(m.zip, "5000"); XCTAssertNotNil(m.lat); XCTAssertTrue(m.timed)
        XCTAssertEqual(EventSource.petziPrice("<h4>\n Ab CHF 28,00\n </h4>"), "ab CHF 28"); XCTAssertNil(EventSource.petziPrice("Ausverkauft"))
    }
    func testOle() throws {
        let x = """
        <?xml version="1.0" encoding="utf-8"?><ole><events><event source_id="e-1"><name><![CDATA[Zukunftsklänge]]></name><name lang="en">Other</name><lead></lead><description><![CDATA[Neujahrskonzert<br>mit Flöte &amp; Klavier, gro&szlig;]]></description><url><![CDATA[https://konzerte-bern.ch/]]></url>
        <shows><show source_id="s1"><date_start><![CDATA[2027-01-05T20:30:00+02:00]]></date_start><date_end>2027-01-05T22:30:00+02:00</date_end><info><![CDATA[<b>Eintritt / Kollekte:</b> CHF 45 bis 75 (je nach Kategorie)<br><b>Vorverkauf:</b> www.stadttheater-langenthal.ch/x<br>]]></info></show><show><date_start>2027-01-06T00:00:00+01:00</date_start><date_end>2027-01-06T00:00:00+01:00</date_end></show></shows>
        <location><name>Casino Bern - Grosser Saal (Casinoplatz 1 3011 Bern)</name><code>3011</code><locality>Bern</locality></location></event>
        <event source_id="e-2"><name>Spielnachmittag für Familien</name><description><![CDATA[Zentralschulhaus, 8953 Dietikon. Eintritt frei. <a href="https://shop.ticketpark.ch/abc">Platz</a>]]></description><shows><show><date_start>2027-01-09T14:00</date_start></show></shows><url>javascript:alert(1)</url><costs>0</costs></event></events></ole>
        """
        let l = try EventSource.ole(Data(x.utf8), "kbern", topics: [.music], home: ("8953", "Dietikon")); XCTAssertEqual(l.count, 3)
        XCTAssertEqual(l[0].start, date(2027, 1, 5, 20, 30)); XCTAssertEqual(l[0].end, date(2027, 1, 5, 22, 30)); XCTAssertEqual(l[0].price, "CHF 45 bis 75"); XCTAssertEqual(l[0].buy, "https://www.stadttheater-langenthal.ch/x"); XCTAssertEqual(l[0].place, "Casino Bern - Grosser Saal"); XCTAssertTrue(l[0].text.contains("gross")); XCTAssertEqual(l[0].seller, "stadttheater-langenthal.ch")
        XCTAssertFalse(l[1].timed); XCTAssertNil(l[1].end); XCTAssertEqual(l[2].price, "gratis"); XCTAssertEqual(l[2].buy, "https://shop.ticketpark.ch/abc"); XCTAssertTrue(l[2].topics.contains(.kids)); XCTAssertEqual(l[2].town, "Dietikon"); XCTAssertFalse(l[2].link.hasPrefix("javascript"))
        XCTAssertThrowsError(try EventSource.ole(Data("<html>Wartung</html>".utf8), "kbern"))
    }
    /// The label of the Bern feed is there even when no price is known: then nothing is claimed.
    func testEmptyPrice() throws {
        func one(_ v: String) throws -> Happening { try EventSource.ole(Data("<ole><events><event source_id=\"e\"><name>Orchester</name><costs>1</costs><shows><show><date_start>2027-01-02T17:00:00+01:00</date_start><info><![CDATA[<br><b>Eintritt / Kollekte:</b> \(v)<br><b>Vorverkauf:</b> www.buehnenbern.ch/spielplan/<br><b>Veranstalter:</b> Bühnen Bern, www.buehnenbern.ch]]></info></show></shows></event></events></ole>".utf8), "kbern")[0] }
        let a = try one(""); XCTAssertNil(a.price); XCTAssertNil(a.free); XCTAssertEqual(a.buy, "https://www.buehnenbern.ch/spielplan/"); let b = try one("Kollekte"); XCTAssertEqual(b.price, "Kollekte"); XCTAssertEqual(b.free, true); XCTAssertEqual(try one("CHF 20.-").price, "CHF 20.-")
    }
    func testPrice() {
        for (t, p, f) in [("Eintritt frei für alle mit Kultur-GA, Eintritt: CHF 20.-", "CHF 20.-", nil), ("Freier Eintritt", "gratis", true), ("Kollekte", "Kollekte", true), ("Wir sammelten CHF 5000 im Jahr", nil, nil), ("Tickets Fr. 12.50", "Fr. 12.50", nil), ("Freier Eintritt für Mitglieder", nil, nil), ("Vorverkauf: kulturticket.ch | Tel 0900 585 887 (CHF 1.20/Min.)", nil, nil), ("Vorverkauf: Mo bis Fr. 10.30- 12.30", nil, nil), ("Eintritt: Tickets zwischen CHF 20.- und 50.-", "CHF 20.- und 50.-", nil), ("Eintritt: CHF 15 / 25", "CHF 15 / 25", nil)] as [(String, String?, Bool?)] { let r = EventSource.price(t); XCTAssertEqual(r.0, p, t); XCTAssertEqual(r.1, f, t) }
    }
    func testOpenData() throws {
        func j(_ t: String) -> [String: Any] { (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any] ?? [:] }
        let a = EventSource.jakob(j(#"{"results":[{"id":"436","name":"EHC Basel - EHC Chur","link":"https://ehcbasel.ch/","standort":"St. Jakob-Arena","datum":"2027-01-05","beginn":"19:45","ende":"22:00","bemerkung":"Swiss League"}]}"#)); XCTAssertEqual(a.first?.start, date(2027, 1, 5, 19, 45)); XCTAssertEqual(a.first?.topics, [.sport]); XCTAssertNil(a.first?.buy)
        let b = EventSource.agenda(j(#"{"results":[{"uid":"5","title_fr":"Théâtre d'impro","conditions_fr":"Plein tarif : CHF 15.- | réduit : CHF 10.-","timings":"[{\"end\":\"2026-12-02T22:00:00+01:00\",\"begin\":\"2026-12-02T20:00:00+01:00\"},{\"end\":\"2027-01-06T22:00:00+01:00\",\"begin\":\"2027-01-06T20:00:00+01:00\"}]","location_name":"Chat Noir","location_postalcode":"1227","location_city":"Carouge GE","location_coordinates":{"lon":6.14,"lat":46.18},"canonicalurl":"https://openagenda.com/x"}]}"#), from: date(2027, 1, 2), to: date(2027, 1, 16))
        XCTAssertEqual(b.first?.start, date(2027, 1, 6, 20)); XCTAssertEqual(b.first?.town, "Carouge"); XCTAssertEqual(b.first?.price, "CHF 15.-"); XCTAssertEqual(b.first?.topics, [.stage])
        // Eventfrog, after the public description of the interface; nobody has tried it with a key yet
        let e = j(#"{"events":[{"id":"7","rubricId":12,"title":{"de":"Neujahrsmarkt"},"url":"https://eventfrog.ch/de/p/7.html","begin":"2027-01-09T10:00:00+01:00","end":"2027-01-09T16:00:00+01:00","cancelled":false,"visible":true,"published":true,"agendaEntryOnly":false,"soldOut":false,"lowestTicketPrice":25.5,"locationIds":["3"],"shortDescription":{"de":"Stände"}},{"id":"8","title":{"de":"Abgesagt"},"begin":"2027-01-09T10:00:00+01:00","cancelled":true},{"id":"9","title":{"de":"Nur Eintrag"},"url":"https://verein.ch/","begin":"2027-01-09T10:00:00+01:00","agendaEntryOnly":true}]}"#)["events"] as! [[String: Any]]
        let f = EventSource.frogs(e, places: [["id": "3", "title": ["de": "Markthalle"], "zip": "5000", "city": "Aarau", "lat": 47.39, "lng": 8.04]], rubrics: [["id": 12, "parentId": 1, "title": ["de": "Märkte"]], ["id": 1, "title": ["de": "Essen"]]])
        XCTAssertEqual(f.map(\.title), ["Neujahrsmarkt", "Nur Eintrag"]); XCTAssertEqual(f[0].price, "ab CHF 25.50"); XCTAssertEqual(f[0].place, "Markthalle"); XCTAssertTrue(f[0].topics.contains(.fair)); XCTAssertNotNil(f[0].buy); XCTAssertNil(f[1].buy)
    }
    /// The same evening from two sources is one line, the one with more in it.
    func testOnce() {
        let d = Date().addingTimeInterval(86400), feed = EventFeed(); feed.fill([Happening(id: "a", title: "Band live!", start: d, source: "petzi"), Happening(id: "b", title: "BAND LIVE", start: d, text: "Mehr Text", source: "kbern"), Happening(id: "c", title: "Vorbei", start: Date().addingTimeInterval(-86400), source: "kbern")]); XCTAssertEqual(feed.all().map(\.id), ["b"])
    }

    // ---- the program
    func testQuestionsAreRemembered() async {
        egg.open("events"); let a = egg.top as! Events; XCTAssertEqual(a.stage, .ask(0)); _ = egg.render()
        await tap(233, 65); XCTAssertEqual(a.taste.likes, [.music]); a.next(); a.next(); a.press(); XCTAssertEqual(a.taste.likes, [.music, .party]); a.press(); XCTAssertEqual(a.taste.likes, [.music])
        await tap(233, 252); XCTAssertEqual(a.stage, .ask(1)); XCTAssertTrue(a.back()); XCTAssertEqual(a.stage, .ask(0)); a.swipe(-1, 0); a.press(); XCTAssertEqual(a.stage, .ask(2))
        await tap(65, 233); XCTAssertEqual(a.taste.when, .fortnight); XCTAssertEqual(a.stage, .ask(3)); await tap(400, 233); XCTAssertEqual(a.taste.km, 25); XCTAssertEqual(a.stage, .overview)
        egg.home(); egg.open("events"); let b = egg.top as! Events; XCTAssertEqual(b.stage, .overview); XCTAssertEqual(b.taste.likes, [.music]); XCTAssertEqual(b.taste.when, .fortnight)
        XCTAssertTrue(b.gist!.contains("nichts"), b.gist!)                                          // nothing found is said, never filled up
    }
    func testOrder() {
        let a = sample(); XCTAssertEqual(a.rows.count, 8); let top = a.rows[0]; XCTAssertTrue(a.fits(top)); XCTAssertTrue(a.fits(a.rows[3])); XCTAssertFalse(a.fits(a.rows.last!))
        let art = a.rows.first { $0.topics == [.art] }!, before = a.rows.firstIndex(of: art)!; a.keep(art); a.keep(a.rows.first { $0.topics == [.sport] }!); a.keep(a.kept.last!); a.sort(); XCTAssertEqual(a.kept.map(\.id), [art.id]); XCTAssertLessThanOrEqual(a.rows.firstIndex(of: art)!, before)
        a.taste.keep(art, true); a.taste.keep(art, true); a.taste.keep(art, true); a.sort(); XCTAssertLessThan(a.rows.firstIndex(of: art)!, before)
        a.dismiss(top); XCTAssertFalse(a.rows.contains { $0.id == top.id }); a.heard("zurückholen"); XCTAssertTrue(a.rows.contains { $0.id == top.id })
        egg.guardian = { var g = Guardian(); g.on = true; return g }(); let b = sample(); XCTAssertFalse(b.rows.contains { $0.topics.contains(.party) })
    }
    func testVoiceFilters() {
        let a = sample(); a.heard("Gibt es in den nächsten 14 Tagen etwas für Kinder?"); XCTAssertEqual(a.rows.count, 2); XCTAssertTrue(a.rows.allSatisfy { $0.topics.contains(.kids) }); XCTAssertTrue(egg.sound.last.contains("für Kinder"), egg.sound.last)
        a.heard("und gratis"); XCTAssertEqual(a.rows.map(\.title), ["Waldspaziergang mit der Försterin"])
        a.heard("Sport in Genf"); XCTAssertTrue(a.rows.isEmpty); XCTAssertTrue(egg.sound.last.contains("nichts"), egg.sound.last); XCTAssertTrue(a.back()); XCTAssertEqual(a.rows.count, 8)
        a.heard("das zweite"); XCTAssertEqual(a.stage, .detail); XCTAssertEqual(a.sel, a.rows[1]); a.heard("merken"); XCTAssertEqual(a.kept.count, 1); a.heard("interessiert mich nicht"); XCTAssertEqual(a.rows.count, 7); XCTAssertTrue(a.kept.isEmpty)
    }
    /// Only a tap or a clear sentence writes into the calendar, once, and it can be undone.
    func testCalendar() async {
        let a = sample(); var writes = 0; let p = EventPlanner.pretend(); a.planner = EventPlanner(add: { writes += 1; return try await p.add($0) }, there: p.there, remove: p.remove)
        a.press(); a.press(); XCTAssertEqual(a.stage, .detail); a.press(); a.next(); a.next(); _ = a.back(); XCTAssertEqual(writes, 0)
        await tap(233, 308); XCTAssertEqual(writes, 1); XCTAssertEqual(a.stage, .added(false)); _ = a.back(); await tap(233, 308); XCTAssertEqual(writes, 1); XCTAssertEqual(a.stage, .added(true))
        await tap(147, 334); XCTAssertEqual(a.stage, .detail); XCTAssertTrue(a.dated.isEmpty); a.heard("Trag das in den Kalender ein"); await wait(0.2); XCTAssertEqual(writes, 2); XCTAssertEqual(a.stage, .added(false)); a.heard("rückgängig"); XCTAssertTrue(a.dated.isEmpty)
        for t in ["Nicht in den Kalender", "Das bitte nicht eintragen", "Kein Ticket kaufen", "Lösch das aus dem Kalender"] { a.go(.detail, a.sel); a.heard(t); await wait(0.1); XCTAssertEqual(writes, 2, t); XCTAssertEqual(a.stage, .detail, t) }; a.go(.got, a.sel); a.heard("Nein, nicht eintragen"); await wait(0.1); XCTAssertEqual(writes, 2); XCTAssertEqual(a.stage, .detail)
        let e = a.sel!; XCTAssertEqual(EventPlanner.place(e), "\(e.place), \(e.zip) \(e.town)"); var o = e; o.end = nil; XCTAssertTrue(EventPlanner.note(o).contains("Ende geschätzt")); XCTAssertEqual(EventPlanner.times(o).1.timeIntervalSince(o.start), 7200)
        a.planner.add = { _ in throw EventPlanner.Trouble.denied }; a.plan(e); await wait(0.2); XCTAssertTrue(a.dated.isEmpty); XCTAssertEqual(a.stage, .detail)
    }
    /// A question about the calendar or the wallet is a question: it goes to its own program, and nothing is written, bought or deleted.
    func testQuestionsAreNoOrders() async {
        for s in [Events.Stage.overview, .detail, .buy, .got, .added(false)] { for q in ["Was steht am Samstag im Kalender?", "Zeig meinen Kalender", "Zeig mein Ticket", "Welche Termine habe ich morgen?", "Hab ich etwas im Kalender?", "Wie komme ich zum Saal am Fluss?"] {
            egg.home(); let a = sample(); var n = 0; a.planner = EventPlanner(add: { _ in n += 1; return ("k", false) }, there: { _ in true }, remove: { _ in n += 1 }); a.go(s, a.rows[0]); a.heard(q); await wait(0.05); XCTAssertEqual(n, 0, "\(s) \(q)"); XCTAssertFalse(egg.top === a && a.stage != s, "\(s) \(q)"); XCTAssertNil(a.place, q) } }
        let a = sample(); a.plan(a.rows[0]); await wait(0.1); XCTAssertEqual(a.stage, .added(false)); a.heard("Regnet es morgen nicht?"); XCTAssertEqual(a.dated.count, 1); egg.home(); let b = sample(); b.plan(b.rows[0]); await wait(0.1); b.heard("Nein, doch nicht"); XCTAssertTrue(b.dated.isEmpty)
    }
    /// The name of a club is enough to ask for it, but not when the sentence is about the way there.
    func testClubs() {
        let a = sample(); a.heard("Was läuft im Saal am Fluss?"); XCTAssertEqual(a.place, "Saal am Fluss"); XCTAssertEqual(a.rows.count, 1); a.heard("Wie komme ich zum Saal am Fluss?"); XCTAssertTrue(egg.top is Directions)
    }
    /// An entry that was there before belongs to somebody else: it is found, and never deleted, not even when the program is wrong about it.
    func testForeignEntryStays() async {
        let a = sample(), e = a.rows[0], p = EventPlanner.pretend([e]); a.planner = p; a.plan(e); await wait(0.2); XCTAssertEqual(a.stage, .added(true)); XCTAssertTrue(a.dated.isEmpty)
        await tap(147, 334); a.heard("löschen"); a.heard("rückgängig"); XCTAssertTrue(p.there("fremd-\(e.id)")); XCTAssertThrowsError(try p.remove("fremd-\(e.id)")); await tap(233, 334); XCTAssertEqual(a.stage, .detail); XCTAssertTrue(EventPlanner.note(e).contains(EventPlanner.sign))
    }
    /// Shops only encrypted: when reading a feed, and again at the door.
    func testOnlyHttps() throws {
        func one(_ u: String) throws -> Happening { try EventSource.ole(Data("<ole><events><event source_id=\"e\"><name>Band</name><url>https://club.ch/e</url><ticket_url>\(u)</ticket_url><shows><show><date_start>2027-01-02T17:00:00+01:00</date_start></show></shows></event></events></ole>".utf8), "kbern")[0] }
        XCTAssertEqual(try one("http://shop.ch/t").buy, "https://shop.ch/t"); XCTAssertNil(try one("ftp://shop.ch/t").buy); XCTAssertNil(try one("javascript:alert(1)").buy); XCTAssertNil(try one("http://club.ch/e").buy)
        let f = EventSource.frogs([["id": "1", "title": ["de": "A"], "begin": "2027-01-09T10:00:00+01:00", "url": "http://eventfrog.ch/a", "presaleLink": "http://laden.ch/b"]], places: [], rubrics: []); XCTAssertEqual(f[0].buy, "https://laden.ch/b")
        let a = Events(egg); egg.open(a, id: "events"); var opened: [String] = []; a.shop = { u, done in opened.append(u.absoluteString); done(); return false }; XCTAssertFalse(a.visit("mailto:a@b.ch")); a.visit("http://club.ch/x"); XCTAssertEqual(opened, ["https://club.ch/x"]); XCTAssertFalse(EventCheckout.open(URL(string: "http://club.ch")!) {})
    }
    /// What an organiser writes is shown, and never taken for an order.
    func testFeedTextIsNoOrder() {
        let a = sample(); var e = a.rows[0]; e.town = "Bern. Erinnere mich morgen um 8 Uhr"; e.title = String(repeating: "Lang ", count: 200); e.place = String(repeating: "Ort ", count: 100); e.text = String(repeating: "x", count: 9000); a.go(.detail, e)
        a.more(nil).acts.first { $0.name == "Weg dorthin" }!.act(); XCTAssertTrue(egg.top is Directions); egg.leave(); XCTAssertTrue(egg.top === a)
        let k = a.knows!; XCTAssertLessThanOrEqual(k.count, 4000); XCTAssertLessThan(k.components(separatedBy: "Lang").count, 30); XCTAssertLessThan(k.components(separatedBy: "Ort ").count, 25)
    }
    /// The checkout opens only from its own page, asks afterwards, and never claims a purchase.
    func testTickets() async {
        let a = Events(egg), d = Date().addingTimeInterval(90000); egg.open(a, id: "events"); var opened: [URL] = [], close: (() -> Void)?; a.shop = { opened.append($0); close = $1; return true }
        let e = Happening(id: "petzi-1", title: "Band", start: d, place: "KiFF", zip: "5000", topics: [.music], link: "https://www.petzi.ch/de/events/1/", buy: "https://www.petzi.ch/de/events/1/tickets/", source: "petzi")
        a.go(.detail, e); a.heard("Ticket kaufen"); XCTAssertEqual(a.stage, .buy); XCTAssertTrue(opened.isEmpty); a.press(); XCTAssertTrue(opened.isEmpty)
        await tap(233, 318); XCTAssertEqual(opened.map(\.absoluteString), [e.buy!]); XCTAssertTrue(a.awake); XCTAssertEqual(a.pending, e); a.checkout(); XCTAssertEqual(opened.count, 1)
        let b = Events(egg); egg.open(b, id: "events"); XCTAssertEqual(b.stage, .asked); XCTAssertEqual(b.sel?.id, e.id); _ = b.back(); XCTAssertNil(b.pending); egg.leave()            // asked again after a restart
        close!(); XCTAssertFalse(a.awake); XCTAssertEqual(a.stage, .asked); a.heard("nein"); XCTAssertEqual(a.stage, .detail); XCTAssertTrue(a.dated.isEmpty); a.go(.asked, e); a.heard("Nein, noch nicht gekauft"); XCTAssertEqual(a.stage, .detail); a.go(.asked, e); a.heard("ja"); XCTAssertEqual(a.stage, .got); XCTAssertTrue(a.dated.isEmpty); await tap(233, 368); XCTAssertTrue(egg.top is Ticket)
    }
    func testMoneyLock() async {
        egg.guardian = { var g = Guardian(); g.on = true; g.money = true; g.web = false; return g }()
        let a = Events(egg); egg.open(a, id: "events"); var opened = 0; a.shop = { _, _ in opened += 1; return true }
        let e = Happening(id: "petzi-1", title: "Band", start: Date().addingTimeInterval(90000), topics: [.music], link: "https://x.ch/", buy: "https://x.ch/t", source: "petzi"); a.go(.detail, e)
        a.heard("Ticket kaufen"); await tap(233, 318); a.checkout(); a.press(); var w = e; w.buy = nil; a.go(.detail, w); await tap(233, 371); a.go(.detail, e, page: 1); await tap(233, 366); a.visit(e.link); XCTAssertEqual(opened, 0); XCTAssertFalse(a.canVisit)
        egg.guardian = { var g = Guardian(); g.on = true; g.money = false; g.web = true; return g }(); XCTAssertFalse(a.canVisit); a.checkout(); XCTAssertEqual(opened, 0)
    }
    /// Stored data of an older version still opens.
    func testOldData() throws { let h = try JSONDecoder().decode(Happening.self, from: Data(#"{"id":"1","title":"A","start":0,"timed":true,"place":"","zip":"","town":"","topics":["music"],"text":"","link":"","source":"petzi"}"#.utf8)); XCTAssertNil(h.price) }

    // ---- real data and pictures
    /// Files as the servers sent them: FILES = folder on the Mac.
    func testSavedFeeds() throws {
        guard let dir = ProcessInfo.processInfo.environment["FILES"] else { throw XCTSkip("kein Ordner") }
        for (f, id) in [("kbern.xml", "kbern"), ("ole/bewegungsmelder.ch-001.xml", "bewegungsmelder"), ("ole/birdseye.ch-001.xml", "birdseye"), ("ole/kulturdietikon.ch-001.xml", "dietikon")] { let l = try EventSource.ole(Data(contentsOf: URL(fileURLWithPath: dir + "/" + f)), id, topics: id == "kbern" ? [.music] : []); print("LIVE == \(id): \(l.count), ohne Ort \(l.filter { $0.lat == nil }.count)"); show(l, 9) }
    }
    private func show(_ l: [Happening], _ n: Int) { for e in l.prefix(n) { print("LIVE  \(Events.when(e, long: true)) | \(e.title) | \(Events.spot(e)) | \(e.price ?? "-") | \(e.free.map { "\($0)" } ?? "-") | \(e.topics.map(\.rawValue)) | \(e.buy.map { _ in e.seller } ?? "-")") } }
    /// The sources that only count in Bern, Basel and Geneva, one load each.
    func testLiveRegions() async {
        egg.net.mode = .wifi; let feed = EventFeed()
        for (n, la, lo) in [("Bern", 46.948, 7.447), ("Basel", 47.555, 7.589), ("Genf", 46.204, 6.143)] { let m = CLLocation(latitude: la, longitude: lo); await feed.load(egg.net, here: m, km: 15, to: Date().addingTimeInterval(14 * 86400)) {}; let l = feed.all().filter { $0.source != "petzi" && ($0.spot?.distance(from: m) ?? .infinity) < 15_000 }; print("LIVE == \(n): \(l.count) ohne PETZI, still: \(feed.silent), \(feed.parts.mapValues(\.list.count))"); show(l, 7); XCTAssertTrue(feed.silent.isEmpty); XCTAssertFalse(l.isEmpty, n) }
    }
    func testLiveSources() async throws {
        egg.net.mode = .wifi; let a = Events(egg); egg.open(a, id: "events"); a.taste.when = .fortnight; a.taste.km = 30; var n: [String: Int] = [:]
        // Zürich is where the tests stand; the lists for the whole country are then there for Aarau too
        await a.fetch(); a.go(.overview); n["Zürich"] = a.rows.count; let parts = a.feed.parts.mapValues(\.list.count)
        func near(_ la: Double, _ lo: Double) -> [Happening] { let m = CLLocation(latitude: la, longitude: lo); return a.feed.all().filter { e in e.spot.map { $0.distance(from: m) < 30_000 } ?? false && e.start < Date().addingTimeInterval(14 * 86400) } }
        print("LIVE Quellen: \(parts), still: \(a.feed.silent)"); let aa = near(47.390, 8.048), zh = near(47.377, 8.542); print("LIVE 30 km um Aarau: \(aa.count), um Zürich: \(zh.count)")
        for e in aa.prefix(6) { print("LIVE  \(Events.when(e, long: true)) \(e.title) – \(Events.spot(e)) \(e.price ?? "")\(e.buy == nil ? "" : " [\(e.seller)]")") }
        print("LIVE \(a.gist ?? "")"); XCTAssertTrue(a.feed.silent.isEmpty); XCTAssertGreaterThan(zh.count, 0); XCTAssertTrue(a.rows.prefix(3).allSatisfy { $0.source != "petzi" || $0.timed })
        let lost = a.feed.all().filter { $0.lat == nil }; print("LIVE ohne Ort: \(lost.map(\.place))")
        if let out = ProcessInfo.processInfo.environment["SHOTS"] { _ = egg.render(); egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/live-1.png")); a.next(); egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/live-2.png")) }
    }
    /// The real calendar and the real browser of the simulator, only when asked for: REAL=1. Takes its own entry out again, and buys nothing.
    func testRealCalendarAndBrowser() async throws {
        guard ProcessInfo.processInfo.environment["REAL"] != nil else { throw XCTSkip("nur auf Wunsch") }
        let e = Happening(id: "t", title: "Zitro Test Anlass", start: Date().addingTimeInterval(86400), place: "KiFF", zip: "5000", town: "Aarau", topics: [.music], link: "https://www.petzi.ch/de/", source: "petzi"), p = EventPlanner.real
        let (k, was) = try await p.add(e); XCTAssertFalse(was); let x = Agenda.db.event(withIdentifier: k); XCTAssertEqual(x?.location, "KiFF, 5000 Aarau"); XCTAssertEqual(x?.url?.absoluteString, e.link); print("LIVE Kalender: \(x?.title ?? "?"), \(x?.notes ?? "")")
        let (k2, again) = try await p.add(e); XCTAssertEqual(k2, k); XCTAssertTrue(again); XCTAssertTrue(p.there(k)); try p.remove(k); XCTAssertFalse(p.there(k))
        let y = EKEvent(eventStore: Agenda.db); y.title = e.title; y.startDate = e.start; y.endDate = e.start.addingTimeInterval(3600); y.calendar = Agenda.db.defaultCalendarForNewEvents; try Agenda.db.save(y, span: .thisEvent)         // written by somebody else
        let (k3, other) = try await p.add(e); XCTAssertTrue(other); XCTAssertThrowsError(try p.remove(k3)); XCTAssertTrue(p.there(k3)); try Agenda.db.remove(y, span: .thisEvent)
        XCTAssertFalse(EventCheckout.open(URL(string: "mailto:a@b.ch")!) {}); var back = false; XCTAssertTrue(EventCheckout.open(URL(string: "https://www.petzi.ch/de/events/")!) { back = true }); await wait(8)
        let v = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController?.presentedViewController }.first as? SFSafariViewController; XCTAssertNotNil(v); (v?.delegate)?.safariViewControllerDidFinish?(v!); XCTAssertTrue(back); v?.dismiss(animated: false)
    }
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; var l: [(String, CGImage)] = []
        func pic(_ n: String) { egg.dirty = true; l.append((n, egg.render()!)) }
        let a = sample(); a.go(.ask(0)); pic("fragen"); a.next(); a.next(); pic("fragen-wahl"); for i in 1...3 { a.go(.ask(i)); pic("fragen-\(i)") }
        a.go(.overview); pic("uebersicht"); a.next(); pic("liste"); a.keep(a.rows[1]); a.next(); a.swipe(-1, 0); pic("liste-2"); await wait(2.6); a.go(.list); pic("liste-3")
        let e = a.rows.first { $0.id == "x1" }!; a.go(.detail, e); pic("detail"); a.go(.detail, e, page: 1); pic("text"); a.go(.detail, e, page: 2); pic("quelle"); a.go(.buy, e); pic("kasse"); a.go(.asked, e); pic("frage"); a.go(.got, e); pic("gekauft"); a.go(.added(false), e); pic("kalender"); a.go(.added(true), e); pic("kalender-schon"); a.plan(e); await wait(0.3); pic("kalender-loeschen"); let was = a.taste; a.taste.likes = [.food]; a.go(.overview); a.sort(); pic("keiner-passt"); a.taste = was; a.sort()
        let long = Happening(id: "l", title: "Donaudampfschifffahrtsgesellschaftskapitän und die wunderbaren Neujahrskonzertmusikanten aus Oberwinterthur", start: Date().addingTimeInterval(3 * 86400), end: Date().addingTimeInterval(3 * 86400 + 9000), place: "Kultur- und Begegnungszentrum Langenbruggerhof", zip: "5036", town: "Oberentfelden", lat: 47.35, lon: 8.04, topics: [.stage], text: String(repeating: "Ein langer Satz mit Kulturveranstaltungsbeschreibungen und vielen Wörtern dahinter. ", count: 14), price: "CHF 45.50 bis 75.00", link: "https://example.org", buy: "https://www.stadttheater-langenthal.ch/x", source: "beispiel")
        a.go(.detail, long); pic("lang-detail"); a.go(.detail, long, page: 1); pic("lang-text"); a.go(.buy, long); pic("lang-kasse"); a.go(.asked, long); pic("lang-frage"); a.go(.added(false), long); pic("lang-kalender"); var full = long; full.full = true; full.buy = nil; a.go(.detail, full); pic("ausverkauft")
        a.feed.fill([long]); a.go(.overview); a.sort(); pic("eine"); a.next(); pic("eine-liste"); _ = a.back(); a.heard("Sport in Genf am Samstag"); pic("nichts"); a.feed.fill([]); a.sort(); pic("leer")
        egg.guardian = { var g = Guardian(); g.on = true; return g }(); let b = sample(); b.go(.buy, e); pic("gesperrt"); let c = Events(egg); egg.open(c, id: "events"); c.go(.overview); pic("leer-erst"); egg.net.mode = .off; await c.fetch(); pic("ohne-netz"); c.feed.fill([e]); await c.fetch(); pic("ohne-netz-nichts"); XCTAssertTrue(c.gist!.hasPrefix("Kein Netz"), c.gist!); c.taste.km = 50; await c.fetch(); pic("ohne-netz-alt"); XCTAssertEqual(c.rows.count, 1); c.go(.overview); XCTAssertTrue(c.gist!.count > 5); egg.net.mode = .wifi; egg.worn = true; let d = sample(); _ = d; pic("am-hals"); d.go(.detail, e); pic("am-hals-detail"); egg.worn = false; egg.home(); pic("start")
        let w = 330.0, cols = 4, f = UIGraphicsImageRendererFormat(); f.scale = 1
        for (n, at) in stride(from: 0, to: l.count, by: 12).enumerated() { let part = Array(l[at..<min(l.count, at + 12)]), rows = (part.count + cols - 1) / cols
            let im = UIGraphicsImageRenderer(size: CGSize(width: w * Double(cols), height: w * Double(rows)), format: f).image { c in UIColor.darkGray.setFill(); c.fill(CGRect(x: 0, y: 0, width: w * Double(cols), height: w * Double(rows))); for (i, p) in part.enumerated() { let r = CGRect(x: Double(i % cols) * w + 5, y: Double(i / cols) * w + 5, width: w - 10, height: w - 10); c.cgContext.saveGState(); c.cgContext.addEllipse(in: r); c.cgContext.clip(); UIImage(cgImage: p.1).draw(in: r); c.cgContext.restoreGState() } }
            try im.pngData()!.write(to: URL(fileURLWithPath: "\(out)/blatt-\(n + 1).png")) }
        for (n, p) in l { try UIImage(cgImage: p).pngData()!.write(to: URL(fileURLWithPath: "\(out)/\(n).png")) }
    }
}

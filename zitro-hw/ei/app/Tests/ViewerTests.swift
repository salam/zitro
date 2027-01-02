import XCTest
import PDFKit
import Compression
@testable import ZitroEi

/// The shared viewers: the same file comes as an attachment, from a service and from a board, and looks the same. All files are invented; those in Tests/files were written by other programs.
@MainActor final class ViewerTests: XCTestCase {
    var egg: Egg!
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; Codes.reset(); egg = Egg(); egg.net.mode = .wifi; egg.net.wifiKB = 500_000; egg.home() }
    override func tearDown() async throws { Codes.reset() }
    private func file(_ n: String) throws -> Data { try Data(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "files/\(n)")) }
    private func until(_ n: String, _ s: Double = 10, _ f: () -> Bool) async { let t = Date(); while !f() { if -t.timeIntervalSinceNow > s { XCTFail("nicht fertig: \(n)"); return }; try? await Task.sleep(for: .milliseconds(10)) } }
    /// Opens it and waits until something is shown or said.
    @discardableResult private func show(_ n: String, _ m: String, _ d: Data) async -> App { let x = FileApp(egg, [FileItem(n, m, d)]); egg.open(x); await until(n) { self.egg.top !== x || !(x.gist!.contains("lädt noch")) }; egg.dirty = true; XCTAssertNotNil(egg.render()); return egg.top }
    private func fails(_ n: String, _ m: String, _ d: Data, _ w: String, line: UInt = #line) async { let x = await show(n, m, d); XCTAssertTrue(x.gist?.contains(w) == true, "\(n): \(x.gist ?? "")", line: line); XCTAssertNil((x as? FileApp)?.view, line: line); egg.home() }
    private func zip(_ l: [(String, Data)]) -> Data { Packed.zip(l) }

    func testTables() async throws {
        let d = try file("Teilnehmer.xlsx"), l = Xlsx.read(d)!; XCTAssertEqual(l.map(\.name), ["Teilnehmer", "Material"], "hidden stays hidden"); XCTAssertEqual(l[0].head, ["Name", "Geburtstag", "Beitrag", "Bezahlt", "Start", "Anteil", "Bemerkung"])
        XCTAssertEqual(l[0].rows[0], ["Nora Keller", "9.3.2015", "25", "Ja", "10:20", "25 %", "isst kein Fleisch"]); XCTAssertEqual(l[0].rows[1], ["Jürg Müller", "31.12.1980", "1234.5", "Nein", "8:05", "50 %"]); XCTAssertEqual(l[0].rows[2][6], "bringt Kuchen & Tee <viel>"); XCTAssertEqual(l[0].rows[3].last, "zwei Zeilen")
        XCTAssertEqual(l[1].said(l[1].rows[0]), ["Was: Seil", "Anzahl: 3"]); XCTAssertEqual(l[1].rows.count, 2)
        let x = await show("Teilnehmer.xlsx", "application/octet-stream", d) as! FileApp, v = x.view as! FileTable; XCTAssertTrue(x.gist!.hasPrefix("Teilnehmer.xlsx. Blatt 1 von 2, Teilnehmer. 4 Zeilen. Name: Nora Keller"), x.gist!)
        XCTAssertNil(x.knows, "was in Dateien steht, geht nicht von selbst an die KI"); x.next(); XCTAssertEqual(v.page, 1); x.next(); XCTAssertEqual(v.n, 1); x.next(); XCTAssertEqual(v.n, 0); x.swipe(1, 0); XCTAssertEqual(v.page, 0)
        x.heard("Suche müller"); XCTAssertTrue(x.gist!.contains("Jürg Müller")); XCTAssertEqual(egg.sound.last, "Eine Zeile."); XCTAssertTrue(x.back()); XCTAssertFalse(x.back()); x.heard("Zeig Material"); XCTAssertEqual(v.n, 1); x.press(); XCTAssertTrue(egg.sound.last.contains("Was: Seil, Anzahl: 3"))
        x.heard("Suche nach Seil"); egg.dirty = true; _ = egg.render(); egg.tap(CGPoint(x: 233, y: 160)); XCTAssertTrue((egg.top as? FileText)?.all == "Was: Seil\n\nAnzahl: 3", (egg.top as? FileText)?.all ?? "\(egg.top)")
    }
    func testCsv() {
        func r(_ s: String) -> Sheet { Csv.read(Data(s.utf8)) }
        var s = r("Name;Ort;Preis\r\n\"Müller; Jürg\";Zürich;1'200.50\r\n\"sagt \"\"Hoi\"\"\nund geht\";;3\r\n"); XCTAssertEqual(s.head, ["Name", "Ort", "Preis"]); XCTAssertEqual(s.rows, [["Müller; Jürg", "Zürich", "1'200.50"], ["sagt \"Hoi\"\nund geht", "", "3"]])
        s = r("sep=|\na|b\n1|2"); XCTAssertEqual(s.head, ["a", "b"]); XCTAssertEqual(s.rows, [["1", "2"]]); s = r("Was\tWieviel\nBrot, dunkel\t2\nKäse, mild\t1"); XCTAssertEqual(s.rows[0], ["Brot, dunkel", "2"]); s = r("1,2\n3,4"); XCTAssertEqual(s.head, ["Spalte A", "Spalte B"]); XCTAssertEqual(s.rows.count, 2)
        XCTAssertEqual(Csv.read(Data([0xFF, 0xFE]) + "a;b\n1;ü".data(using: .utf16LittleEndian)!).rows, [["1", "ü"]]); XCTAssertEqual(Csv.read("Ort;Zahl\nZürich;1".data(using: .windowsCP1252)!).rows, [["Zürich", "1"]]); XCTAssertEqual(r("").rows, []); XCTAssertEqual(r("\"offen").rows.count, 1)
        let t = Date(); s = r("n,wert\n" + (0..<60_000).map { "Zeile \($0),\($0)\n" }.joined()); XCTAssertEqual(s.rows.count, Sheet.mostRows); XCTAssertTrue(s.cut); s = r((0..<3000).map { "s\($0)" }.joined(separator: ",") + "\n" + String(repeating: ",", count: 100_000)); XCTAssertTrue(s.cut); XCTAssertEqual(s.head.count, Sheet.mostColumns); XCTAssertLessThan(-t.timeIntervalSinceNow, 10)
        for (f, w) in [("[$-807]dd. mmm yyyy", Xlsx.Look.date), ("0.00 \"Std\"", .plain), ("[h]:mm", .time), ("0%", .percent), ("[Red]#,##0;[Blue]-0", .plain), ("d.m.yy h:mm", .both), ("General", .plain), ("mmmm", .date)] { XCTAssertEqual(Xlsx.look(f), w, f) }
    }
    func testWordsAndSlides() async throws {
        var x = await show("Programm.docx", "application/msword", try file("Programm.docx")) as! FileText; XCTAssertTrue(x.all.contains("Wanderung am Samstag")); XCTAssertTrue(x.all.contains("Wir treffen uns um zehn Uhr beim Bahnhof.")); XCTAssertTrue(x.all.contains("• Warme Jacke\n• Wasser & Brot"), x.all); XCTAssertEqual(Office.word(zip([("word/document.xml", Data("<w:document xmlns:w=\"w\"><w:tbl><w:tr><w:tc><w:p><w:r><w:t>Bahn</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:instrText>PAGE</w:instrText><w:t>10:20</w:t></w:r></w:p></w:tc></w:tr></w:tbl><w:p><w:r><w:t>Ende</w:t></w:r></w:p></w:document>".utf8))])), "Bahn, 10:20\nEnde"); XCTAssertNil(x.knows); egg.leave(); XCTAssertEqual(egg.stack.count, 1, "der Halter ist weg, zurück geht es eine Stufe")
        x = await show("Vortrag.pptx", "", try file("Vortrag.pptx")) as! FileText; XCTAssertEqual(x.all, "Folie 1\nDer Musterberg\n2100 Meter hoch\n\nFolie 2\nDanke\nFragen?"); egg.home()
        x = await show("a.json", "", Data("{\"b\":[1,2],\"a\":\"ü\"}".utf8)) as! FileText; XCTAssertTrue(x.all.contains("\"a\" : \"ü\"")); egg.home(); x = await show("lies.md", "", Data("# Titel\n\n**fett** und [Link](https://example.com)".utf8)) as! FileText; XCTAssertEqual(x.all, "Titel\nfett und Link"); egg.home()
        x = await show("s.html", "text/html", Data("<p>Hallo <a href=\"https://example.com/x\">Welt</a></p><script>alert(1)</script>".utf8)) as! FileText; XCTAssertEqual(x.all.trimmingCharacters(in: .whitespacesAndNewlines), "Hallo Welt"); XCTAssertEqual(x.links.map(\.host), ["example.com"]); XCTAssertFalse(x.all.contains("alert"))
    }
    func testDatesAndPeople() async throws {
        let ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VTIMEZONE\r\nTZID:Europe/Zurich\r\nBEGIN:STANDARD\r\nDTSTART:19701025T030000\r\nEND:STANDARD\r\nEND:VTIMEZONE\r\nBEGIN:VEVENT\r\nSUMMARY:Wanderung\\, mit\r\n  Picknick\r\nDTSTART;TZID=Europe/Zurich:20270109T102000\r\nDTEND;TZID=Europe/Zurich:20270109T160000\r\nLOCATION:Musterberg\r\nDESCRIPTION:Warme Jacke\\nWasser\r\nBEGIN:VALARM\r\nDESCRIPTION:Wecker\r\nEND:VALARM\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let e = FileDate.read(ics); XCTAssertEqual(e.count, 1); XCTAssertEqual(e[0].title, "Wanderung, mit Picknick"); XCTAssertEqual(e[0].start, ISO8601DateFormatter().date(from: "2027-01-09T09:20:00Z")); XCTAssertEqual(e[0].text, "Warme Jacke\nWasser"); XCTAssertEqual(FileDate.day("20270109T102000Z", ""), ISO8601DateFormatter().date(from: "2027-01-09T10:20:00Z"))
        let was = FileDate.add; defer { FileDate.add = was }; var put: [String] = []; FileDate.add = { put.append($0.title); return true }; let x = await show("einladung.ics", "text/calendar", Data(ics.utf8)) as! FileText; XCTAssertTrue(x.all.contains("Musterberg")); XCTAssertTrue(put.isEmpty, "nichts wird von selbst eingetragen")
        let a = x.more(nil).acts.first { $0.name == "Eintragen" }!; a.act(); await until("Kalender") { put.count == 1 }; XCTAssertEqual(put, ["Wanderung, mit Picknick"]); egg.home(); let off = await show("x.ics", "", Data(ics.replacingOccurrences(of: "LOCATION:", with: "STATUS:CANCELLED\r\nLOCATION:").utf8)) as! FileText; XCTAssertTrue(off.all.contains("Abgesagt")); XCTAssertNil(off.more(nil).acts.first { $0.name == "Eintragen" }); egg.home()
        let v = await show("nora.vcf", "text/vcard", Data("BEGIN:VCARD\nVERSION:3.0\nN:Keller;Nora;;;\nFN:Nora Keller\nORG:Muster AG;Lager\nitem1.TEL;TYPE=CELL:+41 79 000 00 00\nEMAIL:nora@example.com\nADR:;;Hauptstrasse 1;Musterwil;;9999;CH\nPHOTO;ENCODING=b:AAAA\nEND:VCARD".utf8)) as! FileText; XCTAssertEqual(v.all, "Nora Keller\nFirma: Muster AG Lager\nMobil: +41 79 000 00 00\nMail: nora@example.com\nAdresse: Hauptstrasse 1 Musterwil 9999 CH")
    }
    /// The content decides, and what cannot be read says so and harms nothing.
    func testBrokenAndHostile() async throws {
        await fails("a.xlsx", "", Data("PK nichts".utf8), "lässt sich nicht lesen"); await fails("a.xls", "", Data([0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1]) + Data(count: 600), "Altes Office-Format"); await fails("a.pdf", "", Data("%PDF-1.4 kaputt".utf8), "nicht lesen"); await fails("a.png", "", Data("kein Bild".utf8), "nicht lesen"); await fails("a.bin", "application/octet-stream", Data((0..<255).map { UInt8($0) }), "nicht zeigen"); await fails("a.exe", "application/x-msdownload", Data("MZ".utf8), "nicht zeigen"); await fails("a.zip", "application/octet-stream", zip([("x.txt", Data("x".utf8))]), "nicht zeigen")
        await fails("leer.xlsx", "", Data(), "nicht"); await fails("x.pkpass", "", zip([("pass.json", Data("{}".utf8))]), "kein Code")
        // a bomb of entities, and a sheet that unfolds to hundreds of megabytes
        let bomb = Data("<?xml version=\"1.0\"?><!DOCTYPE x [<!ENTITY a \"aaaaaaaaaa\"><!ENTITY b \"&a;&a;&a;&a;&a;&a;&a;&a;&a;&a;\">]><w:document xmlns:w=\"w\"><w:p><w:t>&b;&b;</w:t></w:p></w:document>".utf8); await fails("b.docx", "", zip([("word/document.xml", bomb)]), "nicht lesen")
        let t = Date(), rels = Data("<Relationships><Relationship Id=\"r\" Target=\"s.xml\"/></Relationships>".utf8), book = Data("<workbook><sheets><sheet name=\"A\" id=\"1\" r:id=\"r\"/></sheets></workbook>".utf8); var big = Data("<worksheet><sheetData>".utf8); let row = Data("<row><c t=\"inlineStr\"><is><t>x</t></is></c></row>".utf8); for _ in 0..<1_900_000 { big += row }
        let z = zip([("xl/workbook.xml", book), ("xl/_rels/workbook.xml.rels", rels), ("xl/s.xml", big)]); XCTAssertLessThan(z.count, 2_000_000); await fails("gross.xlsx", "", z, "nicht lesen"); let l = Xlsx.read(zip([("xl/workbook.xml", book), ("xl/_rels/workbook.xml.rels", rels), ("xl/s.xml", big.prefix(50_000_000))]))!; XCTAssertEqual(l[0].rows.count, Sheet.mostRows); XCTAssertTrue(l[0].cut); XCTAssertLessThan(-t.timeIntervalSinceNow, 20)
        // one part named very often, and one long word in very many cells
        let P = Data("<p:presentation xmlns:p=\"p\" xmlns:r=\"r\"><p:sldIdLst>\((1...250).map { "<p:sldId r:id=\"r\($0)\"/>" }.joined())</p:sldIdLst></p:presentation>".utf8), R = Data("<Relationships>\((1...250).map { "<Relationship Id=\"r\($0)\" Target=\"slides/slide1.xml\"/>" }.joined())</Relationships>".utf8); var s = Data("<p:sld xmlns:p=\"p\" xmlns:a=\"a\">".utf8); for _ in 0..<600_000 { s += Data("<a:p></a:p>".utf8) }; s += Data("<a:t>Ende</a:t></p:sld>".utf8)
        var at = Date(); XCTAssertEqual(Office.slides(zip([("ppt/presentation.xml", P), ("ppt/_rels/presentation.xml.rels", R), ("ppt/slides/slide1.xml", s)])), ["Ende"]); XCTAssertLessThan(-at.timeIntervalSinceNow, 8)
        let W = Data("<sst><si><t>\(String(repeating: "wort ", count: 20_000))</t></si></sst>".utf8), cells = Data(("<worksheet><sheetData>" + String(repeating: "<row>" + String(repeating: "<c t=\"s\"><v>0</v></c>", count: 50) + "</row>", count: 4000) + "</sheetData></worksheet>").utf8), links = Data("<Relationships><Relationship Id=\"r\" Target=\"s.xml\"/><Relationship Id=\"q\" Target=\"s.xml\"/></Relationships>".utf8), two = Data("<workbook><sheets><sheet name=\"A\" r:id=\"r\"/><sheet name=\"B\" r:id=\"q\"/></sheets></workbook>".utf8)
        at = Date(); let w = Xlsx.read(zip([("xl/workbook.xml", two), ("xl/_rels/workbook.xml.rels", links), ("xl/s.xml", cells), ("xl/sharedStrings.xml", W)]))!; XCTAssertEqual(w.count, 1); XCTAssertTrue(w[0].cut); XCTAssertLessThan(w[0].rows.joined().reduce(0) { $0 + $1.utf8.count }, 9_000_000); XCTAssertLessThanOrEqual(w[0].rows[0][0].utf8.count, Sheet.mostLetters); XCTAssertLessThan(-at.timeIntervalSinceNow, 8)
        // the wrong name does not matter
        let x = await show("bild.pdf", "application/pdf", UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).pngData { _ in }) as! FileApp; XCTAssertTrue(x.view is FilePaper)
    }
    /// The same table from a service: first a page that says what it is, then the same viewer.
    func testFilesOfServices() async throws {
        let d = try file("Teilnehmer.xlsx"), pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 400)).pdfData { c in c.beginPage(); ("Guten Tag" as NSString).draw(at: CGPoint(x: 20, y: 20), withAttributes: nil) }, png = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 60)).pngData { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 90, height: 60)) }
        func res(_ u: String, _ m: String, _ d: Data) -> Js { ["type": "resource", "resource": ["uri": .str(u), "mimeType": .str(m), "blob": .str(d.base64EncodedString())]] }
        let r: Js = ["content": .arr([res("file:///x/Teilnehmer%202027.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", d), res("doc://9/Brief.pdf", "application/pdf", pdf), ["type": "resource", "resource": ["uri": "db://preise.csv", "mimeType": "text/csv", "text": "Was;Preis\nBrot;4"]], ["type": "image", "data": .str(png.base64EncodedString()), "mimeType": "image/png"], res("x://y", "application/octet-stream", Data((0..<255).map { UInt8($0) })), res("x://notiz.txt", "text/plain", Data("Nur Text".utf8))])]
        let l = McpShow.pages(r, title: "T"); XCTAssertEqual(l.count, 6); guard case .file(let a) = l[0], case .file(let b) = l[1], case .file(let c) = l[2], case .picture(_, _, let p) = l[3], case .text(_, let n) = l[4], case .text(_, let t) = l[5] else { return XCTFail("\(l)") }
        XCTAssertEqual(a.title, "Teilnehmer 2027.xlsx"); XCTAssertEqual([a, b, c, p].map { $0.kind?.id }, ["table", "pdf", "table", "picture"]); XCTAssertTrue(n.contains("nicht zeigen")); XCTAssertEqual(t, "Nur Text")
        let m = McpApp.sample(egg); egg.open(m); m.show(r, "Dateien"); for (i, k) in [FileTable.self, FilePaper.self, FileTable.self, FilePaper.self].enumerated() { if i > 0 { m.next() }; egg.dirty = true; _ = egg.render(); egg.tap(CGPoint(x: 233, y: i == 3 ? 250 : 352)); await until("Viewer \(i)") { (self.egg.top as? FileApp)?.view != nil }; XCTAssertTrue(type(of: (egg.top as! FileApp).view!) == k, "\(i)"); XCTAssertNil(egg.top.knows); egg.leave(); XCTAssertTrue(egg.top === m) }
    }
    /// A file that is still on its way when its owner locks up is shown to nobody.
    func testLateFilesStayAway() async throws {
        let m = Mail(egg); egg.open(m); var go = false; let x = FileApp(egg, [FileItem("a.txt", "text/plain", size: 10) { _ in while !go { try await Task.sleep(for: .milliseconds(5)) }; return Data("geheim".utf8) }]); egg.open(x); egg.fall(to: m); go = true; try await Task.sleep(for: .milliseconds(200)); XCTAssertTrue(egg.top === m); XCTAssertFalse(egg.sound.last.contains("geheim"))
        // while a wheel lies above, the text waits
        var on = false; let y = FileApp(egg, [FileItem("b.txt", "text/plain", size: 10) { _ in while !on { try await Task.sleep(for: .milliseconds(5)) }; return Data("offen".utf8) }]); egg.open(y); let q = Answer(egg, "x", about: ""); egg.open(q); on = true; try await Task.sleep(for: .milliseconds(200)); XCTAssertTrue(egg.top === q); egg.leave(); XCTAssertEqual((egg.top as? FileText)?.all, "offen")
    }
    func testPictures() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }; for w in [false, true] { egg.worn = w; egg.home(); var l: [CGImage] = []; func pic() { egg.dirty = true; l.append(egg.render()!) }
            var x = await show("Teilnehmer.xlsx", "", try file("Teilnehmer.xlsx")); pic(); x.next(); pic(); x.next(); pic(); x.heard("Zeig Teilnehmer"); _ = egg.render(); egg.tap(CGPoint(x: 233, y: 160)); pic(); egg.home(); _ = await show("Programm.docx", "", try file("Programm.docx")); pic(); egg.home(); _ = await show("Vortrag.pptx", "", try file("Vortrag.pptx")); pic(); egg.home()
            x = await show("preise.csv", "text/csv", Data(("Artikel;Preis;Lager\n" + (1...200).map { "Ein recht langer Name für Artikel \($0);\($0).50;Halle \($0 % 4)" }.joined(separator: "\n")).utf8)); pic(); x.heard("Suche Artikel 17"); pic(); egg.home(); _ = await show("a.xls", "", Data([0xD0, 0xCF, 0x11, 0xE0]) + Data(count: 600)); pic(); egg.home(); _ = await show("rätsel.bin", "application/octet-stream", Data((0..<255).map { UInt8($0) })); pic(); egg.home()
            let m = McpApp.sample(egg); egg.open(m); m.show(["content": [["type": "resource", "resource": ["uri": "db://x/preise%20im%20Januar.csv", "mimeType": "text/csv", "text": "Was;Preis\nBrot;4"]]]], "Preise"); pic(); egg.home(); egg.open(FileList(egg, [FileItem("a.xlsx", "", size: 5200) { _ in Data() }, FileItem("Programm.docx", "", size: 999) { _ in Data() }, FileItem("x.ics", "", size: 2_000_000) { _ in Data() }, FileItem("y.zip", "application/zip", size: 9) { _ in Data() }])); pic(); egg.home()
            let z = 466, c = 6, f = UIGraphicsImageRendererFormat(); f.scale = 1; try UIGraphicsImageRenderer(size: CGSize(width: c * z, height: (l.count + c - 1) / c * z), format: f).image { k in for (i, p) in l.enumerated() { let r = CGRect(x: i % c * z + 3, y: i / c * z + 3, width: z - 6, height: z - 6); k.cgContext.saveGState(); k.cgContext.addEllipse(in: r); k.cgContext.clip(); UIImage(cgImage: p).draw(in: r); k.cgContext.restoreGState() } }.pngData()!.write(to: URL(fileURLWithPath: "\(out)/viewer\(w ? "-hals" : "").png")) }; egg.worn = false
    }
}

/// A packed archive, for files that are small on the way and large when opened.
enum Packed {
    static func zip(_ l: [(String, Data)]) -> Data {
        func le(_ v: Int, _ n: Int) -> Data { Data((0..<n).map { UInt8(v >> (8 * $0) & 255) }) }; var o = Data(), dir = Data()
        for (n, d) in l {
            var out = [UInt8](repeating: 0, count: d.count + 1000); let c = d.withUnsafeBytes { compression_encode_buffer(&out, out.count, $0.bindMemory(to: UInt8.self).baseAddress!, d.count, nil, COMPRESSION_ZLIB) }
            let at = o.count; var k = Data(); for (v, w) in [(20, 2), (0, 2), (8, 2), (0, 4), (0, 4), (c, 4), (d.count, 4), (n.utf8.count, 2), (0, 2)] { k += le(v, w) }; o += le(0x04034b50, 4); o += k; o += Data(n.utf8); o += Data(out.prefix(c)); dir += le(0x02014b50, 4); dir += le(20, 2); dir += k; dir += le(0, 10); dir += le(at, 4); dir += Data(n.utf8) }
        let at = o.count, size = dir.count; o += dir; for (v, w) in [(0x06054b50, 4), (0, 4), (l.count, 2), (l.count, 2), (size, 4), (at, 4), (0, 2)] { o += le(v, w) }; return o
    }
}

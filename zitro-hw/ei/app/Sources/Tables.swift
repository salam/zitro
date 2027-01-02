import Foundation

/// A sheet of a table: names of the columns, rows, and whether more was there than is shown. `first`: what the first row is called in the file.
struct Sheet: Sendable, Equatable {
    var name = "", head: [String] = [], rows: [[String]] = [], cut = false
    static let mostRows = 5000, mostColumns = 60, mostLetters = 2000
    /// A row in words. Empty cells say nothing.
    func said(_ r: [String], after: Int = 0) -> [String] { r.enumerated().dropFirst(after).filter { !$1.isEmpty }.map { i, v in i < head.count && !head[i].isEmpty ? "\(head[i]): \(v)" : v } }
    /// What a row is called: the first column that is mostly words, otherwise the first one.
    var title: Int { let l = rows.prefix(50), n = l.map(\.count).max() ?? 0; return (0..<n).first { c in let v = l.compactMap { $0.count > c && !$0[c].isEmpty ? $0[c] : nil }; return v.count * 2 > l.count && v.filter { !Self.number($0) }.count * 2 > v.count } ?? 0 }
    /// Numbers, dates and prices are no names.
    static func number(_ t: String) -> Bool { let d = t.filter(\.isNumber).count; return d > 0 && t.filter(\.isLetter).count < 4 && d * 2 >= t.filter { !$0.isWhitespace }.count }
    static func letter(_ i: Int) -> String { var n = i, s = ""; repeat { s = String(UnicodeScalar(UInt8(65 + n % 26))) + s; n = n / 26 - 1 } while n >= 0; return s }
    /// Takes the first row as names if it can be one: words only, none twice, nothing missing in the middle.
    static func of(_ name: String, _ all: [[String]], cut: Bool) -> Sheet {
        let l = all.filter { $0.contains { !$0.isEmpty } }.map { r in Array(r.prefix(mostColumns)) }, n = l.map(\.count).max() ?? 0; guard let f = l.first else { return Sheet(name: name) }
        let named = f.filter { !$0.isEmpty }, good = l.count > 1 && !named.isEmpty && !named.contains(where: number) && Set(named).count == named.count && (named.count == n || named.count * 3 >= n * 2)
        return Sheet(name: name, head: good ? f + Array(repeating: "", count: max(0, n - f.count)) : n > 1 ? (0..<n).map { "Spalte " + letter($0) } : [], rows: Array((good ? Array(l.dropFirst()) : l).prefix(mostRows)), cut: cut || l.count > mostRows || all.contains { $0.count > mostColumns })
    }
}

/// Comma separated values as they really come: with semicolons, tabs, line breaks inside quotes, and written by an old Excel.
enum Csv {
    static func read(_ d: Data, charset: String? = nil, name: String = "") -> Sheet {
        var s = Array(text(d, charset).unicodeScalars), sep: Unicode.Scalar?; if s.first?.value == 0xFEFF { s.removeFirst() }
        // «sep=;» in the first line is Excel's own way to say it
        let top = String(String.UnicodeScalarView(s.prefix(8))).lowercased(); if top.hasPrefix("sep="), s.count > 4 { sep = s[4]; s = Array(s.drop { $0 != "\n" && $0 != "\r" }.drop { $0 == "\n" || $0 == "\r" }) }
        let by = sep ?? best(s), (l, cut) = rows(s, by, most: Sheet.mostRows + 1); return .of(name, l, cut: cut)
    }
    static func text(_ d: Data, _ charset: String?) -> String {
        if d.starts(with: [0xFF, 0xFE]) { return String(data: d.dropFirst(2), encoding: .utf16LittleEndian) ?? "" }; if d.starts(with: [0xFE, 0xFF]) { return String(data: d.dropFirst(2), encoding: .utf16BigEndian) ?? "" }; return Mime.text(d, charset)
    }
    /// The sign that cuts the first rows into the same number of pieces, and into most of them.
    private static func best(_ s: [Unicode.Scalar]) -> Unicode.Scalar {
        let part = Array(s.prefix(20_000)); return ([";", ",", "\t", "|"] as [Unicode.Scalar]).map { c -> (Unicode.Scalar, Double) in
            let n = rows(part, c, most: 20).0.map(\.count).dropLast(s.count > part.count ? 1 : 0), m = n.filter { $0 > 1 }; guard let k = m.max() else { return (c, 0) }; return (c, Double(n.filter { $0 == n.first }.count) / Double(n.count) * 10 + Double(min(k, 20)) * 0.1) }.max { $0.1 < $1.1 }!.0
    }
    static func rows(_ s: [Unicode.Scalar], _ sep: Unicode.Scalar, most: Int) -> ([[String]], Bool) {
        var o: [[String]] = [], r: [String] = [], c = String.UnicodeScalarView(), n = 0, q = false, i = 0
        func cell() { r.append(Mime.clean(String(c)).trimmingCharacters(in: .whitespacesAndNewlines)); c = .init(); n = 0 }
        while i < s.count {
            let x = s[i]; i += 1
            if q { if x == "\"" { if i < s.count, s[i] == "\"" { i += 1 } else { q = false; continue } }; if n < Sheet.mostLetters { c.append(x); n += 1 }; continue }
            if x == "\"", n == 0 || c.allSatisfy({ $0 == " " }) { q = true; c = .init(); n = 0 } else if x == sep { if r.count < 2000 { cell() } else { c = .init(); n = 0 } }
            else if x == "\n" || x == "\r" { if x == "\r", i < s.count, s[i] == "\n" { i += 1 }; cell(); if r != [""] { o.append(r); if o.count >= most { return (o, i < s.count) } }; r = [] } else if n < Sheet.mostLetters { c.append(x); n += 1 }
        }
        cell(); if r != [""] { o.append(r) }; return (o, false)
    }
}

/// Office files (XLSX, DOCX, PPTX) are archives of XML. Read while it streams by, so that a file made to grow cannot fill the memory, and nothing it defines or points to is followed.
final class Stream: NSObject, XMLParserDelegate {
    var open: (String, [String: String]) -> Void = { _, _ in }, text: (String) -> Void = { _ in }, close: (String) -> Void = { _ in }; private var stopped = false, p: XMLParser?
    /// False if it was broken off by the file itself, not by the reader.
    static func read(_ d: Data, _ set: (Stream) -> Void) -> Bool { let s = Stream(), p = XMLParser(data: d); p.shouldResolveExternalEntities = false; p.delegate = s; s.p = p; set(s); let ok = p.parse(); s.p = nil; s.open = { _, _ in }; s.text = { _ in }; s.close = { _ in }; return ok || s.stopped }
    func stop() { stopped = true; p?.abortParsing() }
    private static func bare(_ n: String) -> String { n.split(separator: ":").last.map(String.init) ?? n }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { open(Self.bare(e), a) }
    func parser(_ p: XMLParser, foundCharacters s: String) { text(s) }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { close(Self.bare(e)) }
    func parser(_ p: XMLParser, foundInternalEntityDeclarationWithName n: String, value: String?) { p.abortParsing() }
    func parser(_ p: XMLParser, foundExternalEntityDeclarationWithName n: String, publicID: String?, systemID: String?) { p.abortParsing() }
}
/// The names of the parts a file of Office points to, by their number.
enum Office {
    static let most = 60_000_000
    static func links(_ z: Zip, _ part: String) -> [String: String] {
        let dir = part.contains("/") ? String(part[...part.lastIndex(of: "/")!]) : "", file = part.split(separator: "/").last.map(String.init) ?? part; var o: [String: String] = [:]; guard let d = z.files["\(dir)_rels/\(file).rels"] else { return o }
        _ = Stream.read(d) { s in s.open = { n, a in if n == "Relationship", o.count < 2000, a["TargetMode"] != "External", let i = a["Id"], let t = a["Target"] { o[i] = join(dir, t) } } }; return o
    }
    /// "xl/" and "../a.xml": "a.xml"
    static func join(_ dir: String, _ t: String) -> String { if t.hasPrefix("/") { return String(t.dropFirst()) }; var l = dir.split(separator: "/").map(String.init); for x in t.split(separator: "/") { if x == ".." { _ = l.popLast() } else if x != "." { l.append(String(x)) } }; return l.joined(separator: "/") }

    /// The paragraphs of a letter; a row of a table becomes one line.
    static func word(_ d: Data) -> String? {
        guard let z = Zip(d, most: most, want: { $0 == "word/document.xml" }), let x = z.files["word/document.xml"] else { return nil }; var o = "", on = false, row = 0, cell = false
        let ok = Stream.read(x) { s in
            s.open = { n, _ in switch n { case "t": on = true; case "tab": o += " "; case "br", "cr": o += "\n"; case "tr": row += 1; cell = false; case "tc": if cell { o += ", " }; cell = true; default: break } }
            s.text = { t in if on { o += t }; if o.utf8.count > 400_000 { s.stop() } }
            s.close = { n in switch n { case "t": on = false; case "p": o += row > 0 ? " " : "\n"; case "tr": row = max(0, row - 1); o += "\n"; default: break } }
        }; return ok || !o.isEmpty ? tidy(o) : nil
    }
    /// The words of each slide, in the order they are shown.
    static func slides(_ d: Data) -> [String]? {
        guard let z = Zip(d, most: most, want: { $0 == "ppt/presentation.xml" || $0 == "ppt/_rels/presentation.xml.rels" || $0.hasPrefix("ppt/slides/slide") }), let p = z.files["ppt/presentation.xml"] else { return nil }; let to = links(z, "ppt/presentation.xml"); var l: [String] = [], had: Set<String> = [], left = 400_000          // a part named a thousand times is read once
        _ = Stream.read(p) { s in s.open = { n, a in if n == "sldId", l.count < 300, let i = a["r:id"] ?? a.first(where: { $0.key.hasSuffix(":id") })?.value, let f = to[i], had.insert(f).inserted { l.append(f) } } }
        return l.compactMap { z.files[$0] }.map { x in guard left > 0 else { return "" }; var o = "", on = false; _ = Stream.read(x) { s in s.open = { n, _ in if n == "t" { on = true } else if n == "br" { o += "\n" } }; s.text = { t in if on { o += t.prefix(40_000) }; if o.utf8.count > 40_000 { s.stop() } }; s.close = { n in if n == "t" { on = false } else if n == "p" { o += "\n" } } }; left -= o.utf8.count; return tidy(o) }
    }
    private static func tidy(_ t: String) -> String { Mime.clean(t).components(separatedBy: "\n").map { $0.split(separator: " ").joined(separator: " ").replacingOccurrences(of: " ,", with: ",") }.joined(separator: "\n").replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Excel's own format. The values as the file remembers them: the egg calculates nothing.
enum Xlsx {
    static func read(_ d: Data) -> [Sheet]? {
        guard let z = Zip(d, most: Office.most, want: { $0.hasPrefix("xl/") && ($0.hasSuffix(".xml") || $0.hasSuffix(".rels")) && !$0.hasPrefix("xl/drawings") && !$0.hasPrefix("xl/charts") }), let book = z.files["xl/workbook.xml"] else { return nil }
        let to = Office.links(z, "xl/workbook.xml"); var l: [(String, String, Bool)] = [], had: Set<String> = [], old = false
        guard Stream.read(book, { s in s.open = { n, a in
            if n == "workbookPr" { old = ["1", "true"].contains(a["date1904"] ?? "") }
            if n == "sheet", l.count < 100, let i = a["r:id"] ?? a.first(where: { $0.key.hasSuffix(":id") })?.value, let f = to[i], z.files[f] != nil, had.insert(f).inserted { l.append((Mime.line(a["name"] ?? "", most: 60), f, a["state"] == nil || a["state"] == "visible")) } } }) else { return nil }
        let words = shared(z.files[to.values.first { $0.hasSuffix("sharedStrings.xml") } ?? "xl/sharedStrings.xml"]), looks = styles(z.files[to.values.first { $0.hasSuffix("styles.xml") } ?? "xl/styles.xml"])
        let seen = l.contains { $0.2 } ? l.filter(\.2) : l; var left = (cells: 400_000, bytes: 8_000_000); return seen.map { sheet($0.0, z.files[$0.1]!, words, looks, old, &left) }          // what is hidden in Excel stays hidden here
    }
    private static func shared(_ d: Data?) -> [String] {
        guard let d else { return [] }; var o: [String] = [], c = "", on = false, aside = 0, all = 0
        _ = Stream.read(d) { s in
            s.open = { n, _ in if n == "si" { c = "" } else if n == "rPh" { aside += 1 } else if n == "t" { on = aside == 0 } }; s.text = { t in if on { c += t.prefix(max(0, Sheet.mostLetters - c.utf8.count)) } }
            s.close = { n in if n == "t" { on = false } else if n == "rPh" { aside -= 1 } else if n == "si" { o.append(clean(c)); all += c.utf8.count; if all > 20_000_000 || o.count > 500_000 { s.stop() } } } }; return o
    }
    enum Look { case plain, date, time, both, percent }
    private static func styles(_ d: Data?) -> [Look] {
        guard let d else { return [] }; var own: [Int: String] = [:], o: [Look] = [], on = false
        _ = Stream.read(d) { s in s.open = { n, a in
            if n == "numFmt", own.count < 5000, let i = a["numFmtId"].flatMap({ Int($0) }) { own[i] = a["formatCode"] ?? "" } else if n == "cellXfs" { on = true } else if n == "xf", on, o.count < 70_000 { let i = a["numFmtId"].flatMap { Int($0) } ?? 0; o.append(own[i].map(look) ?? look(i)) } }; s.close = { n in if n == "cellXfs" { on = false } } }; return o
    }
    private static func look(_ i: Int) -> Look { switch i { case 9, 10: .percent; case 14...17, 27...31, 34...36, 50...58: .date; case 18...21, 32, 33, 45...47: .time; case 22: .both; default: .plain } }
    /// «[$-807]dd. mmm yyyy» and «0.00 "Std"»: letters in quotes, brackets and behind a backslash mean nothing.
    static func look(_ f: String) -> Look {
        var b = "", q = false, k: String?, esc = false
        for c in f.lowercased() {
            if esc { esc = false } else if c == "\\" || c == "_" || c == "*" { esc = !q } else if c == "\"" { q.toggle() } else if q { continue } else if c == "[" { k = "" }
            else if c == "]" { if let x = k, !x.isEmpty, x.allSatisfy({ "hms".contains($0) }) { b += x }; k = nil } else if k != nil { k!.append(c) } else if c == ";" { break } else { b.append(c) }          // [h] counts hours, [red] and [$CHF-807] do not
        }
        if b.contains("general") || b.contains("standard") { return .plain }; let day = b.contains("y") || b.contains("d"), hour = b.contains("h") || b.contains("s"); return day && hour ? .both : day ? .date : hour ? .time : b.contains("%") ? .percent : b.contains("m") ? .date : .plain
    }
    private static func sheet(_ name: String, _ d: Data, _ words: [String], _ looks: [Look], _ old: Bool, _ left: inout (cells: Int, bytes: Int)) -> Sheet {
        var rows: [[String]] = [], r: [String] = [], at = 0, kind = "", style = 0, v = "", on = false, aside = 0, cut = false, n = left
        _ = Stream.read(d) { s in
            s.open = { e, a in switch e {
                case "row": r = []; at = 0
                case "c": if let p = a["r"], let c = column(p) { at = c }; kind = a["t"] ?? "n"; style = a["s"].flatMap { Int($0) } ?? 0; v = ""
                case "v": on = true; case "t": on = aside == 0; case "rPh": aside += 1; default: break } }
            s.text = { t in if on { v += t.prefix(max(0, Sheet.mostLetters - v.utf8.count)) } }
            s.close = { e in switch e {
                case "v", "t": on = false
                case "rPh": aside -= 1
                case "c": if at < Sheet.mostColumns { if !v.isEmpty { while r.count <= at { r.append("") }; let x = show(v, kind, style < looks.count && style >= 0 ? looks[style] : .plain, words, old); r[at] = x; n.cells -= 1; n.bytes -= x.utf8.count } } else if !v.isEmpty { cut = true }; at += 1
                case "row": if r.contains(where: { !$0.isEmpty }) { rows.append(r) }; if rows.count > Sheet.mostRows || n.cells <= 0 || n.bytes <= 0 { cut = true; s.stop() }
                case "sheetData": s.stop()
                default: break } } }
        left = n; return .of(name, rows, cut: cut)
    }
    /// "BC12": 54
    static func column(_ p: String) -> Int? { var n = 0; for c in p.utf8.prefix(4) { guard (65...90).contains(c) else { break }; n = n * 26 + Int(c) - 64 }; return n > 0 ? n - 1 : nil }
    private static func show(_ v: String, _ kind: String, _ look: Look, _ words: [String], _ old: Bool) -> String {
        switch kind {
        case "s": return Int(v).flatMap { words.indices.contains($0) ? words[$0] : nil } ?? ""
        case "b": return v == "1" ? "Ja" : "Nein"; case "str", "inlineStr", "e": return clean(v); case "d": return clean(v.replacingOccurrences(of: "T", with: " "))
        default: guard let x = Double(v), x.isFinite else { return clean(v) }; switch look { case .plain: return number(x); case .percent: return number(x * 100) + " %"; default: return day(x, look, old) ?? number(x) } }
    }
    private static func clean(_ t: String) -> String { Mime.clean(t).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    /// Without the dust that binary fractions leave: 0.1 + 0.2 is 0.3.
    static func number(_ x: Double) -> String { let s = String(format: "%.15g", locale: Locale(identifier: "en_US_POSIX"), x); return s == "-0" ? "0" : s }
    /// Days since the last day of 1899, or since 1904. Excel believes that 1900 had a 29 February, so earlier days are one off; nobody writes those.
    static func day(_ x: Double, _ look: Look, _ old: Bool) -> String? {
        guard x >= 0, x < 2_958_466 else { return nil }; if look == .time, x < 1 { let m = Int((x * 1440).rounded()); return String(format: "%d:%02d", m / 60, m % 60) }; var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(secondsFromGMT: 0)!
        let d = c.date(from: old ? DateComponents(year: 1904, month: 1, day: 1) : DateComponents(year: 1899, month: 12, day: 30))!.addingTimeInterval((x * 1440).rounded() * 60), p = c.dateComponents([.year, .month, .day, .hour, .minute], from: d), t = String(format: "%d:%02d", p.hour!, p.minute!)
        if look == .time { let m = Int((x * 1440).rounded()); return String(format: "%d:%02d", m / 60, m % 60) }; return "\(p.day!).\(p.month!).\(p.year!)" + (look == .both ? " \(t)" : "") }
}

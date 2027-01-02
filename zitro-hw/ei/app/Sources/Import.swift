import UIKit
import Vision
import PDFKit
import Compression
import EventKit

/// Files the app keeps for itself: not visible in the Files app, encrypted while the phone is locked.
enum Vault {
    static var folder = "ei"                        // tests use their own
    static var dir: URL { let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(folder); try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u }
    static func url(_ n: String) -> URL { dir.appendingPathComponent(n) }
    static func get<T: Codable>(_ n: String, _ d: T) -> T { (try? Data(contentsOf: url(n))).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? d }
    static func set<T: Codable>(_ n: String, _ v: T) { try? JSONEncoder().encode(v).write(to: url(n), options: [.atomic, .completeFileProtection]) }
}

/// Reads ZIP archives (EPUB books, Wallet passes, files of Office). `want`: only these are unpacked and counted; the names of all are there.
struct Zip {
    private(set) var files: [String: Data] = [:], names: Set<String> = []
    init?(_ d: Data, most: Int = 60_000_000, want: (String) -> Bool = { _ in true }) {
        let b = [UInt8](d); func n(_ i: Int, _ c: Int) -> Int { i + c <= b.count ? (0..<c).reduce(0) { $0 | Int(b[i + $1]) << (8 * $1) } : 0 }
        guard b.count > 22, var e = stride(from: b.count - 22, through: max(0, b.count - 66_000), by: -1).first(where: { n($0, 4) == 0x06054b50 }) else { return nil }
        let count = n(e + 10, 2); e = n(e + 16, 4); var total = 0
        for _ in 0..<count {
            guard n(e, 4) == 0x02014b50 else { return nil }
            let how = n(e + 10, 2), packed = n(e + 20, 4), size = n(e + 24, 4), ln = n(e + 28, 2), at = n(e + 42, 4); guard e + 46 + ln <= b.count else { return nil }
            let name = String(decoding: b[(e + 46)..<(e + 46 + ln)], as: UTF8.self), from = at + 30 + n(at + 26, 2) + n(at + 28, 2)
            e += 46 + ln + n(e + 30, 2) + n(e + 32, 2); names.insert(name); guard want(name) else { continue }; total += max(size, packed); guard total < most, how != 0 || packed == size, from + packed <= b.count else { return nil }
            if how == 0 { files[name] = Data(b[from..<(from + packed)]) }
            else if how == 8, size > 0 {
                var out = [UInt8](repeating: 0, count: size)
                let got = b.withUnsafeBufferPointer { p in compression_decode_buffer(&out, size, p.baseAddress! + from, packed, nil, COMPRESSION_ZLIB) }
                if got == size { files[name] = Data(out) }
            }
        }
    }
}

/// XML as a small tree, names without their prefix.
final class Node: NSObject, XMLParserDelegate {
    var name = "", text = "", at: [String: String] = [:], kids: [Node] = []; private var stack: [Node] = []
    static func parse(_ d: Data) -> Node? { let r = Node(); r.stack = [r]; let p = XMLParser(data: d); p.delegate = r; p.shouldResolveExternalEntities = false; return p.parse() ? r : nil }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { let n = Node(); n.name = String(e.split(separator: ":").last ?? ""); n.at = a; stack.last!.kids.append(n); stack.append(n) }
    func parser(_ p: XMLParser, foundCharacters s: String) { stack.last!.text += s }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { stack.removeLast() }
    func all(_ n: String) -> [Node] { kids.flatMap { ($0.name == n ? [$0] : []) + $0.all(n) } }
    /// First text at this path.
    func at(_ path: String) -> String? { var l = [self]; for p in path.split(separator: "/") { l = l.flatMap { $0.kids.filter { $0.name == p } } }; return l.first.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) } }
}

// ---------------------------------------------------------------- bank statements
struct Tx: Codable, Equatable { var day: String, cts: Int, text: String, party: String }
enum Statement {
    static func cents(_ s: String) -> Int? {
        var t = s.replacingOccurrences(of: "[^0-9.,+−-]", with: "", options: .regularExpression).replacingOccurrences(of: "−", with: "-"); guard t.contains(where: \.isNumber) else { return nil }
        if let i = t.lastIndex(where: { $0 == "," || $0 == "." }) { let tail = t[t.index(after: i)...]; t = tail.count <= 2 ? t[..<i].filter { $0 != "," && $0 != "." } + "." + tail : t.filter { $0 != "," && $0 != "." } }
        return Double(t).map { Int(($0 * 100).rounded()) }
    }
    static func day(_ s: String) -> String? {
        if let m = s.firstMatch(of: /(\d{4})-(\d\d)-(\d\d)/) { return String(m.0) }
        if let m = s.firstMatch(of: /(\d{1,2})\.(\d{1,2})\.(\d{4}|\d\d)/), let d = Int(m.1), let o = Int(m.2), let y = Int(m.3), d < 32, o < 13 { return String(format: "%04d-%02d-%02d", y < 100 ? 2000 + y : y, o, d) }
        return nil
    }
    /// ISO 20022, end of day (camt.053) or during the day (camt.052). Only booked entries count.
    static func camt(_ d: Data) -> [Tx]? {
        guard let r = Node.parse(d) else { return nil }; let e = r.all("Ntry"); guard !e.isEmpty || !r.all("Stmt").isEmpty else { return nil }
        return e.compactMap { n in
            guard let a = n.at("Amt").flatMap(cents), let day = (n.at("BookgDt/Dt") ?? n.at("BookgDt/DtTm")).flatMap(day) else { return nil }
            let sts = n.at("Sts/Cd") ?? n.at("Sts") ?? ""; if !sts.isEmpty, sts != "BOOK" { return nil }
            let out = n.at("CdtDbtInd") == "DBIT", t = n.all("TxDtls").first, who = out ? "Cdtr" : "Dbtr"
            let party = t?.at("RltdPties/\(who)/Pty/Nm") ?? t?.at("RltdPties/\(who)/Nm") ?? "", txt = (t?.all("Ustrd") ?? []).map(\.text).joined(separator: " ")
            return Tx(day: day, cts: out ? -a : a, text: txt.isEmpty ? n.at("AddtlNtryInf") ?? "" : txt, party: party)
        }
    }
    static func mt940(_ s: String) -> [Tx] {
        var out: [Tx] = [], info = false
        for l in s.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
            if l.hasPrefix(":61:") {
                info = false; guard let m = l.firstMatch(of: /^:61:(\d\d)(\d\d)(\d\d)(\d{4})?(R?)([CD])[A-Z]?(\d+,\d*)/), let a = cents(String(m.7)) else { continue }
                let mm = m.4.map { String($0.prefix(2)) } ?? String(m.2), dd = m.4.map { String($0.suffix(2)) } ?? String(m.3)
                out.append(Tx(day: "20\(m.1)-\(mm)-\(dd)", cts: (m.6 == "D") != (m.5 == "R") ? -a : a, text: "", party: ""))
            } else if l.hasPrefix(":86:") { info = true; if !out.isEmpty { out[out.count - 1].text += " " + l.dropFirst(4).replacingOccurrences(of: "^Z\\d\\d\\?", with: "", options: .regularExpression) } }
            else if l.hasPrefix(":") || l.hasPrefix("-}") { info = false } else if info || !out.isEmpty, !out.isEmpty { out[out.count - 1].text += " " + l }
        }
        return out.map { var t = $0; t.text = t.text.trimmingCharacters(in: .whitespaces); return t }
    }
    /// One table line, quotes respected.
    static func cells(_ l: String, _ sep: Character) -> [String] {
        var o: [String] = [], c = "", q = false; for x in l { if x == "\"" { q.toggle() } else if x == sep, !q { o.append(c); c = "" } else { c.append(x) } }; return (o + [c]).map { $0.trimmingCharacters(in: .whitespaces) }
    }
    static func table(_ s: String, needs: [String]) -> (head: [String], rows: [[String]])? {
        let l = s.replacingOccurrences(of: "\u{feff}", with: "").replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        for (i, x) in l.enumerated().prefix(30) { for sep in [";", ",", "\t"] as [Character] { let h = cells(x.lowercased(), sep); if h.count > 1, needs.allSatisfy({ n in h.contains { $0.range(of: n, options: .regularExpression) != nil } }) { return (h, l.dropFirst(i + 1).map { cells($0, sep) }.filter { $0.count > 1 }) } } }
        return nil
    }
    static func csv(_ s: String) -> [Tx]? {
        guard let (h, rows) = table(s, needs: ["datum|date", "betrag|belastung|lastschrift|amount|debit"]) else { return nil }
        func col(_ r: String) -> Int? { h.firstIndex { $0.range(of: r, options: .regularExpression) != nil } }
        let date = col("buchungsdatum") ?? col("abschlussdatum") ?? col("datum|date"), minus = col("belastung|lastschrift|debit"), plus = col("gutschrift|credit"), one = col("einzelbetrag") == nil ? col("^betrag|amount") : col("^betrag")
        let words = h.indices.filter { h[$0].range(of: "beschreibung|text|empf|zahlung|auftrag|händler|merchant|description|details|name", options: .regularExpression) != nil && h[$0].range(of: "datum|nummer|nr", options: .regularExpression) == nil }
        return rows.compactMap { r in
            func v(_ i: Int?) -> String { i.map { $0 < r.count ? r[$0] : "" } ?? "" }
            guard let d = day(v(date)) else { return nil }
            let a: Int? = cents(v(minus)).map { -abs($0) } ?? cents(v(plus)).map(abs) ?? cents(v(one)); guard let a, a != 0 else { return nil }
            return Tx(day: d, cts: a, text: words.map { v($0) }.filter { !$0.isEmpty }.joined(separator: " "), party: "")
        }
    }
}

// ---------------------------------------------------------------- one door for every file
/// Recognises a file by what is inside, not by its name, and gives it to the right app.
@MainActor enum Importer {
    struct Bad: LocalizedError { let t: String; init(_ t: String) { self.t = t }; var errorDescription: String? { t } }
    static func take(_ u: URL) throws -> String {
        let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
        guard let size = try u.resourceValues(forKeys: [.fileSizeKey]).fileSize, size < 60_000_000 else { throw Bad("Die Datei ist zu gross.") }
        return try take(Data(contentsOf: u), u.deletingPathExtension().lastPathComponent)
    }
    static func take(_ d: Data, _ name: String) throws -> String {
        if d.starts(with: Array("PK".utf8)) { guard let z = Zip(d) else { throw Bad("Das Archiv lässt sich nicht lesen.") }; if let p = z.files["pass.json"] { return try ticket(pass(p)) }; return try epub(z, name) }
        if d.starts(with: Array("%PDF".utf8)) { guard let p = PDFDocument(data: d) else { throw Bad("Das PDF lässt sich nicht lesen.") }
            for i in 0..<min(6, p.pageCount) { let g = p.page(at: i)!, b = g.bounds(for: .mediaBox).size, k = 2200 / max(b.width, b.height, 1); if let c = g.thumbnail(of: CGSize(width: b.width * k, height: b.height * k), for: .mediaBox).cgImage, let r = try codes(c, name) { return r } }; throw Bad("Im PDF ist kein Ticketcode. Bankauszüge bitte als camt.053, MT940 oder CSV.") }
        if let c = UIImage(data: d)?.cgImage { if let r = try codes(c, name) { return r }; throw Bad("Im Bild ist kein Code.") }
        guard let s = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) else { throw Bad("Unbekanntes Format.") }; return try take(text: s, name)
    }
    static func take(text s: String, _ name: String = "") throws -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.contains("BkToCstmr") { return try bank(Statement.camt(Data(s.utf8))) }
        if t.contains(":61:"), t.contains(":25:") { return try bank(Statement.mt940(s)) }
        if let m = t.firstMatch(of: /(?m)^(?:export\s+)?FOODALLY_KEY\s*=\s*["']?([^\s"']+)/) { Secret.set("foodallyKey", String(m.1)); return "FoodAlly-Schlüssel gespeichert" }
        if let m = t.firstMatch(of: /(?m)^(?:export\s+)?EGG_KEY\s*=\s*["']?([^\s"']{32,128})/) { Secret.set("eggKey", String(m.1)); return "Schlüssel für die Karte gespeichert" }
        if t.lowercased().hasPrefix("otpauth") { return try token(t) }
        if t.hasPrefix("{"), let r = try backup(t) { return r }
        if t.contains("<opml") { return try opml(s) }
        if t.contains("BEGIN:VCARD") { let n = t.components(separatedBy: .newlines).filter { $0.hasPrefix("FN") }.compactMap { $0.split(separator: ":", maxSplits: 1).last.map { String($0).trimmingCharacters(in: .whitespaces) } }; return people(n) }
        if let m = t.firstMatch(of: /^(?:https?:\/\/[^\s]+\/r\/)?([a-z]+-[a-z]+-[a-z]+)$/) { Mati.demo = false; Mati.join = String(m.1); return "MATI-Board \(m.1)" }
        if Statement.table(s, needs: ["laden|geschäft|shop", "preis|price"]) != nil { return try prices(s) }
        if let x = Statement.csv(s) { return try bank(x) }
        if t.count > 2000 { return try book(name.isEmpty ? "Text" : name, "eigene Datei", Reader.clean(s)) }
        throw Bad("Das kenne ich nicht.")
    }
    private static func bank(_ l: [Tx]?) throws -> String {
        guard let l, !l.isEmpty else { throw Bad("Keine Buchungen gefunden.") }
        // The same statement twice must not count twice, but two equal purchases on one day must.
        var have: [String: Int] = [:]; let key = { (t: Tx) in "\(t.day)|\(t.cts)|\(t.text)|\(t.party)" }; for t in Bank.tx { have[key(t), default: 0] += 1 }
        let new = l.filter { let k = key($0); if have[k, default: 0] > 0 { have[k]! -= 1; return false }; return true }
        Bank.tx = (Bank.tx + new).sorted { $0.day < $1.day }; return "\(new.count) Buchungen" + (new.count < l.count ? ", \(l.count - new.count) waren schon da" : "")
    }
    static func prices(_ s: String) throws -> String {
        guard let (h, rows) = Statement.table(s, needs: ["laden|geschäft|shop", "preis|price"]) else { throw Bad("Keine Preise gefunden.") }
        func col(_ r: String) -> Int? { h.firstIndex { $0.range(of: r, options: .regularExpression) != nil } }; let p = col("produkt|artikel|name"), l = col("laden|geschäft|shop"), v = col("preis|price"), m = col("menge|einheit|grösse"), c = col("code|ean|gtin"), t = col("datum|date")
        let x = rows.compactMap { r -> RealPrice? in func f(_ i: Int?) -> String { i.map { $0 < r.count ? r[$0] : "" } ?? "" }; guard !f(p).isEmpty, !f(l).isEmpty, let a = Statement.cents(f(v)), a > 0 else { return nil }; return RealPrice(code: f(c), name: f(p), unit: f(m), shop: f(l), chf: Double(a) / 100, day: Statement.day(f(t)) ?? Food.day(), own: true) }
        guard !x.isEmpty else { throw Bad("Keine Preise gefunden.") }; for y in x { Food.keep(y) }; return "\(x.count) Preise"
    }
    static func people(_ n: [String]) -> String { var l: [String] = Store.get("people", Contacts.start); if l == Contacts.start { l = [] }; let new = n.filter { !$0.isEmpty && !l.contains($0) }; Store.set("people", Array((l + new).prefix(40))); return "\(new.count) Kontakte" }
    // ---- two-factor accounts
    /// Adds what the egg can compute and says how many it had to leave out.
    private static func accounts(_ l: [(Token, String)?], _ more: String = "") throws -> String {
        guard !l.isEmpty else { throw Bad("Keine Codes gefunden.") }; var new = 0, old = 0, no = 0
        for x in l { guard let (t, k) = x else { no += 1; continue }; do { if try Codes.add(t, k) { new += 1 } else { old += 1 } } catch { no += 1 } }
        guard new + old > 0 else { throw Bad("Diese Art Code kann das Ei nicht.") }
        return (new == 1 ? "1 Konto" : "\(new) Konten") + (old > 0 ? ", \(old) schon da" : "") + (no > 0 ? ", \(no) nicht möglich" : "") + more
    }
    /// Name and account from "GitHub:matt" and the issuer; missing or odd values are refused later by Codes.add.
    private static func entry(_ label: String, _ issuer: String?, _ digits: Int?, _ period: Int?, _ algo: String?) -> Token {
        let p = label.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }, i = issuer.flatMap { $0.isEmpty ? nil : $0 }, name = i ?? p.first ?? "Konto", acc = p.count > 1 ? p[1] : i != nil ? p.first : nil
        return Token(name: name, account: acc == name || acc == "" ? nil : acc, digits: digits, period: period, algo: algo?.uppercased().replacingOccurrences(of: "-", with: ""))
    }
    static func token(_ s: String) throws -> String {
        var l: [(Token, String)?] = [], more = ""
        for x in s.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) where x.lowercased().hasPrefix("otpauth") {
            guard let c = URLComponents(string: x) else { l.append(nil); continue }; let q = { (k: String) in c.queryItems?.first { $0.name.lowercased() == k }?.value }
            if c.scheme?.lowercased() == "otpauth-migration" {
                guard let d = q("data").flatMap({ Data(base64Encoded: $0.replacingOccurrences(of: " ", with: "+")) }), let m = google(d) else { throw Bad("Der Export aus Google Authenticator lässt sich nicht lesen.") }
                l += m.list; if m.of > 1 { more = " (Bild \(m.part + 1) von \(m.of))" }; continue
            }
            func number(_ k: String) -> Int? { q(k).map { Int($0) ?? -1 } }
            guard c.host?.lowercased() == "totp", let k = q("secret") else { l.append(nil); continue }
            l.append((entry(c.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")), q("issuer"), number("digits"), number("period"), q("algorithm")), k))
        }
        return try accounts(l, more)
    }
    /// Google Authenticator's "Konten übertragen": a protobuf message inside the QR code.
    private static func google(_ d: Data) -> (list: [(Token, String)?], part: Int, of: Int)? {
        guard let f = proto(d) else { return nil }; func n(_ f: [(Int, Int, Data)], _ k: Int) -> Int { f.last { $0.0 == k }?.1 ?? 0 }; func b(_ f: [(Int, Int, Data)], _ k: Int) -> Data { f.last { $0.0 == k }?.2 ?? Data() }
        let l = f.filter { $0.0 == 1 }.map { x -> (Token, String)? in
            guard let p = proto(x.2), n(p, 6) != 1, !b(p, 1).isEmpty, let a = [0: "SHA1", 1: "SHA1", 2: "SHA256", 3: "SHA512"][n(p, 4)] else { return nil }
            return (entry(String(decoding: b(p, 2), as: UTF8.self), String(decoding: b(p, 3), as: UTF8.self), n(p, 5) == 2 ? 8 : 6, 30, a), Codes.text(b(p, 1)))
        }
        return (l, n(f, 4), n(f, 3))
    }
    /// Fields of a protobuf message: number, value, bytes. Nil if it does not add up.
    private static func proto(_ d: Data) -> [(Int, Int, Data)]? {
        let a = Array(d); var i = 0, o: [(Int, Int, Data)] = []
        func num() -> Int? { var v: UInt64 = 0, s: UInt64 = 0; while i < a.count, s < 64 { let c = a[i]; i += 1; v |= UInt64(c & 127) << s; if c < 128 { return Int(truncatingIfNeeded: v) }; s += 7 }; return nil }
        while i < a.count { guard let t = num() else { return nil }
            switch t & 7 {
            case 0: guard let v = num() else { return nil }; o.append((t >> 3, v, Data()))
            case 2: guard let n = num(), n >= 0, n <= a.count - i else { return nil }; o.append((t >> 3, 0, Data(a[i..<i + n]))); i += n
            default: return nil }
        }
        return o
    }
    /// Unprotected backups of 2FAS and Aegis; nil if the JSON is something else.
    private static func backup(_ s: String) throws -> String? {
        guard let j = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { return nil }; let shut = Bad("Diese Sicherung ist mit einem Passwort geschützt. Bitte ohne Passwort exportieren.")
        if let e = j["servicesEncrypted"] as? String, !e.isEmpty { throw shut }
        if let v = j["services"] as? [[String: Any]] {
            return try accounts(v.map { x in let o = x["otp"] as? [String: Any] ?? [:]; guard (o["tokenType"] as? String ?? "TOTP").uppercased() == "TOTP", let k = x["secret"] as? String else { return nil }
                return (entry(o["account"] as? String ?? "", x["name"] as? String ?? o["issuer"] as? String, o["digits"] as? Int, o["period"] as? Int, o["algorithm"] as? String), k) })
        }
        if j["header"] != nil, j["db"] is String { throw shut }
        if let v = (j["db"] as? [String: Any])?["entries"] as? [[String: Any]] {
            return try accounts(v.map { x in let o = x["info"] as? [String: Any] ?? [:]; guard (x["type"] as? String)?.lowercased() == "totp", let k = o["secret"] as? String else { return nil }
                return (entry(x["name"] as? String ?? "", x["issuer"] as? String, o["digits"] as? Int, o["period"] as? Int, o["algo"] as? String), k) })
        }
        return nil
    }
    private static func opml(_ s: String) throws -> String {
        let l = (Node.parse(Data(s.utf8))?.all("outline") ?? []).compactMap { o in o.at["xmlUrl"].map { Podcast.Show(name: o.at["title"] ?? o.at["text"] ?? "Podcast", feed: $0) } }; guard !l.isEmpty else { throw Bad("Keine Podcasts gefunden.") }
        var have: [Podcast.Show] = Store.get("shows", Podcast.start); have = l.filter { n in !have.contains { $0.feed == n.feed } } + have; Store.set("shows", Array(have.prefix(60))); return "\(l.count) Podcasts"
    }
    static func book(_ title: String, _ by: String, _ text: String) throws -> String {
        guard text.count > 200 else { throw Bad("Kein Text gefunden.") }; let f = "buch-\(UUID().uuidString).txt"; try text.write(to: Vault.url(f), atomically: true, encoding: .utf8); Reader.books.insert(Book(title: title, by: by, file: f, id: nil), at: 0); return "Buch «\(title)»"
    }
    private static func epub(_ z: Zip, _ name: String) throws -> String {
        guard let c = z.files["META-INF/container.xml"].flatMap(Node.parse), let path = c.all("rootfile").first?.at["full-path"], let o = z.files[path].flatMap(Node.parse) else { throw Bad("Das ist weder ein Buch noch ein Ticket.") }
        if z.files["META-INF/rights.xml"] != nil || z.files["META-INF/encryption.xml"].map({ String(decoding: $0, as: UTF8.self).contains("aes") }) == true { throw Bad("Das Buch ist kopiergeschützt.") }
        let base = path.contains("/") ? String(path[...path.lastIndex(of: "/")!]) : "", items = Dictionary(o.all("item").map { ($0.at["id"] ?? "", $0.at["href"] ?? "") }, uniquingKeysWith: { a, _ in a })
        let t = o.all("itemref").compactMap { items[$0.at["idref"] ?? ""] }.compactMap { z.files[base + ($0.removingPercentEncoding ?? $0)] }.map { plain(String(decoding: $0, as: UTF8.self)) }.joined(separator: "\n")
        return try book(o.all("title").first?.text ?? name, o.all("creator").first?.text ?? "eigene Datei", t)
    }
    static func plain(_ h: String) -> String {
        var t = h.replacingOccurrences(of: "(?s)<(head|script|style).*?</\\1>", with: "", options: .regularExpression).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).replacingOccurrences(of: "</(p|h[1-6]|div|li|tr)>|<br ?/?>", with: "\n", options: .regularExpression).replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for m in Set(t.matches(of: /&#(x?)([0-9a-fA-F]+);/).map { [String($0.0), String($0.1), String($0.2)] }) { if let v = UInt32(m[2], radix: m[1].isEmpty ? 10 : 16), let u = Unicode.Scalar(v) { t = t.replacingOccurrences(of: m[0], with: String(u)) } }
        for (a, b) in [("&nbsp;", " "), ("&auml;", "ä"), ("&ouml;", "ö"), ("&uuml;", "ü"), ("&Auml;", "Ä"), ("&Ouml;", "Ö"), ("&Uuml;", "Ü"), ("&szlig;", "ß"), ("&quot;", "\""), ("&laquo;", "«"), ("&raquo;", "»"), ("&ndash;", "–"), ("&mdash;", "–"), ("&hellip;", "…"), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&")] { t = t.replacingOccurrences(of: a, with: b) }
        return t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    /// The ticket in a Wallet file, without keeping it.
    static func pass(_ d: Data) throws -> Pass {
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let b = (j["barcodes"] as? [[String: Any]])?.first ?? j["barcode"] as? [String: Any], let m = b["message"] as? String, let f = b["format"] as? String else { throw Bad("Im Ticket ist kein Code.") }
        let kind = f.contains("Aztec") ? "aztec" : f.contains("PDF417") ? "pdf417" : f.contains("128") ? "code128" : "qr", raw = m.data(using: (b["messageEncoding"] as? String ?? "").contains("8859") ? .isoLatin1 : .utf8)
        var when = ""; if let r = j["relevantDate"] as? String, let t = ISO8601DateFormatter().date(from: r) { when = "\(dayText(t)), \(clockText(t))" }
        return Pass(title: j["description"] as? String ?? j["organizationName"] as? String ?? "Ticket", note: when, code: m, kind: kind, raw: raw)
    }
    static func ticket(_ p: Pass) throws -> String {
        // Only what a scanner reads back unchanged is accepted.
        guard let im = Ticket.picture(p), let back = scan(im).first, back.code == p.code || back.raw == p.raw else { throw Bad("Diesen Code kann das Ei nicht sicher zeigen.") }
        Store.set("passes", [p] + Store.get("passes", [Pass]())); return "Ticket «\(p.title)»"
    }
    static func scan(_ c: CGImage) -> [Pass] {
        let r = VNDetectBarcodesRequest(); #if targetEnvironment(simulator)
        r.revision = VNDetectBarcodesRequestRevision1
        #endif
        try? VNImageRequestHandler(cgImage: c).perform([r])
        return (r.results ?? []).compactMap { o in guard let k = [VNBarcodeSymbology.qr: "qr", .aztec: "aztec", .pdf417: "pdf417", .code128: "code128"][o.symbology] else { return nil }; let s = o.payloadStringValue, d = o.payloadData; guard s != nil || d != nil else { return nil }; return Pass(title: "", note: "", code: s ?? "", kind: k, raw: s == nil ? d : nil) }
    }
    private static func codes(_ c: CGImage, _ name: String) throws -> String? {
        let found = scan(c), otp = found.map(\.code).filter { $0.lowercased().hasPrefix("otpauth") }; if !otp.isEmpty { return try token(otp.joined(separator: "\n")) }; guard var p = found.first else { return nil }; if p.code.contains("/r/"), let m = try? take(text: p.code) { return m }
        p.title = name.isEmpty || name.lowercased().hasPrefix("img") || name.count > 28 ? "Ticket" : name; return try ticket(p)
    }
    /// Open reminders of the iPhone become tasks.
    static func reminders() async throws -> String {
        let s = EKEventStore(); guard try await s.requestFullAccessToReminders() else { throw Bad("Der Zugriff auf Erinnerungen ist gesperrt.") }
        let t: [String] = await withCheckedContinuation { c in s.fetchReminders(matching: s.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { l in c.resume(returning: (l ?? []).compactMap(\.title)) } }
        var l: [Item] = Store.get("tasks", []); let new = t.filter { n in !l.contains { $0.t == n } }; l += new.map { Item(t: $0) }; Store.set("tasks", l); return "\(new.count) Aufgaben"
    }
}

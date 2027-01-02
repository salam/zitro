import UIKit

/// The first lines of the German article that fits best.
@MainActor enum Wiki {
    static func look(_ q: String, _ egg: Egg) async throws -> (String, String) {
        let w = q.replacingOccurrences(of: "(?i)^(was|wer|wo|wie|wann|warum) (ist|sind|war|waren|heisst|liegt) (ein |eine |der |die |das )?|[?!.]+$", with: "", options: .regularExpression)
        let j = try await egg.net.json("https://de.wikipedia.org/w/api.php?action=query&list=search&format=json&srlimit=1&srsearch=\(w.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 300); guard let t = ((j["query"] as? [String: Any])?["search"] as? [[String: Any]])?.first?["title"] as? String else { throw EggError.empty }
        let p = try await egg.net.json("https://de.wikipedia.org/api/rest_v1/page/summary/\(t.replacingOccurrences(of: " ", with: "_").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 700); let x = (p["extract"] as? String ?? "").replacingOccurrences(of: "ß", with: "ss"); guard !x.isEmpty else { throw EggError.empty }; return (t, x)
    }
}

/// Exchange rates of the European Central Bank through frankfurter.dev, free and without a key.
final class Money: App {
    override var shares: Bool { true }
    static let names: [(String, [String], String)] = [("CHF", ["franken", "chf", "stutz"], "Franken"), ("EUR", ["euro", "euros", "eur"], "Euro"), ("USD", ["dollar", "dollars", "usd"], "Dollar"), ("GBP", ["pfund", "gbp"], "Pfund"), ("JPY", ["yen"], "Yen"), ("SEK", ["schwedische"], "schwedische Kronen"), ("NOK", ["norwegische"], "norwegische Kronen"), ("DKK", ["dänische"], "dänische Kronen"), ("CZK", ["tschechische"], "tschechische Kronen"), ("PLN", ["zloty"], "Zloty"), ("TRY", ["lira"], "Lira"), ("HUF", ["forint"], "Forint"), ("CNY", ["yuan"], "Yuan"), ("THB", ["baht"], "Baht"), ("CAD", ["kanadische"], "kanadische Dollar"), ("AUD", ["australische"], "australische Dollar")]
    /// "50 Franken in Euro": amount, from, to. Without a second currency: into francs, or francs into euros.
    static func said(_ t: String) -> (Double, String, String)? {
        let w = Words.list(t); var found: [(String, Int)] = []; for (i, x) in w.enumerated() { if let n = names.first(where: { $0.1.contains(x) }), found.last?.0 != n.0, !(x.hasPrefix("dollar") && i > 0 && names.contains { $0.1.contains(w[i - 1]) }) { found.append((n.0, i)) } }
        guard let a = found.first, !t.lowercased().contains("kostet"), let v = w.prefix(a.1).compactMap(Words.number).last ?? (found.count > 1 ? 1 : nil), found.count > 1 || (w.contains("in") || w.contains("umrechnen") || w.contains("wechseln")) else { return nil }
        let b = found.count > 1 ? found[1].0 : a.0 == "CHF" ? "EUR" : "CHF"; return (v, a.0, b) }
    static func word(_ c: String) -> String { names.first { $0.0 == c }?.2 ?? c }
    var v: Double, a: String, b: String, rate: Double?, day = ""
    init(_ e: Egg, _ v: Double, _ a: String, _ b: String) { self.v = v; self.a = a; self.b = b; super.init(e) }
    override func open() { if rate == nil, !Egg.testing { load() } }
    private func load() { rate = nil; let x = a, y = b; run { [self] in let j = try await egg.net.json("https://api.frankfurter.dev/v1/latest?base=\(x)&symbols=\(y)", asText: 90); guard x == a, y == b, let r = (j["rates"] as? [String: Any])?[y] as? Double else { throw EggError.empty }; rate = r; day = j["date"] as? String ?? ""; egg.sound.say(speech) } }
    static func show(_ v: Double) -> String { Bank.big((v * 100).rounded() / 100 + 1e-9, v >= 10000 ? 0 : 2) }
    private var speech: String { rate.map { "\(Self.show(v * $0)) \(Self.word(b))" } ?? "" }
    override func draw(_ s: Canvas) { s.text(233, 130, "\(Self.show(v)) \(Self.word(a))", 36, C.sub, 400, fit: 340); s.text(233, 176, "sind", 26, C.sub, 400); s.text(233, 262, rate.map { Self.show(v * $0) } ?? "…", 84, fit: 420); s.text(233, 312, Self.word(b), 34, C.acc, 600, fit: 360); if let rate { s.text(233, 366, "Kurs \(String(format: "%0.4f", rate)), \(FoodPromos.day(day).replacingOccurrences(of: "bis ", with: "")) EZB", 21, C.sub, 400) }; s.tabs(menu: true) }
    /// Right button: the other way round.
    override func next() { swap(&a, &b); load() }
    override func press() { egg.sound.say(speech) }
    override func more(_ i: Int?) -> More { More(title: "Geld wechseln", acts: ["EUR", "USD", "GBP"].filter { $0 != a && $0 != b }.map { c in Act("💱", "in \(Self.word(c))") { [self] in b = c; load() } }, text: "\(Self.show(v)) \(Self.word(a)) sind \(speech)") }
    override func heard(_ t: String) { if let m = Self.said(t) { (v, a, b) = m; load() } else if let n = Words.list(t).compactMap(Words.number).first, Words.list(t).count < 3 { v = n; egg.sound.say(speech) } else { egg.command(t) } }
}

/// Public and school holidays of every canton, from openholidaysapi.org.
final class Holidays: App {
    override var shares: Bool { true }
    static let cantons: [(String, String)] = [("ZH", "Zürich"), ("BE", "Bern"), ("LU", "Luzern"), ("UR", "Uri"), ("SZ", "Schwyz"), ("OW", "Obwalden"), ("NW", "Nidwalden"), ("GL", "Glarus"), ("ZG", "Zug"), ("FR", "Freiburg"), ("SO", "Solothurn"), ("BS", "Basel-Stadt"), ("BL", "Baselland"), ("SH", "Schaffhausen"), ("AR", "Appenzell Ausserrhoden"), ("AI", "Appenzell Innerrhoden"), ("SG", "St. Gallen"), ("GR", "Graubünden"), ("AG", "Aargau"), ("TG", "Thurgau"), ("TI", "Tessin"), ("VD", "Waadt"), ("VS", "Wallis"), ("NE", "Neuenburg"), ("GE", "Genf"), ("JU", "Jura")]
    struct Day { let name: String, from: String, to: String }
    var school = false, canton: String = Store.get("canton", "ZH"), l: [Day] = [], page = 0, busy = false
    static func parse(_ d: Data) -> [Day] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [[String: Any]] else { return [] }; var l: [Day] = []
        for x in j { guard let a = x["startDate"] as? String, let b = x["endDate"] as? String else { continue }; let n = x["name"] as? [[String: Any]] ?? [], de = n.first { $0["language"] as? String == "DE" } ?? n.first, t = (de?["text"] as? String ?? "").replacingOccurrences(of: "ß", with: "ss"); if !l.contains(where: { $0.name == t && $0.from == a }) { l.append(Day(name: t, from: a, to: b)) } }
        return l.sorted { $0.from < $1.from }
    }
    /// The canton in what was said.
    func pick(_ t: String) { let q = t.lowercased(); if let c = Self.cantons.first(where: { q.contains($0.1.lowercased()) }) ?? (q.contains("basel") ? ("BS", "") : nil) { canton = c.0; Store.set("canton", canton) } }
    override func open() { if l.isEmpty, !Egg.testing { load() } }
    private func load() {
        busy = true; l = []; page = 0; let c = canton, k = school, a = Food.day(), b = String(ISO8601DateFormatter().string(from: Date().addingTimeInterval(400 * 86400)).prefix(10))
        run { [self] in defer { busy = false }; let d = Self.parse(try await egg.net.get("https://openholidaysapi.org/\(k ? "School" : "Public")Holidays?countryIsoCode=CH&languageIsoCode=DE&validFrom=\(a)&validTo=\(b)&subdivisionCode=CH-\(c)", asText: 900)); guard c == canton, k == school else { return }; l = d; if d.isEmpty { throw EggError.empty } } }
    static func date(_ s: String) -> Date? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: s) }
    private func when(_ d: Day) -> String { let f = { (s: String) in Self.date(s).map { dayText($0) } ?? s }; return d.from == d.to ? f(d.from) : "\(f(d.from)) bis \(f(d.to))" }
    override func draw(_ s: Canvas) {
        s.text(233, 84, school ? "Schulferien" : "Feiertage", 28, C.acc, 600); s.text(233, 112, Self.cantons.first { $0.0 == canton }?.1 ?? canton, 22, C.sub, 400); if l.isEmpty { s.text(233, 240, busy ? "lädt …" : "Keine Daten", 32, C.sub, 400) }
        for (i, d) in l.dropFirst(page * 3).prefix(3).enumerated() { let y = 172 + CGFloat(i) * 78; s.mark(CGRect(x: 40, y: y - 40, width: 386, height: 76), page * 3 + i); s.text(62, y, d.name, 31, C.white, 600, .left, fit: 340); s.text(62, y + 29, when(d), 23, C.sub, 400, .left, fit: 340); if i < 2 { s.rect(62, y + 42, 404, y + 43.5, C.dark) } }
        s.tabs(next: l.count > 3) }
    override func next() { page = (page + 1) * 3 < l.count ? page + 1 : 0 }
    override func swipe(_ dx: Int, _ dy: Int) { school.toggle(); load() }
    override func press() { egg.sound.say(l.dropFirst(page * 3).prefix(3).map { "\($0.name): \(when($0))" }.joined(separator: ". ")) }
    override func more(_ i: Int?) -> More {
        let turn = Act(school ? "🎉" : "🏖️", school ? "Feiertage" : "Schulferien") { [self] in school.toggle(); load() }, hint = Act("📍", "Anderer Kanton") { [self] in let k = Self.cantons.firstIndex { $0.0 == canton } ?? 0; canton = Self.cantons[(k + 1) % 26].0; Store.set("canton", canton); load(); egg.note("oder halten und sagen") }
        guard let i, i < l.count else { return More(title: "Kalender", acts: [turn, hint]) }; return More(title: l[i].name, acts: [turn, hint], text: "\(l[i].name): \(when(l[i]))") }
    override func heard(_ t: String) { let was = canton; pick(t); let q = t.lowercased(); if q.contains("feiertag") { school = false } else if q.contains("ferien") { school = true } else if was == canton { egg.command(t); return }; load() }
}

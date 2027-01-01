import UIKit

/// One price in a shop. `own`: entered or imported here, otherwise from FoodAlly or Open Prices.
struct RealPrice: Codable, Equatable { var code: String, name: String, unit: String, shop: String, chf: Double, day: String; var own = false }
/// Everyday goods, whose prices come from FoodAlly, plus real products from FoodAlly and Open Food Facts. `prices` are the made-up ones of the study's drawings, only for tests.
struct Product: Codable { let name: String, emoji: String, unit: String, cat: Int, code: String, base: Double
    var prices: [(String, Double)] {
        let sum = name.unicodeScalars.reduce(0) { $0 + Int($1.value) }, shops: [(String, Double)] = [("Lidl", 1.0), ("Denner", 1.07), ("Migros", 1.2), ("Coop", 1.27)]
        return shops.enumerated().map { i, x in let wobble = Double((sum * (i + 3)) % 9 - 4) / 60; let v: Double = base * x.1 * (1 + wobble); return (x.0, (v * 20).rounded() / 20) }
    }
}
@MainActor enum Food {
    static let cats = [("🥛", "Milchprodukte"), ("🍞", "Brot"), ("🥕", "Gemüse"), ("🍎", "Obst"), ("🥩", "Fleisch"), ("🧃", "Getränke"), ("🍫", "Süsses"), ("🧻", "Haushalt")]
    static let base: [Product] = """
        Butter|🧈|500 g|0|5.95
        Milch|🥛|1 l|0|1.5
        Käse|🧀|300 g|0|5.2
        Glace|🍦|900 ml|0|4.8
        Eier|🥚|10 Stück|0|4.6
        Rahm|🍶|2,5 dl|0|2.3
        Joghurt nature|🥣|500 g|0|1.4
        Bio-Butter|🧈|200 g|0|3.6
        Bratbutter|🧈|450 g|0|7.9
        Brot|🍞|500 g|1|2.4
        Gipfeli|🥐|4 Stück|1|2.6
        Teigwaren|🍝|500 g|1|1.6
        Reis|🍚|1 kg|1|2.5
        Mehl|🌾|1 kg|1|1.5
        Tomaten|🍅|500 g|2|2.6
        Rüebli|🥕|1 kg|2|2.2
        Kartoffeln|🥔|2 kg|2|3.6
        Zwiebeln|🧅|1 kg|2|2.0
        Salat|🥬|1 Stück|2|1.9
        Aubergine|🍆|1 Stück|2|1.7
        Avocado|🥑|1 Stück|2|1.3
        Bananen|🍌|1 kg|3|2.1
        Äpfel|🍎|1 kg|3|3.2
        Zitronen|🍋|500 g|3|1.8
        Poulet|🍗|500 g|4|8.9
        Hackfleisch|🥩|500 g|4|7.5
        Mineralwasser|💧|6 × 1,5 l|5|3.0
        Orangensaft|🧃|1 l|5|2.4
        Kaffee|☕|500 g|5|7.2
        Schokolade|🍫|100 g|6|1.9
        Guetsli|🍪|200 g|6|2.2
        WC-Papier|🧻|12 Rollen|7|6.9
        Abwaschmittel|🧴|750 ml|7|2.3
        """.split(separator: "\n").enumerated().map { i, line in let x = line.split(separator: "|").map(String.init)
            return Product(name: x[0], emoji: x[1], unit: x[2], cat: Int(x[3])!, code: i == 0 ? "7600000041792" : i == 6 ? "7600000041785" : String(format: "76000000%05d", (i * 7919 + 41307) % 100000), base: Double(x[4])!) }
    struct Row: Codable { var name: String, done = false, at = Date() }
    static var list: [Row] = Store.get("food", ["Milch", "Brot", "Eier", "Käse", "Tomaten"].map { Row(name: $0) }) { didSet { Store.set("food", list) } }
    /// When something was ticked off last. The three made-up entries of the first version are gone.
    static var past: [String: Date] = { let p: [String: Date] = Store.get("foodPast", [:]); guard !Egg.testing, !Store.get("foodPastReal", false) else { return p }; Store.set("foodPastReal", true); let real = p.filter { !["Butter", "Kaffee", "Bananen"].contains($0.key) }; Store.set("foodPast", real); return real }() { didSet { Store.set("foodPast", past) } }
    /// Real products that were chosen once.
    static var extra: [Product] = Vault.get("food-extra.json", []) { didSet { Vault.set("food-extra.json", extra) } }
    static var all: [Product] { base + extra }
    static let shops = ["Lidl", "Denner", "Migros", "Coop", "Aldi"]
    nonisolated static func day() -> String { String(ISO8601DateFormatter().string(from: Date()).prefix(10)) }
    private(set) static var real: [RealPrice] = Vault.get("prices.json", []) { didSet { catalog = products(real) } }
    private(set) static var catalog: [Product] = products(real)
    private static func products(_ l: [RealPrice]) -> [Product] {
        var seen = Set<String>(); return l.reversed().filter { $0.code.count >= 8 && seen.insert($0.code).inserted }.map { Product(name: $0.name, emoji: emoji($0.name), unit: $0.unit, cat: 7, code: $0.code, base: 0) }
    }
    static func emoji(_ n: String) -> String { let l = n.lowercased(); return base.first { l.contains($0.name.lowercased()) }?.emoji ?? [("choco", "🍫"), ("schoko", "🍫"), ("lait", "🥛"), ("milk", "🥛"), ("pain", "🍞"), ("yog", "🥣"), ("müesli", "🥣"), ("cola", "🥤"), ("mate", "🥤"), ("chips", "🥔"), ("pasta", "🍝"), ("bier", "🍺"), ("wein", "🍷")].first { l.contains($0.0) }?.1 ?? "🛍️" }
    static func keep(_ p: RealPrice) { real.removeAll { $0.own && $0.name == p.name && $0.shop == p.shop }; real.append(p); Vault.set("prices.json", real) }
    static func shop(_ n: String) -> String? { let l = n.lowercased(); return ["Lidl", "Denner", "Migros", "Coop", "Aldi", "Volg", "Spar", "Manor", "Globus", "Kiosk", "Landi", "Alnatura"].first { l.contains($0.lowercased()) } }
    /// Newest known price per shop: own ones first, then FoodAlly, then Open Prices with the same barcode, or the same everyday name in the same size.
    static func known(_ p: Product) -> [RealPrice] {
        let n = p.name.lowercased(), u = p.unit.lowercased().filter { !$0.isWhitespace }; var out: [String: RealPrice] = [:]
        for r in real { let same = !p.code.isEmpty && r.code == p.code || r.name.lowercased() == n && (r.unit.isEmpty || r.unit.lowercased().filter { !$0.isWhitespace } == u)
            if same, (out[r.shop].map { $0.own == r.own ? $0.day <= r.day : r.own }) ?? true { out[r.shop] = r } }
        for o in FoodAlly.quotes[p.name]?.offers ?? [] where out[o.shop]?.own != true { out[o.shop] = RealPrice(code: "", name: o.name, unit: o.size, shop: o.shop, chf: o.chf, day: o.day) }
        return out.values.sorted { $0.chf < $1.chf }
    }
    /// All Swiss prices volunteers have entered. The Zitro server would fetch them and pass on a short list; only that is charged to the link.
    static func refresh(_ egg: Egg) async throws -> Int {
        var got: [RealPrice] = [], page = 1, pages = 1
        while page <= min(pages, 30) {
            var r = URLRequest(url: URL(string: "https://prices.openfoodfacts.org/api/v1/prices?currency=CHF&size=100&order_by=date&page=\(page)")!, timeoutInterval: 30); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent")
            let (d, _) = try await URLSession.shared.data(for: r); guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any], let l = j["items"] as? [[String: Any]] else { throw EggError.empty }
            pages = Int(ceil(Double(j["total"] as? Int ?? 0) / 100)); page += 1
            got += l.compactMap { i in
                guard let v = i["price"] as? Double, v > 0, i["price_per"] as? String != "KILOGRAM", let q = i["product"] as? [String: Any], let n = q["product_name"] as? String, !n.isEmpty, let c = i["product_code"] as? String, let s = shop((i["location"] as? [String: Any])?["osm_name"] as? String ?? "") else { return nil }
                return RealPrice(code: c, name: n.trimmingCharacters(in: .whitespacesAndNewlines), unit: q["quantity"] as? String ?? "", shop: s, chf: v, day: i["date"] as? String ?? "") }
        }
        guard !got.isEmpty else { throw EggError.empty }; try await egg.net.server(up: 200, down: got.count * 60); real = got + real.filter(\.own); Vault.set("prices.json", real); Store.set("foodLoaded", Date()); return got.count
    }
    static func soon(_ egg: Egg) { FoodAlly.freshen(list.filter { !$0.done }.map(\.name), egg); if !Egg.testing, FoodAlly.key != nil { Task { try? await FoodAlly.loadPromos(egg) } }; guard !Egg.testing, egg.net.mode != .off, Store.get("foodLoaded", Date.distantPast).timeIntervalSinceNow < -7 * 86400 else { return }; Store.set("foodLoaded", Date().addingTimeInterval(-6.9 * 86400)); Task { _ = try? await refresh(egg); egg.dirty = true } }
    /// Products by name at Open Food Facts, sold in Switzerland or not.
    static func search(_ q: String, _ egg: Egg) async throws -> [Product] {
        let j = try await egg.net.json("https://search.openfoodfacts.org/search?q=\(q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")&langs=de&page_size=12&fields=code,product_name,quantity,brands", asText: 900)
        return (j["hits"] as? [[String: Any]] ?? []).compactMap { h in guard let c = h["code"] as? String, let n = h["product_name"] as? String, !n.isEmpty else { return nil }; return Product(name: n, emoji: emoji(n), unit: h["quantity"] as? String ?? "", cat: 7, code: c, base: 0) }
    }
    static func find(_ n: String) -> Product? { all.first { $0.name == n } }
    static func add(_ p: Product, _ egg: Egg) { if find(p.name) == nil { extra.append(p) }; add(p.name, egg) }
    static func add(_ n: String, _ egg: Egg) { if let i = list.firstIndex(where: { $0.name == n }) { list[i].done = false } else { list.append(Row(name: n)) }; egg.motor.buzz([0.05]); egg.note("\(n) ist drauf"); FoodAlly.freshen([n], egg) }
    static func match(_ t: String) -> [Product] {
        let w = Words.list(t).filter { $0.count > 2 }, own = all.filter { p in let n = p.name.lowercased(); return w.contains { n.contains($0) || $0.contains(n) || (n.count > 4 && $0.hasPrefix(n.dropLast())) } }.sorted { $0.name.count < $1.name.count }
        return own + catalog.filter { p in let n = Words.list(p.name); return !own.contains { $0.code == p.code } && !w.isEmpty && w.allSatisfy { x in n.contains { $0.hasPrefix(x) } } }.prefix(9)
    }
    /// What the open items cost in the shops that have a price for most of them. Only goods with a price in every compared shop count, so the sums are comparable.
    static func compare() -> (rows: [(String, Double)], items: Int, missing: Int, demo: Bool) {
        let open = list.filter { !$0.done }.map(\.name)
        if Egg.testing { let l = open.compactMap(find), n = l.first?.prices.map(\.0) ?? []; return (n.enumerated().map { i, s in (s, l.reduce(0) { $0 + $1.prices[i].1 }) }.sorted { $0.1 < $1.1 }, l.count, open.count - l.count, true) }
        return compare(open.map { n in find(n).map { Dictionary(known($0).map { ($0.shop, $0.chf) }, uniquingKeysWith: min) } ?? [:] })
    }
    static func compare(_ l: [[String: Double]]) -> (rows: [(String, Double)], items: Int, missing: Int, demo: Bool) {
        let priced = l.filter { !$0.isEmpty }; var s = Set(priced.flatMap(\.keys)); func common() -> [[String: Double]] { priced.filter { p in s.allSatisfy { p[$0] != nil } } }
        while s.count > 1, common().count * 10 < priced.count * 6, let worst = s.min(by: { a, b in let x = priced.filter { $0[a] != nil }.count, y = priced.filter { $0[b] != nil }.count; return x == y ? a < b : x < y }) { s.remove(worst) }
        let c = common(); return (s.map { k in (k, c.reduce(0) { $0 + ($1[k] ?? 0) }) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 < $1.1 }, c.count, l.count - c.count, false)
    }
}
func chf(_ v: Double) -> String { String(format: "%0.2f", v) }

final class FoodList: App {
    override var gist: String? { let l = Food.list.filter { !$0.done }.map(\.name); return l.isEmpty ? "Es ist nichts mehr einzukaufen." : (l.count == 1 ? "Eine Sache: " : "\(l.count) Sachen: ") + l.prefix(8).joined(separator: ", ") + (l.count > 8 ? " und mehr." : ".") }
    var page = 0
    override func open() { Food.soon(egg) }
    override var wantsDouble: Bool { true }
    private var pages: Int { Food.list.count / 7 + 1 }
    override func draw(_ s: Canvas) {
        let l = Array(Food.list.enumerated().dropFirst(page * 7).prefix(7)); page = min(page, pages - 1)
        for i in 0..<7 { let p = i == 0 ? CGPoint(x: 233, y: 233) : at(153, CGFloat(i - 1) * 60)
            if i < l.count { let (k, r) = l[i], e = Food.find(r.name)?.emoji ?? "🛍️"; s.dot(p, 73, r.done ? rgb(30, 34, 38) : C.food); s.emo(p.x, p.y - 14, e, 62, dim: r.done); s.text(p.x, p.y + 48, r.name, 24, r.done ? C.sub : C.white, 600, fit: 112); s.hit(p.x, p.y, 72, id: k) { [self] in Food.list[k].done.toggle(); if Food.list[k].done { Food.past[r.name] = Date() }; egg.motor.buzz([0.05]) } }
            else if i == l.count { s.dot(p, 73, C.dark); s.text(p.x, p.y + 24, "+", 70, C.white, 500); s.hit(p.x, p.y, 72) { [egg] in egg.open(FoodAdd(egg)) } } } }
    override func double(_ p: CGPoint) -> Bool { let l = Food.list.dropFirst(page * 7).prefix(7); for (i, r) in l.enumerated() { let q = i == 0 ? CGPoint(x: 233, y: 233) : at(153, CGFloat(i - 1) * 60); if hypot(p.x - q.x, p.y - q.y) < 73, let f = Food.find(r.name) { egg.open(FoodPrice(egg, f)); return true } }; return false }
    override func more(_ i: Int?) -> More {
        guard let i, i < Food.list.count else { return More(title: "Einkauf", acts: [Act("🛒", "Wo kaufen") { [egg] in egg.open(FoodBasket(egg)) }, Act("🏷️", "Aktionen") { [egg] in egg.open(FoodPromos(egg)) }], text: "Einkaufsliste: " + Food.list.filter { !$0.done }.map(\.name).joined(separator: ", ")) }; let n = Food.list[i].name
        return More(title: n, acts: [Act("💰", "Preise") { [egg] in if let f = Food.find(n) { egg.open(FoodPrice(egg, f)) } else { egg.note("Kein Produkt dazu") } }, Act("🏷️", "Aktionen") { [egg] in egg.open(FoodPromos(egg, n)) }, Act("🗑️", "Entfernen") { [self] in Food.list.remove(at: i); page = 0 }], text: n) }
    override func next() { if page + 1 < pages, Food.list.count > 7 { page += 1 } else { page = 0; egg.open(FoodBasket(egg)) } }
    override func swipe(_ dx: Int, _ dy: Int) { page = max(0, min(pages - 1, page - dx - dy)) }
    override func press() { if Food.list.contains(where: \.done) { Food.list.removeAll(where: \.done); page = 0; egg.note("Eingekauftes entfernt") } else { egg.open(FoodAdd(egg)) } }
    override func heard(_ t: String) { let m = Food.match(t), n = Words.list(t).filter { $0.count > 2 }
        if m.isEmpty { let x = n.last ?? ""; guard !x.isEmpty else { return }; Food.add(x.prefix(1).uppercased() + x.dropFirst(), egg) } else if m.count == 1 || t.lowercased().contains(" und ") || t.contains(",") { for p in m where Words.list(t).contains(where: { $0 == p.name.lowercased() }) || m.count == 1 { Food.add(p.name, egg) } } else { egg.open(FoodPick(egg, t, m)) } }
}
final class FoodAdd: App {
    override func draw(_ s: Canvas) {
        let l: [(String, String, (Egg) -> App)] = [("💡", "Fällig", { FoodUsual($0) }), ("🗂️", "Gruppen", { FoodCats($0) }), ("🔤", "Tippen", { FoodLetters($0) }), ("🔢", "Strichcode", { FoodDigits($0) })] + (Egg.testing ? [] : [("🏷️", "Aktionen", { FoodPromos($0) })]), w = 360 / CGFloat(l.count)
        for (i, x) in l.enumerated() { let a = CGFloat(i) * w; s.sector(88, 232, a - w / 2, a + w / 2, C.dark) { [egg] in egg.open(x.2(egg)) }; let p = at(162, a); s.emo(p.x, p.y - 16, x.0, 52); s.text(p.x, p.y + 38, x.1, 26, C.white, 500, fit: l.count > 4 ? 112 : 130) }
        s.text(233, 226, "Halten", 30, C.foodText); s.text(233, 262, "und sagen", 26, C.sub, 400) }
    override func heard(_ t: String) { let m = Food.match(t); m.isEmpty ? FoodPick.online(egg, t) : egg.open(FoodPick(egg, t, m)) }
}
final class FoodPick: App {
    let q: String, m: [Product]; var i = 0; init(_ e: Egg, _ q: String, _ m: [Product]) { self.q = q; self.m = m; super.init(e) }
    override func draw(_ s: Canvas) { s.text(233, 92, "«\(q)»", 32, C.sub, 400, fit: 270); let o = i / 3 * 3
        for (k, p) in m.dropFirst(o).prefix(3).enumerated() { let y = 172 + CGFloat(k) * 80; if o + k == i { s.rect(46, y - 36, 420, y + 36, C.food, 36) }; s.text(78, y + 12, p.name, 35, C.white, o + k == i ? 600 : 500, .left, fit: 210); s.text(390, y + 11, p.unit, 28, o + k == i ? C.white : C.sub, 400, .right); s.hit(CGRect(x: 46, y: y - 38, width: 374, height: 76)) { [self] in i = o + k; press() } }; s.tabs() }
    override func next() { i = (i + 1) % m.count }
    override func press() { Food.add(m[i], egg); egg.back(to: FoodList.self) }
    override func heard(_ t: String) { let n = Food.match(t); if n.isEmpty { Self.online(egg, t) } else { egg.leave(); egg.open(FoodPick(egg, t, n)) } }
    static func online(_ egg: Egg, _ t: String) { egg.note("sucht …"); let from = egg.top; from.run { var l = (try? await FoodAlly.search(t, egg)) ?? []; if l.isEmpty { l = try await Food.search(t, egg) }; guard !l.isEmpty else { throw EggError.empty }; if egg.top === from { egg.open(FoodPick(egg, t, l)) } } }
}
final class FoodUsual: App {
    var i = 0; private var due: [(String, Date)] { Food.past.filter { p in !Food.list.contains { $0.name == p.key } }.sorted { $0.value < $1.value }.map { ($0.key, $0.value) } }
    override func draw(_ s: Canvas) { let d = due; guard i < d.count, let p = Food.find(d[i].0) else { s.text(233, 240, "Nichts mehr fällig", 34); s.tabs(next: false); return }
        s.text(233, 92, "Wieder fällig?", 28, C.sub, 400); s.emo(233, 162, p.emoji, 88); s.text(233, 262, p.name, 58, fit: 380); s.text(233, 302, "zuletzt vor \(max(1, Int(-d[i].1.timeIntervalSinceNow / 86400))) Tagen", 26, C.sub, 400)
        s.pill(157, 352, 130, 60, "Nein", C.dark) { [self] in i += 1 }; s.pill(309, 352, 130, 60, "Ja", C.food) { [self] in press() }; s.tabs() }
    override func press() { let d = due; if i < d.count { Food.add(d[i].0, egg) } }
    override func next() { i = i + 1 < due.count ? i + 1 : 0 }
}
final class FoodCats: App {
    var cat = -1, on = 0, page = 0
    override func draw(_ s: Canvas) {
        let items = cat < 0 ? Food.cats : Food.all.filter { $0.cat == cat }.dropFirst(page * 8).prefix(8).map { ($0.emoji, $0.name) }, w = 360 / CGFloat(max(1, items.count))
        for (i, x) in items.enumerated() { let a = CGFloat(i) * w; s.sector(128, 231, a - w / 2, a + w / 2, i == on ? C.food : C.dark) { [self] in if on == i { enter(i, items.map { $0.1 }) } else { on = i; egg.motor.buzz([0.03]) } }; let p = at(182, a); s.emo(p.x, p.y, x.0, 58) }
        on = min(on, items.count - 1); s.text(233, 230, items[on].1, 34, fit: 230); s.text(233, 266, cat < 0 ? "nochmals tippen" : Food.find(items[on].1)?.unit ?? "", 24, C.sub, 400); s.hit(233, 233, 120) { [self] in enter(on, items.map { $0.1 }) } }
    private func enter(_ i: Int, _ n: [String]) { if cat < 0 { cat = i; on = 0; page = 0 } else { Food.add(n[i], egg) } }
    override func back() -> Bool { if cat >= 0 { on = cat; cat = -1; return true }; return false }
    override func next() { if cat >= 0 { page = (page + 1) * 8 < Food.all.filter { $0.cat == cat }.count ? page + 1 : 0; on = 0 } }
    override func press() { enter(on, cat < 0 ? Food.cats.map { $0.1 } : Food.all.filter { $0.cat == cat }.dropFirst(page * 8).prefix(8).map(\.name)) }
}
final class FoodLetters: App {
    static let keys = ["ABC", "DEF", "GHI", "JKL", "MNO", "PQRS", "TUV", "WXYZ"]
    var typed: [Int] = []
    override var gist: String? { typed.isEmpty ? "Tippe die ersten Buchstaben." : Self.hits(typed).first.map { "\($0.name). Einmal drücken legt es auf die Liste." } ?? "Kein Treffer." }
    static func hits(_ t: [Int]) -> [Product] { guard !t.isEmpty else { return [] }; let plain = { (n: String) in n.uppercased().replacingOccurrences(of: "Ä", with: "A").replacingOccurrences(of: "Ö", with: "O").replacingOccurrences(of: "Ü", with: "U").replacingOccurrences(of: "-", with: "") }
        return Food.all.filter { p in let n = Array(plain(p.name)); return n.count >= t.count && zip(n, t).allSatisfy { keys[$1].contains($0) } } }
    override func draw(_ s: Canvas) {
        for (i, k) in Self.keys.enumerated() { let a = CGFloat(i) * 45; s.sector(150, 231, a - 22.5, a + 22.5, typed.contains(i) ? C.food : C.dark) { [self] in typed.append(i); if Self.hits(typed).isEmpty { typed.removeLast(); egg.motor.buzz([0.04, 0.04]) } }; let p = at(192, a); s.text(p.x, p.y + 11, k, k.count < 4 ? 32 : 27) }
        let h = Self.hits(typed); s.text(233, 160, typed.isEmpty ? "Erste Buchstaben" : "\(typed.count) Tipp\(typed.count == 1 ? "" : "s")", 22, C.sub, 400)
        for (i, p) in h.prefix(3).enumerated() { let y = [220.0, 268.0, 306.0][i]; s.text(233, y, p.name, i == 0 ? 46 : 27, i == 0 ? C.white : C.sub, i == 0 ? 600 : 400, fit: 260); s.hit(CGRect(x: 110, y: y - (i == 0 ? 42 : 26), width: 246, height: i == 0 ? 56 : 36)) { [egg] in Food.add(p.name, egg); egg.back(to: FoodList.self) } } }
    override func back() -> Bool { if typed.isEmpty { return false }; typed.removeLast(); return true }
    override func press() { if let p = Self.hits(typed).first { Food.add(p.name, egg); egg.back(to: FoodList.self) } }
}
final class FoodDigits: App {
    var d = ""
    override var gist: String? { d.isEmpty ? "Tippe die letzten fünf Ziffern des Strichcodes." : Self.hits(d).first.map { "\($0.name). Einmal drücken legt es auf die Liste." } ?? "Kein Treffer." }
    static func hits(_ d: String) -> [Product] { d.isEmpty ? [] : (Food.all + Food.catalog.filter { c in !Food.extra.contains { $0.code == c.code } }).filter { $0.code.suffix(5).hasPrefix(d) } }
    override func draw(_ s: Canvas) {
        for (i, k) in ["⌫", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "OK"].enumerated() { let a = CGFloat(i) * 30, num = k.first!.isNumber; s.sector(152, 231, a - 15, a + 15, k == "OK" ? C.food : num ? C.dark : C.key) { [self] in if k == "OK" { press() } else if k == "⌫" { _ = d.popLast() } else if d.count < 5 { d += k } }; let p = at(191, a); if k == "⌫" { s.text(p.x, p.y + 11, k, 32, font: .systemFont(ofSize: 32)) } else { s.text(p.x, p.y + (num ? 15 : 11), k, num ? 42 : 32) } }
        let h = Self.hits(d); s.text(233, 150, "Barcode endet mit", 20, C.sub, 400); s.text(233, 206, (0..<5).map { $0 < d.count ? String(Array(d)[$0]) : "_" }.joined(separator: " "), 46, C.foodText)
        if d.isEmpty { s.text(233, 262, "letzte 5 Ziffern", 26, C.sub, 400); s.text(233, 296, "\(Food.catalog.count) echte Produkte", 22, C.sub, 400) } else if h.isEmpty { s.text(233, 262, "kein Treffer", 28, C.red, 500) }
        else { s.text(233, 256, "\(h[0].name) \(h[0].unit)", 31, fit: 260); if h.count > 1 { s.text(233, 294, h[1].name, 26, C.sub, 400, fit: 230) }; if h.count > 2 { s.text(233, 330, "+ \(h.count - 2) weitere", 22, C.sub, 400) } } }
    override func press() { if let p = Self.hits(d).first { Food.add(p, egg); egg.back(to: FoodList.self) } }
    override func heard(_ t: String) { let n = t.filter(\.isNumber); if n.isEmpty { egg.command(t) } else { d = String(n.suffix(5)) } }
}
final class FoodPrice: App {
    let p: Product; init(_ e: Egg, _ p: Product) { self.p = p; super.init(e) }
    override func draw(_ s: Canvas) {
        let k = Food.known(p), demo = k.isEmpty && Egg.testing && p.base > 0, l = demo ? p.prices.map { RealPrice(code: "", name: "", unit: "", shop: $0.0, chf: $0.1, day: "") }.sorted { $0.chf < $1.chf } : Array(k.prefix(5)), step: CGFloat = l.count > 4 ? 47 : 56, u = FoodAlly.quotes[p.name]?.unit ?? "", size = p.unit.isEmpty ? u : p.unit
        s.emo(233, 74, p.emoji, 52); s.text(233, 132, size.isEmpty ? p.name : "\(p.name), \(size)", 28, C.white, 500, fit: 300)
        if l.isEmpty { s.para(busy ? "Preise laden …" : "Noch kein Preis bekannt. Halten und sagen: «Migros 4.20»", 28, C.sub, y: 210) }
        for (i, x) in l.enumerated() { let v = max(210, min(330, 250 * CGFloat(x.chf / max(0.01, l[0].chf)))), y = 158 + CGFloat(i) * step; s.rect(64, y, 64 + v, y + step - 9, i == 0 ? C.food : C.dark, 12); s.text(82, y + step * 0.59, x.shop, step > 50 ? 30 : 27, C.white, 500, .left); s.text(64 + v - 14, y + step * 0.59, chf(x.chf), step > 50 ? 32 : 28, C.white, 600, .right) }
        if !l.isEmpty { let own = k.contains(where: \.own), fa = FoodAlly.quotes[p.name]?.offers.isEmpty == false; s.text(233, 412, demo ? "Demo-Preise" : (fa ? "FoodAlly" : own ? "eigene Preise" : "Open Prices") + (own && fa ? " und eigene" : "") + ", \(FoodPromos.day(k.map(\.day).max() ?? "").replacingOccurrences(of: "bis ", with: ""))", 20, demo ? C.acc : C.sub, 500, fit: 230) }; s.tabs(next: false) }
    private var busy = false
    override var fps: Double { busy ? 8 : 4 }
    override func open() { guard !Egg.testing, (FoodAlly.quotes[p.name]?.at ?? .distantPast).timeIntervalSinceNow < -86400 else { return }; busy = true; run { [self] in defer { busy = false }; try await FoodAlly.load(p.name, egg) } }
    override func more(_ i: Int?) -> More { More(title: p.name, acts: [Act("➕", "Auf die Liste") { [self] in Food.add(p, egg) }, Act("🏷️", "Aktionen") { [self] in egg.open(FoodPromos(egg, p.name)) }], text: "\(p.name): " + Food.known(p).prefix(5).map { "\($0.shop) \(chf($0.chf))" }.joined(separator: ", ")) }
    /// "Migros 4 Franken 20": keeps a price seen in the shop.
    override func heard(_ t: String) {
        guard let n = Food.shop(t), let v = Self.amount(t) else { egg.note("Sag Laden und Preis"); return }
        Food.keep(RealPrice(code: p.code, name: p.name, unit: p.unit, shop: n, chf: v, day: Food.day(), own: true)); egg.motor.buzz([0.05]); egg.note("\(n) \(chf(v)) gemerkt") }
    static func amount(_ t: String) -> Double? {
        let l = t.lowercased(); if let m = l.firstMatch(of: /(\d+)\s*(?:franken|fr\.?|chf|[.,:])\s*(\d{1,2})?/), let a = Double(m.1) { let c = m.2.map(String.init) ?? "0"; return a + (Double(c) ?? 0) / (c.count == 1 ? 10 : 100) }
        let n = Words.list(l).compactMap(Words.number); return n.isEmpty ? nil : n[0] + (n.count > 1 ? n[1] / 100 : 0) }
}
final class FoodBasket: App {
    override func open() { Food.soon(egg) }
    override func draw(_ s: Canvas) { let t = Food.compare(), c = Food.list.filter { !$0.done }.count, n = FoodAlly.left; s.text(233, 92, c == 1 ? "1 Sache" : "\(c) Sachen", 28, C.sub, 400)
        guard let a = t.rows.first, let z = t.rows.last, t.items > 0 else { if c == 0 { s.text(233, 240, "Liste ist leer", 38) } else { s.para(n > 0 ? "Preise laden, noch \(n) …" : "Für diese Sachen gibt es keine vergleichbaren Preise.", 32, C.white, y: 215) }; s.tabs(next: !Egg.testing); return }
        s.text(233, 178, a.0, 74, C.foodText); s.text(233, 238, "CHF \(chf(a.1))", 48)
        if t.rows.count > 1 { let more = t.rows.dropFirst().prefix(2) + (t.rows.count > 3 ? [z] : []), show = t.demo ? [t.rows[1], z] : Array(more); s.text(233, 296, show.map { "\($0.0) \(chf($0.1))" }.joined(separator: "   "), 25, C.sub, 400, fit: 400); s.rect(112, 318, 354, 368, C.food, 25); s.text(233, 352, z.1 - a.1 < 0.05 ? "überall gleich" : "\(chf(z.1 - a.1)) gespart", 28) } else { s.text(233, 300, "nur hier Preise bekannt", 25, C.sub, 400) }
        s.text(233, 402, t.demo ? "Demo-Preise" : n > 0 ? "lädt noch \(n)" : t.missing > 0 ? "\(t.items) von \(c) verglichen" : "Preise: FoodAlly", 20, C.acc, 500, fit: 240); s.tabs(next: !Egg.testing) }
    override func next() { egg.open(FoodPromos(egg)) }
    override func press() { let t = Food.compare(); if let a = t.rows.first { egg.sound.say("\(a.0), \(chf(a.1).replacingOccurrences(of: ".", with: " Franken "))") } }
}
extension Egg { func back(to t: App.Type) { while stack.count > 1, type(of: top) != t { leave() } } }

// ---------------------------------------------------------------- Banky.cool, public demo household
@MainActor enum Bank {
    static let cats: [(String, String, Double, UIColor, [String])] = [("Gesundheit", "💊", 1989.79, rgb(76, 200, 90), ["gesundheit", "arzt", "krankenkasse", "apotheke"]), ("Wohnen", "🏠", 1815.16, rgb(214, 110, 70), ["wohnen", "miete", "wohnung"]), ("Steuern", "🏛️", 1537.69, rgb(80, 120, 200), ["steuer"]), ("Einkaufen", "🛒", 1145.44, rgb(200, 80, 200), ["einkauf", "lebensmittel", "essen"]), ("Verkehr", "🚋", 1028.94, rgb(70, 200, 190), ["verkehr", "zug", "auto", "sbb"]), ("Reisen", "✈️", 1026.57, rgb(80, 160, 220), ["reise", "ferien", "flug"]), ("Restaurant", "🍴", 706.81, rgb(220, 90, 150), ["restaurant", "auswärts"]), ("Übriges", "", 1954.69, rgb(110, 114, 124), ["übrig", "rest"])]
    /// Real bookings, imported from a statement. Kept encrypted on this phone, never sent anywhere.
    static var tx: [Tx] = Vault.get("bank.json", []) { didSet { Vault.set("bank.json", tx); back = 0 } }
    static var back = 0
    static let demoSubs = [("Handy", "97.99"), ("Fitness", "95.00"), ("Netflix", "19.90"), ("Spotify", "12.90")]
    /// Banky's own keyword table, reduced to the eight fields; the longest word wins.
    static let words: [(String, Int)] = [
        "APOTHEKE ZAHNARZT SPITAL CSS HELSANA SWICA SANITAS VISANA CONCORDIA ASSURA AXA MOBILIAR ALLIANZ HELVETIA FITNESS KRANKENKASSE ARZT|0",
        "MIETE MIETZINS HAUSVERWALTUNG NEBENKOSTEN HYPOTHEK IMMOBILIEN SWISSCOM SUNRISE SALT_ WINGO YALLO EWZ SERAFE ENERGIE|1", "STEUERAMT STEUERVERWALTUNG STEUERN STRASSENVERKEHRSAMT|2",
        "MIGROS COOP DENNER ALDI LIDL VOLG SPAR_ GALAXUS DIGITEC ZALANDO AMAZON IKEA INTERDISCOUNT MANOR GLOBUS DECATHLON JUMBO HORNBACH BRACK MICROSPOT TEMU ALIEXPRESS|3",
        "SBB VBZ ZVV POSTAUTO UBER TAXI MOBILITY PUBLIBIKE PARKING TANKSTELLE SHELL AVIA SOCAR GARAGE|4", "SWISS_INTERNATIONAL EASYJET LUFTHANSA RYANAIR BOOKING.COM AIRBNB HOTEL HOSTEL|5",
        "RESTAURANT CAFE KEBAB PIZZERIA MCDONALD BURGER_KING STARBUCKS TAKEAWAY EAT.CH UBER_EATS JUST_EAT|6", "NETFLIX SPOTIFY DISNEY KINO CINEMA MUSEUM STEAM PLAYSTATION NINTENDO YOUTUBE BANCOMAT BARGELDBEZUG GELDAUTOMAT KONTOFUEHRUNG BANKPAKET GEBUEHR|7"]
        .flatMap { l -> [(String, Int)] in let p = l.split(separator: "|"); return p[0].split(separator: " ").map { ($0.replacingOccurrences(of: "_", with: " "), Int(p[1])!) } }.sorted { $0.0.count > $1.0.count }
    static func fold(_ s: String) -> String { var u = s.uppercased(); for (a, b) in [("Ä", "AE"), ("Ö", "OE"), ("Ü", "UE")] { u = u.replacingOccurrences(of: a, with: b) }; return u + " " }
    static func cat(_ t: Tx) -> Int? { let h = fold(t.text + " " + t.party); return words.first { h.contains($0.0) }?.1 }
    static func moved(_ t: Tx) -> Bool { let h = fold(t.text); return h.contains("UEBERTRAG") || h.contains("KONTOUEBERTRAG") }
    static var months: [String] { Array(Set(tx.map { String($0.day.prefix(7)) })).sorted(by: >) }
    struct Month { var name = "Juli", sums = Bank.cats.map(\.2), counts = [0, 0, 0, 4, 0, 0, 0, 0], left = 842.27, demo = true }
    static func month() -> Month {
        guard !tx.isEmpty else { return Month() }; let k = months[min(back, months.count - 1)]; if let c = cache, c.0 == k, c.1 == tx.count { return c.2 }
        var m = Month(name: "", sums: [Double](repeating: 0, count: 8), counts: [Int](repeating: 0, count: 8), left: 0, demo: false)
        for t in tx where t.day.hasPrefix(k) && !moved(t) { m.left += Double(t.cts) / 100; let c = cat(t); if t.cts < 0 || c != nil { m.sums[c ?? 7] -= Double(t.cts) / 100; m.counts[c ?? 7] += 1 } }
        m.sums = m.sums.map { max(0, $0) }; let p = k.split(separator: "-"), n = ["Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober", "November", "Dezember"][(Int(p[1]) ?? 1) - 1]
        m.name = Int(p[0]) == Calendar.current.component(.year, from: Date()) ? n : "\(n) \(p[0])"; cache = (k, tx.count, m); return m
    }
    private static var cache: (String, Int, Month)?
    /// Same payee, about the same amount, in at least three months in a row.
    static func subs() -> [(String, Double)] {
        let g = Dictionary(grouping: tx.filter { $0.cts < 0 && !moved($0) && ![1, 2, 0].contains(cat($0) ?? 7) }) { t in String(fold(t.party.isEmpty ? t.text : t.party).filter(\.isLetter).prefix(14)) }, newest = months.first ?? ""
        return g.compactMap { k, l in
            let m = Dictionary(grouping: l) { String($0.day.prefix(7)) }; guard k.count > 2, m.count >= 3, m.values.allSatisfy({ $0.count == 1 }), let last = l.max(by: { $0.day < $1.day }), months.prefix(2).contains(String(last.day.prefix(7))) || last.day.hasPrefix(newest) else { return nil }
            let a = l.map { abs($0.cts) }.sorted(), mid = a[a.count / 2]; guard a.allSatisfy({ abs($0 - mid) * 10 <= mid }) else { return nil }
            let n = last.party.isEmpty ? last.text : last.party; return (n.split(separator: " ").prefix(2).joined(separator: " ").capitalized, Double(-last.cts) / 100)
        }.sorted { $0.1 > $1.1 }
    }
    static func big(_ v: Double, _ dec: Int = 0) -> String { let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = "'"; f.decimalSeparator = "."; f.minimumFractionDigits = dec; f.maximumFractionDigits = dec; f.roundingMode = .down; return f.string(from: v as NSNumber)! }
}
final class BankMonth: App {
    override var rush: Bool { true }                 // quick steps through the fields, and no amounts out loud by accident
    var sel = -1
    override func draw(_ s: Canvas) { let m = Bank.month(), sum = max(0.01, m.sums.reduce(0, +)); var a: CGFloat = 0
        for (i, c) in Bank.cats.enumerated() where m.sums[i] > 0 { let w = CGFloat(m.sums[i] / sum) * 360; if w > 2 { s.sector(i == sel ? 152 : 164, 230, a, a + w, c.3, gap: 4) { [self] in sel = sel == i ? -1 : i; egg.motor.buzz([0.03]) } }; if !c.1.isEmpty, w > 14 { let p = at(197, a + w / 2); s.emo(p.x, p.y, c.1, 34) }; a += w }
        if let o = UIImage(named: "owl") { let h: CGFloat = 70, w = o.size.width / o.size.height * h; s.image(o, CGRect(x: 233 - w / 2, y: 103, width: w, height: h)) }
        if sel < 0 { s.text(233, 204, m.name, 26, C.sub, 400); s.text(233, 260, (m.left < 0 ? "−" : "+") + Bank.big(abs(m.left), 2), 60, m.left < 0 ? C.red : C.bank, 600, fit: 280); s.text(233, 298, m.left < 0 ? "zu viel ausgegeben" : "bleiben übrig", 26, C.sub, 400) } else { let c = Bank.cats[sel]; s.text(233, 204, c.0, 28, C.sub, 400); s.text(233, 260, Bank.big(m.sums[sel]), 60, fit: 280); s.text(233, 298, "Franken", 26, C.sub, 400) }; if m.demo { s.text(233, 334, "Demo", 20, C.acc, 500) } }
    override func next() { egg.open(BankSubs(egg)) }
    override func more(_ i: Int?) -> More { More(title: "Banky", acts: [Act("🔁", "Abos") { [egg] in egg.open(BankSubs(egg)) }, Act("⏮️", "Monat davor") { [self] in swipe(1, 0) }], secret: true) }
    override func press() { sel = (sel + 2) % (Bank.cats.count + 1) - 1 }
    /// To the right: the month before.
    override func swipe(_ dx: Int, _ dy: Int) { let n = Bank.months.count; guard n > 0 else { return }; Bank.back = max(0, min(n - 1, Bank.back + dx + dy)); sel = -1; egg.motor.buzz([0.03]) }
    override func heard(_ t: String) { let l = t.lowercased(); if l.contains("abo") { egg.open(BankSubs(egg)) } else if let i = Bank.cats.firstIndex(where: { $0.4.contains { l.contains($0) } }) { egg.open(BankAsk(egg, i)) } else { egg.note("Dazu habe ich keine Zahl") } }
}
final class BankAsk: App {
    let i: Int; init(_ e: Egg, _ i: Int) { self.i = i; super.init(e) }
    override func more(_ i: Int?) -> More { More(title: "Banky", secret: true) }
    override var gist: String? { let m = Bank.month(); return "\(Int(m.sums[i])) Franken im \(m.name)." }
    override func open() { egg.sound.say(gist!) }
    override func draw(_ s: Canvas) { let c = Bank.cats[i], m = Bank.month(); s.text(233, 96, "\(c.0) im \(m.name)?", 28, C.sub, 400, fit: 270); if !c.1.isEmpty { s.emo(233, 144, c.1, 44) }; s.text(233, 262, Bank.big(m.sums[i]), 100, fit: 400); s.text(233, 300, "Franken", 28, C.sub, 400); let n = m.counts[i]; if n > 0 { s.text(233, 350, n == 1 ? "1 Buchung" : "\(n) Buchungen", 28, C.bank, 500) }; if m.demo { s.text(233, 388, "Demo", 20, C.acc, 500) }; s.tabs(next: false) }
    override func heard(_ t: String) { egg.leave(); egg.top.heard(t) }
}
final class BankSubs: App {
    override func more(_ i: Int?) -> More { More(title: "Abos", secret: true) }
    override var gist: String? { let n = Bank.tx.isEmpty ? 13 : l.count; return n == 1 ? "Ein Abo." : "\(n) Abos." }
    private lazy var l: [(String, String)] = Bank.tx.isEmpty ? Bank.demoSubs : Bank.subs().map { ($0.0, Bank.big($0.1, 2)) }
    var page = 0
    override func draw(_ s: Canvas) { let demo = Bank.tx.isEmpty, n = demo ? 13 : l.count; s.text(233, 78, n == 1 ? "1 Abo" : "\(n) Abos", 28, C.sub, 400); if l.isEmpty { s.para("Dafür braucht es Buchungen aus mindestens drei Monaten.", 30, C.sub, y: 200) }
        for (i, x) in l.dropFirst(page * 4).prefix(4).enumerated() { let y = 162 + CGFloat(i) * 58; s.text(74, y, x.0, 34, C.white, 500, .left, fit: 200); s.text(396, y, x.1, 34, rgb(255, 120, 110), 600, .right); if i < 3 { s.rect(74, y + 17, 396, y + 18.5, C.dark) } }; if !l.isEmpty { s.text(233, 384, demo ? "pro Monat, die 4 grössten" : "pro Monat", 22, C.sub, 400) }; if demo { s.text(233, 412, "Demo", 20, C.acc, 500) }; s.tabs(next: l.count > 4, a: false) }
    override func next() { page = (page + 1) * 4 < l.count ? page + 1 : 0 }
}

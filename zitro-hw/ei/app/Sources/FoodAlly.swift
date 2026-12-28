import Foundation

/// One price at FoodAlly. `chf` is for the amount on the shopping list, `pack` for the package as it stands in the shop.
struct Offer: Codable, Equatable { var shop: String, name: String, size: String, pack: Double, chf: Double, day: String }
struct Quote: Codable { var at: Date, unit: String, offers: [Offer] }
struct Promo: Codable, Equatable { var shop: String, name: String, size: String, chf: Double, was: Double?, pct: Double?, to: String, cat: String }

/// Prices and special offers from foodally.ch. Prices need no key (100 questions a day and address), offers need the free one.
@MainActor enum FoodAlly {
    static let shops = ["Migros", "Coop", "Lidl", "Aldi", "Denner"]
    struct Rule { let q: String, cat: String, yes: String, no: String, unit: String, amount: Double }
    /// good # question # category # name must match # name must not match # unit of the comparison # amount on the list. Tuned on real answers of 27 December 2026.
    static let rules: [String: Rule] = #"""
        Butter#Butter#Milchprodukte#^(die |valflora |prima schweizer |m-classic |emmi |floralp )*(vorzugs|koch)?butter( butter| mödeli)?$##kg#0.5
        Milch#Milch#Milchprodukte#(voll|dream|past|uht)?milch#bio|laktos|butter|kokos|soja|hafer|mandel|reis|schoko|erdbeer|banane|vanille|kondens|pulver|protein|mix|kaffee|creme|crème|rahm|jogh?urt|kefir|zieg|schaf|baby|kinder|high|shake|sauer|dessert|schnitte|frapp|caff|macchiato|free from|demeter|natürli|kakao|ovo|glace|käse|mager|quark#l#1
        Käse#Käse#Käse#halbhart|hartkäse|tilsiter|emmentaler|appenzeller|gruy|greyerzer|rahmkäse|bergkäse|schweizer käse#frisch|schmelz|light|reib|extra|italien|cucina|protein|weich#kg#0.3
        Glace#Glace##glace|eiscr|eisschale|glacé#mix|wasser|sandwich|cake|shamp|cornet|stiel|mini|rakete|v-love|bio#l#0.9
        Eier#Eier##eier\b#back|brüh|schoko|oster|wachtel|gekocht|picknick|gefärbt|bio|nudel|koch|likör|salat|xxl#Stk#10
        Rahm#Rahm#Milchprodukte#(voll|halb)rahm#sauer|saure|kaffee|quark|laktos|free from|glace|milch\b|saucen|doppel|pudding|bio#l#0.25
        Joghurt nature#Joghurt nature#Milchprodukte#(jogh?urt.*natu|natu.*jogh?urt)#nestl|alpro|alternativ|kefir|griech|bifidus|soja|protein|laktos|drink#kg#0.5
        Bio-Butter#Butter#Milchprodukte#^bio[- ](vorzugs|koch)?butter$##kg#0.2
        Bratbutter#Bratbutter##bratbutter|butterschmalz|bratcr##kg#0.45
        Brot#Brot#Brot & Gebäck#(ruch|halbweiss|weiss|bauern|haus|vollkorn)brot#mischung|knäcke|stick|chips|brösel|backm|glutenfrei|low|protein|toast|mehl|cracker|bio#kg#0.5
        Gipfeli#Gipfel##gipfel|croissant#schink|schoko|schogg|nuss|mandel|laugen|teig|gefüllt|apri|vanille|himbeer|pista|silser|käse|bio|cream|cailler|choc|zimt|nutella|bauli|cr[eè]me|mini|korn|dolc|dal colle|breakfast#kg#0.2
        Teigwaren#Teigwaren#Teigwaren & Reis#spiral|hörnli|spaghetti|penne|fusilli|teigwaren|nudeln|pasta\b#mehl|reis|chines|thai|asia|gluten|vegan|dinkel|bio|teig$|hülsen|linsen|instant|fertig|glas|schupf|mie|udon|ramen|gusto|hipp|gefüllt|ricotta|tradiz|christmas|gemüse|broccoli|raclette|premium|gourmet#kg#0.5
        Reis#Reis#Teigwaren & Reis#reis#waffel|nudel|cuisine|express|mehl|papier|milch|essig|bio|natur|salat|fertig|drink|puff#kg#1
        Mehl#Mehl##(weiss|ruch|halbweiss)mehl#dinkel|bio|teig|brot|glutenfrei#kg#1
        Tomaten#Tomaten#Gemüse#tomaten#passier|gehackt|geschält|getrock|stück|sauce|püree|purée|mark|ketchup|pelati|konserv|bio|cherry|datterini|oliven|öl|peretti|grill|dose|polpa|cucina|salat|coulis|gewürz#kg#0.5
        Rüebli#Karotten#Gemüse#karotten|rüebli#erbsen|geraffelt|snack|mini|bio|gemüse|salat|saft|baby|gewürf#kg#1
        Kartoffeln#Kartoffeln#Gemüse#kartoffeln#süss|chips|stock|gratin|frites|rösti|bio|salat|gnocchi|vorgekocht|geschält|suppe|raclette|gebraten|baby|püree|kroket#kg#2
        Zwiebeln#Zwiebeln#Gemüse#zwiebeln#rot|silber|röst|gehackt|getrock|bio|bund|borettan|frühling|essig#kg#1
        Salat#Salat#Gemüse#(kopf|eisberg|eichblatt|lollo|batavia|endivien)\w*salat|salat mit wurzel#baby|herzen|sauce|gurke|nüssli|bio|misch#Stk#1
        Aubergine#Aubergine#Gemüse#^auberginen?#bio|grill#kg#0.35
        Avocado#Avocado##^avocado#öl|shamp|creme|guaca|large|dip|spray|haar#Stk#1
        Bananen#Bananen#Obst#^banane#getrock|chips|smooth|mini#kg#1
        Äpfel#Äpfel#Obst#äpfel#bio|mus|brei|chips|ring|getrock|quetsch|saft|mini|kinder|geschnitten|schnitz#kg#1
        Zitronen#Zitronen#Obst#^zitrone#saft|sorbet#Stk#3
        Poulet#Pouletbrust#Fleisch#poulet-?brust#panier|gewürz|bio|aufschnitt|nugget|geräuch|mariniert#kg#0.5
        Hackfleisch#Hackfleisch#Fleisch#hackfleisch#plant|vegan|truten|poulet|bio|braten|ball|kalb|angus|lamm|schwein#kg#0.5
        Mineralwasser#Mineralwasser#Getränke#mineralwasser#aroma|zitrone|lemon|sport|vitamin#l#9
        Orangensaft#Orangensaft#Getränke#orangensaft#bio|blut|karotte|nektar|sirup#l#1
        Kaffee#Kaffee gemahlen#Getränke#gemahlen#instant|kapsel|pads|macchiato|latte|entkoff|bio|oatly#kg#0.5
        Schokolade#Milchschokolade#Süsswaren & Snacks#(milch|tafel)schokolade#müesli|waffel|glace|koch|back|ganz|kugel|münz|streusel|hase|cornet|riegel|keks|traube|nuss|noir|weiss|corn|lebkuchen#kg#0.1
        Guetsli#Biscuits##biscuit|guetzli|guetsli|guezli|petit beurre#teig|baby|bio|kinder|huhn|hund|demeter|hipp|katze|cooper|dinkel|protein#kg#0.2
        WC-Papier#Toilettenpapier##toilettenpapier|wc-papier#feucht|kinder|halter|bürste#Stk#12
        Abwaschmittel#Abwaschmittel#Reinigung & Haushalt#abwaschmittel#maschine|tabs|allzweck#l#0.75
        """#.split(separator: "\n").reduce(into: [:]) { d, l in let x = l.split(separator: "#", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }; d[x[0]] = Rule(q: x[1], cat: x[2], yes: x[3], no: x[4], unit: x[5], amount: Double(x[6])!) }
    private(set) static var quotes: [String: Quote] = Vault.get("foodally.json", [:]) { didSet { Vault.set("foodally.json", quotes) } }
    static var promos: [Promo] = Vault.get("promos.json", []) { didSet { Vault.set("promos.json", promos) } }
    private(set) static var left = 0                 // goods still to be asked for
    private static var pause: Date = Store.get("foodallyPause", .distantPast) { didSet { Store.set("foodallyPause", pause) } }
    static func reset() { quotes = [:]; promos = []; pause = .distantPast; Store.set("promosAt", Date.distantPast); Store.set("promosTag", "") }

    private static func has(_ n: String, _ p: String) -> Bool { !p.isEmpty && n.range(of: p, options: .regularExpression) != nil }
    /// The cheapest suitable offer of every shop. Wrong data (a price per 100 g given as the price of a package) falls outside the plausible range, giant packs are left out.
    static func pick(_ l: [[String: Any]], _ r: Rule, usual: Double) -> [Offer] {
        var best: [String: (Double, Offer)] = [:]
        for x in l {
            guard let s = x["vendorDisplay"] as? String, shops.contains(s), let n = x["name"] as? String, let u = x["unitPrice"] as? Double, u > 0, x["unitPriceUnit"] as? String == r.unit, let p = x["latestPrice"] as? Double else { continue }
            let low = n.lowercased(), v = u * r.amount, small = ["g", "ml"].contains(x["unit"] as? String ?? ""), size = (x["amount"] as? Double ?? 0) * (small ? 0.001 : 1)
            guard has(low, r.yes), !has(low, r.no), usual <= 0 || v >= usual * 0.29 && v <= usual * 4, size > 0, size <= r.amount * 3.01, v < best[s]?.0 ?? .infinity else { continue }
            best[s] = (v, Offer(shop: s, name: n, size: x["quantityText"] as? String ?? "", pack: p, chf: (v * 100).rounded() / 100, day: String((x["priceDate"] as? String ?? "").prefix(10))))
        }
        return best.values.map(\.1).sorted { $0.chf < $1.chf }
    }
    /// For anything without a rule: every word must be in the name, compared by the most frequent size.
    static func auto(_ name: String, _ l: [[String: Any]]) -> (Rule, String)? {
        let w = Words.list(name).filter { $0.count > 2 }.map { NSRegularExpression.escapedPattern(for: $0) }; guard !w.isEmpty else { return nil }; let yes = w.map { "(?=.*\($0))" }.joined()
        let ok = l.filter { has(($0["name"] as? String ?? "").lowercased(), "^" + yes) && $0["unitPriceUnit"] is String && $0["amount"] is Double }
        guard let u = Dictionary(grouping: ok, by: { $0["unitPriceUnit"] as! String }).filter({ !$0.key.isEmpty }).max(by: { $0.value.count < $1.value.count }) else { return nil }
        let sizes = u.value.map { x in (x["amount"] as! Double) * (["g", "ml"].contains(x["unit"] as? String ?? "") ? 0.001 : 1) }, a = Dictionary(grouping: sizes) { $0 }.max { ($0.value.count, -$0.key) < ($1.value.count, -$1.key) }!.key
        guard a > 0 else { return nil }; return (Rule(q: name, cat: "", yes: "^" + yes, no: "", unit: u.key, amount: a), size(a, u.key))
    }
    static func size(_ a: Double, _ u: String) -> String { let f = { (v: Double) in v == v.rounded() ? "\(Int(v))" : String(format: "%g", (v * 100).rounded() / 100).replacingOccurrences(of: ".", with: ",") }; return u == "Stk" ? "\(f(a)) Stück" : a < 1 ? "\(f(a * 1000)) \(u == "kg" ? "g" : "ml")" : "\(f(a)) \(u)" }
    private static func ask(_ q: String, _ cat: String, _ egg: Egg, sort: Bool = true) async throws -> [[String: Any]] {
        guard pause < Date() else { throw EggError.quota }
        var c = URLComponents(string: "https://foodally.ch/api/v2/products")!; c.queryItems = [.init(name: "q", value: q), .init(name: "vendors", value: shops.map { $0.lowercased() }.joined(separator: ",")), .init(name: "limit", value: "100")] + (sort ? [.init(name: "sort", value: "unitPrice")] : []) + (cat.isEmpty ? [] : [.init(name: "category", value: cat)])
        do { return (try await egg.net.json(c.url!.absoluteString.replacingOccurrences(of: "+", with: "%2B"), asText: 500))["results"] as? [[String: Any]] ?? [] } catch EggError.server(429) { pause = Date().addingTimeInterval(3 * 3600); throw EggError.quota }
    }
    /// Asks for one good and keeps the answer for a day, also an empty one.
    static func load(_ name: String, _ egg: Egg) async throws {
        let r = rules[name], l = try await ask(r?.q ?? name, r?.cat ?? "", egg), p = Food.base.first { $0.name == name }
        if let r { quotes[name] = Quote(at: Date(), unit: p?.unit ?? size(r.amount, r.unit), offers: pick(l, r, usual: p?.base ?? 0)) } else if let (a, u) = auto(name, l) { quotes[name] = Quote(at: Date(), unit: u, offers: pick(l, a, usual: 0)) } else { quotes[name] = Quote(at: Date(), unit: "", offers: []) }
    }
    private static var running = false
    /// Everything on the list whose price is older than a day; slowly, because 30 questions a minute are allowed.
    static func freshen(_ names: [String], _ egg: Egg) {
        guard !Egg.testing, !running, pause < Date(), egg.net.mode != .off else { return }; let old = names.filter { (quotes[$0]?.at ?? .distantPast).timeIntervalSinceNow < -86400 }; guard !old.isEmpty else { return }; running = true; left = old.count
        Task { defer { running = false; left = 0; egg.dirty = true }
            for n in old.prefix(30) { do { try await load(n, egg) } catch { return }; left -= 1; egg.dirty = true; try? await Task.sleep(for: .seconds(2.1)) }
            quotes = quotes.filter { $0.value.at.timeIntervalSinceNow > -30 * 86400 } }
    }
    static func search(_ q: String, _ egg: Egg) async throws -> [Product] {
        let w = Words.list(q).filter { $0.count > 2 }; var seen = Set<String>()
        return try await ask(q, "", egg, sort: false).compactMap { x in guard let n = x["name"] as? String, let i = x["id"] as? Int, w.allSatisfy({ n.lowercased().contains($0) }), seen.insert(n.lowercased()).inserted else { return nil }; return Product(name: n, emoji: Food.emoji(n), unit: x["quantityText"] as? String ?? "", cat: cat(x["category"] as? String ?? ""), code: "fa\(i)", base: 0) }.prefix(12).map { $0 }
    }
    static func cat(_ c: String) -> Int { ["Milchprodukte": 0, "Käse": 0, "Eier": 0, "Brot & Gebäck": 1, "Teigwaren & Reis": 1, "Gemüse": 2, "Obst": 3, "Fleisch": 4, "Getränke": 5, "Süsswaren & Snacks": 6][c] ?? 7 }

    // ---- special offers
    static var key: String? { Secret.get("foodallyKey") }
    /// How much of the feed has arrived, 0 to 1.
    static var part = 0.0
    static func promo(_ x: [String: Any]) -> Promo? {
        guard x["national"] as? Bool == true, let s = x["vendorDisplay"] as? String, let n = x["name"] as? String, let c = x["promoPrice"] as? Double, c > 0 else { return nil }
        let cut = x["discountPct"] as? Double, ok = (cut ?? 0) <= 75        // more than that compares a kilo with a piece
        return Promo(shop: s, name: n, size: x["quantityText"] as? String ?? "", chf: c, was: ok ? x["regularPrice"] as? Double : nil, pct: ok ? cut : nil, to: String((x["validTo"] as? String ?? "").prefix(10)), cat: x["category"] as? String ?? "")
    }
    /// Once a day, offers for all of Switzerland only. The Zitro server would keep them; the egg pays for a short list.
    static func loadPromos(_ egg: Egg, force: Bool = false) async throws {
        guard let key else { throw EggError.noKey }; if !force, Store.get("promosAt", Date.distantPast).timeIntervalSinceNow > -20 * 3600 { return }
        part = 0; defer { part = 0 }; var all: [Promo] = [], off = 0, total = 1, tag = ""
        while off < min(total, 8000) {
            var r = URLRequest(url: URL(string: "https://foodally.ch/api/v2/feed/promotions?vendor=\(shops.map { $0.lowercased() }.joined(separator: ","))&status=current&limit=200&offset=\(off)")!, timeoutInterval: 30); r.setValue(key, forHTTPHeaderField: "X-API-Key"); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent"); r.cachePolicy = .reloadIgnoringLocalCacheData
            if off == 0, !promos.isEmpty, !force { r.setValue(Store.get("promosTag", ""), forHTTPHeaderField: "If-None-Match") }
            let (d, resp): (Data, URLResponse); do { (d, resp) = try await URLSession.shared.data(for: r) } catch { throw EggError.offline }
            let h = resp as? HTTPURLResponse, code = h?.statusCode ?? 0; if code == 304 { Store.set("promosAt", Date()); return }; if code == 401 || code == 403 { throw EggError.badKey }; guard code == 200, let j = try JSONSerialization.jsonObject(with: d) as? [String: Any] else { throw code == 429 ? EggError.quota : EggError.server(code) }
            let l = j["promotions"] as? [[String: Any]] ?? []; if off == 0 { tag = h?.value(forHTTPHeaderField: "Etag") ?? "" }; total = j["total"] as? Int ?? 0; all += l.compactMap(promo); off += 200; part = min(1, Double(off) / Double(max(1, total))); if l.isEmpty { break }; try await Task.sleep(for: .milliseconds(550))
        }
        guard !all.isEmpty else { throw EggError.empty }; try await egg.net.server(up: 200, down: 6000); promos = all; Store.set("promosAt", Date()); Store.set("promosTag", tag)
    }
    /// Offers for what is on the list first, then the best others that one eats or drinks. `q`: only what matches these words.
    static func offers(_ list: [String], _ q: String = "", today: String = String(ISO8601DateFormatter().string(from: Date()).prefix(10))) -> [(Promo, Bool)] {
        let ok = promos.filter { $0.to >= today }, w = Words.list(q).filter { $0.count > 2 }
        if !w.isEmpty { return ok.filter { p in let n = p.name.lowercased() + " " + p.cat.lowercased() + " " + p.shop.lowercased(); return w.allSatisfy { n.contains($0) } }.sorted { ($0.pct ?? 0) > ($1.pct ?? 0) }.prefix(60).map { ($0, false) } }
        func mine(_ p: Promo) -> Bool { let n = p.name.lowercased(); return list.contains { g in if let r = rules[g] { return (r.cat.isEmpty || r.cat == p.cat) && has(n, r.yes) && !has(n, r.no) }; let w = Words.list(g).filter { $0.count > 2 }; return !w.isEmpty && w.allSatisfy { n.contains($0) } } }
        let own = ok.filter(mine).sorted { ($0.pct ?? 0) > ($1.pct ?? 0) }, rest = ok.filter { p in cat(p.cat) < 7 && (p.pct ?? 0) >= 20 && !own.contains(p) }.sorted { ($0.pct ?? 0) > ($1.pct ?? 0) }
        return own.prefix(30).map { ($0, true) } + rest.prefix(60).map { ($0, false) }
    }
}

/// Special offers of the day: own list first.
final class FoodPromos: App {
    var q = "", i = 0, busy = false; private var l: [(Promo, Bool)] = []
    init(_ e: Egg, _ q: String = "") { self.q = q; super.init(e) }
    override var fps: Double { busy ? 8 : 2 }
    override func open() { fill(); guard !Egg.testing else { return }; busy = FoodAlly.promos.isEmpty; run { [self] in defer { busy = false }; try await FoodAlly.loadPromos(egg); fill() } }
    private func fill() { l = FoodAlly.offers(Food.list.filter { !$0.done }.map(\.name), q); i = min(i, max(0, l.count - 1)) }
    var now: Promo? { i < l.count ? l[i].0 : nil }
    static func day(_ s: String) -> String { let p = s.split(separator: "-"); return p.count == 3 ? "bis \(Int(p[2]) ?? 0).\(Int(p[1]) ?? 0)." : "" }
    override func draw(_ s: Canvas) {
        s.text(233, 84, q.isEmpty ? "Aktionen" : "Aktionen: \(q)", 28, C.foodText, 600, fit: 270)
        if l.isEmpty { s.para(busy ? FoodAlly.part > 0 ? "Aktionen laden, \(Int(FoodAlly.part * 100)) %" : "Aktionen laden …" : FoodAlly.key == nil ? "Aktionen brauchen den Schlüssel von FoodAlly: Zahnrad, Daten holen." : "Nichts gefunden.", 30, C.sub, y: 200); s.tabs(next: false); return }
        let o = i / 3 * 3; for (k, x) in l.dropFirst(o).prefix(3).enumerated() { let y = 170 + CGFloat(k) * 76, on = o + k == i, p = x.0
            if on { s.rect(40, y - 33, 426, y + 38, C.food, 34) }; s.text(66, y - 2, (x.1 ? "✓ " : "") + p.name, 27, C.white, 600, .left, fit: 236); s.text(66, y + 27, "\(p.shop), \(Self.day(p.to))", 21, on ? C.white : C.sub, 400, .left, fit: 236)
            s.text(402, y - 2, String(format: "%0.2f", p.chf), 30, C.white, 600, .right); if let v = p.pct { s.text(402, y + 27, "−\(Int(v.rounded())) %", 22, on ? C.white : C.acc, 600, .right) }; s.hit(CGRect(x: 40, y: y - 35, width: 386, height: 74), id: o + k) { [self] in if on { press() } else { i = o + k } } }
        s.text(233, 396, "\(i + 1) von \(l.count)", 20, C.sub, 400); s.tabs() }
    override func next() { if !l.isEmpty { i = (i + 1) % l.count } }
    override func more(_ k: Int?) -> More {
        let all = q.isEmpty ? [] : [Act("🏷️", "Alle") { [self] in q = ""; i = 0; fill() }]; guard let k, k < l.count else { return More(title: "Aktionen", acts: all) }; let p = l[k].0
        return More(title: p.name, acts: [Act("➕", "Auf die Liste") { [self] in i = k; press() }, Act("🏪", "Nur \(p.shop)") { [self] in q = p.shop; i = 0; fill() }] + all, text: "\(p.name), \(p.size), bei \(p.shop) für \(chf(p.chf)) Franken\(p.was.map { " statt \(chf($0))" } ?? ""), \(Self.day(p.to))") }
    override func swipe(_ dx: Int, _ dy: Int) { guard !l.isEmpty else { return }; i = max(0, min(l.count - 1, (i / 3 - dx - dy) * 3)) }
    override func press() { if let p = now { Food.add(Product(name: p.name, emoji: Food.emoji(p.name), unit: p.size, cat: FoodAlly.cat(p.cat), code: "", base: 0), egg) } }
    override func heard(_ t: String) { let w = Words.list(t).filter { !["aktion", "aktionen", "zeig", "zeige", "mir", "suche", "bei", "für", "alle"].contains($0) }; q = w.joined(separator: " "); i = 0; fill() }
}

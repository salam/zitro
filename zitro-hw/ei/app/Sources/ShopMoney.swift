import UIKit

/// «Mit Geld»: prices, what the guest pays with and the change, all in Rappen as whole numbers. The prices are made up for the game.
extension Shop {
    /// `francs`: whole francs and small sums, for counting. `rappen`: steps of 10 Rappen up to 20 francs.
    enum Money: Int, Codable, CaseIterable { case none, francs, rappen
        var name: String { ["Ohne Geld", "Mit Franken", "Mit Rappen"][rawValue] }
        var next: Money { Money(rawValue: (rawValue + 1) % 3)! }
        /// The dearest order: little ones count to ten.
        var most: Int { self == .francs ? 1000 : 2000 }
        /// What lies in the till or in the purse, the biggest first. The change never needs more than a ten-franc note.
        func pieces(_ sells: Bool) -> [Int] { self == .francs ? sells ? [500, 200, 100] : [1000, 500, 200, 100] : (sells ? [] : [2000]) + [1000, 500, 200, 100, 50, 20, 10] }
    }
    private static let prices: [String: (Int, Int)] = ["coffee": (400, 450), "tea": (300, 420), "hotchocolate": (400, 480), "lemonade": (300, 460), "orangejuice": (400, 540), "water": (200, 250), "icecream": (300, 350), "cookie": (100, 180),
        "bread": (400, 390), "roll": (100, 90), "croissant": (200, 150), "pretzel": (200, 240), "cake": (400, 470), "cupcake": (300, 360), "doughnut": (200, 270), "sandwich": (500, 680),
        "apple": (100, 70), "banana": (100, 60), "orange": (100, 90), "carrot": (100, 30), "tomato": (100, 60), "egg": (100, 80), "milk": (200, 190), "cheese": (500, 520)]
    static func price(_ g: Good, _ m: Money) -> Int { prices[g.id].map { m == .francs ? $0.0 : $0.1 } ?? 0 }
    static func total(_ l: [Line], _ m: Money) -> Int { l.reduce(0) { $0 + price($1.good, m) * max(0, $1.n) } }
    /// An order the level can pay. When selling there has to be change, so it stays below the biggest note.
    static func order(_ p: Place, _ level: Int, _ m: Money, sells: Bool) -> [Line] {
        func fits(_ l: [Line]) -> Bool { let t = total(l, m); return sells ? t < m.most : t <= m.most }
        if m == .none { return order(p, level) }; for _ in 0..<60 { let l = order(p, level); if fits(l) { return l } }
        var l = order(p, level); while !fits(l) { if let i = l.firstIndex(where: { $0.n > 1 }) { l[i].n -= 1 } else { l.removeLast() } }; return l
    }
    /// The note the guest pays with, always more than it costs.
    static func note(_ total: Int, _ m: Money) -> Int { total < 1000 ? 1000 : 2000 }
    /// The fewest pieces for an amount; nil: not possible with these.
    static func split(_ v: Int, _ pieces: [Int]) -> [Int: Int]? { var v = v, o: [Int: Int] = [:]; for p in pieces where v >= p { o[p] = v / p; v %= p }; return v == 0 ? o : nil }

    /// «auf Deutsch», «mit Rappen», «ohne Geld»: for the start page and for the sentence that starts the game. Alone they start nothing.
    static func extras(_ text: String) -> (german: Bool?, money: Money?) {
        let t = text.lowercased(); func has(_ s: String...) -> Bool { s.contains { t.contains($0) } }
        return (has("deutsch", "german") ? true : has("englisch", "english") ? false : nil, has("ohne geld", "kein geld", "without money") ? Money.none : has("rappen", "rückgeld", "wechselgeld", "retourgeld", "kleingeld", "herausgeld") ? .rappen : has("mit geld", "franken", "münzen", "with money") ? .francs : nil)
    }
    /// 750: "7.50", 700: "7.–", 50: "–.50", as on a Swiss price tag.
    static func tag(_ v: Int) -> String { v == 0 ? "0.–" : "\(v >= 100 ? "\(v / 100)" : "–").\(v % 100 == 0 ? "–" : String(format: "%02d", v % 100))" }
    /// `whom`: «Das macht einen Franken», but «Es fehlt noch ein Franken».
    static func francs(_ v: Int, _ t: Tongue, whom: Bool = false) -> String {
        let f = v / 100, r = v % 100
        if t == .de { return f == 0 ? "\(r) Rappen" : (f == 1 ? whom && r == 0 ? "einen Franken" : "ein Franken" : "\(f) Franken") + (r == 0 ? "" : " \(r)") }
        return f == 0 ? "\(r) rappen" : (f == 1 ? r == 0 ? "one franc" : "1 franc" : r == 0 ? "\(number(f)) francs" : "\(f) francs") + (r == 0 ? "" : " \(r)")
    }
}
/// What is said around the money. A wrong amount is never called wrong: it says what is missing or too much.
extension Shop.Tongue {
    private func say(_ v: Int, whom: Bool = false) -> String { Shop.francs(v, self, whom: whom) }
    /// The guest hands over the note, or the seller names the price.
    func pays(_ total: Int, _ note: Int) -> String { self == .de ? "Das macht \(say(total, whom: true)), gell? Hier sind \(say(note))." : "That's \(say(total)), right? Here are \(say(note))." }
    func costs(_ l: [Shop.Line], _ total: Int) -> String { self == .de ? "Bitte schön: \(list(l)). Das macht \(say(total, whom: true)), bitte." : "Here you are: \(list(l)). That's \(say(total)), please." }
    func off(_ by: Int) -> String { self == .de ? by < 0 ? "Es \(-by == 100 ? "fehlt" : "fehlen") noch \(say(-by))." : "\(Shop.big(say(by))) zu viel." : by < 0 ? "\(Shop.big(say(-by))) more, please." : "\(Shop.big(say(by))) too much." }
    /// The second hint: the amount itself.
    func target(_ v: Int, _ sells: Bool) -> String { self == .de ? (sells ? "Ich bekomme \(say(v, whom: true))." : "Es macht \(say(v, whom: true)).") : (sells ? "I get \(say(v)) back." : "It's \(say(v)).") }
    func thanks(sells: Bool) -> String { sells ? thanks : self == .de ? "Genau! Danke! Tschüss!" : "That's right! Thank you! Bye!" }
    /// Counting along: the amount that is reached.
    func count(_ v: Int) -> String { self == .de ? Shop.De.number(v / 100) : Shop.number(v / 100) }
}

/// Coins and notes, drawn only from a circle or a rectangle, a rim and a number: recognisable by size and value, and no picture of real money.
extension Canvas {
    /// `r`: the radius of the biggest coin here; the others are as much smaller as the real ones, but never too small to read.
    func money(_ v: Int, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, dim: Bool = false) {
        let was = quiet; quiet = true; defer { quiet = was }; cg.saveGState(); defer { cg.restoreGState() }; if dim { cg.setAlpha(0.4) }
        if v >= 1000 {
            let c = v == 1000 ? rgb(244, 205, 74) : rgb(226, 104, 92), w = r * 1.12, h = r * 0.68, d = mix(c, C.black, 0.45)
            rect(x - w, y - h, x + w, y + h, d, r * 0.16); rect(x - w + 2, y - h + 2, x + w - 2, y + h - 2, c, r * 0.14); if r > 24 { rect(x - w + 2, y + h * 0.56, x + w - 2, y + h * 0.72, mix(c, C.white, 0.5)) }; let px = max(22, r * 0.86); text(x, y + px * 0.35, "\(v / 100)", px, C.ink, 800); return
        }
        // real diameters in mm: 31.5, 27.4, 23.2 for francs, 18.2, 21.1, 19.2 for Rappen
        let mm: [Int: CGFloat] = [500: 31.5, 200: 27.4, 100: 23.2, 50: 18.2, 20: 21.1, 10: 19.2], k = max(min(r, 17), r * (0.74 + 0.26 * ((mm[v] ?? 20) - 18.2) / 13.3)), f = v >= 100, c = f ? rgb(224, 228, 234) : rgb(190, 196, 204)
        dot(x, y, k, rgb(120, 126, 136)); dot(x, y, k - 1.5, c); if k > 20 { arc(k - 4, 0, 360, rgb(150, 156, 166), 1.5, centre: CGPoint(x: x, y: y)) }; let px = max(22, k * (f ? 1.2 : 1.25)); text(x, y + px * 0.35, f ? "\(v / 100)" : "\(v)", px, C.ink, 800)
    }
}

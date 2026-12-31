import Foundation

/// The rules of «Verkäuferlis», the shop game in English: the stick's `shop_core.h` in Swift. Goods, orders, what is heard in a child's sentence and
/// what guest and seller answer. Everything is decided here, no chat model takes part, so nothing is made up.
/// Two differences to the stick: the third place is a café (coffee instead of apple juice), and the muffin is called cupcake, as in the picture.
enum Shop {
    enum Place: Int, CaseIterable, Codable { case cafe, bakery, market
        var name: String { ["Café", "Bäckerei", "Laden"][rawValue] }
        var goods: [Good] { Good.all.filter { $0.place == self } }
        var next: Place { Place(rawValue: (rawValue + 1) % Place.allCases.count)! }
    }
    /// `single` follows "a", `many` a number; `word` is the name alone, `kind` follows "we don't have"; `one` and `more`: what is heard, singular and plural.
    struct Good: Equatable { let id: String, place: Place?, single: String, many: String, word: String, kind: String, one: [String], more: [String]
        var an: Bool { "aeio".contains(single.first!) }
        static func == (a: Good, b: Good) -> Bool { a.id == b.id }
        private static func g(_ id: String, _ p: Place?, _ s: String, _ m: String, _ w: String, _ k: String, _ one: String, _ more: String) -> Good { Good(id: id, place: p, single: s, many: m, word: w, kind: k, one: one.components(separatedBy: "|"), more: more.components(separatedBy: "|")) }
        static let all = [
            g("coffee", .cafe, "cup of coffee", "cups of coffee", "coffee", "coffee", "coffee", "coffees"), g("tea", .cafe, "cup of tea", "cups of tea", "tea", "tea", "tea", "teas"),
            g("hotchocolate", .cafe, "hot chocolate", "hot chocolates", "hot chocolate", "hot chocolate", "hot chocolate|chocolate|cocoa", "hot chocolates|chocolates"),
            g("lemonade", .cafe, "lemonade", "lemonades", "lemonade", "lemonade", "lemonade", "lemonades"), g("orangejuice", .cafe, "orange juice", "orange juices", "orange juice", "orange juice", "orange juice", "orange juices"),
            g("water", .cafe, "glass of water", "glasses of water", "water", "water", "water", "waters"), g("icecream", .cafe, "ice cream", "ice creams", "ice cream", "ice cream", "ice cream|icecream", "ice creams|icecreams"),
            g("cookie", .cafe, "cookie", "cookies", "cookie", "cookies", "cookie|biscuit", "cookies|biscuits"),
            g("bread", .bakery, "loaf of bread", "loaves of bread", "bread", "bread", "bread", "breads"), g("roll", .bakery, "bread roll", "bread rolls", "bread roll", "bread rolls", "bread roll|roll|bun", "bread rolls|rolls|buns"),
            g("croissant", .bakery, "croissant", "croissants", "croissant", "croissants", "croissant", "croissants"), g("pretzel", .bakery, "pretzel", "pretzels", "pretzel", "pretzels", "pretzel", "pretzels"),
            g("cake", .bakery, "piece of cake", "pieces of cake", "cake", "cake", "cake|chocolate cake", "cakes|chocolate cakes"), g("cupcake", .bakery, "cupcake", "cupcakes", "cupcake", "cupcakes", "cupcake|cup cake|muffin", "cupcakes|cup cakes|muffins"),
            g("doughnut", .bakery, "doughnut", "doughnuts", "doughnut", "doughnuts", "doughnut|donut", "doughnuts|donuts"), g("sandwich", .bakery, "sandwich", "sandwiches", "sandwich", "sandwiches", "sandwich", "sandwiches"),
            g("apple", .market, "apple", "apples", "apple", "apples", "apple", "apples"), g("banana", .market, "banana", "bananas", "banana", "bananas", "banana", "bananas"), g("orange", .market, "orange", "oranges", "orange", "oranges", "orange", "oranges"),
            g("carrot", .market, "carrot", "carrots", "carrot", "carrots", "carrot", "carrots"), g("tomato", .market, "tomato", "tomatoes", "tomato", "tomatoes", "tomato", "tomatoes|tomatos"), g("egg", .market, "egg", "eggs", "egg", "eggs", "egg", "eggs"),
            g("milk", .market, "bottle of milk", "bottles of milk", "milk", "milk", "milk", "milks"), g("cheese", .market, "piece of cheese", "pieces of cheese", "cheese", "cheese", "cheese", "cheeses"),
            g("applejuice", nil, "apple juice", "apple juices", "apple juice", "apple juice", "apple juice", "apple juices"),                  // sold nowhere, or it would be heard as an apple
        ]
        static func of(_ id: String) -> Good { all.first { $0.id == id }! }
    }
    /// `n` -1: a plural without a number ("lemonades, please").
    struct Line: Equatable { let good: Good; var n: Int; init(_ g: Good, _ n: Int) { good = g; self.n = n }; init(_ id: String, _ n: Int) { self.init(Good.of(id), n) } }
    struct Heard: Equatable { var lines: [Line] = [], please = false }
    static let most = 20, guests = 5

    // ---- phrases
    static let numbers = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"]
    static func number(_ n: Int) -> String { numbers.indices.contains(n) ? numbers[n] : "\(n)" }
    static func big(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    static func phrase(_ g: Good, _ n: Int) -> String { n == 1 ? (g.an ? "an " : "a ") + g.single : n < 1 ? g.many : number(n) + " " + g.many }
    /// "two lemonades, a cookie and an ice cream"
    static func list(_ l: [Line]) -> String { let p = l.map { phrase($0.good, $0.n) }; return p.count < 2 ? p.first ?? "" : p.dropLast().joined(separator: ", ") + " and " + p.last! }

    // ---- hearing
    static func words(_ t: String) -> [String] { t.lowercased().replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "").split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init) }
    private static let names: [(words: [String], good: Good, plural: Bool)] = Good.all.flatMap { g in g.one.map { (words($0), g, false) } + g.more.map { (words($0), g, true) } }
    private static func value(_ w: String) -> Int { ["a", "an", "another"].contains(w) ? 1 : numbers.dropFirst().firstIndex(of: w) ?? Int(w).flatMap { (1...most).contains($0) ? $0 : nil } ?? 0 }
    /// The latest number before a thing counts ("two, no, three lemonades"), words in between don't matter. A thing said again replaces the earlier number, "another" adds one.
    static func hear(_ t: String) -> Heard {
        var h = Heard(), w = words(t)[...], waiting = 0, adds = false
        while let first = w.first {
            if let m = names.filter({ w.starts(with: $0.words) }).max(by: { $0.words.count < $1.words.count }) {
                let n = waiting > 0 ? waiting : m.plural ? -1 : 1
                if let i = h.lines.firstIndex(where: { $0.good == m.good }) { h.lines[i].n = adds && h.lines[i].n > 0 ? min(most, h.lines[i].n + 1) : n } else { h.lines.append(Line(m.good, n)) }
                waiting = 0; adds = false; w = w.dropFirst(m.words.count); continue
            }
            let v = value(first); if v > 0 { waiting = v; adds = first == "another" }; if first == "please" { h.please = true }; w = w.dropFirst()
        }
        return h
    }
    /// Of several guesses at what was said the first one with the most goods of this place in it; the order itself plays no part.
    static func likeliest(_ l: [String], _ p: Place) -> String { l.enumerated().max { a, b in let x = goods(a.element, p), y = goods(b.element, p); return x == y ? a.offset > b.offset : x < y }?.element ?? "" }
    private static func goods(_ t: String, _ p: Place) -> Int { hear(t).lines.filter { $0.good.place == p && $0.n > 0 }.count }
    /// The answer to "How many?": a number and no thing, else 0.
    static func bare(_ t: String) -> Int { hear(t).lines.isEmpty ? words(t).filter { !["a", "an", "another"].contains($0) }.map(value).last { $0 > 0 } ?? 0 : 0 }

    // ---- comparing
    enum Match { case exact, nothing, wrong, notHere }
    /// `want` 0: not ordered; `got` 0: not said, -1: said without a number.
    struct Diff: Equatable { let good: Good, want: Int, got: Int }
    static func count(_ l: [Line], _ g: Good) -> Int { l.first { $0.good == g }?.n ?? 0 }
    static func compare(_ want: [Line], _ h: Heard, _ p: Place) -> (Match, [Diff]) {
        if h.lines.isEmpty { return (.nothing, []) }
        guard h.lines.contains(where: { $0.good.place == p }) else { return (.notHere, h.lines.map { Diff(good: $0.good, want: 0, got: $0.n) }) }
        let d = want.compactMap { w in let g = count(h.lines, w.good); return g == w.n ? nil : Diff(good: w.good, want: w.n, got: g) } + h.lines.filter { count(want, $0.good) == 0 }.map { Diff(good: $0.good, want: 0, got: $0.n) }
        return (d.isEmpty ? .exact : .wrong, d)
    }
    /// Everything said was right, only some of it is missing: the next answer adds to it.
    static func onlyMissing(_ d: [Diff]) -> Bool { !d.isEmpty && d.allSatisfy { $0.want != 0 && $0.got == 0 } }
    static func merge(_ a: Heard, _ b: Heard) -> Heard { var o = a; o.please = a.please || b.please; for l in b.lines { if let i = o.lines.firstIndex(where: { $0.good == l.good }) { o.lines[i].n = l.n } else { o.lines.append(l) } }; return o }

    // ---- what guest and seller say
    static func complaint(_ d: [Diff]) -> String {
        guard let d = d.first else { return "" }
        if d.want == 0 { return "I didn't order \(phrase(d.good, 1))." }; if d.got == 0 { return "And \(phrase(d.good, d.want)), please!" }; if d.got < 0 { return big(phrase(d.good, d.want)) + ", please." }
        return d.got > d.want ? "Just \(number(d.want)) \(d.want == 1 ? d.good.single : d.good.many), please." : "I'd like \(phrase(d.good, d.want)), please."
    }
    static func asked(_ h: Heard, _ p: Place) -> Good? { h.lines.first { $0.n < 0 && $0.good.place == p }?.good }
    static func reply(_ m: Match, _ h: Heard, _ p: Place, part: Bool = false) -> String {
        if m == .exact { return (h.please ? "Of course! " : "") + "Here you are: \(list(h.lines))." }; if m == .nothing || h.lines.isEmpty { return "Sorry? What would you like?" }
        let here = h.lines.filter { $0.good.place == p }; var out = h.lines.first { $0.good.place != p }.map { "Sorry, we don't have \($0.good.kind)." } ?? ""; if here.isEmpty { return out }
        if out.isEmpty, m == .wrong, part { return big(list(here)) + ". Anything else?" }; if !out.isEmpty { out += " " }
        if let q = here.first(where: { $0.n < 0 }) { return out + "How many \(q.good.many)?" }; return out + big(list(here)) + "?"
    }
    static func model(_ l: [Line]) -> String { "Ah, \(list(l)). Here you are!" }
    static func sentence(_ l: [Line]) -> String {
        let t = list(l), hi = ["Hello! ", "Hi! ", "Good morning! ", ""].randomElement()!; return hi + ["\(big(t)), please.", "Can I have \(t), please?", "I'd like \(t), please.", "Could I have \(t), please?"].randomElement()!
    }
    static var thanks: String { ["Thank you! Bye!", "Thanks a lot! Goodbye!", "Yummy! Thank you!", "Great, thank you! Bye!"].randomElement()! }
    static func greeting(_ list: Int) -> String { list == 0 ? "Hello! What would you like?" : ["Hi again! What would you like?", "Next, please! What would you like?", "Hello! What can I get you?"].randomElement()! }
    /// One thing for the first two guests, two for the next two, three for the last; one or two of it for the first, up to three later.
    static func order(_ p: Place, _ level: Int) -> [Line] { p.goods.shuffled().prefix(level < 2 ? 1 : level < 4 ? 2 : 3).map { Line($0, Int.random(in: 1...(level == 0 ? 2 : 3))) } }

    // ---- the people
    enum Kind { case child, woman, man, animal }
    /// `body`: the picture has shoulders of its own.
    struct Person: Equatable { let pic: String, kind: Kind, body: Bool; var shirt = 0, pitch: Float = 1 }
    static let people: [Person] = {
        let folk: [(String, Kind)] = [("boy-0", .child), ("boy-1", .child), ("girl-2", .child), ("girl-3", .child), ("child-4", .child), ("man-5", .man), ("man-6", .man), ("man-7", .man), ("man-8", .man), ("man-9", .man),
                                      ("woman-10", .woman), ("woman-11", .woman), ("woman-12", .woman), ("woman-13", .woman), ("woman-14", .woman)]
        let zoo = ["bear", "panda", "fox", "frog", "cat", "dog", "rabbit", "lion"].map { Person(pic: "guest-animal-" + $0, kind: .animal, body: false) }
        return folk.map { Person(pic: "guest-" + $0.0, kind: $0.1, body: $0.0 == "woman-13") } + zoo
    }()
    static func dressed(_ p: Person) -> Person { var p = p; p.shirt = Int.random(in: 0..<6); p.pitch = switch p.kind { case .child: .random(in: 1.2...1.4); case .animal: [.random(in: 0.7...0.8), .random(in: 1.3...1.5)].randomElement()!; default: .random(in: 0.88...1.1) }; return p }
    /// Five different guests, no more than two animals.
    static func queue() -> [Person] { var a = 0; return Array(people.shuffled().filter { if $0.kind == .animal { a += 1; return a <= 2 }; return true }.prefix(guests)).map(dressed) }
    static func seller(_ p: Place) -> Person {
        func own(_ n: String) -> Person { let w = Bool.random(); return Person(pic: "seller-\(n)-\(w ? "woman" : "man")", kind: w ? .woman : .man, body: true) }
        return dressed(p == .bakery ? own("cook") : p == .market ? own("farmer") : people.filter { $0.kind == .man || $0.kind == .woman }.randomElement()!)
    }

    // ---- starting
    /// "Lass uns Verkäuferlis spielen", "Ich will Bäckerei spielen, ich bin die Kundin", "Ich kaufe ein": place and side, as far as they were said; nil: no wish to play.
    static func wish(_ text: String) -> (place: Place?, sells: Bool?)? {
        let game = /verkäufer\s?(?:lis?t?e?|lies|les|li)\b/, all = text.lowercased(), named = all.contains(game), t = all.replacing(game, with: " "), w = t.split { !$0.isLetter }.map(String.init), side = said(t)
        let alone = ["ich kaufe ein", "ich gehe einkaufen", "lets play shop", "let's play shop", "play shop"].contains(t.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)))
        let play = w.contains { ["spielen", "spiele", "spiel", "play"].contains($0) } && w.count <= 12 && !w.contains { ["musik", "radio", "podcast", "hörbuch", "lied", "song", "schach", "beispiel"].contains($0) }
        return named || alone || play && (side.place != nil || side.sells != nil) ? side : nil
    }
    /// The place and the side in a sentence, for the start screen too.
    static func said(_ text: String) -> (place: Place?, sells: Bool?) {
        let t = text.lowercased(), w = t.split { !$0.isLetter }.map(String.init); func has(_ s: String...) -> Bool { s.contains { t.contains($0) } }
        let p: Place? = has("bäckerei", "bakery", "beck") ? .bakery : has("café", "cafe", "kaffee", "coffee", "limonade", "limo") || w.contains("bar") ? .cafe : has("laden", "shop", "kasse", "markt", "store", "kiosk") ? .market : nil
        return (p, has("verkauf", "verkäuf", "kassier") ? true : has("kund", "gast", "einkauf", "kaufe", "kaufst") ? false : nil)
    }
}

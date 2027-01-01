import Foundation

/// The language of a round of «Verkäuferlis». English is the stick's game in `Shop.swift`; German has words of its own, and the rest of the rules is shared.
/// The German is the one spoken at a Swiss counter: Brötli, Gipfeli, Rüebli, Guetzli, Glace.
extension Shop {
    enum Tongue { case en, de
        private var german: Bool { self == .de }
        func phrase(_ g: Good, _ n: Int) -> String { german ? De.phrase(g, n) : Shop.phrase(g, n) }
        func word(_ g: Good) -> String { german ? De.of(g).word : g.word }
        func list(_ l: [Line]) -> String { german ? De.list(l) : Shop.list(l) }
        func hear(_ t: String) -> Heard { german ? De.hear(t) : Shop.hear(t) }
        func bare(_ t: String) -> Int { german ? De.bare(t) : Shop.bare(t) }
        func likeliest(_ l: [String], _ p: Place) -> String { german ? best(l) { s in De.hear(s).lines.filter { $0.good.place == p && $0.n > 0 }.count } : Shop.likeliest(l, p) }
        func complaint(_ d: [Diff]) -> String { german ? De.complaint(d) : Shop.complaint(d) }
        func reply(_ m: Match, _ h: Heard, _ p: Place, part: Bool = false) -> String { german ? De.reply(m, h, p, part: part) : Shop.reply(m, h, p, part: part) }
        func model(_ l: [Line]) -> String { german ? "Ah, \(De.list(l)). Bitte schön!" : Shop.model(l) }
        func sentence(_ l: [Line]) -> String { german ? De.sentence(l) : Shop.sentence(l) }
        func greeting(_ n: Int) -> String { german ? n == 0 ? "Grüezi! Was möchtest du?" : ["Hallo! Was möchtest du?", "Der Nächste, bitte! Was darf es sein?", "Hoi! Was darf es sein?"].randomElement()! : Shop.greeting(n) }
        var thanks: String { german ? ["Danke! Tschüss!", "Merci vielmal! Ade!", "Mmh, fein! Danke!", "Super, danke! Auf Wiedersehen!"].randomElement()! : Shop.thanks }
        var sorry: String { german ? "Wie bitte?" : "Sorry?" }
        var never: String { german ? "Macht nichts. Danke! Tschüss!" : "Never mind. Thank you! Bye!" }
        func please(_ l: [Line]) -> String { list(l) + (german ? ", bitte." : ", please.") }
        var hints: [String] { german ? ["bitte", "ich hätte gern", "ich möchte", "kann ich"] : ["please", "here you are", "can I have"] }
        /// The first one with the most of something.
        private func best(_ l: [String], _ f: (String) -> Int) -> String { l.enumerated().max { a, b in let x = f(a.element), y = f(b.element); return x == y ? a.offset > b.offset : x < y }?.element ?? "" }
    }

    enum De {
        enum Gender { case m, f, n }
        /// `one` and `many` are what is ordered, in the accusative; `single` and `plural` are what is heard. Where both are the same word, it means one.
        struct Name { let word: String, gender: Gender, one: String, many: String, single: [String], plural: [String] }
        private static func n(_ w: String, _ g: Gender, _ one: String, _ many: String, _ single: String, _ plural: String = "") -> Name { Name(word: w, gender: g, one: one, many: many, single: single.components(separatedBy: "|"), plural: plural.isEmpty ? [] : plural.components(separatedBy: "|")) }
        static let names: [String: Name] = [
            "coffee": n("Kaffee", .m, "Kaffee", "Kaffee", "kaffee|kaffe|kafi|café", "kaffees"), "tea": n("Tee", .m, "Tee", "Tee", "tee", "tees"),
            "hotchocolate": n("heisse Schokolade", .f, "heisse Schokolade", "heisse Schokoladen", "heisse schokolade|heisse schoggi|schokolade|schoggi|kakao", "heisse schokoladen|heissen schokoladen|schokoladen|kakaos"),
            "lemonade": n("Limonade", .f, "Limonade", "Limonaden", "limonade|limo", "limonaden|limos"), "orangejuice": n("Orangensaft", .m, "Orangensaft", "Orangensäfte", "orangensaft|orangen saft|orange saft|o saft", "orangensäfte|orangen säfte"),
            "water": n("Wasser", .n, "Glas Wasser", "Gläser Wasser", "wasser|wasserglas|mineralwasser|mineral", "wassergläser"), "icecream": n("Glace", .f, "Glace", "Glacen", "glace|glacé|glasse|eis", "glacen|glaces|glacés"),
            "cookie": n("Guetzli", .n, "Guetzli", "Guetzli", "guetzli|guetsli|gützli|gutzli|guezli|gizli|keks|cookie|biscuit", "kekse|cookies|biscuits|guetzlis"),
            "bread": n("Brot", .n, "Brot", "Brote", "brot", "brote"), "roll": n("Brötli", .n, "Brötli", "Brötli", "brötli|brötchen|brödli|brötle|brötlein|semmel", "brötlis|semmeln"),
            "croissant": n("Gipfeli", .n, "Gipfeli", "Gipfeli", "gipfeli|gipfel|gipfele|kipferl|croissant|hörnchen", "gipfelis|croissants"), "pretzel": n("Brezel", .f, "Brezel", "Brezeln", "brezel|bretzel|breze|brezeli", "brezeln|bretzeln|brezen"),
            "cake": n("Kuchen", .m, "Stück Kuchen", "Stück Kuchen", "kuchen|schokoladenkuchen|kuchenstück|schoggikuchen|schokokuchen|torte", "kuchenstücke|torten"), "cupcake": n("Cupcake", .m, "Cupcake", "Cupcakes", "cupcake|cup cake|muffin", "cupcakes|cup cakes|muffins"),
            "doughnut": n("Donut", .m, "Donut", "Donuts", "donut|doughnut|donat", "donuts|doughnuts|donats"), "sandwich": n("Sandwich", .n, "Sandwich", "Sandwiches", "sandwich|eingeklemmtes", "sandwiches|sandwichs|sandwichen|eingeklemmte"),
            "apple": n("Apfel", .m, "Apfel", "Äpfel", "apfel", "äpfel|öpfel"), "banana": n("Banane", .f, "Banane", "Bananen", "banane", "bananen"), "orange": n("Orange", .f, "Orange", "Orangen", "orange", "orangen"),
            "carrot": n("Rüebli", .n, "Rüebli", "Rüebli", "rüebli|rübli|rüeble|rüblein|rübe|karotte|möhre", "rüeblis|rüben|karotten|möhren"), "tomato": n("Tomate", .f, "Tomate", "Tomaten", "tomate", "tomaten"), "egg": n("Ei", .n, "Ei", "Eier", "ei", "eier"),
            "milk": n("Milch", .f, "Flasche Milch", "Flaschen Milch", "milch|milchflasche", "milchflaschen"), "cheese": n("Käse", .m, "Stück Käse", "Stück Käse", "käse|käsestück|chäs", "käsestücke"),
            "applejuice": n("Apfelsaft", .m, "Apfelsaft", "Apfelsäfte", "apfelsaft|apfel saft|süssmost", "apfelsäfte"),
        ]
        static func of(_ g: Good) -> Name { names[g.id]! }
        static let numbers = ["null", "eins", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn", "zwanzig"]
        static func number(_ n: Int) -> String { numbers.indices.contains(n) ? numbers[n] : "\(n)" }
        /// «ein Glas Wasser», «eine Flasche Milch», «ein Stück Kuchen»: with a measure its gender counts.
        private static func ordered(_ g: Good) -> Gender { let n = of(g); return n.one.hasPrefix("Flasche ") ? .f : n.one.hasPrefix("Glas ") || n.one.hasPrefix("Stück ") ? .n : n.gender }
        private static func a(_ g: Gender) -> String { g == .m ? "einen" : g == .f ? "eine" : "ein" }
        static func phrase(_ g: Good, _ n: Int) -> String { n == 1 ? a(ordered(g)) + " " + of(g).one : n < 1 ? of(g).many : number(n) + " " + of(g).many }
        private static let counted: Set<String> = ["cookie", "roll", "croissant", "pretzel", "cupcake", "doughnut", "sandwich", "apple", "banana", "orange", "carrot", "tomato", "egg"]
        /// «keine Brötli», but «keinen Kaffee».
        static func none(_ g: Good) -> String { let n = of(g); return counted.contains(g.id) ? "keine " + n.many : "k" + a(n.gender) + " " + n.word }
        static func list(_ l: [Line]) -> String { let p = l.map { phrase($0.good, $0.n) }; return p.count < 2 ? p.first ?? "" : p.dropLast().joined(separator: ", ") + " und " + p.last! }

        static func words(_ t: String) -> [String] { t.lowercased().replacingOccurrences(of: "ß", with: "ss").split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        private static let spoken: [(words: [String], good: Good, plural: Bool)] = Good.all.flatMap { g in of(g).single.map { (words($0), g, false) } + of(g).plural.map { (words($0), g, true) } }
        private static func value(_ w: String) -> Int { ["ein", "eine", "einen", "einem", "einer", "es"].contains(w) ? w == "es" ? 0 : 1 : w == "zwo" ? 2 : numbers.dropFirst().firstIndex(of: w) ?? Int(w).flatMap { (1...most).contains($0) ? $0 : nil } ?? 0 }
        /// As in English; «noch ein» adds one.
        static func hear(_ t: String) -> Heard {
            var h = Heard(), w = words(t)[...], waiting = 0, adds = false, more = false
            while let first = w.first {
                if let m = spoken.filter({ w.starts(with: $0.words) }).max(by: { $0.words.count < $1.words.count }) {
                    let n = waiting > 0 ? waiting : m.plural ? -1 : 1
                    if let i = h.lines.firstIndex(where: { $0.good == m.good }) { h.lines[i].n = adds && h.lines[i].n > 0 ? min(most, h.lines[i].n + 1) : n } else { h.lines.append(Line(m.good, n)) }
                    waiting = 0; adds = false; more = false; w = w.dropFirst(m.words.count); continue
                }
                let v = value(first); if v > 0 { waiting = v; adds = more && v == 1 }; more = first == "noch"; if first == "bitte" { h.please = true }; w = w.dropFirst()
            }
            return h
        }
        static func bare(_ t: String) -> Int { hear(t).lines.isEmpty ? words(t).map(value).last { $0 > 0 } ?? 0 : 0 }

        static func complaint(_ d: [Diff]) -> String {
            guard let d = d.first else { return "" }
            if d.want == 0 { return "Ich habe \(none(d.good)) bestellt." }; if d.got == 0 { return "Und \(phrase(d.good, d.want)), bitte!" }; if d.got < 0 { return big(phrase(d.good, d.want)) + ", bitte." }
            return d.got > d.want ? "Nur \(phrase(d.good, d.want)), bitte." : "Ich möchte \(phrase(d.good, d.want)), bitte."
        }
        static func reply(_ m: Match, _ h: Heard, _ p: Place, part: Bool = false) -> String {
            if m == .exact { return (h.please ? "Gern! " : "") + "Bitte schön: \(list(h.lines))." }; if m == .nothing || h.lines.isEmpty { return "Wie bitte? Was möchtest du?" }
            let here = h.lines.filter { $0.good.place == p }; var out = h.lines.first { $0.good.place != p }.map { "Wir haben leider \(none($0.good))." } ?? ""; if here.isEmpty { return out }
            if out.isEmpty, m == .wrong, part { return big(list(here)) + ". Noch etwas?" }; if !out.isEmpty { out += " " }
            if let q = here.first(where: { $0.n < 0 }) { return out + "Wie viele \(of(q.good).many)?" }; return out + big(list(here)) + "?"
        }
        static func sentence(_ l: [Line]) -> String {
            let t = list(l), hi = ["Hallo! ", "Grüezi! ", "Guten Morgen! ", ""].randomElement()!; return hi + ["\(big(t)), bitte.", "Kann ich \(t) haben, bitte?", "Ich hätte gern \(t), bitte.", "Ich nehme \(t), bitte."].randomElement()!
        }
    }
}

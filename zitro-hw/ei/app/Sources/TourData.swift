import Foundation
import CoreLocation
import MapKit

/// One sight. `id`: its number in Wikidata, or «v:» and its name when only Wikivoyage knows it. `links`: in how many languages and sister projects it has a page, the measure of
/// its fame. `art`: its article in the German Wikipedia. `voy`: the travel guide Wikivoyage recommends it; `hours`, `price` and `about` are from there.
struct Sight: Codable, Equatable {
    var id: String, name: String, lat: Double, lon: Double, links = 1, kind = "ort", art: String? = nil, voy = false, town: String? = nil, hours: String? = nil, price: String? = nil, about: String? = nil
    var place: CLLocation { CLLocation(latitude: lat, longitude: lon) }
    var type: Kind { Kind.named(kind) }
}
/// Everything worth a trip around one place, kept on the egg: the list on the screen is chosen from it again and again without a request.
struct Area: Codable { var lat: Double, lon: Double, at: Date, wide = false, list: [Sight]; /* one of the two sources was silent */ var part: Bool? = nil; var place: CLLocation { CLLocation(latitude: lat, longitude: lon) } }
/// The way there by car. `gap`: metres between the end of the road and the sight. `guess`: from the straight line, no road was asked.
struct Way: Equatable { var mins: Double, km: Double, gap = 0.0, guess = true }
/// What the detail page tells. `tongue`: the language of the text. `pic`: only with a free licence, and then with its author.
struct Story { var text = "", tongue = "de", file: String?, pic: UIImage?, credit: String?, asked = false }

// ---------------------------------------------------------------- the sources
@MainActor enum TourData {
    static let radius = 25.0, wideRadius = 60.0
    private static func esc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
    nonisolated static func coarse(_ v: Double) -> Double { (v * 100).rounded() / 100 }

    // ---- Wikipedia's articles with their coordinates, through Wikidata, which knows for all languages what a thing is
    private static let out = #"(CONCAT(STRAFTER(STR(?i),"/Q"),"|",STR(ROUND(?a*10000)/10000),"|",STR(ROUND(?o*10000)/10000),"|",STR(?l),"|",?ts,"|",COALESCE(STRAFTER(STR(?u),"wiki/"),""),"|",?iLabel) AS ?r)"#
    // without what is gone, and what was given up before it was built
    private static let rest = #"?i p:P625/psv:P625 ?n . ?n wikibase:geoLatitude ?a ; wikibase:geoLongitude ?o . FILTER NOT EXISTS { ?i wdt:P576|wdt:P3999 ?e } FILTER NOT EXISTS { ?i wdt:P5817 wd:Q30108381 } OPTIONAL { ?u schema:about ?i ; schema:isPartOf <https://de.wikipedia.org/> } SERVICE wikibase:label { bd:serviceParam wikibase:language "de,en,fr,it,mul" . ?i rdfs:label ?iLabel }"#
    /// Municipalities, quarters, stations, railway lines, rivers, companies, battles: left out at the source, they would be most of the answer.
    private static let dull = "70208|55488|484170|685309|532|123705|54935504|4022|19644586|1339195|178561|253019|728937|22808404|486972|11183787|484652|4830453|43229"
    static func around(_ lat: Double, _ lon: Double, wide: Bool) -> String {
        #"SELECT \#(out) WHERE { { SELECT ?i ?l (GROUP_CONCAT(DISTINCT STRAFTER(STR(?t),"/Q");separator=" ") AS ?ts) WHERE { hint:Query hint:optimizer "None". SERVICE wikibase:around { ?i wdt:P625 ?c . bd:serviceParam wikibase:center "Point(\#(lon) \#(lat))"^^geo:wktLiteral ; wikibase:radius "\#(Int(wide ? wideRadius : radius))" . } ?i wikibase:sitelinks ?l . FILTER(?l >= \#(wide ? 15 : 3)) ?i wdt:P31 ?t . } GROUP BY ?i ?l HAVING(!REGEX(?ts,"\\b(\#(dull))\\b")) ORDER BY DESC(?l) LIMIT 400 } \#(rest) }"#
    }
    static func these(_ ids: [String]) -> String {
        // without the hint the service plans another order and runs into its time limit
        #"SELECT \#(out) WHERE { hint:Query hint:optimizer "None" . { SELECT ?i ?l (GROUP_CONCAT(DISTINCT STRAFTER(STR(?t),"/Q");separator=" ") AS ?ts) WHERE { VALUES ?i { \#(ids.map { "wd:" + $0 }.joined(separator: " ")) } ?i wikibase:sitelinks ?l ; wdt:P31 ?t . } GROUP BY ?i ?l } \#(rest) }"#
    }
    private static func sparql(_ q: String, _ egg: Egg) async throws -> [(Sight, Bool)] { rows(try await egg.net.json("https://query.wikidata.org/sparql?format=json&query=" + esc(q))) }
    /// True beside a sight: its class is one of ours. The others only count when the travel guide names them.
    nonisolated static func rows(_ j: [String: Any]) -> [(Sight, Bool)] {
        var seen = Set<String>(); return (((j["results"] as? [String: Any])?["bindings"] as? [[String: Any]]) ?? []).compactMap { (b: [String: Any]) -> (Sight, Bool)? in
            guard let r = (b["r"] as? [String: Any])?["value"] as? String else { return nil }; let p = r.split(separator: "|", maxSplits: 6, omittingEmptySubsequences: false).map(String.init)
            guard p.count == 7, let a = Double(p[1]), let o = Double(p[2]), seen.insert(p[0]).inserted else { return nil }
            let art = p[5].isEmpty ? nil : p[5].removingPercentEncoding?.replacingOccurrences(of: "_", with: " "), k = Kind.of(classes: p[4].split(separator: " ").map(String.init))
            let name = String(short(art ?? p[6]).prefix(80)); guard !name.isEmpty, name.firstMatch(of: /^Q\d+$/) == nil else { return nil }
            return (Sight(id: "Q" + p[0], name: name, lat: a, lon: o, links: Int(p[3]) ?? 1, kind: k?.id ?? "ort", art: art), k != nil) }
    }
    /// «Jesuitenkirche (Luzern)» without the brackets, «Vindonissa, keltisches Oppidum …» without the explanation.
    nonisolated static func short(_ t: String) -> String { var s = t.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression).replacingOccurrences(of: "ß", with: "ss"); if s.count > 24, let i = s.firstIndex(of: ","), s.distance(from: s.startIndex, to: i) > 5 { s = String(s[..<i]) }; return s.trimmingCharacters(in: .whitespaces) }

    // ---- the travel guide Wikivoyage: what its authors recommend around here
    /// One entry of the guide: {{vCard|type=castle|name=…|wikidata=Q…|lat=…|hours=…}}
    struct Card { var name = "", type = "", id: String?, lat: Double?, lon: Double?, hours: String?, price: String?, about: String?, page = "" }
    nonisolated static func cards(_ text: String, page: String) -> [Card] {
        // on bytes: half a megabyte letter by letter takes a phone many seconds
        let b = Array(text.utf8), n = b.count, open = UInt8(ascii: "{"), close = UInt8(ascii: "}"), sq = UInt8(ascii: "["), qs = UInt8(ascii: "]"), bar = UInt8(ascii: "|"), eq = UInt8(ascii: "="), nl = UInt8(ascii: "\n")
        func str(_ r: Range<Int>) -> String { String(decoding: b[r], as: UTF8.self) }
        var l: [Card] = [], skip = false, i = 0
        while i + 1 < n {
            // a heading of the second level
            if b[i] == eq, b[i + 1] == eq, i == 0 || b[i - 1] == nl, i + 2 < n, b[i + 2] != eq { var e = i; while e < n, b[e] != nl { e += 1 }; skip = str(i..<e).firstMatch(of: /Unterkunft|Nachtleben|Anreise|Mobilität|Gesundheit|Lernen|Sicherheit|Praktisch|Einkaufen|Arbeiten/) != nil; i = e; continue }
            guard b[i] == open, b[i + 1] == open else { i += 1; continue }; var j = i + 2; while j < n, b[j] == 32 || b[j] == nl { j += 1 }; let word = str(j..<min(n, j + 6)).lowercased(); guard word.hasPrefix("vcard") || word == "marker" else { i += 2; continue }
            // the end of the entry and its fields; brackets may lie inside
            var depth = 1, from = j, fields: [Range<Int>] = []
            while j < n, depth > 0 {
                let two = j + 1 < n; if two, b[j] == open && b[j + 1] == open || b[j] == sq && b[j + 1] == sq { depth += 1; j += 2; continue }
                if two, b[j] == close && b[j + 1] == close || b[j] == qs && b[j + 1] == qs { depth -= 1; if depth == 0 { fields.append(from..<j) }; j += 2; continue }
                if b[j] == bar, depth == 1 { fields.append(from..<j); from = j + 1 }; j += 1
            }
            i = j; if skip { continue }
            var f: [String: String] = [:]; for r in fields { if let e = b[r].firstIndex(of: eq) { let k = str(r.lowerBound..<e).trimmingCharacters(in: .whitespacesAndNewlines).lowercased(); guard ["name", "type", "wikidata", "lat", "long", "hours", "price", "description"].contains(k) else { continue }; let v = plain(str(e + 1..<r.upperBound).trimmingCharacters(in: .whitespacesAndNewlines)); if !v.isEmpty { f[k] = v } } }
            guard let name = f["name"] else { continue }; let id = f["wikidata"].flatMap { $0.wholeMatch(of: /Q\d+/) != nil ? $0 : nil }, a = f["lat"].flatMap(Double.init), o = f["long"].flatMap(Double.init)
            func cut(_ k: String, _ n: Int) -> String? { f[k].map { String($0.prefix(n)) } }                         // foreign text: none of it longer than it needs to be
            l.append(Card(name: String(name.prefix(80)), type: (f["type"] ?? "").lowercased(), id: id, lat: o == nil ? nil : a, lon: a == nil ? nil : o, hours: cut("hours", 120), price: cut("price", 120), about: cut("description", 1000), page: String(page.prefix(80))))
        }
        return l
    }
    /// Without the marks of the wiki.
    nonisolated static func plain(_ t: String) -> String {
        if !t.contains(where: { "[{<'&ß\n".contains($0) }), !t.contains("  ") { return t.trimmingCharacters(in: .whitespaces) }                  // most fields: eleven patterns for each of thousands took twenty seconds
        var s = t; for (a, b) in [(#"(?s)<ref.*?(</ref>|/>)"#, ""), (#"<[^>]+>"#, " "), (#"\[\[[^\]|]*\|([^\]]*)\]\]"#, "$1"), (#"\[\[([^\]]*)\]\]"#, "$1"), (#"\[https?://\S+\s*([^\]]*)\]"#, "$1"), (#"\{\{[^{}]*\}\}"#, " "), ("'{2,}", ""), ("&nbsp;|&#x202F;|&thinsp;", " "), ("&ndash;", "–"), ("ß", "ss"), (#"\s+"#, " ")] { s = s.replacingOccurrences(of: a, with: b, options: .regularExpression) }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// The kind, as the guide names it; nil: nothing to look at.
    nonisolated static func kind(_ type: String, _ name: String) -> String? {
        let n = name.lowercased(); if ["tierpark", "wildpark", "zoo "].contains(where: { (n + " ").contains($0) }) { return "zoo" }; if n.contains("altstadt") { return "altstadt" }
        switch type.components(separatedBy: ",")[0].trimmingCharacters(in: .whitespaces) {
        case "castle", "château", "chateau", "palace", "manor", "stately home": return "burg"; case "ruins": return "ruine"; case "fort", "fortress", "city wall": return "festung"
        case "museum", "gallery", "panorama": return "museum"; case "church", "chapel", "cathedral", "basilica": return "kirche"; case "monastery", "abbey": return "kloster"; case "synagogue": return "synagoge"; case "mosque": return "moschee"; case "temple": return "tempel"
        case "tower", "gate": return "wehrturm"; case "viewpoint", "view": return "aussicht"; case "bridge": return "bruecke"; case "park": return "park"; case "garden", "botanical garden": return "garten"; case "zoo", "aquarium": return "zoo"; case "amusement park": return "freizeit"
        case "mountain": return "berg"; case "lake": return "see"; case "waterfall": return "wasserfall"; case "cave": return "hoehle"; case "valley", "gorge": return "schlucht"; case "monument", "memorial", "artwork", "statue", "sculpture": return "denkmal"; case "well", "fountain": return "brunnen"
        case "archaeological site", "archeological site": return "fund"; case "mill": return "muehle"; case "observatory", "planetarium": return "sternwarte"; case "funicular", "cableway": return "bahn"; case "restaurant", "gasthaus", "cafe", "café", "eat": return "lokal"; case "winery": return "wein"; case "brewery": return "brauerei"
        case "see", "building", "house", "square", "town hall", "historical building", "attraction": return "ort"; default: return nil }
    }
    private static func guide(_ lat: Double, _ lon: Double, _ egg: Egg) async throws -> [Card] {
        // a server for the egg would hand over only the entries, some 9 KB
        let j = try await egg.net.json("https://de.wikivoyage.org/w/api.php?action=query&generator=search&gsrsearch=\(esc("nearcoord:30km,\(lat),\(lon)"))&gsrlimit=50&gsrnamespace=0&prop=revisions&rvprop=content&rvslots=main&format=json&formatversion=2", asText: 9000)
        let texts = (((j["query"] as? [String: Any])?["pages"] as? [[String: Any]]) ?? []).compactMap { p -> (String, String)? in ((((p["revisions"] as? [[String: Any]])?.first?["slots"] as? [String: Any])?["main"] as? [String: Any])?["content"] as? String).map { ($0, p["title"] as? String ?? "") } }
        return await Task.detached { texts.flatMap { cards($0.0, page: $0.1) } }.value                 // half a megabyte of text, beside the screen
    }
    nonisolated static func plainName(_ s: String) -> String { String(short(s).lowercased().filter { $0.isLetter || $0.isNumber }) }

    /// Both sources as one list: what the guide recommends gets its opening hours and counts more; what only the guide knows comes in if it says where.
    nonisolated static func join(_ rows: [(Sight, Bool)], _ cards: [Card]) -> [Sight] {
        var all: [String: Sight] = [:], ours = Set<String>(), names: [String: String] = [:]; for (s, known) in rows { all[s.id] = s; if known { ours.insert(s.id) }; names[plainName(s.name)] = s.id }
        for c in cards { let k = kind(c.type, c.name); var id = c.id.flatMap { all[$0] == nil ? nil : $0 }
            if id == nil, let n = names[plainName(c.name)], let s = all[n], c.lat == nil || s.place.distance(from: CLLocation(latitude: c.lat!, longitude: c.lon!)) < 400 { id = c.lat == nil && !known(c, s) ? nil : n }
            if let id, var s = all[id] { guard ours.contains(id) || k != nil && k != "lokal" else { continue }; if !ours.contains(id) { s.kind = k!; ours.insert(id) } else if s.kind == "denkmal" || s.kind == "festung", k == "museum" { s.kind = "museum" }
                s.voy = true; s.town = s.town ?? c.page; s.hours = s.hours ?? c.hours; s.price = s.price ?? c.price; s.about = s.about ?? c.about; all[id] = s; continue }
            guard let k, let a = c.lat, let o = c.lon, !c.name.isEmpty else { continue }; let v = "v:" + plainName(c.name); all[v] = Sight(id: v, name: short(c.name), lat: a, lon: o, links: 2, kind: k, voy: true, town: c.page, hours: c.hours, price: c.price, about: c.about); ours.insert(v)
        }
        return all.values.filter { ours.contains($0.id) }.sorted { ($0.links, $0.id) > ($1.links, $1.id) }
    }
    /// Without a place in the guide the name alone has to do; «Stadtkirche» or «Rathaus» are in every town.
    private nonisolated static func known(_ c: Card, _ s: Sight) -> Bool { s.art?.contains(c.page) == true || c.name.count > 11 && !["stadtkirche", "pfarrkirche", "heimatmuseum", "ortsmuseum", "stadtmuseum", "historischesmuseum"].contains(where: plainName(c.name).hasSuffix) }

    static func load(_ p: CLLocation, wide: Bool, _ egg: Egg) async throws -> Area {
        let la = coarse(p.coordinate.latitude), lo = coarse(p.coordinate.longitude); var l: [(Sight, Bool)] = [], c: [Card] = [], wrong: Error?
        async let index = sparql(around(la, lo, wide: wide), egg); async let trips = wide ? [] : guide(la, lo, egg)
        do { l = try await index } catch { wrong = error }; do { c = try await trips } catch { wrong = wrong ?? error }; if l.isEmpty, c.isEmpty { throw wrong ?? EggError.empty }
        let have = Set(l.map(\.0.id)), miss = Array(Set(c.filter { let k = kind($0.type, $0.name); return k != nil && k != "lokal" }.compactMap(\.id)).subtracting(have)).sorted().prefix(150)
        if !miss.isEmpty, let m = try? await sparql(these(Array(miss)), egg) { l += m.filter { $0.0.place.distance(from: p) < 45_000 } }
        return Area(lat: la, lon: lo, at: Date(), wide: wide, list: join(l, c), part: wrong == nil ? nil : true)
    }

    // ---- the words and the picture
    /// The beginnings of the articles of several sights in one request.
    static func stories(_ l: [Sight], _ egg: Egg, in tongue: String = "de", titles: [String: String]? = nil) async throws -> [String: Story] {
        let t = titles ?? Dictionary(l.compactMap { s in s.art.map { (s.id, $0) } }, uniquingKeysWith: { a, _ in a }); guard !t.isEmpty else { return [:] }
        let j = try await egg.net.json("https://\(tongue).wikipedia.org/w/api.php?action=query&prop=extracts|pageimages&exintro=1&explaintext=1&exlimit=20&piprop=name&redirects=1&format=json&formatversion=2&titles=\(t.values.map(esc).joined(separator: "|"))".replacingOccurrences(of: "|", with: "%7C"))
        return read(j, t, tongue)
    }
    nonisolated static func read(_ j: [String: Any], _ titles: [String: String], _ tongue: String) -> [String: Story] {
        guard let q = j["query"] as? [String: Any] else { return [:] }; var to: [String: String] = [:]; for k in ["normalized", "redirects"] { for r in q[k] as? [[String: Any]] ?? [] { if let a = r["from"] as? String, let b = r["to"] as? String { to[a] = b } } }
        var d: [String: Story] = [:]; let pages = q["pages"] as? [[String: Any]] ?? []
        for (id, t) in titles { var n = t; for _ in 0..<3 { n = to[n] ?? n }; guard let p = pages.first(where: { $0["title"] as? String == n }), let x = p["extract"] as? String else { continue }; d[id] = Story(text: tidy(x), tongue: tongue, file: (p["pageimage"] as? String).flatMap { f in ["logo", "wappen", "karte", "map", ".svg"].contains { f.lowercased().contains($0) } ? nil : f }) }
        return d
    }
    /// Whole sentences up to about `most` letters, without phonetics and empty brackets.
    nonisolated static func tidy(_ t: String, most: Int = 700) -> String {
        var s = t; for (a, b) in [(#"\[[^\]]*\]"#, ""), (#"\((?:[^()]|\([^()]*\))*\)"#, ""), ("ß", "ss"), (#"\s+"#, " "), (#"\s+([,.;:])"#, "$1")] { s = s.replacingOccurrences(of: a, with: b, options: .regularExpression) }
        var out = ""; for x in sentences(s) { if !out.isEmpty, out.count + x.count > most { break }; out += (out.isEmpty ? "" : " ") + x }; return String(out.prefix(1200))
    }
    /// «am 10. August» and «St. Peter» do not end a sentence.
    nonisolated static func sentences(_ s: String) -> [String] {
        var l: [String] = [], from = s.startIndex; for m in s.matches(of: /[\p{L})«»"]{3,}[.!?]\s+(?=[\p{Lu}«"„\d])/) { l.append(s[from..<m.range.upperBound].trimmingCharacters(in: .whitespaces)); from = m.range.upperBound }
        let r = s[from...].trimmingCharacters(in: .whitespaces); if !r.isEmpty { l.append(r) }; return l
    }
    /// A sight without a German article: the short German description of Wikidata, or the article in another language.
    static func abroad(_ s: Sight, _ egg: Egg) async throws -> Story? {
        guard s.id.hasPrefix("Q") else { return nil }
        let j = try await egg.net.json("https://www.wikidata.org/w/api.php?action=wbgetentities&ids=\(s.id)&props=sitelinks%7Cdescriptions&languages=de&sitefilter=enwiki%7Cfrwiki%7Citwiki&format=json"), e = (j["entities"] as? [String: Any])?[s.id] as? [String: Any], l = e?["sitelinks"] as? [String: Any] ?? [:]
        for w in ["en", "fr", "it"] { if let t = (l[w + "wiki"] as? [String: Any])?["title"] as? String, var y = try await stories([], egg, in: w, titles: [s.id: t])[s.id] {
            if let d = ((e?["descriptions"] as? [String: Any])?["de"] as? [String: Any])?["value"] as? String { y.text = d.prefix(1).uppercased() + d.dropFirst() + "."; y.tongue = "de" }; return y } }
        return nil
    }
    /// The picture from Wikimedia Commons with its author and licence; without both there is none.
    static func picture(_ file: String, _ egg: Egg) async throws -> (UIImage, String)? {
        let j = try await egg.net.json("https://commons.wikimedia.org/w/api.php?action=query&prop=imageinfo&iiprop=url%7Cextmetadata&iiurlwidth=500&iiextmetadatafilter=Artist%7CLicenseShortName%7CAttribution&format=json&formatversion=2&titles=\(esc("File:" + file))", asText: 400)
        guard let i = (((j["query"] as? [String: Any])?["pages"] as? [[String: Any]])?.first?["imageinfo"] as? [[String: Any]])?.first, let u = i["thumburl"] as? String, let c = credit(i["extmetadata"] as? [String: Any] ?? [:]), let im = UIImage(data: try await egg.net.get(u)) else { return nil }; return (im, c)
    }
    nonisolated static func credit(_ m: [String: Any]) -> String? {
        func v(_ k: String) -> String? { ((m[k] as? [String: Any])?["value"] as? String).map { plain($0.replacingOccurrences(of: "&amp;", with: "&")) }.flatMap { $0.isEmpty ? nil : String($0.prefix(60)) } }
        guard let l = v("LicenseShortName"), let a = v("Attribution") ?? v("Artist"), l.firstMatch(of: /(?i)^(cc|public|pd|gemeinfrei|fal|gfdl|attribution|copyrighted free)/) != nil else { return nil }
        let who = a.replacingOccurrences(of: #"(?i)^(photo(graph)?( by)?|foto( von)?)[: ]+|\s*\([^)]*\)"#, with: "", options: .regularExpression); return (who.count > 28 ? who.prefix(26).trimmingCharacters(in: .whitespaces) + "…" : who) + ", " + (l.lowercased().hasPrefix("public") ? "gemeinfrei" : l)
    }
}

// ---------------------------------------------------------------- which five
enum TourRank {
    /// Interests to choose from: id, emoji, name, and the words they are known by.
    static let wishes: [(id: String, emoji: String, name: String, words: Set<String>)] = [
        ("burg", "🏰", "Burgen", ["burg", "burgen", "schloss", "schlösser", "ruine", "ruinen", "festung", "festungen"]), ("aussicht", "🏔️", "Aussicht", ["aussicht", "aussichten", "aussichtspunkt", "aussichtspunkte", "aussichtsturm", "aussichtstürme", "berg", "berge", "gipfel", "pass", "pässe"]),
        ("natur", "🌳", "Natur", ["natur", "see", "seen", "wasserfall", "wasserfälle", "schlucht", "schluchten", "höhle", "höhlen", "park", "parks", "garten", "gärten", "gletscher"]), ("museum", "🏛️", "Museum", ["museum", "museen", "ausstellung", "ausstellungen"]),
        ("kirche", "⛪", "Kirchen", ["kirche", "kirchen", "kloster", "klöster", "kathedrale", "münster", "kapelle", "kapellen"]), ("kinder", "🧸", "Kinder", ["kinder", "kindern", "kind", "familie", "familien", "zoo", "zoos", "tierpark", "tierparks", "freizeitpark"]),
        ("technik", "⚙️", "Technik", ["technik", "brücke", "brücken", "bergbahn", "bergbahnen", "kraftwerk", "kraftwerke", "staumauer", "staumauern", "sternwarte"]), ("essen", "🍽️", "Essen", ["essen", "regional", "regionales", "restaurant", "restaurants", "einkehren", "weingut", "brauerei"]),
        ("kurios", "🗿", "Kurios", ["kurios", "kurioses", "verrücktes", "ungewöhnliches", "spezielles", "denkmal", "denkmäler", "statue", "statuen", "altstadt"])]
    static func bearing(_ a: CLLocation, _ b: CLLocation) -> Double { let p = a.coordinate, q = b.coordinate, x = (q.longitude - p.longitude) * cos((p.latitude + q.latitude) / 2 * .pi / 180), y = q.latitude - p.latitude; let d = atan2(x, y) * 180 / .pi; return d < 0 ? d + 360 : d }
    /// From -180 (left) to 180 (right).
    static func turn(_ course: Double, _ to: Double) -> Double { let d = (to - course + 540).truncatingRemainder(dividingBy: 360) - 180; return d }
    /// Minutes by car from the straight line: roads are a good third longer, and short ways are slow.
    static func guess(_ metres: Double) -> Way { let km = metres / 1000, v = km < 5 ? 32.0 : km < 15 ? 48 : km < 35 ? 60 : 72; return Way(mins: 2 + km * 1.35 / v * 60, km: km * 1.35) }
    /// How good a sight is now: its fame, the word of the travel guide, and every 18 minutes of driving cost as much as being known a third as well.
    static func score(_ s: Sight, _ w: Way, from p: CLLocation, course: Double?, wish: Set<String>, far: Bool = false, month: Int = Calendar.current.component(.month, from: Date())) -> Double {
        var v = log(Double(max(1, min(s.links, 60)))) + (s.voy ? 1 : 0) - (s.art == nil ? 0.5 : 0) - w.mins / (far ? 45 : 18) - min(1.2, w.gap / 1000 * 0.45); let asked = !wish.isDisjoint(with: s.type.tags)
        switch s.kind { case "berg": v -= s.links >= 25 ? 0.4 : 2; case "see": v -= 1; case "kraftwerk": v -= asked ? 0 : 1.6; case "pass": v -= month < 6 || month > 10 ? 1.8 : 0.5; case "kirche", "bruecke": v -= 0.3; case "schutz": v -= 1; case "mauer": v -= 0.4; case "ort": v -= 0.5; default: break }
        if !far { v -= max(0, w.mins - 25) / 10 }                                                                     // «soon» ends somewhere
        if let c = course { v -= (1 - cos(turn(c, bearing(p, s.place)) * .pi / 180)) * 0.6 }                 // what lies behind would mean turning round
        return v
    }
    /// The best `n`. Every further one of the same sort counts less; with one interest the kinds within it take turns, so that «Aussicht» is not five passes.
    static func best(_ l: [(Sight, Double)], _ n: Int, wish: Set<String>, cost: Double = 0.5) -> [Sight] {
        var out: [Sight] = [], count: [String: Int] = [:], left = l.sorted { ($0.1, $0.0.id) > ($1.1, $1.0.id) }; func sort(_ s: Sight) -> String { wish.count == 1 ? s.kind : s.type.tags.first { wish.isEmpty || wish.contains($0) } ?? s.kind }
        while out.count < n, let (s, _) = left.max(by: { $0.1 - cost * Double(count[sort($0.0), default: 0]) < $1.1 - cost * Double(count[sort($1.0), default: 0]) }) {
            left.removeAll { $0.0.id == s.id || $0.0.place.distance(from: s.place) < 60 && $0.0.name.hasPrefix(s.name.prefix(5)) }; count[sort(s), default: 0] += 1; out.append(s)
        }
        return out
    }
    static func fits(_ s: Sight, _ wish: Set<String>) -> Bool { wish.isEmpty ? !s.type.tags.contains("essen") : !wish.isDisjoint(with: s.type.tags) }
}

/// Driving times from Apple's maps, a few at once and remembered: no more than 50 a minute are allowed.
@MainActor final class TourWays {
    private var known: [String: Way?] = [:], paused = Date.distantPast
    /// Apple did not answer for all of the last ones: some times are guessed, and summits and passes are missing.
    private(set) var patchy = false
    func ways(_ p: CLLocation, _ l: [Sight]) async -> [String: Way] {
        patchy = false; var w: [String: Way] = [:], i = 0; while i < l.count { let part = l[i..<min(i + 4, l.count)]; await withTaskGroup(of: (String, Way?).self) { g in for s in part { g.addTask { await (s.id, self.way(p, s)) } }; for await (k, v) in g { w[k] = v } }; i += 4 }; return w
    }
    /// nil: no road leads there. Both ends are rounded as everywhere, which makes a minute or two of difference.
    private func way(_ p: CLLocation, _ s: Sight) async -> Way? {
        // without a road nobody knows whether a pass is open or how far from a summit or a mountain lake the road ends
        let high = ["pass", "berg", "gletscher", "see"].contains(s.kind), g = high ? nil : TourRank.guess(p.distance(from: s.place)); let la = TourData.coarse(p.coordinate.latitude), lo = TourData.coarse(p.coordinate.longitude), k = "\(la) \(lo) \(s.id)"; if let w = known[k] { return w }; guard paused < Date() else { patchy = true; return g }
        let r = MKDirections.Request(); r.source = MKMapItem(location: CLLocation(latitude: la, longitude: lo), address: nil); r.destination = MKMapItem(location: s.place, address: nil); r.transportType = .automobile
        do { guard let x = try await MKDirections(request: r).calculate().routes.first, x.polyline.pointCount > 0 else { return g }
            let c = x.polyline.points()[x.polyline.pointCount - 1].coordinate, w = Way(mins: max(1, x.expectedTravelTime / 60), km: x.distance / 1000, gap: CLLocation(latitude: c.latitude, longitude: c.longitude).distance(from: s.place), guess: false); if known.count > 300 { known = [:] }; known[k] = .some(w); return w
        } catch { let c = (error as? MKError)?.code; if c == .directionsNotFound { known[k] = .some(nil); return nil }; patchy = true; if c == .loadingThrottled { paused = Date().addingTimeInterval(60) }; return g }
    }
}

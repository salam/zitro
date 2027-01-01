import Foundation

/// One question of a form, made from a JSON Schema. The path says where the answer belongs.
struct McpField: Equatable {
    struct Pick: Equatable { let value: Js, title: String }
    enum Kind: Equatable { case text, number(whole: Bool), yesNo, pick([Pick]), many([Pick]), words, day, moment, time, cannot }
    let path: [String], title: String, group: String, about: String, kind: Kind
    let needs: [Bool]                                // for every step of the path: must it be there?
    var schema: Js = [:], standard: Js?, nullable = false
    /// Whether everything above it must be there too.
    var needed: Bool { needs.allSatisfy { $0 } }
    /// A question for a password. The egg never passes one on.
    var secret: Bool { let t = McpText.bare(path.last! + title); return ["passwor", "passphrase", "kennwort", "apikey", "secret", "accesstoken", "pincode", "privatekey", "kreditkart", "creditcard", "cvv", "cvc", "iban"].contains { t.contains($0) } || ["pin", "token"].contains(McpText.bare(path.last!)) || ["pin", "token"].contains(McpText.bare(title)) || schema["format"]?.string == "password" }
}
enum McpForm {
    // ---- reading a schema
    /// Follows `$ref` inside the same document only (never into the net), joins `allOf`, and drops the "or nothing" of `anyOf`.
    static func flat(_ s: Js, _ root: Js, _ deep: Int = 0) -> (Js, null: Bool) {
        guard deep < 12, s.pairs != nil else { return (s, false) }; var s = s, null = false
        if let r = s["$ref"]?.string {
            guard r == "#" || r.hasPrefix("#/") else { return (["x-cannot": true], false) }; var j: Js? = root
            for k in r.dropFirst(2).split(separator: "/") { let k = (String(k).removingPercentEncoding ?? String(k)).replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~"); j = j?[k] ?? Int(k).flatMap { i in j?.list.flatMap { i < $0.count ? $0[i] : nil } } }
            guard let j else { return (["x-cannot": true], false) }; var (o, n) = flat(j, root, deep + 1); for p in s.pairs! where p.k != "$ref" { o = o.with(p.k, p.v) }; s = o; null = n
        }
        if let l = s["allOf"]?.list { var o = s.with("allOf", nil); for x in l { let (f, _) = flat(x, root, deep + 1); for p in f.pairs ?? [] { if p.k == "properties", let old = o["properties"] { var q = old; for y in p.v.pairs ?? [] { q = q.with(y.k, y.v) }; o = o.with(p.k, q) } else if p.k == "required", let old = o["required"]?.list { o = o.with(p.k, .arr(old + (p.v.list ?? []))) } else if o[p.k] == nil { o = o.with(p.k, p.v) } } }; s = o }
        for k in ["anyOf", "oneOf"] { if let l = s[k]?.list {
            let all = l.prefix(300).map { flat($0, root, deep + 1) }, rest = all.filter { $0.0["type"]?.string != "null" }; if rest.count < all.count || all.contains(where: \.null) { null = true }; if rest.allSatisfy({ $0.0["const"] != nil }) { if rest.count < all.count { s = s.with(k, .arr(rest.map(\.0))) }; continue }
            // one way left, or the simplest one of several: a single text instead of a list of texts
            guard let b = rest.count == 1 ? rest[0].0 : ["string", "number", "integer", "boolean", "array"].lazy.compactMap({ t in rest.first { $0.0["type"]?.string == t }?.0 }).first else { return (s.with("x-cannot", true), null) }; var o = s.with(k, nil); for p in b.pairs ?? [] where o[p.k] == nil { o = o.with(p.k, p.v) }; s = o } }
        if let l = s["type"]?.list { let t = l.compactMap(\.string); if t.contains("null") { null = true }; if let b = ["string", "number", "integer", "boolean", "array", "object"].first(where: { t.contains($0) }) { s = s.with("type", .str(b)) } }
        return (s, null)
    }
    private static func picks(_ s: Js) -> [McpField.Pick]? {
        func name(_ v: Js) -> String { v.string.map { McpText.line($0, 80) } ?? (v.bool.map { $0 ? "Ja" : "Nein" } ?? v.text) }
        if let l = (s["oneOf"] ?? s["anyOf"])?.list, !l.isEmpty, l.allSatisfy({ $0["const"] != nil }) { return l.prefix(300).map { .init(value: $0["const"]!, title: McpText.line($0["title"]?.string ?? name($0["const"]!), 80)) } }
        if let l = s["enum"]?.list { let n = s["enumNames"]?.list; return l.prefix(300).enumerated().filter { !$1.isNull }.map { i, v in .init(value: v, title: n.flatMap { i < $0.count ? $0[i].string : nil }.map { McpText.line($0, 80) } ?? name(v)) } }
        return nil
    }
    static let mostFields = 40
    /// All questions of a tool: what it needs first, then the rest. Objects inside are laid out flat with their name as heading.
    static func fields(_ schema: Js) -> [McpField] {
        var l: [McpField] = []
        func walk(_ s: Js, _ path: [String], _ needs: [Bool], _ group: String, _ deep: Int) {
            let must = Set((s["required"]?.list ?? []).compactMap(\.string)), all = s["properties"]?.pairs ?? []
            for p in all where l.count < mostFields {
                let (f, null) = flat(p.v, schema), t = f["type"]?.string, at = path + [p.k], n = needs + [must.contains(p.k)]; if f["const"] != nil, f["oneOf"] == nil { continue }
                let title = McpTool.label(f["title"]?.string ?? p.v["title"]?.string, p.k)
                if t == "object" || t == nil && f["properties"] != nil, !(f["properties"]?.pairs ?? []).isEmpty, deep < 4 { walk(f, at, n, all.count == 1 && path.isEmpty ? "" : title, deep + 1); continue }        // a single wrapper ("params") is no heading
                l.append(McpField(path: at, title: title, group: group, about: McpText.clean((p.v["description"] ?? f["description"])?.string ?? "", 600), kind: kind(f, schema), needs: n, schema: f, standard: f["default"].flatMap { $0.isNull ? nil : $0 }, nullable: null))
            }
        }
        walk(flat(schema, schema).0, [], [], "", 0); return l.filter(\.needed) + l.filter { !$0.needed }
    }
    private static func kind(_ s: Js, _ root: Js) -> McpField.Kind {
        if s["x-cannot"] != nil { return .cannot }; if let p = picks(s) { return p.isEmpty ? .cannot : .pick(p) }
        switch s["type"]?.string {
        case "boolean": return .yesNo; case "integer": return .number(whole: true); case "number": return .number(whole: false)
        case "string", nil: if s["type"] == nil, s["items"] != nil || s["additionalProperties"] != nil { return .cannot }; switch s["format"]?.string { case "date": return .day; case "date-time": return .moment; case "time": return .time; default: return .text }
        case "array": guard let i = s["items"].map({ flat($0, root).0 }) else { return .words }; if let p = picks(i) { return p.isEmpty ? .cannot : .many(p) }; return i["type"]?.string == "string" ? .words : .cannot
        default: return .cannot }
    }

    // ---- the answers
    static func get(_ a: Js, _ path: [String]) -> Js? { var j: Js? = a; for k in path { j = j?[k] }; return j }
    /// Sets or (nil) removes an answer; an object that becomes empty goes too.
    static func put(_ a: Js, _ path: [String], _ v: Js?) -> Js { guard let k = path.first else { return v ?? [:] }; if path.count == 1 { return a.with(k, v) }; let n = put(a[k] ?? [:], Array(path.dropFirst()), v); return a.with(k, n.pairs?.isEmpty ?? true ? nil : n) }
    /// What is fixed or must be there even if nobody is asked: constants, defaults of needed fields, and the empty wrapper of an object that only has optional fields.
    static func begin(_ schema: Js, all: Bool = false) -> Js {
        func fill(_ s: Js, _ must: Bool, _ deep: Int) -> Js? {
            guard let p = s["properties"]?.pairs, deep < 5 else { return must ? [:] : nil }; var o: Js = [:]; let req = Set((s["required"]?.list ?? []).compactMap(\.string))
            for x in p { let f = flat(x.v, schema).0, r = req.contains(x.k); if let c = f["const"], f["oneOf"] == nil { if r { o = o.with(x.k, c) } } else if f["properties"] != nil || f["type"]?.string == "object" { if r || all, let v = fill(f, r, deep + 1) { o = o.with(x.k, v) } } else if r || all, let d = f["default"], !d.isNull { o = o.with(x.k, d) } }
            return must || !(o.pairs ?? []).isEmpty ? o : nil }
        return fill(flat(schema, schema).0, true, 0) ?? [:]
    }
    /// The first question without which the service cannot work: needed itself, or needed because its neighbours are filled in.
    static func missing(_ l: [McpField], _ a: Js) -> McpField? { l.first { f in get(a, f.path) == nil && f.needs.indices.allSatisfy { i in f.needs[i] || i < f.path.count - 1 && get(a, Array(f.path.prefix(i + 1))) != nil } } }

    // ---- checking
    /// Whether a value fits its schema; nil: yes. Small, but the same for the finger, the voice and the AI.
    static func wrong(_ v: Js, _ s: Js, _ root: Js, _ deep: Int = 0) -> String? {
        guard deep < 12 else { return "zu tief" }; let (s, null) = flat(s, root); if v.isNull { return null || s["type"] == nil ? nil : "fehlt" }
        if s["x-cannot"] != nil { return nil }; if let p = picks(s) { return p.contains { $0.value.same(v) } ? nil : "steht nicht zur Auswahl" }; if let c = s["const"] { return c.same(v) ? nil : "ist fest" }
        switch s["type"]?.string {
        case "string":
            guard let t = v.string else { return "muss Text sein" }; if let n = s["minLength"]?.int, t.count < n { return t.isEmpty ? "ist leer" : "braucht mindestens \(n) Zeichen" }; if let n = s["maxLength"]?.int, t.count > n { return "darf höchstens \(n) Zeichen haben" }
            if let p = s["pattern"]?.string, tame(p), t.count < 300, let r = try? NSRegularExpression(pattern: p), r.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) == nil { return "hat nicht die richtige Form" }
            switch s["format"]?.string { case "date": return day(t) == nil ? "ist kein Datum" : nil; case "date-time": return moment(t) == nil ? "ist kein Zeitpunkt" : nil; case "email": return t.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) == nil ? "ist keine E-Mail-Adresse" : nil; case "uri": return URL(string: t)?.scheme == nil ? "ist keine Adresse" : nil; default: return nil }
        case "integer", "number":
            guard let n = v.double else { return "muss eine Zahl sein" }; if s["type"]?.string == "integer", v.int == nil { return "muss eine ganze Zahl sein" }; func z(_ d: Double) -> String { show(d) }
            if let m = s["minimum"]?.double, n < m { return "muss mindestens \(z(m)) sein" }; if let m = s["maximum"]?.double, n > m { return "darf höchstens \(z(m)) sein" }; if let m = s["exclusiveMinimum"]?.double, n <= m { return "muss grösser als \(z(m)) sein" }; if let m = s["exclusiveMaximum"]?.double, n >= m { return "muss kleiner als \(z(m)) sein" }; return nil
        case "boolean": return v.bool == nil ? "muss ja oder nein sein" : nil
        case "array":
            guard let l = v.list else { return "muss eine Liste sein" }; if let n = s["minItems"]?.int, l.count < n { return n == 1 ? "braucht mindestens einen Eintrag" : "braucht mindestens \(n) Einträge" }; if let n = s["maxItems"]?.int, l.count > n { return "darf höchstens \(n) Einträge haben" }
            if let i = s["items"] { for x in l.prefix(200) { if let w = wrong(x, i, root, deep + 1) { return w } } }; return nil
        case "object", nil:
            guard let l = v.pairs else { return s["type"] == nil ? nil : "muss mehrere Angaben haben" }; for r in (s["required"]?.list ?? []).compactMap(\.string) where v[r] == nil { return "«\(name(r, s))» fehlt" }
            for p in l { if let f = s["properties"]?[p.k] { if let w = wrong(p.v, f, root, deep + 1) { return w.hasPrefix("«") ? w : "«\(name(p.k, s))» \(w)" } } }; return nil
        default: return nil }
    }
    private static func name(_ k: String, _ s: Js) -> String { McpTool.label(s["properties"]?[k]?["title"]?.string, k) }
    /// A pattern of a stranger can keep a phone busy for years; only those without repeated groups and references are tried, the service checks the rest itself.
    private static func tame(_ p: String) -> Bool { p.count < 200 && p.firstMatch(of: /\)[*+?{]|\\[1-9]|\(\?[^:]/) == nil && p.filter { "*+{".contains($0) }.count <= 4 }
    /// Only what the schema knows; for arguments that an AI wrote.
    static func known(_ v: Js, _ s: Js, _ root: Js, _ deep: Int = 0) -> Js {
        guard deep < 12 else { return v }; let s = flat(s, root).0; if let l = v.list, let i = s["items"] { return .arr(l.map { known($0, i, root, deep + 1) }) }; guard let l = v.pairs, let p = s["properties"] else { return v }
        return .obj(l.compactMap { x in guard let f = p[x.k] else { return nil }; if x.v.isNull, !flat(f, root).null { return nil }; return .init(k: x.k, v: known(x.v, f, root, deep + 1)) })
    }

    /// Takes out signs nobody can see, so that what goes out is what the summary shows.
    static func tidy(_ v: Js) -> Js { switch v { case .str(let t): .str(McpText.clean(t)); case .arr(let l): .arr(l.map(tidy)); case .obj(let l): .obj(l.map { .init(k: $0.k, v: tidy($0.v)) }); default: v } }

    // ---- what was said
    static func hear(_ f: McpField, _ said: String, now: Date = Date()) -> Js? {
        var t = said.trimmingCharacters(in: .whitespacesAndNewlines); if f.kind != .text || t.split(separator: " ").count < 4, t.hasSuffix(".") || t.hasSuffix("!") || t.hasSuffix("?") { t.removeLast() }; guard !t.isEmpty else { return nil }; let l = t.lowercased(), w = Words.list(t)
        switch f.kind {
        case .text:
            if ["email", "uri"].contains(f.schema["format"]?.string) { return .str(l.replacingOccurrences(of: " (at|ät|klammeraffe) ", with: "@", options: .regularExpression).replacingOccurrences(of: " (punkt|dot) ", with: ".", options: .regularExpression).replacingOccurrences(of: " (strich|minus|bindestrich) ", with: "-", options: .regularExpression).replacingOccurrences(of: " ", with: "")) }
            return .str(t)
        case .number(let whole):
            let neg = l.contains("minus") || l.hasPrefix("-"); guard let n = Double(l.replacingOccurrences(of: "[’' ]", with: "", options: .regularExpression).replacingOccurrences(of: ",", with: ".")).map({ abs($0) }) ?? w.lazy.compactMap({ Words.number($0) }).first.map({ abs($0) }) else { return nil }; let v = neg ? -n : n
            return whole ? Int(exactly: v).map { .num(String($0)) } : .num(show(v, plain: true))
        case .yesNo: if w.contains(where: { ["ja", "jo", "gern", "gerne", "klar", "ein", "an", "richtig", "stimmt"].contains($0) }) { return true }; if w.contains(where: { ["nein", "nei", "nicht", "aus", "falsch", "kein"].contains($0) }) { return false }; return nil
        case .pick(let p): return best(p, t).map(\.value)
        case .many(let p): let b = McpText.bare(t), l = p.filter { !McpText.bare($0.title).isEmpty && b.contains(McpText.bare($0.title)) }; return l.isEmpty ? nil : .arr(l.map(\.value))
        case .words: let l = t.replacingOccurrences(of: " und ", with: ",").split(whereSeparator: { ",;\n".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; return .arr(l.map { .str($0) })
        case .day: return date(l, now).map { .str(iso($0)) }
        case .moment: guard let d = date(l, now) else { return nil }; let c = Calendar.current, h = Words.time(l); if h == nil, let s = Words.duration(l), l.contains("in ") { return .str(stamp(now.addingTimeInterval(s))) }; guard let (a, b) = h else { return nil }; return .str(stamp(c.date(bySettingHour: a, minute: b, second: 0, of: d) ?? d))
        case .time: return Words.time(l).map { .str(String(format: "%02d:%02d:00", $0.0, $0.1)) }
        case .cannot: return nil }
    }
    static func best(_ p: [McpField.Pick], _ t: String) -> McpField.Pick? {
        let b = McpText.bare(t); guard !b.isEmpty else { return nil }; func names(_ x: McpField.Pick) -> [String] { [x.title, x.value.string ?? x.value.text].map(McpText.bare).filter { !$0.isEmpty } }
        if let x = p.first(where: { names($0).contains(b) }) { return x }; if let x = p.filter({ x in names(x).contains { b.contains($0) && $0.count > 1 } }).max(by: { $0.title.count < $1.title.count }) { return x }; let s = p.filter { names($0).contains { $0.hasPrefix(b) } }; return s.count == 1 ? s[0] : nil
    }
    private static let months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    /// "heute", "morgen", "am Freitag", "3. Februar", "3.2.2027". A day without a year is the next one.
    private static func date(_ l: String, _ now: Date) -> Date? {
        let c = Calendar.current, today = c.startOfDay(for: now); var d: Int?, m: Int?, y: Int?
        if let x = l.firstMatch(of: /(\d{4})-(\d{2})-(\d{2})/) { (y, m, d) = (Int(x.1), Int(x.2), Int(x.3)) } else if let x = l.firstMatch(of: /(\d{1,2})\. ?(\d{1,2})\.? ?(\d{4})?/), let k = Int(x.2), k <= 12 { d = Int(x.1); m = k; y = x.3.flatMap { Int($0) } }
        else if let i = months.firstIndex(where: { l.contains($0) }) { let p = l.components(separatedBy: months[i]); m = i + 1; d = p[0].matches(of: /(\d{1,2})\.?/).last.flatMap { Int($0.1) } ?? (p[0].contains("erste") ? 1 : nil); y = p[1].firstMatch(of: /\d{4}/).flatMap { Int($0.0) } }
        if let d, let m { let want = DateComponents(year: y ?? c.component(.year, from: now), month: m, day: d); guard let r = c.date(from: want), c.component(.day, from: r) == d, c.component(.month, from: r) == m else { return nil }; return y == nil && r < today ? c.date(byAdding: .year, value: 1, to: r) : r }
        if l.contains("vorgestern") { return c.date(byAdding: .day, value: -2, to: today) }; if l.contains("gestern") { return c.date(byAdding: .day, value: -1, to: today) }; if l.contains("heute") { return today }; if let (x, _) = Words.when(l, now: now) { return c.startOfDay(for: x) }; return nil
    }
    static func day(_ t: String) -> Date? { guard t.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return nil }; let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f.date(from: t) }
    static func iso(_ d: Date) -> String { let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    static func moment(_ t: String) -> Date? { let f = ISO8601DateFormatter(); if let d = f.date(from: t) { return d }; f.formatOptions.insert(.withFractionalSeconds); return f.date(from: t) }
    static func stamp(_ d: Date) -> String { let f = ISO8601DateFormatter(); f.timeZone = .current; return f.string(from: d) }

    // ---- showing
    static func show(_ d: Double, plain: Bool = false) -> String { if let i = Int(exactly: d), abs(d) < 1e15 { return plain ? String(i) : group(String(i)) }; let t = String(d); return plain || t.contains("e") ? t : { let p = t.split(separator: "."); return group(String(p[0])) + "," + p[1] }() }
    private static func group(_ t: String) -> String { let neg = t.hasPrefix("-"), d = Array(neg ? t.dropFirst() : t[...]); guard d.count > 4 else { return t }; var o = ""; for (i, c) in d.enumerated() { if i > 0, (d.count - i) % 3 == 0 { o += "’" }; o.append(c) }; return (neg ? "-" : "") + o }
    static func show(_ f: McpField, _ v: Js) -> String { switch f.kind { case .pick(let p), .many(let p): (v.list ?? [v]).map { x in p.first { $0.value.same(x) }?.title ?? show(x) }.joined(separator: ", "); default: show(v) } }
    private static func long(_ d: Date) -> String { let c = Calendar.current, y = c.component(.year, from: d); return dayText(d, short: false) + (y == c.component(.year, from: Date()) ? "" : " \(y)") }
    /// A value of the service or for the service in words. Whole numbers that may be years or numbers of things stay as they are.
    static func show(_ v: Js) -> String {
        switch v {
        case .null: "keine Angabe"; case .bool(let b): b ? "Ja" : "Nein"; case .num(let n): Int(n).map { abs($0) >= 10_000 ? group(String($0)) : String($0) } ?? Double(n).map { show($0) } ?? n
        case .str(let t): { if t.count == 10, let d = day(t) { return long(d) }; if t.count > 15, t.count < 36, t.contains("T"), let d = moment(t) { return "\(long(d)), \(clockText(d))" }; return McpText.clean(t) }()
        case .arr(let l): l.isEmpty ? "nichts" : l.allSatisfy { $0.pairs == nil && $0.list == nil } ? l.map { show($0) }.joined(separator: ", ") : l.count == 1 ? "1 Eintrag" : "\(l.count) Einträge"
        case .obj(let l): l.isEmpty ? "nichts" : l.prefix(4).filter { $0.v.pairs == nil && $0.v.list == nil }.map { "\(McpText.pretty($0.k)): \(show($0.v))" }.joined(separator: ", ") }
    }
    /// Every single value that is about to go out, in the order of the form. Nothing may be missing here, so what the form does not know is listed by its own name.
    static func rows(_ a: Js, _ l: [McpField]) -> [(String, String)] {
        var o: [(String, String)] = []
        func walk(_ v: Js, _ path: [String]) { if let f = l.first(where: { $0.path == path }) { o.append((f.group.isEmpty ? f.title : "\(f.group), \(f.title)", v.list?.contains { $0.pairs != nil || $0.list != nil } ?? (v.pairs != nil) ? v.text : show(f, v))) } else if let p = v.pairs, !p.isEmpty { for x in p { walk(x.v, path + [x.k]) } } else if !path.isEmpty, v.pairs == nil { o.append((path.map(McpText.pretty).joined(separator: ", "), v.list == nil ? show(v) : v.text)) } }
        walk(a, []); return o.map { ($0.0, $0.1.replacingOccurrences(of: "\\s*\n\\s*", with: " / ", options: .regularExpression)) }                 // one row stays one row
    }
}

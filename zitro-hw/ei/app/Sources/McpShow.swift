import UIKit

/// One thing of a result that fills the glass: a text, a card or list one can step into, a picture, a sound, a link or a content of the service.
enum McpPage {
    case text(String, String)                        // heading, text
    case tree(String, Js)                            // an object ("name: value") or a list
    case picture(UIImage, String, FileItem), file(FileItem), sound(Data), link(String, URL), source(McpSource)
    /// In words, for reading aloud, for questions and for the long touch.
    var words: String {
        switch self {
        case .text(let h, let t): h.isEmpty ? t : "\(h). \(t)"; case .tree(let h, let j): "\(h.isEmpty ? "" : h + ". ")\(McpShow.tell(j))"; case .picture(_, let t, _): t.isEmpty ? "Ein Bild." : "Bild: \(t)"; case .file(let f): "Datei: \(f.title), \(f.line)"; case .sound: "Ein Ton."
        case .link(let t, let u): "Link auf \(u.host ?? "?"): \(t)"; case .source(let s): "Inhalt: \(s.title)" }
    }
}
enum McpShow {
    /// The pages of a result of `tools/call`, `resources/read` or `prompts/get`.
    static func pages(_ r: Js, title: String) -> [McpPage] {
        var l: [McpPage] = [], texts: [String] = []
        func text(_ t: String, _ head: String) { let t = t.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty else { return }; texts.append(t); if t.hasPrefix("{") || t.hasPrefix("["), let j = Js.parse(t) { l.append(tree(head, j)) } else { l.append(.text(head, plain(t))); l += links(t).prefix(12).map { .link($0.0, $0.1) } } }
        func content(_ u: Js, _ head: String) {
            let kind = u["mimeType"]?.string ?? "", last = (u["uri"]?.string ?? "").split(separator: "/").last.map(String.init) ?? "", name = last.removingPercentEncoding ?? last
            if let t = u["text"]?.string { let f = FileItem(name, kind, Data(t.utf8), charset: "utf-8"); if let k = f.kind, ["table", "date", "person", "page"].contains(k.id) { l.append(.file(f)) } else { text(t, head) } } else if let b = u["blob"]?.string { blob(b, kind, head, name) }
        }
        /// Everything that is a file goes to the viewers, like the attachments of a mail; a picture is seen at once.
        func blob(_ b: String, _ kind: String, _ head: String, _ name: String = "") { guard b.utf8.count < 6_000_000, let d = Data(base64Encoded: b, options: .ignoreUnknownCharacters) else { l.append(.text(head, "Die Beilage ist beschädigt.")); return }; 
            let f = FileItem(name, kind, d), k = FileKind.of(d, f)?.id; if k == "picture", let i = McpPicture.load(d, 700) { l.append(.picture(i, head, f)) } else if k == "sound" { l.append(.sound(d)) } else if k == "text" { text(Csv.text(d, nil), head) } else if k != nil { l.append(.file(f)) } else { l.append(.text(head, "Eine Datei, die das Ei nicht zeigen kann (\(McpText.line(kind.isEmpty ? "unbekannt" : kind, 40)), \(FileItem.size(d.count))).")) } }
        func block(_ c: Js, _ head: String) {
            switch c["type"]?.string {
            case "text": text(c["text"]?.string ?? "", head)
            case "image", "audio": blob(c["data"]?.string ?? "", c["mimeType"]?.string ?? "", head)
            case "resource_link": guard let u = c["uri"]?.string else { return }; let t = McpTool.label(c["title"]?.string, c["name"]?.string ?? u); if let x = web(u) { l.append(.link(t, x)) } else { l.append(.source(McpSource(uri: u, title: t, about: McpText.clean(c["description"]?.string ?? "", 600), kind: c["mimeType"]?.string ?? "", template: false))) }
            case "resource": if let u = c["resource"] { content(u, McpText.pretty(String((u["uri"]?.string ?? "").split(separator: "/").last ?? "Beilage"))) }
            default: l.append(.text(head, "Ein Teil der Antwort ist von einer Art, die das Ei nicht kennt.")) }
        }
        let bad = r["isError"]?.bool == true; for c in (r["content"]?.list ?? []).prefix(40) { block(c, bad ? "Es ging schief" : "") }; for c in (r["contents"]?.list ?? []).prefix(40) { content(c, "") }
        for m in (r["messages"]?.list ?? []).prefix(40) { for c in m["content"]?.list ?? [m["content"] ?? [:]] { block(c, m["role"]?.string == "assistant" ? "Antwort" : "Vorlage") } }
        // the structured form says the same as the text in most services: once is enough
        if let s = r["structuredContent"], !s.isNull {
            let whole = s.pairs?.count == 1 ? s.pairs![0].v.string : nil; if let whole, texts.contains(where: { $0 == whole.trimmingCharacters(in: .whitespacesAndNewlines) }) {} else if texts.contains(where: { Js.parse($0)?.same(s) ?? false }) {} else if let whole { text(whole, "") } else { let t = tree("", s); if texts.reduce(0, { $0 + $1.count }) > 200 { l.append(t) } else { l.insert(t, at: l.isEmpty ? 0 : 1) } } }
        if l.isEmpty { l = [.text("", bad ? "Der Dienst meldet einen Fehler, ohne zu sagen welchen." : "Fertig. Der Dienst hat nichts dazu gesagt.")] }; return l
    }
    /// Skips wrappers with only one thing inside.
    static func tree(_ head: String, _ j: Js) -> McpPage {
        var j = j, h = head, n = 0; while n < 5, let p = j.pairs, p.count == 1, p[0].v.pairs != nil || p[0].v.list != nil { h = McpText.pretty(p[0].k); j = p[0].v; n += 1 }
        if let l = j.list, l.count == 1, l[0].pairs != nil { j = l[0] }; return j.pairs == nil && j.list == nil ? .text(h, McpForm.show(j)) : .tree(h, j)
    }
    /// What an entry of a list is called, and a second line under it.
    static func name(_ j: Js, _ i: Int) -> (String, String) {
        guard let p = j.pairs else { return j.list == nil ? (McpForm.show(j), "") : ("Eintrag \(i + 1)", McpForm.show(j)) }; let flat = p.filter { $0.v.pairs == nil && $0.v.list == nil && !$0.v.isNull && $0.v.string != "" }
        let best = ["title", "name", "label", "titel", "bezeichnung", "headline", "subject", "text", "id"].lazy.compactMap { k in flat.first { $0.k.lowercased() == k } }.first ?? flat.first { k in ["title", "name"].contains { k.k.lowercased().hasSuffix($0) } } ?? flat.first { $0.v.string != nil } ?? flat.first
        guard let best else { return ("Eintrag \(i + 1)", McpForm.show(j)) }; let two = flat.first { $0.k != best.k && !["id", "url", "uri", "href"].contains($0.k.lowercased()) }; return (McpText.line(McpForm.show(best.v), 80), two.map { "\(McpText.pretty($0.k)): \(McpText.line(McpForm.show($0.v), 60))" } ?? "")
    }
    static func tell(_ j: Js) -> String { j.pairs.map { $0.prefix(12).map { "\(McpText.pretty($0.k)): \(McpForm.show($0.v))" }.joined(separator: ". ") } ?? j.list.map { l in "\(l.count) Einträge. " + l.prefix(8).enumerated().map { let (a, b) = name($1, $0); return b.isEmpty ? a : "\(a), \(b)" }.joined(separator: ". ") } ?? McpForm.show(j) }
    static func web(_ t: String) -> URL? { guard let u = URL(string: t), u.scheme?.lowercased() == "https", let h = u.host, !h.isEmpty, u.user == nil else { return nil }; return u }
    static func sound(_ d: Data) -> String? { let b = [UInt8](d.prefix(12)); if b.count == 12, b.starts(with: [0x52, 0x49, 0x46, 0x46]), Array(b[8...]) == [0x57, 0x41, 0x56, 0x45] { return "wav" }; if b.starts(with: [0x49, 0x44, 0x33]) || b.count > 1 && b[0] == 0xFF && b[1] & 0xE0 == 0xE0 { return "mp3" }; return b.count == 12 && Array(b[4..<8]) == [0x66, 0x74, 0x79, 0x70] ? "m4a" : nil }

    // ---- Markdown, as far as a round glass can show it
    static func links(_ t: String) -> [(String, URL)] { var o: [(String, URL)] = []; for m in t.prefix(60_000).matches(of: /\[([^\]\n]{1,200})\]\((https:[^)\s]{1,800})\)/) { if let u = web(String(m.2)), !o.contains(where: { $0.1 == u }) { o.append((bare(McpText.line(String(m.1), 100)), u)) } }; return o }
    private static func bare(_ t: String) -> String {
        func r(_ s: String, _ p: String, _ n: String) -> String { s.replacingOccurrences(of: p, with: n, options: .regularExpression) }
        var s = r(t, "!\\[([^\\]\\n]{0,200})\\]\\([^)\\n]{0,800}\\)", "$1"); s = r(s, "\\[([^\\]\\n]{1,200})\\]\\([^)\\n]{0,800}\\)", "$1"); s = r(s, "(?i)<br ?/?>", "\n"); s = r(s, "</?[a-zA-Z][^>\\n]{0,200}>", ""); s = r(s, "\\*\\*|__|~~|`", ""); s = r(s, "(?<![\\w*])\\*([^*\\n]+)\\*(?![\\w*])", "$1")
        for (a, b) in [("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " ")] { s = s.replacingOccurrences(of: a, with: b) }; return noEmoji(s)
    }
    /// The egg draws its own icons; emoji inside a text would be the ones of iOS.
    static func noEmoji(_ t: String) -> String { String(t.filter { c in let u = c.unicodeScalars.first!; return !(u.properties.isEmojiPresentation || c.unicodeScalars.count > 1 && u.properties.isEmoji && !c.isNumber) }) }
    static func plain(_ t: String) -> String {
        var o: [String] = [], head: [String]?, code = false
        func cells(_ l: String) -> [String] { var c = l.split(separator: "|", omittingEmptySubsequences: false).map { bare(String($0)).trimmingCharacters(in: .whitespaces) }; if c.first == "" { c.removeFirst() }; if c.last == "" { c.removeLast() }; return c }
        for raw in McpText.clean(t, 60_000).components(separatedBy: "\n") {
            let l = raw.trimmingCharacters(in: .whitespaces); if l.hasPrefix("```") { code.toggle(); continue }; if code { o.append(l); continue }
            if l.hasPrefix("|"), l.count > 2 { let c = cells(l); if c.allSatisfy({ !$0.isEmpty && $0.allSatisfy { "-: ".contains($0) } }) { continue }; if let h = head { o.append(zip(h, c).filter { !$1.isEmpty }.map { $0.isEmpty ? $1 : "\($0): \($1)" }.joined(separator: ", ")) } else { head = c }; continue }; head = nil
            if l.count > 2, l.allSatisfy({ "-*_= ".contains($0) }) { continue }
            var x = bare(l).trimmingCharacters(in: .whitespaces); if let m = x.firstMatch(of: /^#{1,6}\s+/) { x.removeSubrange(m.range) } else if let m = x.firstMatch(of: /^[-*+]\s+/) { x.replaceSubrange(m.range, with: "• ") } else if let m = x.firstMatch(of: /^>\s?/) { x.removeSubrange(m.range) }; o.append(x)
        }
        return o.joined(separator: "\n").replacingOccurrences(of: "\n{2,}", with: "\n", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Lines for the glass; an empty line between paragraphs. What is longer than a line (an address) is cut after a sign like / or . if there is one, and nothing is added to it.
    static func lines(_ t: String, _ px: CGFloat, _ column: CGFloat) -> [String] {
        var o: [String] = []; func w(_ s: String) -> CGFloat { Canvas.width(s, px, 400) }
        for (i, p) in t.components(separatedBy: "\n").filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).enumerated() {
            if i > 0 { o.append("") }; var cur = ""
            for x in p.replacingOccurrences(of: "• ", with: "•\u{00A0}").split(separator: " ") {
                var x = String(x); if !cur.isEmpty { if w(cur + " " + x) <= column { cur += " " + x; continue }; o.append(cur); cur = "" }
                while w(x) > column { var n = max(1, min(x.count - 1, Int(column / px * 1.4))); while n > 1, w(String(x.prefix(n))) > column { n -= 1 }; while n < x.count - 1, w(String(x.prefix(n + 1))) <= column { n += 1 }; let c = Array(x.prefix(n)); if let k = c.lastIndex(where: { "/.?&=-_,:".contains($0) }), k > n / 3 { n = k + 1 }; o.append(String(x.prefix(n))); x = String(x.dropFirst(n)) }; cur = x
            }
            if !cur.isEmpty { o.append(cur) }; if o.count > 2000 { break }
        }
        return o
    }
}

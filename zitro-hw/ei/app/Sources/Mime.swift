import Foundation

/// One part of a mail, either from the server's BODYSTRUCTURE or from our own parser. `path` is its number on the server; `data` is only there if the whole mail was loaded at once.
struct MailPart: Sendable {
    var type = "text/plain", charset: String?, flowed = false, delsp = false, enc = "7bit", size = 0, path = "1", name = "", attached = false, kids: [MailPart] = [], data: Data?
    /// What it weighs once it is decoded: base64 adds a third and the ends of the lines.
    var bytes: Int { enc == "base64" ? size * 57 / 78 : size }
    /// Every field that says something about a part, whoever read it.
    init(type: String = "text/plain", params: [String: String] = [:], enc: String = "", size: Int = 0, path: String = "1", disposition: String = "", more: [String: String] = [:], kids: [MailPart] = [], data: Data? = nil) {
        let p = Mime.join(params), m = Mime.join(more); self.type = type.lowercased(); charset = p["charset"]; flowed = p["format"]?.lowercased() == "flowed"; delsp = p["delsp"]?.lowercased() == "yes"
        self.enc = enc.lowercased().trimmingCharacters(in: .whitespaces); self.size = Mime.sane(size); self.path = path; name = Mime.line(Mime.words(m["filename"] ?? p["name"] ?? "")).trimmingCharacters(in: CharacterSet(charactersIn: "\" ")); attached = disposition.lowercased() == "attachment"; self.kids = kids; self.data = data
    }
    enum Kind { case picture, pdf, pass, text, other }
    /// A guess from type and name, before anything is loaded; afterwards the content decides.
    var kind: Kind {
        let e = name.lowercased().split(separator: ".").last.map(String.init) ?? ""; if type == "application/pdf" || e == "pdf" { return .pdf }; if type.contains("pkpass") && !type.contains("pkpasses") || e == "pkpass" { return .pass }
        if type.hasPrefix("image/") && type != "image/svg+xml" || ["jpg", "jpeg", "png", "heic", "gif", "webp", "tif", "tiff", "bmp"].contains(e) { return .picture }; return type == "text/plain" || e == "txt" ? .text : .other
    }
    /// What is read as the mail itself, and what hangs on it.
    var split: (texts: [MailPart], files: [MailPart]) {
        if type == "message/rfc822" || type.hasPrefix("multipart/") && type != "multipart/alternative" { return kids.reduce(into: ([], [])) { let s = $1.split; $0.0 += s.texts; $0.1 += s.files } }
        if type == "multipart/alternative" {
            // The same text several times: the plain one, unless it is only a stub that points to the other.
            let l = kids.map(\.split), all = l.flatMap(\.texts), plain = all.first { $0.type == "text/plain" }, html = l.last { $0.texts.contains { $0.type == "text/html" } }?.texts
            let t = plain.map { p in p.size < 150 && html != nil ? html! : l.first { $0.texts.contains { $0.path == p.path } }!.texts.filter { $0.type == "text/plain" } } ?? html ?? []
            return (t, l.flatMap(\.files).filter { $0.type != "text/calendar" })
        }
        if type.hasPrefix("text/"), type == "text/plain" || type == "text/html", !attached, name.isEmpty { return ([self], []) }
        if type.hasPrefix("image/"), !attached, size < 8000 { return ([], []) }                                        // logos in signatures and the dots that count readers
        return ([], type == "message/delivery-status" || type == "text/rfc822-headers" || type.hasSuffix("signature") || size == 0 && name.isEmpty ? [] : [self])
    }
}
/// `host` is where the link really leads and always stands beside it on the screen. `lie`: its text shows the address of somebody else; then the text is not shown at all.
struct MailLink: Equatable, Sendable { let label: String, url: String, host: String, lie: Bool
    init?(_ t: String, _ u: String) {
        guard let h = Mime.host(u) else { return nil }; url = u; host = h; let files: Set = ["pdf", "jpg", "jpeg", "png", "gif", "heic", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "csv", "zip", "html", "htm", "ics", "pkpass", "mp3", "mp4"]
        let plain = t.precomposedStringWithCompatibilityMapping.replacing("。", with: ".").lowercased()                     // full-width letters look like an address too
        lie = plain.matches(of: /(?:[\p{L}\p{M}\p{N}_-]+\.)+([\p{L}][\p{L}\p{M}\p{N}-]+)/).contains { m in let d = m.0.hasPrefix("www.") ? String(m.0.dropFirst(4)) : String(m.0); guard !files.contains(String(m.1)) else { return false }; let x = Mime.host("https://" + d) ?? d; return h != x && !h.hasSuffix("." + x) }
        label = lie || t.isEmpty ? h : t
    }
}
/// A mail as the egg shows it. `text` is cut into pieces; those marked as old are the quoted history.
struct MailLetter: Sendable { var pieces: [(text: String, old: Bool)] = [], links: [MailLink] = [], files: [MailPart] = [], cut = false; var text: String { pieces.filter { !$0.old }.map(\.text).joined(separator: "\n") } }

/// Turns what comes over the wire into text. Everything here runs once over the input and never fails: a broken mail gives broken text, not an error.
enum Mime {
    /// A size as somebody states it: never negative, and small enough to calculate with.
    static func sane(_ n: Int?) -> Int { min(max(0, n ?? 0), 2_000_000_000) }
    // ---- bytes
    static func bytes(_ d: Data, _ enc: String) -> Data {
        switch enc {
        case "base64":
            // by hand, because a cut or dirty block must still give what is there
            var o = [UInt8](); o.reserveCapacity(d.count * 3 / 4); var v: UInt32 = 0, n = 0
            for c in d { let x: UInt32; switch c { case 65...90: x = UInt32(c) - 65; case 97...122: x = UInt32(c) - 71; case 48...57: x = UInt32(c) + 4; case 43: x = 62; case 47: x = 63; case 61: if n == 2 { o.append(UInt8(v >> 4 & 255)) } else if n == 3 { o.append(UInt8(v >> 10 & 255)); o.append(UInt8(v >> 2 & 255)) }; v = 0; n = 0; continue; default: continue }
                v = v << 6 | x; n += 1; if n == 4 { o.append(UInt8(v >> 16 & 255)); o.append(UInt8(v >> 8 & 255)); o.append(UInt8(v & 255)); v = 0; n = 0 } }
            if n == 2 { o.append(UInt8(v >> 4 & 255)) } else if n == 3 { o.append(UInt8(v >> 10 & 255)); o.append(UInt8(v >> 2 & 255)) }; return Data(o)
        case "quoted-printable": return Data(quoted([UInt8](d)))
        default: return d }
    }
    private static func hex(_ c: UInt8) -> UInt8? { switch c { case 48...57: c - 48; case 65...70: c - 55; case 97...102: c - 87; default: nil } }
    /// Quoted-printable; `under`: in headers the underscore is a space.
    static func quoted(_ b: [UInt8], under: Bool = false) -> [UInt8] {
        var o = [UInt8](), i = 0; o.reserveCapacity(b.count)
        while i < b.count {
            let c = b[i]; if c == 95, under { o.append(32); i += 1; continue }; guard c == 61 else { o.append(c); i += 1; continue }
            if i + 2 < b.count, let h = hex(b[i + 1]), let l = hex(b[i + 2]) { o.append(h << 4 | l); i += 3; continue }
            var k = i + 1; while k < b.count, b[k] == 32 || b[k] == 9 { k += 1 }                                       // a soft end of line, possibly with blanks that a server added
            if k < b.count, b[k] == 13 || b[k] == 10 { i = b[k] == 13 && k + 1 < b.count && b[k + 1] == 10 ? k + 2 : k + 1 } else if k >= b.count { i = k } else { o.append(c); i += 1 }
        }
        return o
    }
    /// Text in the named character set, or in the one it is obviously in: many mails lie about it.
    static func text(_ d: Data, _ charset: String? = nil) -> String {
        let n = (charset ?? "").lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " \"'")), high = d.contains { $0 > 127 }; guard high || n.hasPrefix("iso-2022") || n.hasPrefix("utf-16") || n == "utf-7" || n.hasPrefix("hz") else { return String(decoding: d, as: UTF8.self) }
        let west = ["", "us-ascii", "ascii", "iso-8859-1", "latin1", "windows-1252", "cp1252", "unknown-8bit", "x-unknown", "default", "8bit"].contains(n)
        if west || n == "utf-8" || n == "utf8" {
            for k in 0..<4 where d.count > k && (k == 0 || (0xC2...0xF4).contains(d[d.endIndex - k])) { if let s = String(data: d.dropLast(k), encoding: .utf8) { return s } }          // the last letter may be cut in half
            let s = String(decoding: d, as: UTF8.self); if !west, s.unicodeScalars.contains(where: { $0.value > 127 && $0.value != 0xFFFD }) { return s }
            return latin(d)
        }
        let cf = CFStringConvertIANACharSetNameToEncoding(n as CFString); guard cf != kCFStringEncodingInvalidId else { return text(d) }
        let e = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf)); for k in 0..<4 where d.count > k { if let s = String(data: d.dropLast(k), encoding: e) { return s } }; return text(d)
    }
    /// Windows-1252, as everybody means when he writes ISO-8859-1. Every byte becomes a letter.
    private static func latin(_ d: Data) -> String {
        let up: [UInt32] = [0x20AC, 0x81, 0x201A, 0x192, 0x201E, 0x2026, 0x2020, 0x2021, 0x2C6, 0x2030, 0x160, 0x2039, 0x152, 0x8D, 0x17D, 0x8F, 0x90, 0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x2DC, 0x2122, 0x161, 0x203A, 0x153, 0x9D, 0x17E, 0x178]
        var s = String.UnicodeScalarView(); for c in d { s.append(Unicode.Scalar((128..<160).contains(c) ? up[Int(c) - 128] : UInt32(c))!) }; return String(s)
    }
    /// Without what is invisible or turns the direction of writing round: with it "gpj.exe" can be made to look like "exe.jpg".
    static func clean(_ t: String) -> String {
        var s = String.UnicodeScalarView(); for c in t.unicodeScalars { switch c.value { case 9, 0xA0, 0x2000...0x200A, 0x202F, 0x205F, 0x3000: s.append(" "); case 10: s.append(c); case 0..<32, 127..<160, 0xAD, 0x34F, 0x61C, 0x115F, 0x1160, 0x17B4, 0x17B5, 0x180E, 0x200B, 0x200C, 0x200E, 0x200F, 0x2028...0x202E, 0x2060...0x206F, 0x3164, 0xFEFF, 0xFFA0, 0xFFF9...0xFFFB, 0xE0000...0xE0FFF: continue; default: s.append(c) } }; return String(s)
    }
    /// For a single line of the screen: subject, name, file.
    static func line(_ t: String, most: Int = 300) -> String { String(clean(t.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: " ")).split(separator: " ").joined(separator: " ").prefix(most)) }

    // ---- headers
    /// Encoded words (=?UTF-8?Q?…?=). Neighbours are joined before decoding, because some programs cut in the middle of a letter.
    static func words(_ t: String) -> String {
        guard t.contains("=?") else { return t }; let b = Array(t.utf8); var o = "", i = 0, plain = 0, hold: (set: String, bytes: [UInt8])?
        func flush() { if let h = hold { o += text(Data(h.bytes), h.set); hold = nil } }
        while i < b.count {
            guard b[i] == 61, i + 1 < b.count, b[i + 1] == 63, let q = word(b, i) else { i += 1; continue }
            let gap = b[plain..<i]; if hold == nil || gap.contains(where: { $0 != 32 && $0 != 9 && $0 != 10 && $0 != 13 }) { flush(); o += String(decoding: gap, as: UTF8.self) } else if hold!.set != q.set { flush() }
            hold = (q.set, (hold?.bytes ?? []) + q.bytes); i = q.end; plain = i
        }
        flush(); return o + String(decoding: b[plain...], as: UTF8.self)
    }
    private static func word(_ b: [UInt8], _ i: Int) -> (set: String, bytes: [UInt8], end: Int)? {
        let stop = min(b.count, i + 1200); guard let a = b[(i + 2)..<stop].firstIndex(of: 63), a + 2 < stop, b[a + 2] == 63, a > i + 2 else { return nil }; var e = a + 3; while e + 1 < stop, !(b[e] == 63 && b[e + 1] == 61) { e += 1 }; guard e + 1 < stop else { return nil }
        let set = String(decoding: b[(i + 2)..<a], as: UTF8.self).split(separator: "*").first.map { $0.lowercased() } ?? "", c = Array(b[(a + 3)..<e])          // after a star: the language
        switch b[a + 1] { case 66, 98: return (set, [UInt8](bytes(Data(c), "base64")), e + 2); case 81, 113: return (set, quoted(c, under: true), e + 2); default: return nil }
    }
    /// The first field of each name, unfolded, its encoded words not yet read.
    static func fields(_ d: Data) -> [String: String] {
        var o: [String: String] = [:], name = "", v = ""; func keep() { if !name.isEmpty, o[name] == nil { o[name] = v.trimmingCharacters(in: .whitespaces) }; name = ""; v = "" }
        for l in text(d).replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).prefix(3000) {
            if l.isEmpty { break }; if let f = l.first, f == " " || f == "\t" { if v.utf8.count < 20_000 { v += " " + l.trimmingCharacters(in: .whitespaces) }; continue }
            keep(); if let c = l.firstIndex(of: ":") { name = l[..<c].lowercased().trimmingCharacters(in: .whitespaces); v = String(l[l.index(after: c)...]) }
        }
        keep(); return o
    }
    /// "text/plain; charset=utf-8; name*0=…": the value and its parameters, quotes respected.
    static func params(_ v: String) -> (String, [String: String]) {
        var cells: [String] = [], c = "", q = false, esc = false
        for x in v { if esc { c.append(x); esc = false } else if q, x == "\\" { esc = true } else if x == "\"" { q.toggle() } else if x == ";", !q { cells.append(c); c = "" } else { c.append(x) } }; cells.append(c)
        var o: [String: String] = [:]; for p in cells.dropFirst().prefix(60) { if let e = p.firstIndex(of: "=") { let k = p[..<e].trimmingCharacters(in: .whitespaces).lowercased(); if o[k] == nil { o[k] = p[p.index(after: e)...].trimmingCharacters(in: .whitespaces) } } }
        return (cells[0].trimmingCharacters(in: .whitespaces).lowercased(), o)
    }
    /// File names in pieces and with their character set (RFC 2231): name*0*=UTF-8''Gr%C3%B6…
    static func join(_ p: [String: String]) -> [String: String] {
        var o = p.filter { !$0.key.contains("*") }, parts: [String: [(Int, Bool, String)]] = [:]
        for (k, v) in p where k.contains("*") { let s = k.split(separator: "*", omittingEmptySubsequences: false).map(String.init); parts[s[0], default: []].append((s.count > 1 ? Int(s[1]) ?? 0 : 0, k.hasSuffix("*"), v)) }
        for (k, l) in parts { var b = [UInt8](), set = ""; for (n, coded, v) in l.sorted(by: { $0.0 < $1.0 }) {
            var v = v; if coded, n == 0 { let s = v.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false); if s.count == 3 { set = String(s[0]); v = String(s[2]) } }
            guard coded else { b += Array(v.utf8); continue }; let u = Array(v.utf8); var i = 0; while i < u.count { if u[i] == 37, i + 2 < u.count, let h = hex(u[i + 1]), let q = hex(u[i + 2]) { b.append(h << 4 | q); i += 3 } else { b.append(u[i]); i += 1 } } }
            o[k] = text(Data(b), set) }
        return o
    }
    /// Who a mail says it is from. A name that is itself an address may not stand in for the real one.
    static func sender(_ v: String) -> (name: String, address: String) {
        let w = Array(v); var name = "", addr = "", q = false, esc = false, deep = 0, inside = false
        for x in w { if esc { if inside { addr.append(x) } else { name.append(x) }; esc = false } else if x == "\\" { esc = true } else if x == "\"" { q.toggle() } else if !q, x == "(" { deep += 1 } else if !q, x == ")" { deep = max(0, deep - 1) } else if deep > 0 { continue }
            else if !q, x == "<" { inside = true; addr = "" } else if !q, x == ">" { if inside { break } } else if !q, x == ",", !inside { if name.contains("@") || !addr.isEmpty { break } else { name.append(x) } } else if inside { addr.append(x) } else { name.append(x) } }
        name = line(words(name)); addr = line(addr, most: 320); if addr.isEmpty, name.contains("@") { addr = name; name = "" }
        if name.contains("@"), name.lowercased() != addr.lowercased() { name = "" }; return (name.isEmpty ? addr.split(separator: "@").first.map(String.init) ?? "Unbekannt" : name, addr)
    }

    // ---- a whole mail, if the server cannot take it apart
    static func tree(_ d: Data, path: String = "1", deep: Int = 0) -> MailPart { tree([UInt8](d)[...], path, deep) }
    private static func tree(_ b: ArraySlice<UInt8>, _ path: String, _ deep: Int) -> MailPart {
        var i = b.startIndex, body = b.endIndex; while i < b.endIndex { guard let e = b[i...].firstIndex(of: 10) else { break }; if e == i || e == i + 1 && b[i] == 13 { body = e + 1; break }; i = e + 1 }
        let h = fields(Data(b[..<body])), (type, p) = params(h["content-type"] ?? "text/plain"), (disp, more) = params(h["content-disposition"] ?? ""), rest = b[body...], enc = h["content-transfer-encoding"] ?? ""
        func leaf(_ t: String) -> MailPart { MailPart(type: t.contains("/") ? t : "text/plain", params: p, enc: enc, size: rest.count, path: path, disposition: disp, more: more, data: Data(rest)) }
        guard deep < 12 else { return MailPart(type: "application/octet-stream") }
        if type == "message/rfc822" { return MailPart(type: type, size: rest.count, path: path, kids: [tree([UInt8](bytes(Data(rest), enc.lowercased()))[...], path + ".1", deep + 1)]) }
        guard type.hasPrefix("multipart/"), let mark = join(p)["boundary"], !mark.isEmpty else { return leaf(type.hasPrefix("multipart/") ? "text/plain" : type) }
        let m = Array("--\(mark)".utf8); var kids: [MailPart] = [], from: Int?, at = rest.startIndex
        while at < rest.endIndex {
            let e = rest[at...].firstIndex(of: 10) ?? rest.endIndex - 1
            if rest[at...e].starts(with: m) { let tail = rest[at...e].dropFirst(m.count).filter { $0 > 32 }; if tail.isEmpty || tail == [45, 45] { if let f = from, f < at, kids.count < 100 { kids.append(tree(rest[f..<at], "\(path).\(kids.count + 1)", deep + 1)) }; from = tail.isEmpty ? e + 1 : nil; if !tail.isEmpty { break } } }
            at = e + 1
        }
        if let f = from, f < rest.endIndex { kids.append(tree(rest[f...], "\(path).\(kids.count + 1)", deep + 1)) }                 // the end is missing
        return kids.isEmpty ? leaf("text/plain") : MailPart(type: type, size: rest.count, path: path, kids: kids)
    }

    // ---- from parts to a letter
    static func letter(_ l: [(MailPart, Data)], files: [MailPart], cut: Bool, forwarded: Bool = false) -> MailLetter {
        var o = MailLetter(files: Array(files.prefix(30)), cut: cut)
        for (p, d) in l {
            let raw = text(bytes(d, p.enc), p.charset).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"); var t: String, found: [MailLink]
            if p.type == "text/html" { (t, found) = MailHtml.read(raw); t = clean(t) } else { found = []; t = clean(p.flowed ? flow(raw, p.delsp) : unwrap(raw)) }
            let (s, urls) = addresses(t); if p.type != "text/html" { found = urls }; for x in found where !o.links.contains(where: { $0.url == x.url }) && o.links.count < 60 { o.links.append(x) }; o.pieces += fold(s, forwarded: forwarded)
        }
        o.pieces = o.pieces.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }; if !o.pieces.contains(where: { !$0.old }) { o.pieces = o.pieces.map { ($0.text, false) } }; return o
    }
    /// format=flowed: a blank at the end of a line means that the sentence goes on.
    static func flow(_ t: String, _ delsp: Bool) -> String {
        var o: [String] = [], open = false, depth = 0
        for l in t.split(separator: "\n", omittingEmptySubsequences: false) {
            let d = l.prefix { $0 == ">" }.count; var s = l.dropFirst(d); if s.first == " " { s = s.dropFirst() }; let sig = s == "-- "; if sig { open = false }
            let more = s.last == " " && !sig, body = more && delsp ? s.dropLast() : s; if open, d == depth, !o.isEmpty { o[o.count - 1] += body } else { o.append((d > 0 ? "> " : "") + body) }; open = more; depth = d
        }
        return o.joined(separator: "\n")
    }
    /// Lines that a program broke after some 70 letters become sentences again; short ones, as in addresses, stay.
    static func unwrap(_ t: String) -> String {
        var o: [String] = [], long = false
        for l in t.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = l.trimmingCharacters(in: .whitespaces), f = s.first, new = s.isEmpty || l.first == " " || l.first == "\t" || f == ">" || f == "-" || f == "*" || f == "•" || f == "_" || f == "=" || s.prefix(3).contains { $0 == "." || $0 == ")" } && f?.isNumber == true
            if long, !new { o[o.count - 1] += " " + s } else { o.append(s) }; long = (long && !new || f != ">") && l.count >= 58 && !s.isEmpty
        }
        return o.joined(separator: "\n")
    }
    /// Web addresses in the text give way to the name of the site; the whole address goes into the list.
    static func addresses(_ t: String) -> (String, [MailLink]) {
        let b = Array(t.utf8); var o: [UInt8] = [], l: [MailLink] = [], i = 0; o.reserveCapacity(b.count); let ends = Set("<>\"".utf8), tail = Set(".,;:!?']".utf8)
        func web(_ i: Int) -> Int? { guard b[i] | 32 == 104, i + 8 < b.count, i == 0 || !(b[i - 1] | 32 >= 97 && b[i - 1] | 32 <= 122) else { return nil }; let low = b[i..<(i + 8)].map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 }; return low.starts(with: Array("https://".utf8)) ? 8 : low.starts(with: Array("http://".utf8)) ? 7 : nil }
        while i < b.count {
            guard let n = web(i) else { o.append(b[i]); i += 1; continue }; var e = i + n, open = false; while e < b.count, b[e] > 32, !ends.contains(b[e]), !(b[e] == 0xC2 && e + 1 < b.count && [0xA0, 0xAB, 0xBB].contains(b[e + 1])), !(b[e] == 0xE2 && e + 1 < b.count && b[e + 1] == 0x80) { if b[e] == 40 { open = true }; e += 1 }
            while e > i + n, tail.contains(b[e - 1]) || b[e - 1] == 41 && !open { e -= 1 }; let u = b[i..<e]
            if u.count < 8000, l.count < 200, let x = MailLink("", String(decoding: u, as: UTF8.self)) { o += Array(x.host.utf8); l.append(x) } else { o += u }; i = e
        }
        return (String(decoding: o, as: UTF8.self), l)
    }
    /// The machine a link really leads to, as the browser understands it; nil: not a web address, or one that is built to deceive.
    static func host(_ u: String) -> String? {
        guard u.utf8.count < 8000, !u.contains("\\"), !u.unicodeScalars.contains(where: { $0.value <= 32 || $0.value == 127 }), let c = URL(string: u), ["http", "https"].contains(c.scheme?.lowercased() ?? ""), c.user == nil, c.password == nil, let h = c.host?.lowercased(), h.utf8.count <= 253, h.contains("."), h == clean(h) else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }
    private static func attribution(_ s: String) -> Bool { let l = s.lowercased(); return l.hasSuffix(":") && ["schrieb", "wrote", "a écrit", "ha scritto", "geschrieben"].contains { l.contains($0) } }
    /// Takes the older mails out of an answer. A forwarded mail is not history: it is what one should read.
    static func fold(_ t: String, forwarded: Bool = false) -> [(text: String, old: Bool)] {
        let l = t.components(separatedBy: "\n"); var old = l.map { $0.hasPrefix(">") }
        for i in l.indices where old[i] && (i == 0 || !old[i - 1]) { var k = i - 1, n = 0, s = ""; while k >= 0, n < 4, !old[k] { let x = l[k].trimmingCharacters(in: .whitespaces); if x.isEmpty { if s.isEmpty { k -= 1; continue } else { break } }; s = x + " " + s; n += 1; if attribution(s.trimmingCharacters(in: .whitespaces)), ["am ", "on ", "le ", "il "].contains(where: { s.lowercased().hasPrefix($0) }) || n == 1 && s.count < 200 { for j in k..<i { old[j] = true }; break }; k -= 1 } }
        if !forwarded { for i in l.indices {
            let x = l[i].lowercased().trimmingCharacters(in: .whitespaces); let line = x.hasPrefix("---") && (x.contains("ursprüngliche nachricht") || x.contains("original message") || x.contains("original-nachricht") || x.contains("message d'origine"))
            let head = ["von:", "from:", "de:", "da:"].contains { x.hasPrefix($0) } && l[(i + 1)..<min(l.count, i + 6)].contains { y in ["gesendet:", "sent:", "datum:", "date:", "envoyé", "inviato:"].contains { y.lowercased().hasPrefix($0) } }
            if line || head, i > 0 { for j in i..<l.count { old[j] = true }; break } } }
        var o: [(text: String, old: Bool)] = []; for (i, x) in l.enumerated() { let s = old[i] ? String(x.drop { $0 == ">" || $0 == " " }) : x; if let z = o.last, z.old == old[i] { o[o.count - 1].text += "\n" + s } else { o.append((s, old[i])) } }; return o
    }
}

/// Reduces a page of HTML to its text and its links. Nothing is ever loaded: no pictures, no styles, no scripts.
enum MailHtml {
    private static let breaks: Set<String> = ["br", "div", "tr", "li", "dt", "dd", "section", "article", "header", "footer", "center", "caption", "address"], gaps: Set<String> = ["p", "h1", "h2", "h3", "h4", "h5", "h6", "table", "ul", "ol", "hr", "pre", "blockquote"]
    private static let void: Set<String> = ["br", "img", "hr", "input", "meta", "link", "area", "base", "col", "wbr", "source"], dropped: Set<String> = ["script", "style", "head", "title", "noscript", "template", "svg", "object", "select"]
    static func read(_ h: String) -> (String, [MailLink]) { let r = pass(Array(h.utf8), hide: true); return r.0.contains { $0.isLetter || $0.isNumber } ? r : pass(Array(h.utf8), hide: false) }        // a hidden part that never ends must not swallow the mail
    private static func pass(_ b: [UInt8], hide: Bool) -> (String, [MailLink]) {
        var o: [UInt8] = [], links: [MailLink] = [], i = 0, quote = 0, pre = 0, off: (String, Int)?, a: (url: String, at: Int)?, missing: Set<String> = [], waste = 0; let lastEnd = b.lastIndex(of: 62) ?? -1; o.reserveCapacity(b.count / 3)
        func space() { if let l = o.last, l != 32, l != 10 { o.append(32) } }
        func line(_ n: Int) { while o.last == 32 { o.removeLast() }; var k = 0; while k < n, k < o.count, o[o.count - 1 - k] == 10 { k += 1 }; if o.isEmpty { return }; while k < n { o.append(10); k += 1 } }
        func put(_ c: UInt8) { if quote > 0, o.isEmpty || o.last == 10 { o += [62, 32] }; o.append(c) }
        func say(_ t: String) { for c in t.utf8 { if c == 32 { space() } else { put(c) } } }
        func end() { guard let x = a else { return }; a = nil; let t = Mime.line(String(decoding: o[min(x.at, o.count)...], as: UTF8.self), most: 120); if links.count < 200, let l = MailLink(t, x.url) { links.append(l) } }
        /// Where the next such end is. One that is missing once is missing for the rest of the page: a page full of beginnings must not be searched again and again.
        func seek(_ n: String) -> Int? { if missing.contains(n) { return nil }; if let e = find(b, Array(n.utf8), i) { return e }; missing.insert(n); return nil }
        while i < b.count {
            let c = b[i]
            if c == 60, i + 1 < b.count, i < lastEnd {
                if b[i + 1] == 33 || b[i + 1] == 63 {                                                                  // comments, among them the ones for Outlook
                    if b[i...].starts(with: [60, 33, 45, 45]), let e = seek("-->") { i = e + 3 } else { i = (b[i...].firstIndex(of: 62) ?? b.count - 1) + 1 }; continue }
                if let t = tag(b, i, &waste) {
                    i = t.end
                    if let (n, k) = off { if t.name == n { let m = t.close ? k - 1 : void.contains(n) ? k : k + 1; off = m == 0 ? nil : (n, m) }; continue }
                    if !t.close, dropped.contains(t.name), !t.alone { if t.name == "script" || t.name == "style" { if let e = seek("</\(t.name)") { i = e } else { continue } }; if seek("</\(t.name)") != nil { off = (t.name, 1) }; continue }
                    if hide, !t.close, !void.contains(t.name), !t.alone { let s = (t.at["style"] ?? "").lowercased().filter { !$0.isWhitespace }; if s.contains("display:none") || s.contains("visibility:hidden") || s.contains("mso-hide:all") || s.contains("font-size:0;") || s.hasSuffix("font-size:0") || t.at["hidden"] != nil { off = (t.name, 1); continue } }
                    switch t.name {
                    case "a": end(); if !t.close, let u = t.at["href"] { a = (entities(u).trimmingCharacters(in: .whitespacesAndNewlines), o.count) }
                    case "img": if a != nil, let x = t.at["alt"], !x.isEmpty { space(); say(Mime.line(entities(x))); space() }
                    case "td", "th": space()
                    case "blockquote": line(2); quote = t.close ? max(0, quote - 1) : quote + 1
                    case "li": line(1); if !t.close { say("• ") }
                    default: if gaps.contains(t.name) { line(t.name == "table" ? 1 : 2) } else if breaks.contains(t.name) { if t.name == "br" { while o.last == 32 { o.removeLast() }; if !o.isEmpty { o.append(10) } } else { line(1) } } }
                    if t.name == "pre" { pre = t.close ? max(0, pre - 1) : pre + 1 }; continue
                }
            }
            if off != nil { i += 1; continue }
            if c == 38, let (t, e) = entity(b, i) { t == " " ? space() : say(t); i = e; continue }
            if c == 10 && pre > 0 { o.append(10) } else if c == 32 || c == 9 || c == 10 || c == 13 { space() } else { put(c) }; i += 1
        }
        end(); var t = String(decoding: o, as: UTF8.self); while t.contains("\n\n\n") { t = t.replacingOccurrences(of: "\n\n\n", with: "\n\n") }; return (t.trimmingCharacters(in: .whitespacesAndNewlines), links)
    }
    /// Large and small letters count the same.
    private static func find(_ b: [UInt8], _ n: [UInt8], _ i: Int) -> Int? {
        var k = i; let stop = b.count - n.count; while k <= stop { if b[k] == n[0] { var j = 1; while j < n.count, b[k + j] == n[j] || n[j] >= 97 && b[k + j] | 32 == n[j] { j += 1 }; if j == n.count { return k } }; k += 1 }; return nil
    }
    /// `waste`: bytes that were looked at in vain, over the whole page. Beginnings without an end would otherwise be read again from each of them on; once it is used up, «<» is only a sign.
    private static func tag(_ b: [UInt8], _ i: Int, _ waste: inout Int) -> (name: String, close: Bool, alone: Bool, at: [String: String], end: Int)? {
        guard waste < 1_000_000 else { return nil }; let stop = min(b.count, i + 100_000); var k = i + 1; let close = b[k] == 47; if close { k += 1 }; let s = k; while k < stop, k - s < 40, b[k] | 32 >= 97 && b[k] | 32 <= 122 || b[k] >= 48 && b[k] <= 58 || b[k] == 45 { k += 1 }; guard k > s, b[s] | 32 >= 97, k - s < 40 else { return nil }
        let name = String(decoding: b[s..<k], as: UTF8.self).lowercased().split(separator: ":").last.map(String.init) ?? ""; var at: [String: String] = [:], n = 0
        while k < stop, n < 200 {
            while k < stop, b[k] <= 32 || b[k] == 47 { k += 1 }; guard k < stop else { break }; if b[k] == 62 { return (name, close, b[k - 1] == 47, at, k + 1) }
            let a = k; while k < stop, k - a < 200, b[k] > 32, b[k] != 61 || k == a, b[k] != 62, b[k] != 47 { k += 1 }; let key = String(decoding: b[a..<k], as: UTF8.self).lowercased(); while k < stop, b[k] <= 32 { k += 1 }
            var v = ""; if k < stop, b[k] == 61 { k += 1; while k < stop, b[k] <= 32 { k += 1 }; guard k < stop else { break }
                if b[k] == 34 || b[k] == 39 { let q = b[k]; guard let e = b[(k + 1)..<stop].firstIndex(of: q) else { k = stop; break }; if ["href", "style", "alt"].contains(key) { v = String(decoding: b[(k + 1)..<e], as: UTF8.self) }; k = e + 1 } else { let f = k; while k < stop, b[k] > 32, b[k] != 62 { k += 1 }; v = String(decoding: b[f..<k], as: UTF8.self) } }
            if at[key] == nil { at[key] = v }; n += 1
        }
        waste += k - i; guard let e = b[i..<min(b.count, i + 5000)].firstIndex(of: 62) else { return nil }; return (name, close, false, at, e + 1)                // a quote that never closes
    }
    private static let names: [String: String] = {
        var o = ["quot": "\"", "amp": "&", "lt": "<", "gt": ">", "apos": "'", "euro": "€", "ndash": "–", "mdash": "—", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„", "lsaquo": "‹", "rsaquo": "›", "hellip": "…", "bull": "•", "trade": "™", "rarr": "→", "larr": "←", "OElig": "Œ", "oelig": "œ", "Scaron": "Š", "scaron": "š", "ensp": " ", "emsp": " ", "thinsp": " ", "zwnj": "", "zwj": "", "lrm": "", "rlm": "", "minus": "−", "infin": "∞", "ne": "≠", "le": "≤", "ge": "≥", "check": "✓", "star": "☆", "dagger": "†", "permil": "‰"]
        for (i, n) in "nbsp iexcl cent pound curren yen brvbar sect uml copy ordf laquo not shy reg macr deg plusmn sup2 sup3 acute micro para middot cedil sup1 ordm raquo frac14 frac12 frac34 iquest Agrave Aacute Acirc Atilde Auml Aring AElig Ccedil Egrave Eacute Ecirc Euml Igrave Iacute Icirc Iuml ETH Ntilde Ograve Oacute Ocirc Otilde Ouml times Oslash Ugrave Uacute Ucirc Uuml Yacute THORN szlig agrave aacute acirc atilde auml aring aelig ccedil egrave eacute ecirc euml igrave iacute icirc iuml eth ntilde ograve oacute ocirc otilde ouml divide oslash ugrave uacute ucirc uuml yacute thorn yuml".split(separator: " ").enumerated() { o[String(n)] = String(Unicode.Scalar(UInt32(160 + i))!) }
        o["nbsp"] = " "; o["shy"] = ""; return o }()
    private static func entity(_ b: [UInt8], _ i: Int) -> (String, Int)? {
        guard let e = b[(i + 1)..<min(b.count, i + 12)].firstIndex(of: 59), e > i + 1 else { return nil }; let n = String(decoding: b[(i + 1)..<e], as: UTF8.self)
        if n.hasPrefix("#") { let x = n.dropFirst(), v = x.first == "x" || x.first == "X" ? UInt32(x.dropFirst(), radix: 16) : UInt32(x); guard let v else { return nil }; return ((128..<160).contains(v) ? Mime.text(Data([UInt8(v)])) : Unicode.Scalar(v).map { String($0) } ?? "", e + 1) }
        return names[n].map { ($0, e + 1) }
    }
    static func entities(_ t: String) -> String { guard t.contains("&") else { return t }; let b = Array(t.utf8); var o: [UInt8] = [], i = 0; while i < b.count { if b[i] == 38, let (s, e) = entity(b, i) { o += Array(s.utf8); i = e } else { o.append(b[i]); i += 1 } }; return String(decoding: o, as: UTF8.self) }
}

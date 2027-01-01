import UIKit
import ImageIO

// The Model Context Protocol, read on 1 January 2027: revision 2026-07-28 (every request stands alone) and, for older services, 2025-03-26 to 2025-11-25 (a handshake and a session).

// ---------------------------------------------------------------- JSON
/// JSON that keeps the order of its fields (a form asks in the order of its schema) and has limits, because it comes from outside.
enum Js: Equatable, Sendable {
    struct Pair: Equatable, Sendable { let k: String; var v: Js }
    case null, bool(Bool), num(String), str(String), arr([Js]), obj([Pair])

    subscript(_ k: String) -> Js? { if case .obj(let l) = self { return l.first { $0.k == k }?.v }; return nil }
    var string: String? { if case .str(let s) = self { return s }; return nil }
    var double: Double? { if case .num(let n) = self { return Double(n) }; return nil }
    var int: Int? { if case .num(let n) = self { return Int(n) ?? Double(n).flatMap { Int(exactly: $0) } }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var list: [Js]? { if case .arr(let l) = self { return l }; return nil }
    var pairs: [Pair]? { if case .obj(let l) = self { return l }; return nil }
    var isNull: Bool { self == .null }
    /// An object with this field set, changed or (nil) taken out.
    func with(_ k: String, _ v: Js?) -> Js { var l = pairs ?? []; if let i = l.firstIndex(where: { $0.k == k }) { if let v { l[i].v = v } else { l.remove(at: i) } } else if let v { l.append(Pair(k: k, v: v)) }; return .obj(l) }
    /// The same content, whatever the order of the fields.
    func same(_ o: Js) -> Bool {
        switch (self, o) { case (.obj(let a), .obj(let b)): a.count == b.count && a.allSatisfy { p in o[p.k].map { p.v.same($0) } ?? false }; case (.arr(let a), .arr(let b)): a.count == b.count && zip(a, b).allSatisfy { $0.same($1) }
        case (.num, .num): double == o.double; default: self == o }
    }

    var text: String { var s = ""; write(&s); return s }
    private func write(_ s: inout String) {
        switch self {
        case .null: s += "null"; case .bool(let b): s += b ? "true" : "false"; case .num(let n): s += n; case .str(let t): Self.quote(t, &s)
        case .arr(let l): s += "["; for (i, x) in l.enumerated() { if i > 0 { s += "," }; x.write(&s) }; s += "]"
        case .obj(let l): s += "{"; for (i, x) in l.enumerated() { if i > 0 { s += "," }; Self.quote(x.k, &s); s += ":"; x.v.write(&s) }; s += "}" }
    }
    private static func quote(_ t: String, _ s: inout String) {
        s += "\""; for u in t.unicodeScalars { switch u { case "\"": s += "\\\""; case "\\": s += "\\\\"; case "\n": s += "\\n"; case "\r": s += "\\r"; case "\t": s += "\\t"; default: if u.value < 32 || u.value == 0x2028 || u.value == 0x2029 { s += String(format: "\\u%04x", u.value) } else { s.unicodeScalars.append(u) } } }; s += "\""
    }

    static let deepest = 40, mostParts = 150_000
    static func parse(_ t: String) -> Js? { parse(Data(t.utf8)) }
    static func parse(_ d: Data) -> Js? { var r = Reader(b: [UInt8](d)); guard let v = r.value(0) else { return nil }; r.space(); return r.i == r.b.count ? v : nil }
    private struct Reader {
        let b: [UInt8]; var i = 0, n = 0
        mutating func space() { while i < b.count, b[i] == 32 || b[i] == 10 || b[i] == 13 || b[i] == 9 { i += 1 } }
        mutating func eat(_ w: StaticString) -> Bool { let c = w.utf8CodeUnitCount; guard i + c <= b.count, (0..<c).allSatisfy({ b[i + $0] == w.utf8Start[$0] }) else { return false }; i += c; return true }
        mutating func value(_ deep: Int) -> Js? {
            n += 1; guard deep <= Js.deepest, n <= Js.mostParts else { return nil }; space(); guard i < b.count else { return nil }
            switch b[i] {
            case UInt8(ascii: "{"):
                i += 1; var l: [Pair] = [], at: [String: Int] = [:]; space(); if i < b.count, b[i] == UInt8(ascii: "}") { i += 1; return .obj([]) }
                while true { space(); guard let k = string() else { return nil }; space(); guard i < b.count, b[i] == UInt8(ascii: ":") else { return nil }; i += 1; guard let v = value(deep + 1) else { return nil }
                    if let j = at[k] { l[j].v = v } else { at[k] = l.count; l.append(Pair(k: k, v: v)) }
                    space(); guard i < b.count else { return nil }; if b[i] == UInt8(ascii: ",") { i += 1; continue }; guard b[i] == UInt8(ascii: "}") else { return nil }; i += 1; return .obj(l) }
            case UInt8(ascii: "["):
                i += 1; var l: [Js] = []; space(); if i < b.count, b[i] == UInt8(ascii: "]") { i += 1; return .arr([]) }
                while true { guard let v = value(deep + 1) else { return nil }; l.append(v); space(); guard i < b.count else { return nil }; if b[i] == UInt8(ascii: ",") { i += 1; continue }; guard b[i] == UInt8(ascii: "]") else { return nil }; i += 1; return .arr(l) }
            case UInt8(ascii: "\""): return string().map { .str($0) }
            case UInt8(ascii: "t"): return eat("true") ? .bool(true) : nil
            case UInt8(ascii: "f"): return eat("false") ? .bool(false) : nil
            case UInt8(ascii: "n"): return eat("null") ? .null : nil
            default: let a = i; while i < b.count, (48...57).contains(b[i]) || [43, 45, 46, 69, 101].contains(b[i]) { i += 1 }; let t = String(decoding: b[a..<i], as: UTF8.self); guard i > a, i - a < 60, let v = Double(t), v.isFinite, b[a] != 43 else { return nil }; return .num(t)
            }
        }
        mutating func string() -> String? {
            guard i < b.count, b[i] == UInt8(ascii: "\"") else { return nil }; i += 1; var o: [UInt8] = []
            func hex() -> UInt32? { guard i + 4 <= b.count else { return nil }; return UInt32(String(decoding: b[i..<i + 4], as: UTF8.self), radix: 16) }
            while i < b.count {
                let c = b[i]; i += 1; if c == UInt8(ascii: "\"") { return String(decoding: o, as: UTF8.self) }; if c < 32 { return nil }; guard c == UInt8(ascii: "\\") else { o.append(c); continue }
                guard i < b.count else { return nil }; let e = b[i]; i += 1
                switch e { case UInt8(ascii: "n"): o.append(10); case UInt8(ascii: "t"): o.append(9); case UInt8(ascii: "r"): o.append(13); case UInt8(ascii: "b"): o.append(8); case UInt8(ascii: "f"): o.append(12); case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): o.append(e)
                case UInt8(ascii: "u"):
                    guard var u = hex() else { return nil }; i += 4; if (0xD800..<0xDC00).contains(u), i + 6 <= b.count, b[i] == UInt8(ascii: "\\"), b[i + 1] == UInt8(ascii: "u") { i += 2; if let v = hex(), (0xDC00..<0xE000).contains(v) { u = 0x10000 + (u - 0xD800) << 10 + (v - 0xDC00); i += 4 } else { i -= 2 } }
                    o += Array(String(Character(Unicode.Scalar(u) ?? "\u{FFFD}")).utf8)
                default: return nil }
            }
            return nil
        }
    }
}
extension Js: ExpressibleByStringLiteral, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral {
    init(stringLiteral v: String) { self = .str(v) }; init(booleanLiteral v: Bool) { self = .bool(v) }; init(integerLiteral v: Int) { self = .num(String(v)) }
    init(arrayLiteral l: Js...) { self = .arr(l) }; init(dictionaryLiteral l: (String, Js)...) { self = .obj(l.map { Pair(k: $0.0, v: $0.1) }) }
}
/// Stored as its text, so that the order survives.
extension Js: Codable {
    init(from d: Decoder) throws { guard let v = Js.parse(try d.singleValueContainer().decode(String.self)) else { throw McpTrouble.strange }; self = v }
    func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(text) }
}

// ---------------------------------------------------------------- foreign text
enum McpText {
    /// What a service writes is only shown: no control characters, no signs that turn the writing direction or hide something.
    static func clean(_ t: String, _ most: Int = 20_000) -> String {
        var o = String.UnicodeScalarView(); var n = 0
        for u in t.unicodeScalars { if n >= most { break }; let v = u.value; if v == 10 || v == 9 || v >= 32 && !(0x7F...0x9F).contains(v) && !(0x200B...0x200F).contains(v) && !(0x202A...0x202E).contains(v) && !(0x2060...0x206F).contains(v) && v != 0xFEFF && !(0xE0000...0xE007F).contains(v) || v == 0x200D { o.append(v == 9 ? " " : u); n += 1 } }
        return String(o).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func line(_ t: String, _ most: Int = 200) -> String { clean(t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression), most) }
    /// "repoName", "updated_at" -> "Repo name", "Updated at".
    static func pretty(_ n: String) -> String {
        let s = line(n, 80).replacingOccurrences(of: "([a-z0-9])([A-Z])", with: "$1 $2", options: .regularExpression).replacingOccurrences(of: "[_.\\-/]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let w = s.split(separator: " ").enumerated().map { i, x in x.count > 1 && x.allSatisfy { $0.isUppercase || $0.isNumber } ? String(x) : x.lowercased() }.joined(separator: " "); return w.prefix(1).uppercased() + w.dropFirst()
    }
    /// Letters and digits only, for comparing what was heard with a name.
    static func bare(_ t: String) -> String { t.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "de_CH")).filter { $0.isLetter || $0.isNumber } }
    /// Words longer than a line (addresses, numbers) get places to break; the round edge would cut them.
    static func breakable(_ t: String, _ most: Int = 22) -> String { t.split(separator: " ", omittingEmptySubsequences: false).map { w in w.count <= most ? String(w) : stride(from: 0, to: w.count, by: most).map { String(w.dropFirst($0).prefix(most)) }.joined(separator: " ") }.joined(separator: " ") }
}

// ---------------------------------------------------------------- troubles
enum McpTrouble: LocalizedError, Equatable {
    case login(String), scope(String), http(Int), rpc(Int, String, Js?), big, strange, moved, cert, slow, offline, unclear(String), version, asks(String), blocked, gone, changed, auth(String), address(String)
    var errorDescription: String? {
        switch self {
        case .login: "Dieser Dienst braucht eine Anmeldung."; case .scope: "Dafür reicht die Anmeldung nicht."; case .http(let c): c == 429 ? "Zu viele Fragen. Versuch es später nochmals." : c >= 500 ? "Der Dienst hat eine Störung (\(c))." : "Der Dienst lehnt ab (\(c))."
        case .rpc(let c, let m, _): c == -32601 ? "Das kann der Dienst nicht." : m.isEmpty ? "Der Dienst meldet einen Fehler (\(c))." : "Der Dienst meldet: «\(McpText.line(m, 160))»"
        case .big: "Die Antwort ist zu gross für das Ei."; case .strange: "Der Dienst antwortet nicht in MCP."; case .moved: "Der Dienst schickt mich an eine andere Adresse. Das mache ich nicht mit."; case .cert: "Das Zertifikat des Dienstes stimmt nicht. Ich verbinde nicht."
        case .slow: "Der Dienst braucht zu lange."; case .offline: "Der Dienst ist nicht erreichbar."; case .unclear(let w): "\(w) Unklar, ob es ausgeführt wurde. Ich versuche es nicht von selbst nochmals."
        case .version: "Der Dienst spricht eine MCP-Version, die das Ei nicht kennt."; case .asks(let m): m.hasPrefix("sampling") ? "Der Dienst wollte die KI des Eis benutzen. Das erlaube ich nicht." : "Der Dienst wollte etwas, das ich ihm nicht gebe."; case .blocked: "Gesperrt: Der Kinderschutz lässt nur ausgewählte Websites zu."
        case .gone: "Das gibt es beim Dienst nicht mehr."; case .changed: "Der Dienst hat dieses Werkzeug geändert. Schau es dir nochmals an."; case .auth(let t): t; case .address(let t): t }
    }
}

// ---------------------------------------------------------------- services
struct McpService: Codable, Identifiable, Equatable {
    var id = UUID(); var name: String, url: String
    var trusted = false                              // only the person says so, never the service
    var version: String?                             // the last protocol version that worked
    var title: String?, icon: Data?, needsLogin: Bool?
    var client: String?, clientIssuer: String?, back: String?       // a client number typed in by hand, and the login server it belongs to
    var host: String { URL(string: url)?.host ?? "?" }
}
@MainActor enum McpHub {
    #if DEBUG
    /// Tests only: lets requests through and allows http to this machine. A released app cannot do that at all.
    static var lab = false
    #else
    static let lab = false
    #endif
    static var all: [McpService] { get { Store.get("mcpServices", []) } set { Store.set("mcpServices", newValue) } }
    private static var lines: [UUID: McpLine] = [:]
    static func line(_ s: McpService, _ e: Egg) -> McpLine { if let l = lines[s.id], l.egg === e, l.s.url == s.url { return l }; let l = McpLine(s, e); lines[s.id] = l; return l }
    /// Changes the record as it is now. Nobody writes back a whole copy: it may be old and would undo what others changed meanwhile.
    static func change(_ id: UUID, _ f: (inout McpService) -> Void) { var l = all; guard let i = l.firstIndex(where: { $0.id == id }) else { return }; var n = l[i]; f(&n); if n != l[i] { l[i] = n; all = l }; lines[id]?.s = n }
    /// May anything go out at all? Asked before every request, also those of the login.
    static func gate(_ e: Egg) throws { if e.guardian.on, e.guardian.web { throw McpTrouble.blocked }; if e.net.mode == .off { throw EggError.offline }; if Egg.testing, !lab { throw McpTrouble.offline } }
    @discardableResult static func add(_ name: String, _ url: String, token: String? = nil, client: String? = nil) throws -> McpService {
        let u = try check(url); if let old = all.first(where: { $0.url == u.absoluteString }) { if let token, !token.isEmpty { McpAuth.keep(token, for: old); forget(old) }; return old }
        guard all.count < 30 else { throw McpTrouble.address("Mehr als 30 Dienste gehen nicht.") }
        let n = McpText.line(name, 40), s = McpService(name: n.isEmpty ? Self.short(u.host ?? "Dienst") : n, url: u.absoluteString, client: client.flatMap { $0.isEmpty ? nil : $0 }); all.append(s); if let token, !token.isEmpty { McpAuth.keep(token, for: s) }; return s
    }
    /// The service with its token, its results and everything in memory.
    static func delete(_ s: McpService, _ e: Egg) { lines[s.id]?.bye(); McpAuth.delete(s, e); forget(s); all.removeAll { $0.id == s.id }; McpPast.drop(s.id) }
    /// Another login may see other tools.
    static func forget(_ s: McpService) { lines[s.id] = nil }
    static func short(_ h: String) -> String { let p = h.split(separator: ".").filter { !["www", "mcp", "api", "com", "ch", "org", "io", "app", "dev", "ai", "net"].contains($0) }; return (p.last.map(String.init) ?? h).capitalized }

    /// https only, no login data inside the address.
    static func check(_ t: String) throws -> URL {
        var t = t.trimmingCharacters(in: .whitespacesAndNewlines); if !t.contains("://"), t.contains("."), !t.contains(" ") { t = "https://" + t }
        guard t.utf8.count < 1000, var c = URLComponents(string: t), let h = c.host?.lowercased(), !h.isEmpty else { throw McpTrouble.address("Das ist keine Adresse.") }
        c.scheme = c.scheme?.lowercased(); c.host = h; c.fragment = nil; guard safe(c.scheme, h) else { throw McpTrouble.address("Nur Adressen mit https gehen.") }
        guard c.user == nil, c.password == nil, !(c.queryItems ?? []).contains(where: { q in ["key", "token", "secret", "passw", "auth"].contains { q.name.lowercased().contains($0) } }) else { throw McpTrouble.address("In der Adresse steckt ein Schlüssel. Trag ihn beim Token ein, sonst landet er in fremden Protokollen.") }
        if c.path == "/" { c.path = "" }; guard let u = c.url else { throw McpTrouble.address("Das ist keine Adresse.") }; return u
    }
    static func safe(_ scheme: String?, _ host: String?) -> Bool { scheme == "https" || lab && scheme == "http" && host == "127.0.0.1" }
    nonisolated static func origin(_ u: URL?) -> String { guard let u, let s = u.scheme?.lowercased(), let h = u.host?.lowercased() else { return "?" }; return "\(s)://\(h):\(u.port ?? (s == "http" ? 80 : 443))" }

    struct Found: Equatable { var name = "", url = "", token = "" }
    /// What a QR code or the clipboard brings: an address, or the usual {"mcpServers": {name: {"url": …, "headers": …}}}.
    static func read(_ t: String) throws -> Found {
        let t = t.trimmingCharacters(in: .whitespacesAndNewlines); guard t.hasPrefix("{") else { return Found(url: try check(t).absoluteString) }
        guard let j = Js.parse(t) else { throw McpTrouble.address("Das kann ich nicht lesen.") }; let l = (j["mcpServers"] ?? j["servers"])?.pairs?.first, x = l?.v ?? j
        guard let u = (x["url"] ?? x["serverUrl"])?.string else { throw McpTrouble.address(x["command"] == nil ? "Da steht keine Adresse drin." : "Das ist ein lokaler Dienst für Computer (stdio). Auf dem iPhone und dem Ei gehen nur Dienste mit Adresse.") }
        let a = x["headers"]?.pairs?.first { $0.k.lowercased() == "authorization" }?.v.string ?? ""; return Found(name: l?.k ?? x["name"]?.string ?? "", url: try check(u).absoluteString, token: a.lowercased().hasPrefix("bearer ") ? String(a.dropFirst(7)).trimmingCharacters(in: .whitespaces) : "")
    }
}

// ---------------------------------------------------------------- one POST
/// Sends one request and hands on the answer piece by piece. Redirects to another host, port or scheme are refused: the arguments would travel along, not only the token.
final class McpPost: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    enum Piece: Sendable { case head(HTTPURLResponse), data(Data) }
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCache = nil; c.urlCredentialStorage = nil; c.timeoutIntervalForRequest = 60; c.timeoutIntervalForResource = 900; return URLSession(configuration: c) }()
    let pieces: AsyncThrowingStream<Piece, Error>; private let out: AsyncThrowingStream<Piece, Error>.Continuation, first: URLRequest, most: Int; private var sum = 0, task: URLSessionDataTask?
    init(_ r: URLRequest, most: Int) { (pieces, out) = AsyncThrowingStream.makeStream(); first = r; self.most = most; super.init(); let t = Self.session.dataTask(with: r); task = t; t.delegate = self; t.resume() }
    /// The request ends with its reader, however that one leaves: this object holds its own stream, so nobody else would notice.
    func close() { task?.cancel(); out.finish() }
    /// Ends it from outside, with the reason.
    func stop(_ e: Error) { out.finish(throwing: e) }
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection h: HTTPURLResponse, newRequest r: URLRequest, completionHandler done: @escaping (URLRequest?) -> Void) {
        func o(_ u: URL?) -> String { "\(u?.scheme ?? "")|\(u?.host?.lowercased() ?? "")|\(u?.port ?? 0)" }; guard o(r.url) == o(first.url), h.statusCode == 307 || h.statusCode == 308 || first.httpMethod == "GET" else { done(nil); return }; var n = first; n.url = r.url; done(n)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive h: URLResponse, completionHandler done: @escaping (URLSession.ResponseDisposition) -> Void) { if let h = h as? HTTPURLResponse { out.yield(.head(h)) }; done(.allow) }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive d: Data) { sum += d.count; if sum > most { out.finish(throwing: McpTrouble.big) } else { out.yield(.data(d)) } }       // counted here, not by the slow reader, or it would pile up in between
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) { if let e { out.finish(throwing: e) } else { out.finish() } }

    /// The whole answer to a small request (login, icons).
    static func whole(_ r: URLRequest, most: Int = 300_000) async throws -> (Data, HTTPURLResponse) {
        let post = McpPost(r, most: most); defer { post.close() }; var d = Data(), h: HTTPURLResponse?; do { for try await p in post.pieces { switch p { case .head(let x): h = x; case .data(let x): d += x } } } catch { throw trouble(error, sent: false) }
        try Task.checkCancellation(); guard let h else { throw McpTrouble.offline }; return (d, h)
    }
    static func trouble(_ e: Error, sent: Bool) -> Error {
        guard let u = e as? URLError else { return e }
        switch u.code { case .cancelled: return CancellationError(); case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .secureConnectionFailed, .appTransportSecurityRequiresSecureConnection: return McpTrouble.cert
        case .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet, .internationalRoamingOff, .dataNotAllowed: return McpTrouble.offline; default: return u.code == .timedOut ? McpTrouble.slow : sent ? McpTrouble.unclear("Die Verbindung brach ab.") : McpTrouble.offline }
    }
}
/// Server-sent events out of pieces of bytes: lines may end in CR, LF or both, a message may span several `data:` lines, and the last one may lack its blank line.
struct McpEvents {
    private var line: [UInt8] = [], data: [String] = [], cr = false; private(set) var size = 0
    mutating func feed(_ d: Data) -> [String] {
        var o: [String] = []; for b in d { if b == 10, cr { cr = false; continue }; cr = b == 13; if b == 10 || b == 13 { if let m = end() { o.append(m) } } else { line.append(b); size += 1 } }; return o
    }
    /// What is left when the stream ends.
    mutating func rest() -> String? { if !line.isEmpty { _ = end() }; return end() }
    private mutating func end() -> String? {
        defer { line = [] }; if line.isEmpty { guard !data.isEmpty else { return nil }; defer { data = []; size = 0 }; return data.joined(separator: "\n") }
        var l = String(decoding: line, as: UTF8.self); if l.hasPrefix("\u{FEFF}") { l.removeFirst() }; if l == "data" { data.append("") } else if l.hasPrefix("data:") { l.removeFirst(5); if l.hasPrefix(" ") { l.removeFirst() }; data.append(l) }; return nil
    }
}

// ---------------------------------------------------------------- what a service offers
struct McpHints: Equatable { var reads: Bool?, destroys: Bool? }
struct McpTool: Identifiable, Equatable {
    let name: String, title: String, about: String, schema: Js, hints: McpHints, heads: [McpHead]; var id: String { name }
    /// nil: a tool the specification tells the client to leave out.
    init?(_ j: Js) {
        guard let n = j["name"]?.string, !n.isEmpty, n.utf8.count <= 300, let s = j["inputSchema"], s.pairs != nil, let h = McpHead.all(s) else { return nil }; name = n; schema = s; heads = h; let a = j["annotations"]
        title = McpTool.label(j["title"]?.string ?? a?["title"]?.string, n); about = McpText.clean(j["description"]?.string ?? "", 4000); hints = McpHints(reads: a?["readOnlyHint"]?.bool, destroys: a?["destructiveHint"]?.bool)
    }
    /// A title that is a whole sentence does not fit a button.
    static func label(_ t: String?, _ n: String) -> String { let t = McpText.line(t ?? "", 200); return t.isEmpty || t.count > 60 ? McpText.pretty(n) : t }
}
/// An argument that also travels in a header (`x-mcp-header`).
struct McpHead: Equatable {
    let path: [String], name: String
    static func all(_ s: Js) -> [McpHead]? {
        var l: [McpHead] = [], bad = false; let ok = Set("!#$%&'*+-.^_`|~0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ")
        func walk(_ j: Js, _ path: [String], _ reach: Bool, _ deep: Int) {
            guard deep < Js.deepest else { bad = true; return }
            if let h = j["x-mcp-header"] { let t = j["type"]?.string; if reach, !path.isEmpty, let n = h.string, !n.isEmpty, n.allSatisfy({ ok.contains($0) }), ["string", "integer", "boolean"].contains(t), !l.contains(where: { $0.name.lowercased() == n.lowercased() }) { l.append(McpHead(path: path, name: n)) } else { bad = true } }
            for p in j.pairs ?? [] { if p.k == "properties", let q = p.v.pairs { for x in q { walk(x.v, path + [x.k], reach, deep + 1) } } else if ["$defs", "definitions", "patternProperties", "dependentSchemas"].contains(p.k), let q = p.v.pairs { for x in q { walk(x.v, path, false, deep + 1) } } else if !["default", "const", "enum", "examples"].contains(p.k) { if p.v.pairs != nil { walk(p.v, path, false, deep + 1) } else if let q = p.v.list { for x in q where x.pairs != nil { walk(x, path, false, deep + 1) } } } }
        }
        walk(s, [], true, 0); return bad ? nil : l
    }
    func value(_ args: Js) -> String? { var j: Js? = args; for k in path { j = j?[k] }; switch j { case .str(let s): return s; case .bool(let b): return b ? "true" : "false"; case .num(let n): return j?.int.map(String.init) ?? n; default: return nil } }
    /// Plain visible ASCII goes as it is, everything else in Base64 with the marks of the specification.
    static func safe(_ v: String) -> String { let plain = v.unicodeScalars.allSatisfy { (0x20...0x7E).contains($0.value) || $0.value == 9 } && v.trimmingCharacters(in: .whitespaces) == v && !(v.hasPrefix("=?base64?") && v.hasSuffix("?=")); return plain ? v : "=?base64?\(Data(v.utf8).base64EncodedString())?=" }
}
struct McpSource: Equatable { let uri: String, title: String, about: String, kind: String, template: Bool }
struct McpPrompt: Equatable { let name: String, title: String, about: String, args: Js }

// ---------------------------------------------------------------- the connection to one service
@MainActor final class McpLine {
    static let modern = "2026-07-28", legacy = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"], most = 6_000_000, patience = 120.0, mostItems = 500, mostPages = 12
    let egg: Egg; var s: McpService
    private(set) var can: Js = [:], guide = "", tools: [McpTool] = [], sources: [McpSource] = [], prompts: [McpPrompt] = [], cut = false, dropped = 0
    private var session: String?, started = false, loadedAt: [String: Date] = [:], count = 0
    init(_ s: McpService, _ e: Egg) { self.s = s; egg = e }
    private var old: Bool { s.version.map { $0 != Self.modern } ?? false }

    /// Asks the person; gives back the answer for the service. Only `elicitation/create` ever comes here.
    typealias Asker = (Js) async throws -> Js
    struct Ways { var progress: (Double?, Double?, String) -> Void = { _, _, _ in }; var ask: Asker?; var task: (String) -> Void = { _ in } }

    // ---- hello
    /// Finds out which age of the protocol the service speaks, and what it can do.
    func start(fresh: Bool = false) async throws {
        if started, !fresh { return }; started = false; session = nil
        if old { do { try await shake(); started = true; return } catch let e as McpTrouble { if [.offline, .cert, .blocked, .slow].contains(e) { throw e }; if case .login = e { throw e }; if case .scope = e { throw e }; s.version = nil } }        // the remembered age no longer fits: look again
        do {
            let r = try await once("server/discover", [:], version: Self.modern), l = (r["supportedVersions"]?.list ?? []).compactMap(\.string)
            if l.contains(Self.modern) { learn(r["capabilities"], r["_meta"]?["io.modelcontextprotocol/serverInfo"], r["instructions"], Self.modern) } else if l.contains(where: { Self.legacy.contains($0) }) { try await shake() } else { throw McpTrouble.version }
        } catch let e as McpTrouble {
            switch e {
            case .rpc(-32022, _, let d): if (d?["supported"]?.list ?? []).compactMap(\.string).contains(where: { Self.legacy.contains($0) }) { try await shake() } else { throw McpTrouble.version }
            case .rpc(-32020, _, _), .rpc(-32021, _, _): throw e
            case .rpc, .http(400), .http(404), .http(405), .http(406), .http(415), .http(500), .strange: try await shake()         // anything else is an older service
            default: throw e }
        }
        started = true
    }
    private func note(_ f: (inout McpService) -> Void) { f(&s); McpHub.change(s.id, f) }
    private func learn(_ c: Js?, _ info: Js?, _ g: Js?, _ v: String) {
        can = c ?? [:]; guide = McpText.clean(g?.string ?? "", 3000); let t = McpText.line((info?["title"] ?? info?["name"])?.string ?? "", 60), open = !McpAuth.has(s)
        note { $0.version = v; $0.title = t.isEmpty ? nil : t; if open { $0.needsLogin = false } }; if s.icon == nil, let l = info?["icons"]?.list { Task { await icon(l) } }
    }
    private static let caps: Js = ["elicitation": ["form": [:], "url": [:]]], me: Js = ["name": "zitro-ei", "title": "Zitro Ei", "version": "0.1"]
    private func shake() async throws {
        session = nil; let r = try await once("initialize", ["protocolVersion": .str(Self.legacy[0]), "capabilities": Self.caps, "clientInfo": Self.me], version: Self.legacy[0])
        guard let v = r["protocolVersion"]?.string, Self.legacy.contains(v) else { throw McpTrouble.version }; learn(r["capabilities"], r["serverInfo"], r["instructions"], v); try? await tell("notifications/initialized", [:])
    }
    /// An older service keeps a session for us; say goodbye, without waiting.
    func bye() { guard let id = session, let u = try? allowed() else { return }; session = nil; started = false; var r = URLRequest(url: u, timeoutInterval: 10); r.httpMethod = "DELETE"; r.setValue(id, forHTTPHeaderField: "Mcp-Session-Id"); if let t = McpAuth.now(s) { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }; Task { _ = try? await McpPost.whole(r) } }

    // ---- lists
    enum Kind: String { case tools, resources, prompts, templates = "resources/templates" }
    /// Every page of a list, within limits; kept as long as the service says, five minutes if it says nothing.
    func load(fresh: Bool = false) async throws {
        try await start(); if can["tools"] != nil { try await list(.tools, fresh) }
        if can["resources"] != nil { try await quiet { try await self.list(.resources, fresh); try await self.list(.templates, fresh) } }; if can["prompts"] != nil { try await quiet { try await self.list(.prompts, fresh) } }
    }
    /// Without the side lists a service is still useful.
    private func quiet(_ f: () async throws -> Void) async throws { do { try await f() } catch let e as McpTrouble { if case .login = e { throw e }; if e == .offline { throw e } } }
    private func list(_ k: Kind, _ fresh: Bool) async throws {
        if !fresh, let d = loadedAt[k.rawValue], d > Date() { return }; var l: [Js] = [], cursor: Js?, seen: Set<String> = [], ttl = 300_000.0, more = false
        for page in 0..<Self.mostPages {
            let r = try await once("\(k.rawValue)/list", cursor.map { ["cursor": $0] } ?? [:]); guard let x = r[k == .templates ? "resourceTemplates" : k.rawValue]?.list else { throw McpTrouble.strange }; l += x.prefix(Self.mostItems - l.count); ttl = min(ttl, max(r["ttlMs"]?.double ?? 300_000, 60_000))
            guard let c = r["nextCursor"], let t = c.string else { break }; if l.count >= Self.mostItems || !seen.insert(t).inserted || page == Self.mostPages - 1 { more = true; break }; cursor = c                  // an empty text is a valid cursor
        }
        loadedAt[k.rawValue] = Date().addingTimeInterval(ttl / 1000)
        switch k {
        case .tools: tools = []; for j in l { if let t = McpTool(j), !tools.contains(where: { $0.name == t.name }) { tools.append(t) } }; dropped = l.count - tools.count; cut = more
        case .resources: sources = sources.filter(\.template) + l.compactMap { j in guard let u = j["uri"]?.string, u.utf8.count < 2000 else { return nil }; return McpSource(uri: u, title: McpTool.label(j["title"]?.string, j["name"]?.string ?? u), about: McpText.clean(j["description"]?.string ?? "", 2000), kind: j["mimeType"]?.string ?? "", template: false) }
        case .templates: sources = sources.filter { !$0.template } + l.compactMap { j in guard let u = j["uriTemplate"]?.string, u.utf8.count < 2000 else { return nil }; return McpSource(uri: u, title: McpTool.label(j["title"]?.string, j["name"]?.string ?? u), about: McpText.clean(j["description"]?.string ?? "", 2000), kind: j["mimeType"]?.string ?? "", template: true) }
        case .prompts: prompts = l.compactMap { j in guard let n = j["name"]?.string else { return nil }; return McpPrompt(name: n, title: McpTool.label(j["title"]?.string, n), about: McpText.clean(j["description"]?.string ?? "", 2000), args: j["arguments"] ?? []) } }
    }

    // ---- use
    func call(_ t: McpTool, _ args: Js, _ w: Ways) async throws -> Js {
        func go() async throws -> Js { var h: [String: String] = [:]; if !old { for x in t.heads { if let v = x.value(args) { h["Mcp-Param-\(x.name)"] = McpHead.safe(v) } } }; return try await rounds("tools/call", ["name": .str(t.name), "arguments": args], t.name, h, w) }
        // refused because of the headers, before anything ran: the tool has changed, so the person decides again
        do { return try await go() } catch McpTrouble.rpc(-32020, let m, let d) { try await list(.tools, true); guard let n = tools.first(where: { $0.name == t.name }) else { throw McpTrouble.gone }; throw n == t ? McpTrouble.rpc(-32020, m, d) : McpTrouble.changed }
    }
    func read(_ uri: String, _ w: Ways) async throws -> Js { try await rounds("resources/read", ["uri": .str(uri)], uri, [:], w) }
    func prompt(_ n: String, _ args: Js, _ w: Ways) async throws -> Js { try await rounds("prompts/get", ["name": .str(n), "arguments": args], n, [:], w) }

    /// One request and the questions the service asks back; each round is a request of its own.
    private func rounds(_ m: String, _ p: Js, _ name: String, _ heads: [String: String], _ w: Ways) async throws -> Js {
        try await start(); var q = p
        for _ in 0..<8 {
            let r: Js; do { r = try await once(m, q, name: name, heads: heads, ways: w) } catch McpTrouble.rpc(-32042, _, let d) {            // 2025-11-25: open a page first, then ask again
                guard let l = d?["elicitations"]?.list, !l.isEmpty else { throw McpTrouble.strange }; for e in l.prefix(3) { guard try await answer(["method": "elicitation/create", "params": e.with("mode", "url")], w)["action"]?.string == "accept" else { throw CancellationError() } }; continue }
            switch r["resultType"]?.string ?? "complete" {
            case "complete": return r
            case "input_required":
                q = p; let l = r["inputRequests"]?.pairs ?? []; guard l.count <= 6, !l.isEmpty || r["requestState"] != nil else { throw McpTrouble.strange }; if l.isEmpty { try await Task.sleep(for: .seconds(1)) }
                var a: [Js.Pair] = []; for x in l { a.append(.init(k: x.k, v: try await answer(x.v, w))) }; if !a.isEmpty { q = q.with("inputResponses", .obj(a)) }; if let st = r["requestState"] { q = q.with("requestState", st) }
            case "task": guard m == "tools/call", let id = r["taskId"]?.string else { throw McpTrouble.strange }; w.task(id); return try await follow(id, r, w)
            default: throw McpTrouble.strange }
        }
        throw McpTrouble.strange
    }
    private func answer(_ x: Js, _ w: Ways) async throws -> Js { guard x["method"]?.string == "elicitation/create", let p = x["params"], let ask = w.ask else { throw McpTrouble.asks(x["method"]?.string ?? "") }; return try await ask(p) }

    /// A long job (extension io.modelcontextprotocol/tasks): looks again at the pace the service asks for.
    func follow(_ id: String, _ first: Js? = nil, _ w: Ways) async throws -> Js {
        try await start(); var t = first ?? [:], done: Set<String> = [], misses = 0; let since = Date()
        do {
            while true {
                switch t["status"]?.string {
                case "completed": guard let r = t["result"] else { throw McpTrouble.strange }; return r
                case "failed": throw McpTrouble.rpc(t["error"]?["code"]?.int ?? 0, t["error"]?["message"]?.string ?? t["statusMessage"]?.string ?? "", nil)
                case "cancelled": throw McpTrouble.rpc(0, "Abgebrochen", nil)
                case "input_required": for x in t["inputRequests"]?.pairs ?? [] where !done.contains(x.k) { guard done.count < 8 else { throw McpTrouble.strange }; done.insert(x.k); let a = try await answer(x.v, w); _ = try await once("tasks/update", ["taskId": .str(id), "inputResponses": .obj([.init(k: x.k, v: a)])], name: id) }
                default: break }
                w.progress(nil, nil, McpText.line(t["statusMessage"]?.string ?? "", 120)); guard -since.timeIntervalSinceNow < 3600 else { throw McpTrouble.slow }
                try await Task.sleep(for: .milliseconds(Int(min(30_000, max(t.isEmpty ? 0 : 500, t["pollIntervalMs"]?.double ?? 2000)))))
                do { t = try await once("tasks/get", ["taskId": .str(id)], name: id); misses = 0 } catch let e as McpTrouble { misses += 1; guard misses < 4, e == .offline || e == .slow else { throw e } }                       // asking is harmless, so it may be repeated
            }
        } catch is CancellationError { Task { _ = try? await once("tasks/cancel", ["taskId": .str(id)], name: id) }; throw CancellationError() }
    }

    // ---- the wire
    private func headers(_ r: inout URLRequest, _ m: String, _ v: String, _ token: String?) {
        r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept"); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent")
        if m != "initialize" || v == Self.modern { r.setValue(v, forHTTPHeaderField: "MCP-Protocol-Version") }; if v == Self.modern { r.setValue(m, forHTTPHeaderField: "Mcp-Method") } else if let session { r.setValue(session, forHTTPHeaderField: "Mcp-Session-Id") }; if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    }
    private func allowed() throws -> URL {
        try McpHub.gate(egg); guard let u = URL(string: s.url), McpHub.safe(u.scheme, u.host) else { throw McpTrouble.address("Nur Adressen mit https gehen.") }; return u
    }
    /// A message that gets no result: a notification, or the answer to a question of an older service.
    private func tell(_ m: String, _ p: Js, reply: (Js, Js)? = nil) async throws {
        let u = try allowed(); var r = URLRequest(url: u, timeoutInterval: 20); headers(&r, m, s.version ?? Self.legacy[0], try await McpAuth.token(s, egg))
        let b: Js = reply.map { ["jsonrpc": "2.0", "id": $0.0, $0.1["code"] == nil ? "result" : "error": $0.1] } ?? ["jsonrpc": "2.0", "method": .str(m), "params": p]; r.httpBody = Data(b.text.utf8); try await egg.net.connect(u.host ?? ""); try await egg.net.pay(r.httpBody!.count + 400); _ = try await McpPost.whole(r)
    }
    /// One request, one answer. A login that ran out is renewed once; nothing else is ever sent twice from here.
    private func once(_ m: String, _ p: Js, version: String? = nil, name: String? = nil, heads: [String: String] = [:], ways: Ways = Ways()) async throws -> Js {
        _ = try allowed(); let used = try await McpAuth.token(s, egg); do { return try await one(m, p, version, name, heads, ways) }
        catch McpTrouble.login(let c) { guard try await McpAuth.renew(s, egg, used) else { note { $0.needsLogin = true }; throw McpTrouble.login(c) }; return try await one(m, p, version, name, heads, ways) }
        catch McpTrouble.http(404) where old && session != nil && m != "initialize" { try await shake(); return try await one(m, p, version, name, heads, ways) }     // the session is gone, so the service did nothing
    }
    private func one(_ m: String, _ p: Js, _ version: String?, _ name: String?, _ heads: [String: String], _ w: Ways) async throws -> Js {
        let u = try allowed(), v = version ?? s.version ?? Self.modern, token = try await McpAuth.token(s, egg); count += 1; let id = count, tag = "p\(id)"; var r = URLRequest(url: u, timeoutInterval: m == "tools/call" ? 900 : 30); headers(&r, m, v, token)
        var q = p; if v == Self.modern {
            q = p.with("_meta", ["io.modelcontextprotocol/protocolVersion": .str(v), "io.modelcontextprotocol/clientInfo": Self.me, "io.modelcontextprotocol/clientCapabilities": Self.caps.with("extensions", ["io.modelcontextprotocol/tasks": [:]]), "progressToken": .str(tag)])
            if let name { r.setValue(McpHead.safe(name), forHTTPHeaderField: "Mcp-Name") }; for (k, x) in heads { r.setValue(x, forHTTPHeaderField: k) }
        } else if m == "tools/call" { q = p.with("_meta", ["progressToken": .str(tag)]) }
        let body: Js = ["jsonrpc": "2.0", "id": .num(String(id)), "method": .str(m), "params": q]; r.httpBody = Data(body.text.utf8); guard r.httpBody!.count < 200_000 else { throw McpTrouble.big }
        try await egg.net.connect(u.host ?? ""); try await egg.net.pay(r.httpBody!.count + 500)
        var head: HTTPURLResponse?, d = Data(), ev = McpEvents(), stream = false, heard = Date(), asking = false, sent = false; let tool = m == "tools/call", end = Date().addingTimeInterval(tool ? 900 : 60)
        /// A message of the stream; the result if it is the one waited for.
        func take(_ t: String) async throws -> Js? {
            guard !t.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }; guard let j = Js.parse(t) else { throw McpTrouble.strange }; guard let meth = j["method"]?.string else { return j["id"]?.int == id || j["id"]?.isNull == true && j["error"] != nil ? try result(j) : nil }
            if let back = j["id"] { guard v != Self.modern else { return nil }; asking = true; defer { asking = false; heard = Date() }; try await serve(meth, back, j["params"] ?? [:], w) } else if meth == "notifications/progress", j["params"]?["progressToken"]?.string == tag { let x = j["params"]!; w.progress(x["progress"]?.double, x["total"]?.double, McpText.line(x["message"]?.string ?? "", 120)) }
            return nil
        }
        // quiet for two minutes, or a quarter of an hour in all: enough; the time in which the person answers a question does not count
        let post = McpPost(r, most: Self.most), dog = Task { while !Task.isCancelled { try await Task.sleep(for: .seconds(1)); if !asking, -heard.timeIntervalSinceNow > Self.patience || end < Date() { post.stop(McpTrouble.slow) } } }; defer { dog.cancel(); post.close() }; sent = true
        do {
            for try await x in post.pieces {
                heard = Date(); switch x {
                case .head(let h):
                    head = h; stream = h.value(forHTTPHeaderField: "Content-Type")?.lowercased().hasPrefix("text/event-stream") ?? false; try door(h)
                    if m == "initialize", h.statusCode == 200, let i = h.value(forHTTPHeaderField: "Mcp-Session-Id"), i.utf8.count < 2000 { session = i }
                case .data(let x):
                    try await egg.net.pay(x.count); heard = Date()
                    if stream { for t in ev.feed(x) { if let r = try await take(t) { return r } } } else { d += x }
                }
            }
            try Task.checkCancellation(); guard let h = head else { throw McpTrouble.offline }; if stream { if let t = ev.rest(), let r = try await take(t) { return r }; throw McpTrouble.offline }
            let j = Js.parse(d); if let j, j["error"] != nil || h.statusCode == 200 && j["result"] != nil { return try result(j) }; throw h.statusCode == 200 || h.statusCode == 202 ? McpTrouble.strange : McpTrouble.http(h.statusCode)
        } catch is CancellationError { stop(m, id, v); throw CancellationError() } catch {
            let e = McpPost.trouble(error, sent: sent && tool); if e is CancellationError { stop(m, id, v) }; guard tool, sent else { throw e }
            switch e { case McpTrouble.slow: stop(m, id, v); throw McpTrouble.unclear("Der Dienst braucht zu lange."); case McpTrouble.big: throw McpTrouble.unclear("Die Antwort ist zu gross für das Ei."); case McpTrouble.strange: throw McpTrouble.unclear("Die Antwort ist unverständlich oder unvollständig."); case McpTrouble.http(500...): throw McpTrouble.unclear("Der Dienst hat eine Störung."); case McpTrouble.offline where head != nil: throw McpTrouble.unclear("Die Verbindung brach ab."); case EggError.offline: throw McpTrouble.unclear("Das Netz ist weg."); default: throw e }
        }
    }
    /// Closing the stream is the cancellation; only older services want to be told.
    private func stop(_ m: String, _ id: Int, _ v: String) { if v != Self.modern, m != "initialize" { Task { try? await tell("notifications/cancelled", ["requestId": .num(String(id)), "reason": "Vom Menschen abgebrochen"]) } } }
    private func door(_ h: HTTPURLResponse) throws {
        let c = h.value(forHTTPHeaderField: "WWW-Authenticate") ?? ""
        switch h.statusCode { case 401: throw McpTrouble.login(c); case 403 where McpAuth.challenge(c)["error"] == "insufficient_scope": throw McpTrouble.scope(c); case 300..<400: throw McpTrouble.moved; default: break }
    }
    private func result(_ j: Js) throws -> Js { if let e = j["error"] { throw McpTrouble.rpc(e["code"]?.int ?? 0, McpText.clean(e["message"]?.string ?? "", 600), e["data"]) }; guard let r = j["result"], r.pairs != nil else { throw McpTrouble.strange }; return r }
    /// Older services ask back inside the running answer. Only questions to the person are answered, never the AI, never files.
    private func serve(_ m: String, _ id: Js, _ p: Js, _ w: Ways) async throws {
        switch m {
        case "ping": try await tell("", [:], reply: (id, [:]))
        case "elicitation/create": if let ask = w.ask { try await tell("", [:], reply: (id, try await ask(p))) } else { try await tell("", [:], reply: (id, ["action": "cancel"])) }
        default: try await tell("", [:], reply: (id, ["code": -32601, "message": "Not supported"])) }
    }

    // ---- icon
    /// From the same place as the service or inside the message, without any login, PNG or JPEG by their first bytes, and small.
    private func icon(_ l: [Js]) async {
        for i in l.prefix(6) {
            guard let t = i["src"]?.string else { continue }; var d: Data?
            if t.hasPrefix("data:image/"), t.utf8.count < 400_000, let k = t.range(of: ";base64,") { d = Data(base64Encoded: String(t[k.upperBound...])) }
            else if let u = URL(string: t), McpHub.safe(u.scheme, u.host), McpHub.origin(u) == McpHub.origin(URL(string: s.url)), (try? allowed()) != nil { d = try? await McpPost.whole(URLRequest(url: u, timeoutInterval: 15)).0; if let d { try? await egg.net.pay(d.count) } }
            guard let d, let im = McpPicture.load(d, 96), let p = im.pngData() else { continue }; note { $0.icon = p }; egg.dirty = true; return
        }
    }
}
private extension Js { var isEmpty: Bool { pairs?.isEmpty ?? list?.isEmpty ?? false } }

/// Pictures from outside: known formats only, and never decoded in full size.
enum McpPicture {
    static func load(_ d: Data, _ px: Int) -> UIImage? {
        let b = [UInt8](d.prefix(12)); guard b.starts(with: [0x89, 0x50, 0x4E, 0x47]) || b.starts(with: [0xFF, 0xD8, 0xFF]) || b.starts(with: [0x47, 0x49, 0x46, 0x38]) || b.count == 12 && b.starts(with: [0x52, 0x49, 0x46, 0x46]) && Array(b[8...]) == [0x57, 0x45, 0x42, 0x50] else { return nil }
        guard let s = CGImageSourceCreateWithData(d as CFData, [kCGImageSourceShouldCache: false] as CFDictionary), let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0, w <= 12_000, h <= 12_000, w * h <= 50_000_000 else { return nil }
        guard let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: px] as CFDictionary) else { return nil }; return UIImage(cgImage: i)
    }
}

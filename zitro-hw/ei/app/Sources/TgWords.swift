import Foundation
import zlib

/// One value of Telegram's language TL. Read without believing any of it: a wrong kind is the same as nothing.
indirect enum Tl: Equatable, ExpressibleByIntegerLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral {
    case int(Int64), real(Double), bytes(Data), list([Tl]), on, thing(String, [String: Tl])
    init(integerLiteral v: Int64) { self = .int(v) }
    init(stringLiteral v: String) { self = .bytes(Data(v.utf8)) }
    init(arrayLiteral l: Tl...) { self = .list(l) }
    static func text(_ s: String) -> Tl { .bytes(Data(s.utf8)) }
    static func flag(_ b: Bool) -> Tl { .thing(b ? "boolTrue" : "boolFalse", [:]) }
    subscript(_ k: String) -> Tl? { if case .thing(_, let d) = self { return d[k] }; return nil }
    var name: String { if case .thing(let n, _) = self { return n }; return "" }
    var list: [Tl] { if case .list(let l) = self { return l }; return [] }
    var data: Data? { if case .bytes(let d) = self { return d }; return nil }
    func int(_ k: String) -> Int64? { if case .int(let n)? = self[k] { return n }; return nil }
    func num(_ k: String) -> Int { Int(int(k) ?? 0) }
    func has(_ k: String) -> Bool { self[k] == .on }
    func text(_ k: String) -> String? { self[k]?.data.map { String(decoding: $0, as: UTF8.self) } }
    func items(_ k: String) -> [Tl] { self[k]?.list ?? [] }

    /// Bytes as the language writes them: the length, the bytes, zeros up to the next multiple of four.
    static func pack(_ d: Data) -> Data { var o = d.count < 254 ? Data([UInt8(d.count)]) : Data([254, UInt8(d.count & 255), UInt8(d.count >> 8 & 255), UInt8(d.count >> 16 & 255)]); o += d; while o.count % 4 != 0 { o.append(0) }; return o }
}

/// What can be wrong with something read. The person never sees these words.
enum TlBad: Error { case short, unknown(UInt32), deep, many, kind }

/// The official schema, read from its own text (`Resources/telegram.tl`, made by tools/telegram_schema.py). An object in this language does not say how long it is: whoever
/// does not know one kind cannot find the next. So the whole table is here, not just the kinds the chat uses, and anything that is not in it stops the reading at once.
final class TlBook: @unchecked Sendable {
    static let layer = 225
    indirect enum Kind: Equatable { case int, long, real, bytes, wide(Int), flags, on, any, list(Kind, Bool), one(String) }
    struct Field { let name: String, kind: Kind, of: String, bit: Int }
    struct Entry { let name: String, id: UInt32, fields: [Field], type: String }
    private(set) var byID: [UInt32: Entry] = [:], byName: [String: Entry] = [:], methods: [String: Entry] = [:]
    static let shared = TlBook((try? String(contentsOf: Bundle.main.url(forResource: "telegram", withExtension: "tl") ?? URL(fileURLWithPath: "/"), encoding: .utf8)) ?? "")
    init(_ text: String) {
        var calls = false
        for l in text.split(separator: "\n") where !l.hasPrefix("//") {
            if l.hasPrefix("---") { calls = true; continue }; let w = l.split(separator: " "), h = w[0].split(separator: "#"); guard h.count == 2, let id = UInt32(h[1], radix: 16), w.count >= 3 else { continue }; let name = String(h[0])
            let e = Entry(name: name, id: id, fields: w[1..<(w.count - 2)].map(Self.field), type: String(w[w.count - 1])); if calls { methods[name] = e } else { byID[id] = e; byName[name] = e }
        }
    }
    private static func field(_ s: Substring) -> Field {
        let i = s.firstIndex(of: ":")!, name = String(s[..<i]); var t = s[s.index(after: i)...], of = "", bit = 0; if let q = t.firstIndex(of: "?") { let f = t[..<q].split(separator: "."); of = String(f[0]); bit = Int(f[1]) ?? 0; t = t[t.index(after: q)...] }; return Field(name: name, kind: kind(t), of: of, bit: bit)
    }
    private static func kind(_ t: Substring) -> Kind {
        switch t { case "int": .int; case "long": .long; case "double": .real; case "string", "bytes": .bytes; case "int128": .wide(16); case "int256": .wide(32); case "#": .flags; case "true": .on; case "!X", "X", "Object": .any
        case _ where t.hasPrefix("Vector<"): .list(kind(t.dropFirst(7).dropLast()), true); case _ where t.hasPrefix("vector<"): .list(kind(t.dropFirst(7).dropLast()), false); default: .one(String(t)) }
    }

    // ---- reading
    struct Reader {
        let d: Data; var at: Int, deep = 0, left = 200_000; private let end: Int
        init(_ d: Data) { self.d = d; at = 0; end = d.count }
        var rest: Int { end - at }
        mutating func take(_ n: Int) throws -> Data { guard n >= 0, n <= rest else { throw TlBad.short }; defer { at += n }; return d.part(at, n) }
        mutating func int() throws -> Int32 { guard rest >= 4 else { throw TlBad.short }; defer { at += 4 }; return d.int(at) }
        mutating func long() throws -> Int64 { guard rest >= 8 else { throw TlBad.short }; defer { at += 8 }; return d.long(at) }
        var id: UInt32 { rest >= 4 ? UInt32(bitPattern: d.int(at)) : 0 }
        mutating func bytes() throws -> Data {
            guard rest >= 4 else { throw TlBad.short }; let a = Int(d[d.startIndex + at]); var n = a, h = 1; if a == 254 { n = Int(UInt32(bitPattern: d.int(at)) >> 8); h = 4 } else if a == 255 { throw TlBad.kind }
            let all = (h + n + 3) / 4 * 4; guard all <= rest else { throw TlBad.short }; defer { at += all }; return d.part(at + h, n)
        }
    }
    /// One object of the kind that belongs here. The number in front of it has to be known and of that kind.
    func read(_ r: inout Reader, _ k: Kind) throws -> Tl {
        r.left -= 1; guard r.left > 0 else { throw TlBad.many }
        switch k {
        case .int: return .int(Int64(try r.int())); case .flags: return .int(Int64(UInt32(bitPattern: try r.int()))); case .long: return .int(try r.long()); case .real: return .real(Double(bitPattern: UInt64(bitPattern: try r.long())))
        case .bytes: return .bytes(try r.bytes()); case .wide(let n): return .bytes(try r.take(n)); case .on: return .on
        case .list(let k, let boxed):
            if boxed { guard try r.int() == 0x1cb5c415 else { throw TlBad.kind } }; let n = Int(try r.int()); guard n >= 0, n <= r.rest / 4, n <= r.left else { throw TlBad.many }          // nothing in a list is shorter than four bytes
            var l: [Tl] = []; l.reserveCapacity(min(n, 1000)); r.deep += 1; defer { r.deep -= 1 }; guard r.deep < 64 else { throw TlBad.deep }; for _ in 0..<n { l.append(try read(&r, k)) }; return .list(l)
        case .any: guard let e = byID[r.id] else { throw TlBad.unknown(r.id) }; return try body(&r, e, boxed: true)
        case .one(let t):
            if let e = byName[t], e.type != t { return try body(&r, e, boxed: false) }                                                              // a small letter: without its number
            let id = r.id; guard let e = byID[id] else { throw TlBad.unknown(id) }; guard e.type == t else { throw TlBad.kind }; return try body(&r, e, boxed: true)
        }
    }
    private func body(_ r: inout Reader, _ e: Entry, boxed: Bool) throws -> Tl {
        if boxed { _ = try r.int() }; r.deep += 1; defer { r.deep -= 1 }; guard r.deep < 64 else { throw TlBad.deep }; var d: [String: Tl] = [:], flags: [String: Int64] = [:]
        for f in e.fields { if !f.of.isEmpty, (flags[f.of] ?? 0) >> Int64(f.bit) & 1 == 0 { continue }; let v = try read(&r, f.kind); if f.kind == .flags, case .int(let n) = v { flags[f.name] = n } else { d[f.name] = v } }
        return .thing(e.name, d)
    }
    /// The whole of it, nothing left over.
    func read(_ d: Data, _ k: Kind) throws -> Tl { var r = Reader(d); let t = try read(&r, k); guard r.rest == 0 else { throw TlBad.kind }; return t }
    /// What a method gives back. A method around another one gives what the inner one does.
    func result(_ call: Tl) -> Kind { guard let m = methods[call.name] else { return .any }; if m.type == "X", let q = call["query"] { return result(q) }; return Self.kind(Substring(m.type)) }

    // ---- writing
    /// Only for what the egg itself makes; a field that is missing is a mistake in the egg, and then nothing goes out.
    func write(_ t: Tl) throws -> Data { var o = Data(); try write(t, .any, &o); return o }
    private func write(_ t: Tl, _ k: Kind, _ o: inout Data) throws {
        switch (k, t) {
        case (.int, .int(let n)), (.flags, .int(let n)): guard let x = Int32(exactly: n) else { throw TlBad.kind }; o += Data(le: x); case (.long, .int(let n)): o += Data(le: n); case (.real, .real(let x)): o += Data(le: Int64(bitPattern: x.bitPattern)); case (.bytes, .bytes(let d)): guard d.count < 1 << 24 else { throw TlBad.many }; o += Tl.pack(d)
        case (.wide(let n), .bytes(let d)): guard d.count == n else { throw TlBad.kind }; o += d; case (.on, .on): break
        case (.list(let k, let boxed), .list(let l)): if boxed { o += Data(le: Int32(0x1cb5c415)) }; o += Data(le: Int32(l.count)); for x in l { try write(x, k, &o) }
        case (.any, .thing(let n, let d)), (.one, .thing(let n, let d)):
            guard let e = methods[n] ?? byName[n] else { throw TlBad.kind }; var bare = false; if case .one(let t) = k { bare = t == e.name && e.type != t; guard bare || e.type == t else { throw TlBad.kind } }; if !bare { o += Data(le: Int32(bitPattern: e.id)) }
            guard Set(d.keys).isSubset(of: e.fields.map(\.name)) else { throw TlBad.kind }
            for f in e.fields { if f.kind == .flags { o += Data(le: Int32(bitPattern: e.fields.filter { $0.of == f.name && d[$0.name] != nil }.reduce(UInt32(0)) { $0 | 1 << UInt32($1.bit) })); continue }; guard let v = d[f.name] else { if f.of.isEmpty { throw TlBad.kind }; continue }; try write(v, f.kind, &o) }
        default: throw TlBad.kind }
    }

    /// Unpacks what the server has squeezed (gzip), and stops as soon as it gets bigger than allowed: a few bytes can blow up to gigabytes.
    static func unzip(_ d: Data, most: Int = 8_000_000) throws -> Data {
        var z = z_stream(), out = Data(), buf = [UInt8](repeating: 0, count: 65536), src = [UInt8](d); guard !src.isEmpty, inflateInit2_(&z, 16 + MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw TlBad.short }; defer { inflateEnd(&z) }
        return try src.withUnsafeMutableBufferPointer { s in z.next_in = s.baseAddress; z.avail_in = UInt32(s.count)
            while true { let r = buf.withUnsafeMutableBufferPointer { b in z.next_out = b.baseAddress; z.avail_out = UInt32(b.count); return inflate(&z, Z_NO_FLUSH) }; out.append(contentsOf: buf[0..<(buf.count - Int(z.avail_out))]); if out.count > most { throw TlBad.many }; if r == Z_STREAM_END { return out }; guard r == Z_OK, z.avail_in > 0 || z.avail_out == 0 else { throw TlBad.short } } }
    }
}

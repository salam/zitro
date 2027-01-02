import Foundation
import CryptoKit
import CommonCrypto

/// What Telegram's protocol needs of arithmetic and ciphers, after core.telegram.org/mtproto/auth_key, /description and /api/srp.
/// AES, SHA and PBKDF2 are the system's. Only powers of big numbers are our own: no system library offers them, and a foreign one would hold the person's key.
enum TgMath {
    /// The only source of chance here. Without it nothing may go on: a guessable number would be worse than a crash.
    static func random(_ n: Int) -> Data { var b = [UInt8](repeating: 0, count: n); guard SecRandomCopyBytes(kSecRandomDefault, n, &b) == errSecSuccess else { fatalError("no random numbers") }; return Data(b) }
    static func long() -> Int64 { random(8).long(0) }
    static func sha1(_ d: Data) -> Data { Data(Insecure.SHA1.hash(data: d)) }
    static func sha256(_ d: Data) -> Data { Data(SHA256.hash(data: d)) }
    static func xor(_ a: Data, _ b: Data) -> Data { Data(zip(a, b).map { $0 ^ $1 }) }
    /// Takes as long for the first wrong byte as for the last one.
    static func same(_ a: Data, _ b: Data) -> Bool { a.count == b.count && zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0 }

    // ---- AES-256 in the mode «infinite garble extension»: each block is mixed with the plain and the secret one before it
    static func ige(_ d: Data, key: Data, iv: Data, encrypt: Bool) -> Data? {
        guard d.count % 16 == 0, key.count == 32, iv.count == 32 else { return nil }; var c: CCCryptorRef?; let k = [UInt8](key), v = [UInt8](iv), s = [UInt8](d), n = s.count
        guard CCCryptorCreate(CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode), k, 32, nil, &c) == kCCSuccess, let c else { return nil }; defer { CCCryptorRelease(c) }
        var out = [UInt8](repeating: 0, count: n), a = Array(encrypt ? v[0..<16] : v[16..<32]), b = Array(encrypt ? v[16..<32] : v[0..<16]), x = [UInt8](repeating: 0, count: 16), y = x, moved = 0, good = true
        s.withUnsafeBufferPointer { s in out.withUnsafeMutableBufferPointer { o in a.withUnsafeMutableBufferPointer { a in b.withUnsafeMutableBufferPointer { b in x.withUnsafeMutableBufferPointer { x in y.withUnsafeMutableBufferPointer { y in
            var i = 0; while i < n { var j = 0; while j < 16 { x[j] = s[i + j] ^ a[j]; j += 1 }; if CCCryptorUpdate(c, x.baseAddress!, 16, y.baseAddress!, 16, &moved) != kCCSuccess || moved != 16 { good = false }; j = 0; while j < 16 { o[i + j] = y[j] ^ b[j]; a[j] = o[i + j]; b[j] = s[i + j]; j += 1 }; i += 16 }
        } } } } } }
        return good ? Data(out) : nil
    }
    /// The running cipher around the line (AES-256 in counter mode). It hides nothing that is not hidden already; the web address of Telegram demands it.
    final class Stream { private var c: CCCryptorRef?
        init?(_ key: Data, _ iv: Data) { guard key.count == 32, iv.count == 16, CCCryptorCreateWithMode(CCOperation(kCCEncrypt), CCMode(kCCModeCTR), CCAlgorithm(kCCAlgorithmAES), CCPadding(ccNoPadding), [UInt8](iv), [UInt8](key), 32, nil, 0, 0, CCModeOptions(kCCModeOptionCTR_BE), &c) == kCCSuccess else { return nil } }
        deinit { if let c { CCCryptorRelease(c) } }
        func run(_ d: Data) -> Data { guard let c, !d.isEmpty else { return d }; var o = [UInt8](repeating: 0, count: d.count), n = 0; guard CCCryptorUpdate(c, [UInt8](d), d.count, &o, d.count, &n) == kCCSuccess, n == d.count else { fatalError("cipher") }; return Data(o) }
    }

    // ---- messages (MTProto 2.0)
    /// Key and start of one message. `x` is 0 for what the client sends and 8 for what the server sends.
    static func keys(_ auth: Data, _ msg: Data, _ x: Int) -> (Data, Data) { let a = sha256(msg + auth.part(x, 36)), b = sha256(auth.part(40 + x, 36) + msg); return (a.part(0, 8) + b.part(8, 16) + a.part(24, 8), b.part(0, 8) + a.part(8, 16) + b.part(24, 8)) }
    static func mark(_ auth: Data, _ plain: Data, _ x: Int) -> Data { sha256(auth.part(88 + x, 32) + plain).part(8, 16) }

    // ---- the product that the server wants taken apart (Pollard, with Brent's steps)
    static func prime(_ n: UInt64) -> Bool {
        if n < 2 { return false }; for p in [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37] as [UInt64] where n % p == 0 { return n == p }; let s = (n - 1).trailingZeroBitCount, d = (n - 1) >> UInt64(s)
        next: for a in [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37] as [UInt64] { var x = power(a, d, n); if x == 1 || x == n - 1 { continue }; for _ in 1..<max(1, s) { x = times(x, x, n); if x == n - 1 { continue next } }; return false }; return true          // these bases decide for all 64-bit numbers
    }
    private static func times(_ a: UInt64, _ b: UInt64, _ n: UInt64) -> UInt64 { n.dividingFullWidth(a.multipliedFullWidth(by: b)).remainder }
    private static func power(_ a: UInt64, _ e: UInt64, _ n: UInt64) -> UInt64 { var r: UInt64 = 1, b = a % n, e = e; while e > 0 { if e & 1 == 1 { r = times(r, b, n) }; b = times(b, b, n); e >>= 1 }; return r }
    /// Both primes, the smaller one first. Nothing if it is not such a product, or if it would take for ever.
    static func factor(_ n: UInt64) -> (UInt64, UInt64)? {
        guard n > 8, n % 2 == 1, !prime(n) else { return nil }; func gcd(_ a: UInt64, _ b: UInt64) -> UInt64 { var a = a, b = b; while b != 0 { (a, b) = (b, a % b) }; return a }
        for c in 1...8 as ClosedRange<UInt64> { var y: UInt64 = 2, r = 1, q: UInt64 = 1, g: UInt64 = 1, x = y, old = y; func f(_ v: UInt64) -> UInt64 { let (s, o) = times(v, v, n).addingReportingOverflow(c); return o || s >= n ? s &- n : s }
            while g == 1, r < 1 << 20 { x = y; for _ in 0..<r { y = f(y) }; var k = 0; while k < r, g == 1 { old = y; for _ in 0..<min(128, r - k) { y = f(y); q = times(q, x > y ? x - y : y - x, n) }; g = gcd(q, n); k += 128 }; r *= 2 }
            if g == n || g == 0 { g = 1; var t = 0; while g == 1, t < 1 << 20 { old = f(old); g = gcd(x > old ? x - old : old - x, n); t += 1 } }
            if g > 1, g < n { let a = min(g, n / g), b = max(g, n / g); return a != b && prime(a) && prime(b) ? (a, b) : nil } }
        return nil
    }

    // ---- RSA
    struct Lock { let n: Data, e: Data
        /// The short name of the key: the last 64 bits of SHA1 over both numbers, written as the schema writes them.
        var id: Int64 { sha1(Tl.pack(n) + Tl.pack(e)).long(12) }
        /// From the usual text form (PKCS#1): a sequence of two whole numbers.
        init?(_ text: String) {
            guard let d = Data(base64Encoded: text.split(separator: "\n").filter { !$0.hasPrefix("-") }.joined()) else { return nil }; var at = 0
            func piece(_ tag: UInt8) -> Data? { guard at + 2 < d.count, d[at] == tag else { return nil }; var n = Int(d[at + 1]); at += 2; if n > 127 { let k = n - 128; guard (1...2).contains(k), at + k < d.count else { return nil }; n = 0; for _ in 0..<k { n = n << 8 | Int(d[at]); at += 1 } }; guard at + n <= d.count else { return nil }; defer { at += tag == 0x30 ? 0 : n }; return d.part(at, n) }
            guard piece(0x30) != nil, let a = piece(2), let b = piece(2) else { return nil }; n = Data(a.drop { $0 == 0 }); e = Data(b.drop { $0 == 0 }); guard n.count == 256 else { return nil }
        }
        init(n: Data, e: Data) { self.n = n; self.e = e }
    }
    /// RSA_PAD of step 4.1. `pad` and `temp` are for the worked example only.
    static func seal(_ d: Data, _ k: Lock, pad: Data? = nil, temp: Data? = nil) -> Data? {
        guard d.count <= 144, let m = TgMod(k.n) else { return nil }; let full = d + (pad ?? random(192 - d.count)); guard full.count == 192 else { return nil }
        while true { let t = temp ?? random(32); guard let a = ige(Data(full.reversed()) + sha256(t + full), key: t, iv: Data(count: 32), encrypt: true) else { return nil }; let b = xor(t, sha256(a)) + a; if TgMod.less(b, k.n) { return m.power(b, k.e) }; if temp != nil { return nil } }
    }

    // ---- the numbers of the key exchange
    /// The prime that Telegram names itself on its page about the key; checked there, so the long check can be left out for it.
    static let known = Data(hex: "C71CAEB9C6B1C9048E6C522F70F13F73980D40238E3E21C14934D037563D930F48198A0AA7C14058229493D22530F4DBFA336F6E0AC925139543AED44CCE7C3720FD51F69458705AC68CD4FE6B6B13ABDC9746512969328454F18FAF8C595F642477FE96BB2A941D5BCD1D4AC8CC49880708FA9B378E3C4F3A9060BEE67CF9A4A4A695811051907E162753B56B0F6B410DBA74D8A84B2A14B3144E0EF1284754FD17ED950D5965B4B9DD46582DB1178D169C6BC465B0D6FF9CA3928FEF5B9AE4E418FC15E83EBEA0F87FA9FF5EED70050DED2849F47BF959D956850CE929851F0D8115F635B105EE2E4E15D04B2454BF6F4FADF034B10403119CD8E3B92FCC5B")
    /// A safe prime of 2048 bits, and `g` makes the half of all numbers that it should.
    static func fits(g: Int, p: Data) -> Bool {
        guard p.count == 256, p[p.startIndex] >= 128, p.last! & 1 == 1 else { return false }; func rest(_ m: Int) -> Int { p.reduce(0) { ($0 << 8 | Int($1)) % m } }
        switch g { case 2: guard rest(8) == 7 else { return false }; case 3: guard rest(3) == 2 else { return false }; case 4: break; case 5: guard [1, 4].contains(rest(5)) else { return false }
        case 6: guard [19, 23].contains(rest(24)) else { return false }; case 7: guard [3, 5, 6].contains(rest(7)) else { return false }; default: return false }
        return p == known || prime(p) && prime(half(p))
    }
    /// (p - 1) / 2 of an odd p.
    private static func half(_ p: Data) -> Data { var c: UInt8 = 0; return Data(p.map { let r = $0 >> 1 | c; c = $0 << 7; return r }) }
    /// Miller and Rabin with 64 chosen bases: a wrong yes is less likely than a broken chip.
    private static func prime(_ p: Data) -> Bool {
        for q in [3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97] where p.reduce(0, { ($0 << 8 | Int($1)) % q }) == 0 { return false }
        guard let m = TgMod(p) else { return false }; let one = TgMod.pad(Data([1]), p.count), top = down(p); var d = half(p), s = 1; while d.last! & 1 == 0 { d = half(d); s += 1 }
        next: for _ in 0..<64 { let a = TgMod.pad(Data([2]) + random(p.count - 9), p.count); var x = m.power(a, d); if x == one || x == top { continue }; for _ in 1..<max(1, s) { x = m.times(x, x); if x == top { continue next } }; return false }; return true
    }
    private static func down(_ p: Data) -> Data { var q = p; q[q.endIndex - 1] &-= 1; return q }          // p is odd
    /// Far enough from both ends: 2^(2048-64) ... p - 2^(2048-64).
    static func inside(_ x: Data, _ p: Data) -> Bool { guard x.count <= 256, p.count == 256 else { return false }; let a = TgMod.pad(x, 256), edge = TgMod.pad(Data([1]) + Data(count: 248), 256); guard let m = TgMod(p), let high = m.minus(Data(count: 256), edge) else { return false }; return !TgMod.less(a, edge) && !TgMod.less(high, a) }

    // ---- the second password (SRP 6a in Telegram's form)
    struct Answer { let a: Data, m1: Data }
    /// `secret` is for the tests. Nothing if a number of the server is not what it must be: a made-up prime would give the password away.
    static func srp(_ password: String, salt1: Data, salt2: Data, g: Int, p: Data, b: Data, secret: Data? = nil) -> Answer? {
        guard fits(g: g, p: p), let m = TgMod(p), b.count <= 256, inside(b, p) else { return nil }; let pg = TgMod.pad(Data([UInt8(g)]), 256), pb = TgMod.pad(b, 256)
        func around(_ d: Data, _ s: Data) -> Data { sha256(s + d + s) }; let first = [UInt8](around(around(Data(password.utf8), salt1), salt2)), s1 = [UInt8](salt1); var long = [UInt8](repeating: 0, count: 64)
        guard first.withUnsafeBytes({ CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), $0.bindMemory(to: CChar.self).baseAddress, first.count, s1, s1.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 100_000, &long, 64) }) == kCCSuccess else { return nil }
        let x = around(Data(long), salt2), v = m.power(pg, x), kv = m.times(TgMod.pad(sha256(p + pg), 256), v); var a = secret ?? random(256), ga = m.power(pg, a); if secret == nil { while !inside(ga, p) { a = random(256); ga = m.power(pg, a) } }
        let u = sha256(ga + pb); guard u.contains(where: { $0 != 0 }), let t = m.minus(pb, kv), t.contains(where: { $0 != 0 }) else { return nil }
        let k = sha256(m.power(t, TgMod.plus(a, TgMod.product(u, x)))); return Answer(a: ga, m1: sha256(xor(sha256(p), sha256(pg)) + sha256(salt1) + sha256(salt2) + ga + pb + k))
    }
}

/// Counting modulo one odd number, by Montgomery's way. Numbers outside are bytes, the highest first; inside 32 bits in each of the places, so that no product overflows, also not on the small chip of the egg.
final class TgMod {
    private let n: [UInt64], k: Int, inv: UInt64, two: [UInt64], size: Int; private static let low: UInt64 = 0xffff_ffff
    init?(_ m: Data) {
        size = m.count; guard let l = m.last, l & 1 == 1, m.count % 4 == 0, m.count >= 8, m.first != 0 else { return nil }; n = Self.limbs(m); k = n.count
        var i: UInt64 = 1; for _ in 0..<5 { i = i &* (2 &- n[0] &* i) & Self.low }; inv = (1 << 32 &- i) & Self.low                 // -1 / n modulo 2^32
        var r = [UInt64](repeating: 0, count: k); r[0] = 1; for _ in 0..<64 * k { var c: UInt64 = 0; for j in 0..<k { let s = r[j] << 1 | c; r[j] = s & Self.low; c = s >> 32 }; if c > 0 || !Self.under(r, n) { Self.cut(&r, n) } }; two = r
    }
    private static func limbs(_ d: Data) -> [UInt64] { let b = [UInt8](d); return stride(from: b.count - 4, through: 0, by: -4).map { i in var x: UInt64 = 0; for j in 0..<4 { x = x << 8 | UInt64(b[i + j]) }; return x } }
    private static func bytes(_ l: [UInt64]) -> Data { var d = Data(); for x in l.reversed() { for s in [24, 16, 8, 0] as [UInt64] { d.append(UInt8(x >> s & 255)) } }; return d }
    private static func under(_ a: [UInt64], _ b: [UInt64]) -> Bool { var i = a.count - 1; while i >= 0 { if a[i] != b[i] { return a[i] < b[i] }; i -= 1 }; return false }
    private static func cut(_ a: inout [UInt64], _ b: [UInt64]) { var c: UInt64 = 0; for i in 0..<b.count { let s = a[i] &- b[i] &- c; a[i] = s & low; c = s >> 63 } }
    /// a * b / 2^(32k) modulo n. Plain loops over pointers: the same lines must be quick enough without an optimiser, in the tests.
    private func mont(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        var t = [UInt64](repeating: 0, count: k + 2), out = [UInt64](repeating: 0, count: k); let k = k, inv = inv, low = Self.low
        t.withUnsafeMutableBufferPointer { tb in a.withUnsafeBufferPointer { ab in b.withUnsafeBufferPointer { bb in n.withUnsafeBufferPointer { nb in out.withUnsafeMutableBufferPointer { ob in
            let t = tb.baseAddress!, a = ab.baseAddress!, b = bb.baseAddress!, n = nb.baseAddress!, o = ob.baseAddress!; var i = 0
            while i < k {
                let x = a[i]; var c: UInt64 = 0, j = 0; while j < k { let s = t[j] &+ x &* b[j] &+ c; t[j] = s & low; c = s &>> 32; j = j &+ 1 }; var s = t[k] &+ c; t[k] = s & low; t[k + 1] = s &>> 32
                let m = (t[0] &* inv) & low; c = (t[0] &+ m &* n[0]) &>> 32; j = 1; while j < k { let s = t[j] &+ m &* n[j] &+ c; t[j &- 1] = s & low; c = s &>> 32; j = j &+ 1 }; s = t[k] &+ c; t[k - 1] = s & low; t[k] = t[k + 1] &+ s &>> 32; i = i &+ 1
            }
            // always subtracts, then picks: how long it takes does not tell which one it was
            var c: UInt64 = 0, j = 0; while j < k { let s = t[j] &- n[j] &- c; o[j] = s & low; c = s &>> 63; j = j &+ 1 }; let keep = 0 &- (t[k] == 0 ? c : 0); j = 0; while j < k { o[j] = (t[j] & keep) | (o[j] & ~keep); j = j &+ 1 }
        } } } } }
        return out
    }
    private func small(_ d: Data) -> [UInt64] { var l = Self.limbs(Self.pad(d, size)); while !Self.under(l, n) { Self.cut(&l, n) }; return l }          // at most as long as n, whose first bit is set where it matters: a few steps
    /// Four bits of the exponent at a time, and the same work for each of them.
    func power(_ b: Data, _ e: Data) -> Data {
        var one = [UInt64](repeating: 0, count: k); one[0] = 1; let base = mont(small(b), two); var t = [mont(one, two), base]; for i in 2..<16 { t.append(mont(t[i - 1], base)) }; var r = t[0]
        for x in e { for q in [Int(x >> 4), Int(x & 15)] { for _ in 0..<4 { r = mont(r, r) }; r = mont(r, t[q]) } }; return Self.bytes(mont(r, one))
    }
    func times(_ a: Data, _ b: Data) -> Data { Self.bytes(mont(mont(small(a), two), small(b))) }
    /// a - b, never below zero. Both must be smaller than n.
    func minus(_ a: Data, _ b: Data) -> Data? {
        var x = Self.limbs(Self.pad(a, size)); let y = Self.limbs(Self.pad(b, size)); guard Self.under(x, n), Self.under(y, n) else { return nil }
        if Self.under(x, y) { var c: UInt64 = 0; for i in 0..<k { let s = x[i] + n[i] + c; x[i] = s & Self.low; c = s >> 32 } }; Self.cut(&x, y); return Self.bytes(x)
    }
    // ---- without a modulus, for exponents
    static func pad(_ d: Data, _ n: Int) -> Data { let c = Data(d.drop { $0 == 0 }); return c.count >= n ? c : Data(count: n - c.count) + c }
    static func less(_ a: Data, _ b: Data) -> Bool { let n = max(a.count, b.count), x = pad(a, n), y = pad(b, n); for (i, j) in zip(x, y) where i != j { return i < j }; return false }
    static func plus(_ a: Data, _ b: Data) -> Data { let n = max(a.count, b.count) + 1, x = pad(a, n), y = pad(b, n); var o = [UInt8](repeating: 0, count: n), c = 0; for i in stride(from: n - 1, through: 0, by: -1) { let s = Int(x[i]) + Int(y[i]) + c; o[i] = UInt8(s & 255); c = s >> 8 }; return Data(o) }
    static func product(_ a: Data, _ b: Data) -> Data { let x = [UInt8](a), y = [UInt8](b); var o = [Int](repeating: 0, count: x.count + y.count); for i in stride(from: x.count - 1, through: 0, by: -1) { var c = 0; for j in stride(from: y.count - 1, through: 0, by: -1) { let s = o[i + j + 1] + Int(x[i]) * Int(y[j]) + c; o[i + j + 1] = s & 255; c = s >> 8 }; o[i] += c }; return Data(o.map { UInt8($0) }) }
}

extension Data {
    init(hex: String) { let h = Array(hex.utf8.filter { $0 > 32 }); func v(_ c: UInt8) -> UInt8 { c > 96 ? c - 87 : c > 64 ? c - 55 : c - 48 }; self.init(stride(from: 0, to: h.count - 1, by: 2).map { v(h[$0]) << 4 | v(h[$0 + 1]) }) }
    /// Always starts at 0 again, unlike a slice.
    func part(_ at: Int, _ n: Int) -> Data { Data(self[startIndex + at ..< startIndex + at + n]) }
    func int(_ at: Int) -> Int32 { precondition(at >= 0 && at + 4 <= count); return withUnsafeBytes { Int32(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: Int32.self)) } }
    func long(_ at: Int) -> Int64 { precondition(at >= 0 && at + 8 <= count); return withUnsafeBytes { Int64(littleEndian: $0.loadUnaligned(fromByteOffset: at, as: Int64.self)) } }
    init(le x: Int32) { let u = UInt32(bitPattern: x); self.init((0..<4).map { UInt8(u >> (8 * UInt32($0)) & 255) }) }
    init(le x: Int64) { let u = UInt64(bitPattern: x); self.init((0..<8).map { UInt8(u >> (8 * UInt64($0)) & 255) }) }
}

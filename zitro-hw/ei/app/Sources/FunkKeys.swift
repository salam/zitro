import CryptoKit
import Foundation

/// The secrets of the walkie-talkie. Two eggs are paired once: each makes a fresh key, the first one commits to its own before it sees the other,
/// and both show six digits that follow from everything exchanged. Whoever sits in between has one single guess in a million, and the two wearers
/// see it, because the digits differ. The digits themselves are no key: from what goes over the air nothing can be tried out later.
/// The pairing leaves a random key of 256 bits on both. Each call proves that key and makes fresh ones (Noise, pattern NNpsk0), so an old call
/// stays secret even if the key is lost one day.
enum FunkError: Error { case broken, stranger }

/// One direction of a secured line: a key that counts its messages, so nothing can be repeated, left out or swapped.
struct FunkKey {
    let key: SymmetricKey; private(set) var n: UInt64 = 0
    init(_ k: SymmetricKey) { key = k }
    static func nonce(_ n: UInt64) -> ChaChaPoly.Nonce { var d = Data(count: 4); withUnsafeBytes(of: n.littleEndian) { d.append(contentsOf: $0) }; return try! ChaChaPoly.Nonce(data: d) }      // always 12 bytes
    static func seal(_ d: Data, _ k: SymmetricKey, _ n: UInt64, _ ad: Data = Data()) throws -> Data { let b = try ChaChaPoly.seal(d, using: k, nonce: nonce(n), authenticating: ad); return b.ciphertext + b.tag }
    static func open(_ d: Data, _ k: SymmetricKey, _ n: UInt64, _ ad: Data = Data()) throws -> Data {
        guard d.count >= 16 else { throw FunkError.broken }; return try ChaChaPoly.open(.init(nonce: nonce(n), ciphertext: d.dropLast(16), tag: d.suffix(16)), using: k, authenticating: ad)
    }
    mutating func seal(_ d: Data, _ ad: Data = Data()) throws -> Data { let o = try Self.seal(d, key, n, ad); n += 1; return o }
    mutating func open(_ d: Data, _ ad: Data = Data()) throws -> Data { let o = try Self.open(d, key, n, ad); n += 1; return o }
}

/// Noise_NNpsk0_25519_ChaChaPoly_SHA256, checked against the published test vectors. Two messages, then both sides know that the other holds the key of the pair.
struct FunkNoise {
    static let size = 48                            // both messages, without anything inside
    private(set) var h: Data; private var ck: Data, k: FunkKey?; private let psk: SymmetricKey, e: Curve25519.KeyAgreement.PrivateKey
    init(_ psk: SymmetricKey, prologue: Data, e: Curve25519.KeyAgreement.PrivateKey = .init()) {
        self.psk = psk; self.e = e; h = Data(SHA256.hash(data: Data("Noise_NNpsk0_25519_ChaChaPoly_SHA256".utf8))); ck = h; mix(prologue)
    }
    private mutating func mix(_ d: Data) { h = Data(SHA256.hash(data: h + d)) }
    private static func bytes(_ k: SymmetricKey) -> Data { k.withUnsafeBytes { Data($0) } }
    private func hkdf(_ d: SymmetricKey, _ parts: Int) -> [Data] { let o = Self.bytes(HKDF<SHA256>.deriveKey(inputKeyMaterial: d, salt: ck, info: Data(), outputByteCount: 32 * parts)); return (0..<parts).map { Data(o[$0 * 32..<$0 * 32 + 32]) } }
    private mutating func mixKey(_ d: SymmetricKey) { let o = hkdf(d, 2); ck = o[0]; k = FunkKey(SymmetricKey(data: o[1])) }
    private mutating func start() { let o = hkdf(psk, 3); ck = o[0]; mix(o[1]); k = FunkKey(SymmetricKey(data: o[2])) }
    private mutating func seal(_ d: Data) throws -> Data { let c = try k!.seal(d, h); mix(c); return c }
    private mutating func open(_ d: Data) throws -> Data { let o = try k!.open(d, h); mix(d); return o }
    private mutating func take(_ pub: Data) { mix(pub); mixKey(SymmetricKey(data: pub)) }
    private func dh(_ pub: Data) throws -> SymmetricKey {
        let s = try e.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: pub)).withUnsafeBytes { Data($0) }; guard s.contains(where: { $0 != 0 }) else { throw FunkError.broken }; return SymmetricKey(data: s)
    }
    /// The caller's first message.
    mutating func hello(_ inside: Data = Data()) throws -> Data { start(); let p = e.publicKey.rawRepresentation; take(p); return p + (try seal(inside)) }
    /// The called one reads it, which only works with the same key of the pair, and answers.
    mutating func answer(_ m: Data, _ inside: Data = Data()) throws -> (Data, Data) {
        let m = Data(m); guard m.count >= Self.size else { throw FunkError.broken }; start(); let them = Data(m.prefix(32)); take(them); let got = try open(Data(m.dropFirst(32)))
        let p = e.publicKey.rawRepresentation; take(p); mixKey(try dh(them)); return (p + (try seal(inside)), got)
    }
    mutating func finish(_ m: Data) throws -> Data { let m = Data(m); guard m.count >= Self.size else { throw FunkError.broken }; let them = Data(m.prefix(32)); take(them); mixKey(try dh(them)); return try open(Data(m.dropFirst(32))) }
    /// For the two directions: from the caller, to the caller.
    func lines() -> (FunkKey, FunkKey) { let o = hkdf(SymmetricKey(data: Data()), 2); return (FunkKey(SymmetricKey(data: o[0])), FunkKey(SymmetricKey(data: o[1]))) }
    /// The sound has keys of its own, as it counts by itself and may lose packets.
    func sound() -> (SymmetricKey, SymmetricKey) { let o = Self.bytes(HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: ck), salt: h, info: Data("zitro-funk sound".utf8), outputByteCount: 64)); return (SymmetricKey(data: Data(o.prefix(32))), SymmetricKey(data: Data(o.suffix(32)))) }
}

/// Pairing, one side of it. `first`: the one that commits.
struct FunkMeeting {
    static let commit = 32, open = 48
    let first: Bool; private let e = Curve25519.KeyAgreement.PrivateKey(), r = Funk.random(16)
    init(first: Bool) { self.first = first }
    var mine: Data { e.publicKey.rawRepresentation + r }
    private static func hash(_ d: Data) -> Data { Data(SHA256.hash(data: Data("zitro-funk pair 1".utf8) + d)) }
    var promise: Data { Self.hash(mine) }
    struct Result { let code: String, root: SymmetricKey; fileprivate let check: SymmetricKey
        /// What an egg sends once its wearer has said that the digits are the same.
        func yes(_ first: Bool) -> Data { Data(HMAC<SHA256>.authenticationCode(for: Data([first ? 1 : 2]), using: check)) }
        func proves(_ d: Data, _ first: Bool) -> Bool { HMAC<SHA256>.isValidAuthenticationCode(d, authenticating: Data([first ? 1 : 2]), using: check) } }
    /// `promise`: what the first one sent before it saw the other's key. The second one checks it here.
    func result(_ theirs: Data, promise p: Data) throws -> Result {
        let theirs = Data(theirs), p = Data(p); guard theirs.count == Self.open, p == (first ? promise : Self.hash(theirs)) else { throw FunkError.broken }
        let s = try e.sharedSecretFromKeyAgreement(with: .init(rawRepresentation: theirs.prefix(32))); guard s.withUnsafeBytes({ $0.contains { $0 != 0 } }) else { throw FunkError.broken }
        let all = Self.hash(p + (first ? theirs + mine : mine + theirs)); func key(_ n: String) -> SymmetricKey { s.hkdfDerivedSymmetricKey(using: SHA256.self, salt: all, sharedInfo: Data("zitro-funk \(n)".utf8), outputByteCount: 32) }
        let n = key("code").withUnsafeBytes { $0.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) } } % 1_000_000; return Result(code: String(format: "%06d", Int(n)), root: key("root"), check: key("yes"))
    }
}

/// Packets may come late or twice, but each one counts once: remembers the last 64.
struct FunkWindow {
    private var top: UInt64 = 0, seen: UInt64 = 0
    func fresh(_ n: UInt64) -> Bool { if n > top || seen == 0 { return true }; let d = top - n; return d < 64 && seen >> d & 1 == 0 }
    mutating func mark(_ n: UInt64) { if seen == 0 { top = n; seen = 1 } else if n > top { let d = n - top; seen = d < 64 ? seen << d | 1 : 1; top = n } else if top - n < 64 { seen |= 1 << (top - n) } }
}

/// Someone this egg is paired with. The name is what this wearer calls them: it is never sent, so nobody else learns it and nobody can pretend to be another.
struct FunkPeer: Codable, Equatable { let id: String, name: String, first: Bool }

/// Who is paired. The keys lie in the keychain of this iPhone, only names and numbers in the settings.
@MainActor final class FunkBook {
    static let most = 12
    private let memory: Bool; private var kept: [String: String] = [:], ready: [String: SymmetricKey] = [:]
    private(set) var all: [FunkPeer] { didSet { if !memory { Store.set("funk", all) } } }
    /// `memory`: for the tests, where two eggs live in one app.
    init(memory: Bool = false) { self.memory = memory; all = memory ? [] : Store.get("funk", []) }
    private func root(_ p: FunkPeer) -> SymmetricKey? {
        if let k = ready[p.id] { return k }; guard let s = memory ? kept[p.id] : Secret.get("funk-\(p.id)"), let d = Data(base64Encoded: s), d.count == 32 else { return nil }; let k = SymmetricKey(data: d); ready[p.id] = k; return k
    }
    private func derived(_ p: FunkPeer, _ n: String) -> SymmetricKey? { root(p).map { HKDF<SHA256>.deriveKey(inputKeyMaterial: $0, info: Data("zitro-funk \(n)".utf8), outputByteCount: 32) } }
    func psk(_ p: FunkPeer) -> SymmetricKey? { derived(p, "call") }
    func named(_ n: String) -> FunkPeer? { all.first { $0.name.caseInsensitiveCompare(n) == .orderedSame } }
    var full: Bool { all.count >= Self.most }
    /// False: the keychain did not take the key, so there is no pair.
    @discardableResult func add(_ n: String, _ k: SymmetricKey, first: Bool) -> Bool {
        let old = named(n); guard old != nil || !full else { return false }; let p = FunkPeer(id: UUID().uuidString, name: n, first: first), s = k.withUnsafeBytes { Data($0) }.base64EncodedString(); if memory { kept[p.id] = s } else { Secret.set("funk-\(p.id)", s) }
        guard root(p) != nil else { return false }; if let old { remove(old) }; all.append(p); return true
    }
    func remove(_ p: FunkPeer) { ready[p.id] = nil; kept[p.id] = nil; if !memory { Secret.set("funk-\(p.id)", nil) }; all.removeAll { $0.id == p.id } }

    // ---- who is around: each egg shows a number that is new every time, and behind it a sign for each of its people that only they can read
    private static let sign = 8
    private func sign(_ p: FunkPeer, _ n: Data, first: Bool) -> Data? { derived(p, "here").map { Data(HMAC<SHA256>.authenticationCode(for: n + Data([first ? 1 : 2]), using: $0).prefix(Self.sign)) } }
    /// Always as many signs as fit, in any order, so that nobody can count this wearer's people.
    func signs(_ n: Data) -> Data { var l = all.prefix(Self.most).compactMap { sign($0, n, first: $0.first) }; while l.count < Self.most { l.append(Funk.random(Self.sign)) }; return l.shuffled().reduce(Data(), +) }
    func who(_ n: Data, _ signs: Data) -> FunkPeer? { guard n.count == 16, signs.count == Self.most * Self.sign else { return nil }; let b = [UInt8](signs), l = Set(stride(from: 0, to: b.count, by: Self.sign).map { Data(b[$0..<$0 + Self.sign]) }); return all.first { p in sign(p, n, first: !p.first).map(l.contains) ?? false } }
}

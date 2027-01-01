import AVFoundation
import CryptoKit
import Network
import os

/// Opus, as iOS brings it: 16 kHz, mono, pieces of 20 ms, about 24 kbit/s.
final class FunkCoder {
    static let rate = 16000.0, frame = 320, biggest = 320
    private static let pcm = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    private static let opus: AVAudioFormat = { var d = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatOpus, mFormatFlags: 0, mBytesPerPacket: 0, mFramesPerPacket: UInt32(frame), mBytesPerFrame: 0, mChannelsPerFrame: 1, mBitsPerChannel: 0, mReserved: 0); return AVAudioFormat(streamDescription: &d)! }()
    private let enc: AVAudioConverter, dec: AVAudioConverter
    init?() { guard let e = AVAudioConverter(from: Self.pcm, to: Self.opus), let d = AVAudioConverter(from: Self.opus, to: Self.pcm) else { return nil }; e.bitRate = 24000; enc = e; dec = d }
    private static func feed(_ b: AVAudioBuffer) -> AVAudioConverterInputBlock { var given = false; return { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return b } }
    func encode(_ x: ArraySlice<Float>) -> Data? {
        guard x.count == Self.frame, let b = AVAudioPCMBuffer(pcmFormat: Self.pcm, frameCapacity: AVAudioFrameCount(Self.frame)) else { return nil }; b.frameLength = b.frameCapacity; for (i, v) in x.enumerated() { b.floatChannelData![0][i] = v.isFinite ? max(-1, min(1, v)) : 0 }
        let o = AVAudioCompressedBuffer(format: Self.opus, packetCapacity: 1, maximumPacketSize: max(1500, enc.maximumOutputPacketSize)); var err: NSError?
        guard enc.convert(to: o, error: &err, withInputFrom: Self.feed(b)) != .error, err == nil, o.packetCount == 1, o.byteLength > 0, o.byteLength <= Self.biggest else { return nil }; return Data(bytes: o.data, count: Int(o.byteLength))
    }
    /// What an Opus packet says about itself in its first byte: only one piece of 20 ms, mono, gets to the decoder.
    static func fits(_ d: Data) -> Bool {
        guard let t = d.first, d.count > 1, d.count <= biggest, t & 7 == 0 else { return false }; let c = t >> 3; return c < 12 ? c % 4 == 1 : c < 16 ? c % 2 == 1 : c % 4 == 3
    }
    func decode(_ d: Data) -> [Float]? {
        guard Self.fits(d), let o = AVAudioPCMBuffer(pcmFormat: Self.pcm, frameCapacity: AVAudioFrameCount(Self.frame * 2)) else { return nil }
        let b = AVAudioCompressedBuffer(format: Self.opus, packetCapacity: 1, maximumPacketSize: Self.biggest); d.copyBytes(to: b.data.assumingMemoryBound(to: UInt8.self), count: d.count); b.byteLength = UInt32(d.count); b.packetCount = 1; b.packetDescriptions?[0] = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: 0, mDataByteSize: UInt32(d.count)); var err: NSError?
        guard dec.convert(to: o, error: &err, withInputFrom: Self.feed(b)) != .error, err == nil, o.frameLength > 0 else { dec.reset(); return nil }; return (0..<Int(o.frameLength)).map { let v = o.floatChannelData![0][$0]; return v.isFinite ? max(-1, min(1, v)) : 0 }
    }
}

/// Puts the pieces back in order and waits just long enough that a late one still fits in. It starts with 60 ms and only grows when the sound ran dry.
struct FunkJitter {
    enum Out: Equatable { case piece(Data), gap, rest }
    static let step = 0.02, most = 30
    private var held: [Int: Data] = [:], next: Int?, last: Int?, press: UInt8?, since: Double?, dry = 0, stalled: UInt8?, playing = false
    private(set) var target = 3, got = 0, lost = 0, late = 0
    var count: Int { held.count }
    /// `chunk`: how many pieces the other microphone delivers at once.
    mutating func expect(_ chunk: Int) { target = max(target, min(8, max(1, chunk) + 2)) }
    mutating func put(_ i: Int, press p: UInt8, _ d: Data, now: Double) {
        if let n = next, i < n { late += 1; return }; guard held[i] == nil else { return }; if let s = stalled { if s == p { target = min(10, target + 1) }; stalled = nil }
        if p != press { press = p; if let l = last, i > l { last = nil } }; held[i] = d; got += 1; if since == nil { since = now }
        if held.count > Self.most { let l = held.keys.sorted(), cut = l[l.count - target]; lost += held.count - target; held = held.filter { $0.key >= cut }; next = cut }            // far behind: catch up
    }
    /// The button was let go after this piece.
    mutating func end(_ i: Int) { if i >= (next ?? 0) { last = i } else if held.isEmpty { playing = false }; stalled = nil }
    mutating func take(now: Double) -> Out {
        if !playing {
            guard let a = held.keys.min(), let s = since else { return .rest }; let whole = last.map { held[$0] != nil } ?? false; guard held.count >= target || whole || now - s >= Double(target) * Self.step else { return .rest }
            if let n = next, a > n { lost += a - n }; next = a; playing = true; dry = 0
        }
        guard let n = next else { playing = false; return .rest }
        if let d = held.removeValue(forKey: n) { next = n + 1; dry = 0; since = nil; return .piece(d) }
        if let l = last, n > l, held.isEmpty { rest(); last = nil; return .rest }
        if let a = held.keys.min() { if a - n > 5 { lost += a - n; next = a; return take(now: now) }; lost += 1; next = n + 1; return .gap }          // newer ones are there: this one is lost
        dry += 1; if dry > 3 { rest(); stalled = press; return .rest }; return .gap
    }
    private mutating func rest() { playing = false; since = nil; dry = 0 }
    /// Came while nobody listens: gone, but not lost on the way.
    mutating func skip(_ i: Int) { flush(); next = max(next ?? 0, i + 1); got += 1 }
    /// Nobody listens: what is there is thrown away.
    mutating func flush() { if let m = held.keys.max() { next = m + 1 }; held = [:]; rest(); stalled = nil }
}

/// The sound between the computing and the loudspeaker. The sound thread only ever takes from here.
final class FunkPipe: @unchecked Sendable {
    private struct State { var ring = [Float](repeating: 0, count: 8192), at = 0, n = 0, first: Date? }
    private let s = OSAllocatedUnfairLock(initialState: State())
    var count: Int { s.withLock { $0.n } }
    /// When something loud last began to sound, for measuring.
    var loudAt: Date? { s.withLock { $0.first } }
    func push(_ x: [Float]) { s.withLock { q in for v in x where q.n < q.ring.count { q.ring[(q.at + q.n) % q.ring.count] = v; q.n += 1 } } }
    func clear() { s.withLock { $0.n = 0 } }
    func forget() { s.withLock { $0.first = nil } }
    func fill(_ p: UnsafeMutablePointer<Float>, _ count: Int) { s.withLockUnchecked { q in for i in 0..<count { if q.n > 0 { p[i] = q.ring[q.at]; q.at = (q.at + 1) % q.ring.count; q.n -= 1; if q.first == nil, abs(p[i]) > 0.02 { q.first = Date() } } else { p[i] = 0 } } } }
}

/// The voices of one call, over UDP in the local network. Everything runs on its own queue. Nothing is kept: a piece is sealed, sent and forgotten, and what arrives is played once.
final class FunkVoice: @unchecked Sendable {
    struct Count { var sent = 0, got = 0, lost = 0, late = 0, bad = 0, bytes = 0, wait = 3, levels: [Float] = [], up = false }
    /// began to speak, stopped after this piece, the way is open, it broke
    enum News { case began, ended(Int), up, broken }
    static let head = 8, biggest = 8 + 7 + FunkCoder.biggest + 16
    let pipe = FunkPipe(); private let q = DispatchQueue(label: "funk.sound", qos: .userInteractive), out: SymmetricKey, into: SymmetricKey, drive: Sound.Drive, tell: (News) -> Void
    private var coder: FunkCoder?, speaker: EggSpeaker?, jitter = FunkJitter(), window = FunkWindow(), seq: UInt64 = 0, piece = 0, press: UInt8 = 0, chunk: UInt8 = 1
    private var way: NWConnection?, door: NWListener?, guests: [NWConnection] = [], timer: DispatchSourceTimer?, hello: DispatchSourceTimer?, done = false
    private var speaking = false, told = false, rest: [Float] = [], turn: AVAudioConverter?, tail: [Float] = [], deaf = false
    private let c = OSAllocatedUnfairLock(initialState: Count())
    var count: Count { c.withLock { $0 } }
    /// For the tests: every n-th packet gets lost on the way out.
    var drop = 0, garble: ((Data) -> Data)?
    init(out: SymmetricKey, into: SymmetricKey, drive: Sound.Drive, tell: @escaping (News) -> Void) { self.out = out; self.into = into; self.drive = drive; self.tell = tell }

    // ---- the way
    private func run() {
        coder = FunkCoder(); speaker = EggSpeaker(rate: FunkCoder.rate); let t = DispatchSource.makeTimerSource(flags: .strict, queue: q); t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(1)); t.setEventHandler { [weak self] in self?.play() }; t.resume(); timer = t
    }
    /// The called egg opens a door and says through the secured line which one.
    func listen(_ port: @escaping (UInt16?) -> Void) {
        q.async { [self] in
            run(); guard let l = try? NWListener(using: Funk.way(udp: true)) else { port(nil); return }; door = l; var said = false
            l.stateUpdateHandler = { s in switch s { case .ready: if !said { said = true; port(l.port?.rawValue) }; case .failed: if !said { said = true; port(nil) }; default: break } }
            l.newConnectionHandler = { [weak self] n in guard let self, !self.done, self.way == nil, self.guests.count < 4, Funk.local(n.endpoint) else { n.cancel(); return }; self.guests.append(n); n.start(queue: self.q); self.read(n) }; l.start(queue: q)
        }
    }
    /// The caller knocks until the other answers.
    func connect(_ host: NWEndpoint.Host, _ port: NWEndpoint.Port) {
        q.async { [self] in
            run(); let n = NWConnection(host: host, port: port, using: Funk.way(udp: true)); way = n; n.start(queue: q); read(n)
            let t = DispatchSource.makeTimerSource(queue: q); t.schedule(deadline: .now(), repeating: .milliseconds(150)); t.setEventHandler { [weak self] in guard let self else { return }; if self.count.up { self.hello?.cancel() } else { self.send(0) } }; t.resume(); hello = t
        }
    }
    func stop() { q.async { [self] in done = true; timer?.cancel(); hello?.cancel(); way?.cancel(); door?.cancel(); guests.forEach { $0.cancel() }; guests = []; pipe.clear(); rest = []; tail = [] } }
    private func read(_ n: NWConnection) {
        n.receiveMessage { [weak self] d, _, _, err in
            guard let self, !self.done else { return }; if let d, !d.isEmpty { self.take(d, n) }
            if err != nil { n.cancel(); self.guests.removeAll { $0 === n }; if n === self.way { self.tell(.broken) }; return }; self.read(n)
        }
    }
    /// Everything that does not fit in length, number or seal is dropped, without an answer.
    private func take(_ d: Data, _ n: NWConnection) {
        func bad() { c.withLock { $0.bad += 1 } }
        guard d.count >= Self.head + 1 + 16, d.count <= Self.biggest else { bad(); return }; let b = Data(d), s = b.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        guard window.fresh(s), let p = try? FunkKey.open(Data(b.dropFirst(8)), into, s, Data(b.prefix(8))) else { bad(); return }; window.mark(s); let x = [UInt8](p)
        if way == nil { way = n; guests.forEach { if $0 !== n { $0.cancel() } }; guests = [] }; guard n === way else { return }; if !count.up { c.withLock { $0.up = true }; tell(.up) }
        switch x.first {
        case 0: send(2)
        case 1: guard x.count > 7, FunkCoder.fits(Data(x[7...])) else { bad(); return }; c.withLock { $0.bytes += d.count }; let i = x[3...6].reduce(0) { $0 << 8 | Int($1) }; if deaf { jitter.skip(i) } else { jitter.expect(Int(x[2])); jitter.put(i, press: x[1], Data(x[7...]), now: Self.now) }; note()
        default: break }
    }
    private func send(_ kind: UInt8, _ body: Data = Data()) {
        guard let w = way, !done else { return }; let n = seq; seq += 1; let h = withUnsafeBytes(of: n.bigEndian) { Data($0) }; guard var d = try? FunkKey.seal(Data([kind]) + body, out, n, h) else { return }; d = h + d; if let g = garble { d = g(d) }
        if kind == 1 { c.withLock { $0.sent += 1; $0.bytes += d.count }; if drop > 0, piece % drop == 0 { return } }; w.send(content: d, completion: .idempotent)
    }
    private static var now: Double { ProcessInfo.processInfo.systemUptime }

    // ---- my voice
    func talk(_ on: Bool) {
        q.async { [self] in
            guard on != speaking else { return }; speaking = on; if on { press &+= 1; told = false; rest = []; turn = nil; return }
            guard told else { return }; rest += [Float](repeating: 0, count: FunkCoder.frame * 2 - rest.count % FunkCoder.frame); cut(); tell(.ended(piece - 1))                    // the last syllable still sits in the encoder
        }
    }
    /// From the microphone, as it comes: any rate and length. Copied at once, the buffer belongs to the system.
    func speak(_ b: AVAudioPCMBuffer) {
        guard let d = b.floatChannelData, b.frameLength > 0 else { return }; let x = Array(UnsafeBufferPointer(start: d[0], count: Int(b.frameLength))), r = b.format.sampleRate; q.async { [self] in hear(x, r) }
    }
    private func hear(_ x: [Float], _ r: Double) {
        guard speaking, !done else { return }; if !told { told = true; chunk = UInt8(max(1, min(50, Double(x.count) / r / FunkJitter.step)).rounded(.up)); tell(.began) }; rest += r == FunkCoder.rate ? x : slower(x, r); cut()
    }
    private func slower(_ x: [Float], _ r: Double) -> [Float] {
        guard let from = AVAudioFormat(standardFormatWithSampleRate: r, channels: 1), let to = AVAudioFormat(standardFormatWithSampleRate: FunkCoder.rate, channels: 1) else { return [] }; if turn == nil || turn!.inputFormat.sampleRate != r { turn = AVAudioConverter(from: from, to: to) }
        guard let t = turn, let b = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(x.count)), let o = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: AVAudioFrameCount(Double(x.count) * FunkCoder.rate / r) + 64) else { return [] }
        b.frameLength = b.frameCapacity; for (i, v) in x.enumerated() { b.floatChannelData![0][i] = v }; var given = false, err: NSError?
        t.convert(to: o, error: &err) { _, s in if given { s.pointee = .noDataNow; return nil }; given = true; s.pointee = .haveData; return b }; return err == nil ? (0..<Int(o.frameLength)).map { o.floatChannelData![0][$0] } : []
    }
    private func cut() {
        while rest.count >= FunkCoder.frame {
            let p = rest.prefix(FunkCoder.frame); if let d = coder?.encode(p) { let i = UInt32(truncatingIfNeeded: piece); send(1, Data([press, chunk]) + withUnsafeBytes(of: i.bigEndian) { Data($0) } + d); piece += 1 }; rest.removeFirst(FunkCoder.frame)
        }
    }

    // ---- the other voice
    func ended(_ i: Int) { q.async { [self] in jitter.end(i) } }
    /// While this microphone is open, or the egg is silent, nothing is played.
    func mute(_ on: Bool) { q.async { [self] in guard on != deaf else { return }; deaf = on; if on { jitter.flush(); pipe.clear() } } }
    private func play() {
        guard !done else { return }; var n = 0
        while !deaf, n < 8, pipe.count < 640 { n += 1
            var x: [Float]; switch jitter.take(now: Self.now) { case .rest: tail = []; if n == 1, pipe.count == 0 { c.withLock { $0.levels = [] } }; note(); return
            case .piece(let d): x = coder?.decode(d) ?? tail.map { $0 * 0.5 }; tail = x; case .gap: tail = tail.map { $0 * 0.5 }; x = tail.isEmpty ? [Float](repeating: 0, count: FunkCoder.frame) : tail }            // a lost piece: the one before, fading
            guard !x.isEmpty else { continue }; let l = sqrt(x.reduce(0) { $0 + $1 * $1 } / Float(x.count)); if EggSpeaker.on { x.withUnsafeMutableBufferPointer { speaker?.run($0.baseAddress!, $0.count, drive: drive.v) } }; pipe.push(x); c.withLock { $0.levels = ($0.levels + [l]).suffix(9) }; note()
        }
    }
    private func note() { let j = jitter; c.withLock { $0.got = j.got; $0.lost = j.lost; $0.late = j.late; $0.wait = j.target } }
}

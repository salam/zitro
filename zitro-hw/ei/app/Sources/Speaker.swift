import Accelerate
import AVFoundation

/// The egg's own loudspeaker, computed: everything the app plays goes through this before it reaches the iPhone.
///
/// What it follows:
/// - mono, there is one speaker (GSPK2014035PN-8R1W, 20 x 14 mm)
/// - the high pass in front of the amplifier: C26/C27 10 nF into R27/R28 100 kΩ = 159 Hz, 6 dB per octave (tools/design.py)
/// - the measured frequency response on page 5 of the speaker's data sheet, read off the picture (about ±1 dB), as a minimum phase filter
/// - its distortion: the cone moves furthest below its resonance (650 Hz) and stops following there; about 3 % at 1 kHz and full level (data sheet: at most 5 %)
/// Left out: the 45 holes in the case (their resonance with the small space behind them lies near 22 kHz), the shell's own sound, and the
/// table or hand behind it. The maker measured on an ear coupler, so the real egg may sound duller above 5 kHz. Nothing here has been measured on an egg.
final class EggSpeaker {
    static let resonance = 650.0, coupling = 159.15, watts = 0.72
    /// Hz, dB at 10 cm and 2 V.
    static let curve: [(Double, Double)] = [(20, 40), (50, 45), (100, 51.4), (125, 56.7), (160, 61.9), (200, 63.5), (250, 68.2), (315, 73.6), (400, 79.3), (500, 82.7), (630, 87.1), (800, 89.7), (1000, 90.9), (1250, 90.3), (1600, 90.2), (2000, 91.5), (2500, 94), (3150, 96.1), (4000, 98.2), (5000, 98.5), (6300, 97.9), (7000, 97.3), (8000, 98.4), (9000, 100.3), (9600, 103), (10500, 102.2), (11500, 97.1), (12500, 88.2), (13500, 81.5), (14500, 86), (16000, 90.8), (17000, 97.3), (18500, 95.7), (20000, 93.8)]
    /// On: the egg. Off: the iPhone as it is.
    nonisolated(unsafe) static var on = true
    static func level(_ hz: Double) -> Double {
        guard hz > curve[0].0 else { return curve[0].1 }; guard let i = curve.firstIndex(where: { $0.0 >= hz }) else { return curve.last!.1 }
        let a = curve[i - 1], b = curve[i]; return a.1 + (b.1 - a.1) * log(hz / a.0) / log(b.0 / a.0)
    }
    /// dB relative to 1 kHz, speaker and high pass together.
    static func response(_ hz: Double) -> Double { func hp(_ f: Double) -> Double { let q = f * f; return 10 * log10(q / (q + coupling * coupling)) }; return level(hz) - level(1000) + hp(hz) - hp(1000) }

    // ---- filter
    static let taps = 512
    nonisolated(unsafe) private static var made: [Int: [Float]] = [:]; private static let lock = NSLock()
    /// Minimum phase impulse response from the curve (folded cepstrum), so there is no echo before a click.
    static func impulse(_ rate: Double) -> [Float] {
        lock.lock(); defer { lock.unlock() }; if let h = made[Int(rate)] { return h }
        let n = 2048, half = n / 2, turn = 2 * Double.pi / Double(n), cosT: [Double] = (0..<n).map { cos(turn * Double($0)) }, sinT: [Double] = (0..<n).map { sin(turn * Double($0)) }
        // the high pass and the lowest octave are done by the one-pole filter in run(), the curve holds the speaker alone
        let one = level(1000), neper = log(10.0) / 20
        let l: [Double] = (0...half).map { (k: Int) -> Double in let hz = max(20, Double(k) * rate / Double(n)); return (level(hz) - one + trim) * neper }
        var c = [Double](repeating: 0, count: half + 1)
        for q in 0...half { var s = l[0] + l[half] * (q % 2 == 0 ? 1 : -1); for k in 1..<half { s += 2 * l[k] * cosT[k * q % n] }; c[q] = s / Double(n) * (q == 0 || q == half ? 1 : 2) }
        var re = [Double](repeating: 0, count: half + 1), im = re
        for k in 0...half { var a = 0.0, b = 0.0; for q in 0...half { a += c[q] * cosT[k * q % n]; b -= c[q] * sinT[k * q % n] }; let e = exp(a); re[k] = e * cos(b); im[k] = e * sin(b) }
        var h = [Float](repeating: 0, count: taps)
        for t in 0..<taps { var s = re[0] + re[half] * (t % 2 == 0 ? 1 : -1); for k in 1..<half { s += 2 * (re[k] * cosT[k * t % n] - im[k] * sinT[k * t % n]) }; let w = t < taps / 2 ? 1 : 0.5 + 0.5 * cos(.pi * Double(t - taps / 2) / Double(taps / 2)); h[t] = Float(s / Double(n) * w) }
        made[Int(rate)] = h; return h
    }
    /// The curve rises by 12 dB towards 10 kHz; this much lower, speech and music rarely reach the limit.
    static let trim = -5.0

    private let back: [Float], pole: Float, low: Float; private var x1: Float = 0, y1: Float = 0, l1: Float = 0, l2: Float = 0, line: [Float], wet: [Float], room: Int
    init(rate: Double) {
        back = Self.impulse(rate).reversed(); pole = Float(exp(-2 * .pi * Self.coupling / rate)); low = Float(1 - exp(-2 * .pi * Self.resonance / rate))
        room = 16384; line = [Float](repeating: 0, count: room + Self.taps); wet = [Float](repeating: 0, count: room)
    }
    /// In place, no memory asked for: also runs on the sound thread. `drive` is the volume, because a small speaker distorts more when it is loud.
    func run(_ p: UnsafeMutablePointer<Float>, _ count: Int, drive: Float = 1) {
        var at = 0; let d = max(0.05, min(1, drive)), t = Self.taps
        while at < count {
            let n = min(room, count - at), q = p + at
            line.withUnsafeMutableBufferPointer { l in
                for i in 0..<n {
                    let x = q[i].isFinite ? q[i] : 0, y = pole * (y1 + x - x1); x1 = x; y1 = y                          // the capacitor
                    l1 += low * (y - l1); l2 += low * (l1 - l2)                                                         // how far the cone moves
                    l[t - 1 + i] = y - l2 + tanh(l2 * d * 2.8) / (d * 2.8)
                }
                wet.withUnsafeMutableBufferPointer { w in back.withUnsafeBufferPointer { b in vDSP_conv(l.baseAddress!, 1, b.baseAddress!, 1, w.baseAddress!, 1, vDSP_Length(n), vDSP_Length(t)) }
                    for i in 0..<n { let v = w[i]; q[i] = abs(v) < 0.8 ? v : (v < 0 ? -1 : 1) * (0.8 + 0.2 * tanh((abs(v) - 0.8) / 0.2)) } }
                memmove(l.baseAddress!, l.baseAddress! + n, (t - 1) * MemoryLayout<Float>.size)
            }
            at += n
        }
    }

    /// A finished piece of sound as mono, through the speaker. A loop is run twice, so that its end leads into its beginning.
    static func buffer(_ b: AVAudioPCMBuffer, drive: Float, loop: Bool = false, with s: EggSpeaker? = nil) -> AVAudioPCMBuffer? {
        let n = Int(b.frameLength), rate = b.format.sampleRate, ch = Int(b.format.channelCount); guard n > 0, rate > 0, let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let o = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(n)) else { return nil }
        o.frameLength = AVAudioFrameCount(n); let q = o.floatChannelData![0], step = b.stride
        func mix(_ at: (Int, Int) -> Float) { for i in 0..<n { var v: Float = 0; for c in 0..<ch { v += at(c, i) }; q[i] = v / Float(ch) } }
        if let d = b.floatChannelData { mix { d[$0][$1 * step] } } else if let d = b.int16ChannelData { mix { Float(d[$0][$1 * step]) / 32768 } } else if let d = b.int32ChannelData { mix { Float(d[$0][$1 * step]) / 2147483648 } } else { return nil }
        guard on else { return o }; let e = s ?? EggSpeaker(rate: rate)
        if loop { let c = UnsafeMutablePointer<Float>.allocate(capacity: n); c.update(from: q, count: n); e.run(c, n, drive: drive); c.deallocate() }
        e.run(q, n, drive: drive); return o
    }

    // ---- streams: a tap in the player
    /// Gives a player's sound to the speaker. Works with plain audio files and radio; if the system refuses the tap, the stream plays untouched.
    static func attach(_ item: AVPlayerItem, _ track: AVAssetTrack, drive: @escaping () -> Float) {
        let box = Unmanaged.passRetained(Box(drive))
        var c = MTAudioProcessingTapCallbacks(version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: box.toOpaque(),
            init: { _, info, out in out.pointee = info }, finalize: { t in Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(t)).release() },
            prepare: { t, _, f in let b = Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(t)).takeUnretainedValue(); b.flat = f.pointee.mFormatFlags & kAudioFormatFlagIsFloat != 0 && f.pointee.mBitsPerChannel == 32; b.speaker = EggSpeaker(rate: f.pointee.mSampleRate) }, unprepare: nil,
            process: { t, n, _, list, got, flags in
                guard MTAudioProcessingTapGetSourceAudio(t, n, list, flags, nil, got) == noErr else { return }; let b = Unmanaged<Box>.fromOpaque(MTAudioProcessingTapGetStorage(t)).takeUnretainedValue(); guard EggSpeaker.on, b.flat, let s = b.speaker else { return }
                let l = UnsafeMutableAudioBufferListPointer(list), k = Int(got.pointee); guard k > 0, k <= b.mono.count, let first = l.first, first.mData != nil else { return }; let inner = Int(first.mNumberChannels), all = Float(l.count * inner); b.ran += k
                b.mono.withUnsafeMutableBufferPointer { m in
                    for i in 0..<k { m[i] = 0 }; for x in l { let p = x.mData!.assumingMemoryBound(to: Float.self); for i in 0..<k { for c in 0..<inner { m[i] += p[i * inner + c] / all } } }
                    s.run(m.baseAddress!, k, drive: b.drive()); for x in l { let p = x.mData!.assumingMemoryBound(to: Float.self); for i in 0..<k { for c in 0..<inner { p[i * inner + c] = m[i] } } }
                } })
        var tap: MTAudioProcessingTap?; guard MTAudioProcessingTapCreate(kCFAllocatorDefault, &c, kMTAudioProcessingTapCreationFlag_PostEffects, &tap) == noErr, let tap else { box.release(); return }
        let p = AVMutableAudioMixInputParameters(track: track); p.audioTapProcessor = tap; let m = AVMutableAudioMix(); m.inputParameters = [p]; item.audioMix = m; last = box.takeUnretainedValue()
    }
    final class Box { let drive: () -> Float; var speaker: EggSpeaker?, flat = false, mono = [Float](repeating: 0, count: 16384), ran = 0; init(_ d: @escaping () -> Float) { drive = d } }
    /// For the tests: how much sound the newest tap has treated.
    nonisolated(unsafe) static weak var last: Box?
}

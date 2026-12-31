import AVFoundation
import Network
import Speech
import UIKit

/// Another voice than the egg's own: a person of the shop game. `rate` 1 is the usual speed.
struct Speaker { var woman = true, pitch: Float = 1, rate: Float = 1 }

/// Microphone and loudspeaker of the egg. The microphone only has power while A is held or the slide is on; nothing else in the app can open it.
@MainActor final class Sound: NSObject {
    unowned let egg: Egg
    var volume: Float = Store.get("vol", 0.7) { didSet { volume = min(1, max(0, volume)); Store.set("vol", volume); player?.volume = volume; tone.volume = volume; bed.volume = volume; mouth.volume = volume; drive.v = volume } }
    /// The volume, readable from the sound thread.
    final class Drive: @unchecked Sendable { var v: Float = 0.7 }
    let drive = Drive()
    init(_ e: Egg) { egg = e; super.init(); drive.v = volume }

    private func session(record: Bool) {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(record ? .playAndRecord : .playback, mode: .default, options: record ? [.defaultToSpeaker, .allowBluetoothA2DP] : [])
        try? s.setAllowHapticsAndSystemSoundsDuringRecording(true); try? s.setActive(true)
    }

    // ---- microphone
    private let ear = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?, task: SFSpeechRecognitionTask?, file: AVAudioFile?
    private(set) var listening = false, words = "", level: Float = 0, levels: [Float] = [], began = Date(), pitch: Double = 0, taken = false
    var clip: URL { FileManager.default.temporaryDirectory.appendingPathComponent("clip.caf") }
    var problem: String?
    /// What the program on top listens for; set anew each time the microphone opens.
    var tongue = "de", hints: [String] = []
    /// Everything the recognition thinks it could have been, the likeliest first.
    private(set) var guesses: [String] = []

    func openMic() {
        guard !listening, !Egg.testing else { listening = true; began = Date(); return }
        listening = true; began = Date(); words = ""; guesses = []; levels = []; pitch = 0; problem = nil; taken = false; hush()
        Task {
            guard await AVAudioApplication.requestRecordPermission() else { problem = "Mikrofon nicht erlaubt"; return }
            let speech = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) } }
            guard listening else { return }                        // the button was let go in the meantime
            session(record: true)
            let inp = ear.inputNode, f = inp.outputFormat(forBus: 0); guard f.sampleRate > 0 else { problem = "Kein Mikrofon"; return }
            let r = SFSpeechAudioBufferRecognitionRequest(); if speech { recognise(r) } else { problem = "Spracherkennung nicht erlaubt" }
            try? FileManager.default.removeItem(at: clip); let out = try? AVAudioFile(forWriting: clip, settings: f.settings); file = out
            inp.removeTap(onBus: 0)
            inp.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, _ in
                r.append(b); try? out?.write(from: b)
                guard let x = b.floatChannelData?[0] else { return }; let n = Int(b.frameLength); var e: Float = 0; for i in 0..<n { e += x[i] * x[i] }
                let l = sqrt(e / Float(max(1, n))), hz = l > 0.004 ? Sound.pitch(x, n, f.sampleRate) : 0
                Task { @MainActor in guard let self else { return }; self.taken = true; self.level = l; self.levels.append(l); if hz > 0 { self.pitch = hz }; if self.levels.count > 2000 { self.levels.removeFirst(500) } }
            }
            do { ear.prepare(); try ear.start() } catch { problem = "Mikrofon belegt"; closeMic() }
        }
    }
    private func recognise(_ r: SFSpeechAudioBufferRecognitionRequest) {
        r.shouldReportPartialResults = true; r.addsPunctuation = false
        r.contextualStrings = hints; let rec = (tongue == "en" ? ["en-GB", "en-US"] : ["de-CH", "de-DE"]).lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }.first; if rec?.supportsOnDeviceRecognition == true { r.requiresOnDeviceRecognition = true }
        request = r; task = rec?.recognitionTask(with: r) { [weak self] res, _ in guard let t = res?.bestTranscription.formattedString else { return }; let l = res!.transcriptions.map(\.formattedString); Task { @MainActor in self?.words = t; self?.guesses = l } }
    }
    /// For the tests: a recording instead of the microphone, the rest of the way is the same.
    func hear(_ u: URL) async throws -> String {
        words = ""; guesses = []; began = Date(); let r = SFSpeechAudioBufferRecognitionRequest(), f = try AVAudioFile(forReading: u); recognise(r)
        while f.framePosition < f.length, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: 4096) { try f.read(into: b); r.append(b) }
        r.endAudio(); for _ in 0..<60 where words.split(separator: " ").count < 5 { try await Task.sleep(for: .milliseconds(100)) }; return try await understood()
    }
    func closeMic() {
        guard listening else { return }; listening = false; level = 0
        guard !Egg.testing else { return }
        ear.stop(); ear.inputNode.removeTap(onBus: 0); file = nil; request?.endAudio(); request = nil
    }
    /// What was said, once the button is up. Going through the network as on the egg: 3 KB per second of speech.
    func understood() async throws -> String {
        let secs = max(0.3, min(60, -began.timeIntervalSinceNow)), before = words
        for _ in 0..<12 where words == before { try? await Task.sleep(for: .milliseconds(100)) }
        task?.finish(); task = nil; session(record: false)
        try await egg.net.server(up: Int(secs * 3000), down: 400, think: 0.4)
        return words.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// A call needs the sound, not the words.
    func drop() { task?.cancel(); task = nil }
    /// Autocorrelation, 60 to 1000 Hz.
    nonisolated static func pitch(_ x: UnsafePointer<Float>, _ n: Int, _ rate: Double) -> Double {
        let lo = Int(rate / 1000), hi = min(n / 2, Int(rate / 60)); guard hi > lo + 2 else { return 0 }
        var c = [Float](repeating: 0, count: hi + 1), e0: Float = 0; let m = n - hi
        for i in 0..<m { e0 += x[i] * x[i] }; guard e0 > 0 else { return 0 }
        for lag in lo...hi { var s: Float = 0, e: Float = 0; for i in 0..<m { s += x[i] * x[i + lag]; e += x[i + lag] * x[i + lag] }; c[lag] = s / sqrt(e0 * max(e, 1e-9)) }
        let top = c[lo...hi].max() ?? 0; guard top > 0.8 else { return 0 }
        for lag in (lo + 1)..<hi where c[lag] > top * 0.93 && c[lag] >= c[lag - 1] && c[lag] >= c[lag + 1] {
            let d = c[lag - 1] - 2 * c[lag] + c[lag + 1]; return rate / (Double(lag) + (d == 0 ? 0 : Double(0.5 * (c[lag - 1] - c[lag + 1]) / d)))
        }
        return 0
    }

    // ---- reading aloud: the voice is computed first and then played, so that it can pass the egg's speaker
    private let voice = AVSpeechSynthesizer(), mouth = AVAudioPlayerNode(); private var turn = 0, words1: [(at: Double, range: NSRange)] = []
    private(set) var speaking = false { didSet { if oldValue, !speaking { let f = quiet; quiet = nil; f?() } } }
    /// Called once when the current reading ends, however it ends.
    private var quiet: (() -> Void)?
    private static var voices: [String: AVSpeechSynthesisVoice] = [:]
    /// The best installed voice of a language ("de", "en", "fr").
    static func best(_ lang: String) -> AVSpeechSynthesisVoice? {
        if let v = voices[lang] { return v }; let home = ["de": "de-DE", "en": "en-GB", "fr": "fr-FR", "it": "it-IT"][lang] ?? lang
        let v = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(lang) }.max { ($0.quality.rawValue, $0.language == home ? 1 : 0) < ($1.quality.rawValue, $1.language == home ? 1 : 0) }; voices[lang] = v; return v
    }
    /// For the people in the shop game: British voices, without the robots. iOS brings only a man; until a British woman is downloaded, the Irish or the Australian one speaks for women.
    private static let english = AVSpeechSynthesisVoice.speechVoices().filter { ["en-GB", "en-IE", "en-AU"].contains($0.language) && !$0.identifier.contains("eloquence") && $0.voiceTraits.isEmpty }
    static func voice(_ who: Speaker) -> AVSpeechSynthesisVoice? {
        for (land, any) in [("en-GB", false), ("en-IE", false), ("en-AU", false), ("en-GB", true)] { if let v = english.filter({ $0.language == land && (any || $0.gender == (who.woman ? .female : .male)) }).max(by: { $0.quality.rawValue < $1.quality.rawValue }) { return v } }; return nil
    }
    /// False: nothing will be heard.
    @discardableResult func say(_ t: String, lang: String = "de", who: Speaker? = nil, range: ((NSRange) -> Void)? = nil, quiet: (() -> Void)? = nil, then: (() -> Void)? = nil) -> Bool {
        stopTalk(); guard !Egg.testing, !egg.silent, !t.isEmpty, ready() else { return false }
        self.quiet = quiet; speaking = true; turn += 1; let me = turn, u = AVSpeechUtterance(string: t); u.voice = who.flatMap(Self.voice) ?? Self.best(lang) ?? Self.best("de"); words1 = []; if let who { u.pitchMultiplier = who.pitch; u.rate = AVSpeechUtteranceDefaultSpeechRate * who.rate }
        let box = Mouth(drive.v); mouth.volume = volume
        voice.write(u, toBufferCallback: { b in
            guard let p = b as? AVAudioPCMBuffer else { return }; let end = p.frameLength == 0, o = end ? nil : box.pass(p), last = box.sum
            Task { @MainActor [weak self] in guard let self, self.turn == me else { return }; if let o { self.hand(o) } else if end { self.finish(me, last, then) } }
        }, toMarkerCallback: { l in let rate = box.rate, bytes = box.bytes; let w = l.filter { $0.mark == .word }.map { (at: Double($0.byteSampleOffset) / bytes / rate, range: $0.textRange) }; Task { @MainActor [weak self] in guard let self, self.turn == me else { return }; self.words1 += w } })
        if let range { Task { [weak self] in var i = 0; while let self, self.turn == me, self.speaking { while i < self.words1.count, self.words1[i].at <= self.spokenFor { range(self.words1[i].range); i += 1 }; try? await Task.sleep(for: .milliseconds(40)) } } }
        return true
    }
    private final class Mouth: @unchecked Sendable { let d: Float; var speaker: EggSpeaker?, rate = 22050.0, bytes = 4.0, sum = 0.0; init(_ d: Float) { self.d = d }
        func pass(_ b: AVAudioPCMBuffer) -> AVAudioPCMBuffer? { rate = b.format.sampleRate; bytes = Double(b.format.streamDescription.pointee.mBytesPerFrame); if speaker == nil { speaker = EggSpeaker(rate: rate) }; sum += Double(b.frameLength) / rate; return EggSpeaker.buffer(b, drive: d, with: speaker) } }
    private var spokenFor: Double { guard let t = mouth.lastRenderTime, let p = mouth.playerTime(forNodeTime: t) else { return 0 }; return Double(p.sampleTime) / p.sampleRate }
    private func hand(_ b: AVAudioPCMBuffer) { if mouth.outputFormat(forBus: 0).sampleRate != b.format.sampleRate || !mouthWired { out.disconnectNodeOutput(mouth); out.connect(mouth, to: out.mainMixerNode, format: b.format); mouthWired = true }; mouth.scheduleBuffer(b); if !mouth.isPlaying { mouth.play() } }
    private var mouthWired = false
    private func finish(_ me: Int, _ secs: Double, _ then: (() -> Void)?) { Task { while turn == me, spokenFor < secs { try? await Task.sleep(for: .milliseconds(60)); if !out.isRunning { break } }; guard turn == me else { return }; speaking = false; turn += 1; mouth.stop(); then?() } }
    func stopTalk() { turn += 1; speaking = false; if voice.isSpeaking { voice.stopSpeaking(at: .immediate) }; if mouth.engine != nil { mouth.stop() } }

    // ---- streams: podcast, radio, audiobook, always through the throttled link
    private var player: AVPlayer?, proxy: Proxy?
    private(set) var source = "", failed = false
    var playing: Bool { player != nil && player!.rate > 0 }
    var waiting: Bool { player?.timeControlStatus == .waitingToPlayAtSpecifiedRate }
    var position: Double { player.map { $0.currentTime().seconds }.flatMap { $0.isFinite ? $0 : nil } ?? 0 }
    var length: Double { (player?.currentItem?.duration.seconds).flatMap { $0.isFinite ? $0 : nil } ?? 0 }
    func stream(_ url: String, from: Double = 0, title: String) {
        stopBed(); stopTalk(); guard !Egg.testing else { source = url; return }
        session(record: false); source = url; failed = false
        Task {
            if proxy == nil { proxy = Proxy(egg.net) }
            guard let u = await proxy?.address(url), source == url else { failed = true; return }
            let item = AVPlayerItem(url: u), p = AVPlayer(playerItem: item); p.volume = volume; tapped = false; Task { [drive] in if let t = try? await item.asset.loadTracks(withMediaType: .audio).first { EggSpeaker.attach(item, t) { drive.v }; if p === player { tapped = true } } }; p.automaticallyWaitsToMinimizeStalling = true; player?.pause(); player = p
            if from > 1 { await p.seek(to: CMTime(seconds: from, preferredTimescale: 600)) }
            p.play()
        }
    }
    /// The stream passes the egg's speaker.
    private(set) var tapped = false
    func toggle() { guard let p = player else { return }; if p.rate > 0 { p.pause() } else { session(record: false); p.play() } }
    func pause() { player?.pause() }
    func seek(_ d: Double) { guard let p = player else { return }; p.seek(to: CMTime(seconds: max(0, position + d), preferredTimescale: 600)) }
    func stopStream() { player?.pause(); player = nil; source = "" }
    var report: String { let i = player?.currentItem; return "pos \(position) rate \(player?.rate ?? -1) status \(i?.status.rawValue ?? -1) wait \(player?.reasonForWaitingToPlay?.rawValue ?? "-") failed \(failed) proxy [\(proxy?.trace ?? "")] err \(String(describing: i?.error)) log \(i?.errorLog()?.events.map { "\($0.errorStatusCode) \($0.errorComment ?? "")" } ?? [])" }
    var streamError: Bool { failed || player?.currentItem?.status == .failed }

    // ---- made on the chip: beats, alarm, noise, and playing back what was recorded
    private let out = AVAudioEngine(), tone = AVAudioPlayerNode(), bed = AVAudioMixerNode(); private var hiss: AVAudioSourceNode?, wired = false
    private let fmt = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    private func ready() -> Bool {
        guard !Egg.testing else { return false }; session(record: false)
        if !wired { out.attach(tone); out.attach(bed); out.attach(mouth); out.connect(tone, to: out.mainMixerNode, format: fmt); out.connect(bed, to: out.mainMixerNode, format: fmt); wired = true }
        tone.volume = volume; bed.volume = volume
        if !out.isRunning { try? out.start() }; return out.isRunning
    }
    private func buffer(_ secs: Double, loop: Bool = true, _ f: (Double) -> Double) -> AVAudioPCMBuffer {
        let n = Int(secs * 44100), b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n))!; b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { b.floatChannelData![0][i] = Float(f(Double(i) / 44100)) }; return EggSpeaker.buffer(b, drive: volume, loop: loop) ?? b
    }
    /// A bar of four beats as one loop, so the beat cannot drift. Returns when the first beat sounds.
    func beat(_ bpm: Int) { guard ready() else { return }; let g = 60 / Double(bpm); tone.stop(); tone.scheduleBuffer(buffer(g * 4) { t in let k = Int(t / g), u = t - Double(k) * g; return u < 0.04 ? sin(2 * .pi * (k == 0 ? 1760 : 1175) * u) * exp(-u * 90) * 0.9 : 0 }, at: nil, options: .loops); tone.play() }
    /// Position inside the bar, 0 to 4, taken from the sound itself.
    func beatAt(_ bpm: Int) -> Double? { guard tone.isPlaying, let t = tone.lastRenderTime, let p = tone.playerTime(forNodeTime: t), p.sampleTime >= 0 else { return nil }; return (Double(p.sampleTime) / 44100 / (60 / Double(bpm))).truncatingRemainder(dividingBy: 4) }
    func alarm() {
        guard ready() else { return }
        let notes: [Double] = [880, 1108, 1318]
        tone.stop()
        tone.scheduleBuffer(buffer(1.2) { t in
            guard t < 0.75 else { return 0 }
            let hz: Double = notes[min(2, Int(t / 0.25))], fade: Double = 1 - (t / 0.25).truncatingRemainder(dividingBy: 1) * 0.7
            return sin(2 * Double.pi * hz * t) * 0.6 * fade
        }, at: nil, options: .loops)
        tone.play()
    }
    /// A plucked string, to tune by ear.
    func note(_ hz: Double) { guard ready() else { return }; stopTone(); tone.scheduleBuffer(buffer(2.5, loop: false) { t in
        var v: Double = 0; for k in 1...5 { let n = Double(k); v += sin(2 * Double.pi * hz * n * t) / n }; let fade: Double = exp(-t * 1.4) * min(1, t / 0.005); return v * 0.25 * fade }); tone.play() }
    func blip(_ hz: Double = 1200) { guard ready(), !tone.isPlaying else { return }; tone.scheduleBuffer(buffer(0.08, loop: false) { sin(2 * .pi * hz * $0) * 0.3 * max(0, 1 - $0 / 0.05) }) ; tone.play() }
    func stopTone() { guard wired else { return }; tone.stop() }
    func play(file u: URL, then: (() -> Void)? = nil) {
        guard ready(), let f = try? AVAudioFile(forReading: u), f.length > 0, let raw = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)), (try? f.read(into: raw)) != nil, let b = EggSpeaker.buffer(raw, drive: volume) else { then?(); return }
        out.disconnectNodeOutput(tone); out.connect(tone, to: out.mainMixerNode, format: b.format); tone.stop()
        tone.scheduleBuffer(b, at: nil, completionCallbackType: .dataPlayedBack) { _ in Task { @MainActor in self.out.disconnectNodeOutput(self.tone); self.out.connect(self.tone, to: self.out.mainMixerNode, format: self.fmt); then?() } }
        tone.play()
    }
    private(set) var bedKind = -1
    /// Rain, sea, fire, forest: filtered noise, no files.
    func startBed(_ kind: Int) {
        stopStream(); stopTalk(); stopBed(); bedKind = kind; guard ready() else { return }
        let speaker = EggSpeaker(rate: 44100), drive = drive; var a: Float = 0, b: Float = 0, t = 0.0, phase = 0.0, crack: Float = 0, seed: UInt32 = 7
        func r() -> Float { seed = seed &* 1664525 &+ 1013904223; return Float(seed >> 8) / 8388608 - 1 }
        let n = AVAudioSourceNode(format: fmt) { (_: UnsafeMutablePointer<ObjCBool>, _: UnsafePointer<AudioTimeStamp>, count: AVAudioFrameCount, list: UnsafeMutablePointer<AudioBufferList>) -> OSStatus in
            let p = UnsafeMutableAudioBufferListPointer(list)[0].mData!.assumingMemoryBound(to: Float.self)
            for i in 0..<Int(count) {
                let w = r(); t += 1 / 44100
                switch kind {
                case 0: a += (w - a) * 0.35; b += (a - b) * 0.02; p[i] = (a - b) * 0.5
                case 1: a += (w - a) * 0.06; let swell: Double = 0.7 + 0.6 * sin(t * 0.6) + 0.2 * sin(t * 0.23); p[i] = a * Float(swell) * 1.1
                case 2: a += (w - a) * 0.01; if r() > 0.99965 { crack = r() * 0.9 }; crack *= 0.985; p[i] = a * 2.2 + crack * w
                default: a += (w - a) * 0.12; b += (a - b) * 0.01; let bird: Double = max(0, sin(t * 0.7) * sin(t * 1.9) - 0.75) * 3, wind: Double = 0.25 + 0.12 * sin(t * 0.3); phase += (2600 + 500 * sin(t * 38)) / 44100; let song: Double = sin(2 * Double.pi * phase) * bird * 0.1; p[i] = (a - b) * Float(wind) + Float(song)
                }
            }
            if EggSpeaker.on { speaker.run(p, Int(count), drive: drive.v) }; return noErr
        }
        hiss = n; out.attach(n); out.connect(n, to: bed, format: fmt)
    }
    func stopBed() { bedKind = -1; if let h = hiss { out.disconnectNodeOutput(h); out.detach(h); hiss = nil } }
    /// Everything the loudspeaker does ends when the microphone opens.
    func hush() { stopTalk(); stopTone(); if playing { pause() }; stopBed() }
    var loud: Bool { speaking || playing || bedKind >= 0 || (wired && tone.isPlaying) }
}

/// AVPlayer loads by itself and would ignore the egg's slow link. So it only talks to this small server on the phone,
/// which fetches the real address and hands the bytes on at the simulated speed.
final class Proxy: @unchecked Sendable {
    private let net: Net, token = UUID().uuidString; private var listener: NWListener?; nonisolated(unsafe) var trace = ""
    @MainActor init(_ n: Net) { net = n }
    @MainActor func address(_ url: String) async -> URL? {
        if listener?.state != .ready {
            listener?.cancel(); let p = NWParameters.tcp; p.requiredInterfaceType = .loopback
            guard let l = try? NWListener(using: p) else { return nil }; listener = l
            l.newConnectionHandler = { [weak self] c in guard let self else { return }; self.trace += "conn "; c.start(queue: .global()); self.read(c, Data()) }; l.start(queue: .global())
            for _ in 0..<40 where l.state != .ready { try? await Task.sleep(for: .milliseconds(50)) }
        }
        trace += "listener \(String(describing: listener?.state)) "; guard let port = listener?.port, let e = Data(url.utf8).base64EncodedString().addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        return URL(string: "http://127.0.0.1:\(port)/\(token)/audio.mp3?u=\(e)")
    }
    private func read(_ c: NWConnection, _ have: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] d, _, end, err in
            var all = have; if let d { all.append(d) }
            guard let self, err == nil, all.count < 32768 else { c.cancel(); return }
            guard let s = String(data: all, encoding: .utf8), s.contains("\r\n\r\n") else { if end { c.cancel() } else { self.read(c, all) }; return }
            let l = s.components(separatedBy: "\r\n"), path = l[0].split(separator: " ").dropFirst().first.map(String.init) ?? ""
            guard path.hasPrefix("/\(self.token)/"), let q = path.components(separatedBy: "u=").last?.removingPercentEncoding, let b = Data(base64Encoded: q), let u = String(data: b, encoding: .utf8).flatMap(URL.init) else { c.cancel(); return }
            var r = URLRequest(url: u); if let g = l.first(where: { $0.lowercased().hasPrefix("range:") }) { r.setValue(g.dropFirst(6).trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "Range") }
            Relay(c, self.net, head: l[0].hasPrefix("HEAD")).start(r)
        }
    }
}
private final class Relay: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    let c: NWConnection, net: Net, head: Bool; var q: [Data] = [], held = 0, over = false, pumping = false, task: URLSessionDataTask?, session: URLSession?; let lock = NSLock()
    init(_ c: NWConnection, _ n: Net, head: Bool) { self.c = c; net = n; self.head = head }
    func start(_ r: URLRequest) {
        c.stateUpdateHandler = { s in switch s { case .cancelled, .failed: self.task?.cancel(); self.session?.finishTasksAndInvalidate(); default: break } }
        Task { do { try await net.connect(r.url?.host ?? "") } catch { c.cancel(); return }; session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil); task = session!.dataTask(with: r); task!.resume() }
    }
    /// Many podcast hosts still pass through plain http on the way; the target is asked for over https. Only the SRG radio needs http itself.
    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest r: URLRequest) async -> URLRequest? {
        var r = r; if let u = r.url, u.scheme == "http", !(u.host ?? "").hasSuffix("srg-ssr.ch"), var c = URLComponents(url: u, resolvingAgainstBaseURL: false) { c.scheme = "https"; r.url = c.url }; return r
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive resp: URLResponse) async -> URLSession.ResponseDisposition {
        guard let h = resp as? HTTPURLResponse, h.statusCode < 400 else { c.cancel(); return .cancel }
        var t = "HTTP/1.1 \(h.statusCode) OK\r\nContent-Type: \(h.mimeType ?? "audio/mpeg")\r\nConnection: close\r\n"
        for k in ["Content-Length", "Content-Range", "Accept-Ranges"] { if let v = h.value(forHTTPHeaderField: k) { t += "\(k): \(v)\r\n" } }
        c.send(content: Data((t + "\r\n").utf8), completion: .contentProcessed { _ in }); if head { finish(); return .cancel }; return .allow
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock(); q.append(data); held += data.count; if held > 262_144 { dataTask.suspend() }; let go = !pumping; pumping = true; lock.unlock(); if go { Task { await pump() } }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { lock.lock(); over = true; let idle = !pumping; lock.unlock(); if idle { finish() } }
    private func take() -> Data? {
        lock.lock(); defer { lock.unlock() }
        guard !q.isEmpty else { pumping = false; if over { finish() }; return nil }
        let d = q.removeFirst(); held -= d.count; if held < 131_072 { task?.resume() }; return d
    }
    private func pump() async {
        while let d = take() {
            do { try await net.pay(d.count) } catch { c.cancel(); return }
            let ok: Bool = await withCheckedContinuation { k in c.send(content: d, completion: .contentProcessed { k.resume(returning: $0 == nil) }) }
            if !ok { c.cancel(); return }
        }
    }
    private func finish() { c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in self.c.cancel() }) }
}

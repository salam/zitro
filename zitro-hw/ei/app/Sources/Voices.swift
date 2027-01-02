import AVFoundation
import CryptoKit
import NaturalLanguage
import SwiftUI
import WebKit

/// Who reads aloud. iPhone: the voices of iOS. Pico and Sano are small enough for the egg's own chip and need no network. Remote: a service, as the egg's server would do it.
enum VoiceKind: String, CaseIterable, Codable { case phone = "iPhone", pico = "Pico", sano = "Sano", remote = "Remote"
    static var choice: VoiceKind { get { Store.get("voice", VoiceKind.phone) } set { Store.set("voice", newValue) } }
    func speaks(_ lang: String) -> Bool { let l = String(lang.prefix(2)); switch self { case .phone: return true; case .pico, .sano: return ["de", "en", "fr", "it"].contains(l); case .remote: return true } }
}
enum VoiceError: LocalizedError { case engine, late, big, wrong
    var errorDescription: String? { switch self { case .engine: "Diese Stimme geht gerade nicht"; case .late: "Die Stimme braucht zu lange"; case .big: "Zu viel Ton"; case .wrong: "Falsche Datei bekommen" } } }

@MainActor enum Voices {
    private static let pico = PicoVoice(), sano = SanoVoice()
    static func make(_ t: String, _ lang: String, _ v: VoiceKind, _ net: Net) async throws -> AVAudioPCMBuffer {
        let l = String(lang.prefix(2)), t = plain(t, l)
        switch v {
        case .pico: return try await pico.say(t, l)
        case .sano: guard SanoFiles.complete else { throw VoiceError.engine }; return try await sano.say(t, l)
        case .remote: return try await RemoteVoice.say(t, l, net)
        case .phone: throw VoiceError.engine }
    }
    nonisolated static func sound(_ s: [Float], _ rate: Double) throws -> AVAudioPCMBuffer {
        guard !s.isEmpty, let f = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1), let b = AVAudioPCMBuffer(pcmFormat: f, frameCapacity: AVAudioFrameCount(s.count)) else { throw VoiceError.engine }
        b.frameLength = AVAudioFrameCount(s.count); s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }; return b
    }

    // ---- text
    /// What a small voice stumbles over: Swiss spelling without ß makes vowels short («Strasse»), and < > would be commands to Pico.
    nonisolated static func plain(_ t: String, _ lang: String) -> String {
        var s = t.precomposedStringWithCanonicalMapping.replacingOccurrences(of: "[<>\\p{Extended_Pictographic}\\x{FE0F}\\x{200D}]", with: " ", options: .regularExpression).replacingOccurrences(of: "[«»„“”]", with: "\"", options: .regularExpression)
        if lang == "de" { for w in long { s = s.replacingOccurrences(of: w.find, with: w.put, options: .regularExpression) } }
        return s
    }
    private nonisolated static let long: [(find: String, put: String)] = ["[Ss]tra#", "[Gg]ro#", "[Gg]rö#", "\\b[Ff]u#", "\\b[Ff]ü#", "[Hh]ei#(?!p)", "[Ww]ei#", "[Dd]rei#i", "[Dd]rau#en", "\\b[Aa]u#en(?!d(?!ie))", "\\b[Aa]u#er", "[Ää]u#er", "[Ss]chie#", "[Ll]ie#", "[Gg]ie#", "[Gg]enie#", "[Ss]ü#", "[Gg]rü#", "[Gg]ru#", "\\b[Ss]pa#", "\\b[Ss]pä#", "[Ss]to#(?=[^t]|t\\b)", "[Ss]tö#", "\\b[Mm]a#(?=\\b|es\\b|n|stab|geb)", "[Mm]ä#ig", "\\b[Gg]emä#", "[Bb]ei#", "\\b[Rr]ei#(?=en|t|e\\b|v)", "[Ff]lei#", "\\b[Aa]#en"]
        .map { let p = $0.components(separatedBy: "#"); return ("(" + p[0] + ")ss" + (p[1].isEmpty || p[1].hasPrefix("(?") ? p[1] : "(?=\(p[1]))"), "$1ß") }
    /// Pieces that are computed one after the other: sentences, several short ones together for a service, and never more than `most` letters.
    nonisolated static func pieces(_ t: String, most: Int = 300, together: Int = 0) -> [(at: Int, text: String)] {
        let n = t as NSString; var l: [NSRange] = []; let k = NLTokenizer(unit: .sentence); k.string = t
        k.enumerateTokens(in: t.startIndex..<t.endIndex) { r, _ in
            var q = NSRange(r, in: t); while q.length > most { let cut = n.rangeOfCharacter(from: CharacterSet(charactersIn: " \n"), options: .backwards, range: NSRange(location: q.location, length: most)), k = cut.location == NSNotFound || cut.location == q.location ? n.rangeOfComposedCharacterSequence(at: q.location + most).location - q.location : cut.location - q.location + 1; l.append(NSRange(location: q.location, length: k)); q = NSRange(location: q.location + k, length: q.length - k) }
            if let z = l.last, z.length + q.length <= together, z.location + z.length == q.location { l[l.count - 1].length += q.length } else { l.append(q) }; return true }
        return l.map { ($0.location, n.substring(with: $0)) }.filter { $0.1.contains { $0.isLetter || $0.isNumber } }
    }
    /// When each word is about spoken. These voices do not tell, so the time is shared out by length, with a rest at commas.
    nonisolated static func words(_ p: (at: Int, text: String), from: Double, secs: Double) -> [(at: Double, range: NSRange)] {
        let n = p.text as NSString; var l: [(NSRange, Double)] = [], sum = 0.0
        n.enumerateSubstrings(in: NSRange(location: 0, length: n.length), options: .byWords) { _, r, all, _ in
            let rest = n.substring(with: NSRange(location: r.location + r.length, length: max(0, all.location + all.length - r.location - r.length))); l.append((r, sum)); sum += Double(r.length) + 1 + (rest.contains { ",;:.!?–".contains($0) } ? 4 : 0) }
        return l.map { (from + secs * $0.1 / max(1, sum), NSRange(location: p.at + $0.0.location, length: $0.0.length)) }
    }
    static let trial = "Hallo, ich bin Zitro. Um halb drei fährt dein Zug nach Zürich."
}

/// PicoTTS (Vendor/pico), 16 kHz. One language is loaded at a time; on the egg that takes 1.1 MB.
actor PicoVoice {
    private var open: (String, OpaquePointer)?
    private static let files = ["de": ("de-DE_ta", "de-DE_gl0_sg"), "en": ("en-GB_ta", "en-GB_kh0_sg"), "fr": ("fr-FR_ta", "fr-FR_nk0_sg"), "it": ("it-IT_ta", "it-IT_cm0_sg")]
    func say(_ t: String, _ lang: String) throws -> AVAudioPCMBuffer {
        if open?.0 != lang {
            if let o = open { pico_say_close(o.1); open = nil }
            guard let f = Self.files[lang], let a = Bundle.main.path(forResource: f.0, ofType: "bin"), let b = Bundle.main.path(forResource: f.1, ofType: "bin"), let p = pico_say_open(a, b) else { throw VoiceError.engine }; open = (lang, p)
        }
        var pcm: UnsafeMutablePointer<Int16>?, n: Int32 = 0; defer { free(pcm) }
        guard pico_say(open!.1, t.replacingOccurrences(of: "\0", with: ""), &pcm, &n) == 0, let pcm, n > 0 else { pico_say_close(open!.1); open = nil; throw VoiceError.engine }          // after a fault it starts afresh
        return try Voices.sound((0..<Int(n)).map { Float(pcm[$0]) / 32768 }, 16_000)
    }
}

/// Sano does not come with the app: the egg fetches it once, in the background from the first start on, and keeps it on the card.
/// Which files, and that they are exactly the tested ones, says Resources/sano.sum. This is the version for browsers; the one for the egg's chip is smaller.
@MainActor final class SanoFiles: ObservableObject {
    struct Part { let sum: String, size: Int, path: String; var url: URL { Vault.url("sano/" + path) }; var here: Bool { Card.size(url) == size } }
    enum State: Equatable { case waiting(String), loading(Double), ready }
    nonisolated static let source = "https://raw.githubusercontent.com/Ampixa/sanoTTS/d6268eff9959f65c7a5d4e79927375ec012f2fab/"
    static let all: [Part] = (Bundle.main.url(forResource: "sano", withExtension: "sum").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "").split(separator: "\n").compactMap { let w = $0.split(separator: " "); return w.count == 3 ? Int(w[1]).map { Part(sum: String(w[0]), size: $0, path: String(w[2])) } : nil }
    static let bytes = all.reduce(0) { $0 + $1.size }
    static var complete: Bool { !all.isEmpty && all.allSatisfy(\.here) }
    @Published private(set) var state = State.waiting("")
    private let net: Net, card: Card; private var job: Task<Void, Never>?
    /// The iPhone's own mobile data are not used for it. Tests put their own source here.
    var fetch: (String) async throws -> Data = { p in
        var r = URLRequest(url: URL(string: SanoFiles.source + (p.hasPrefix("LICENSE") ? p : "web/" + p))!, timeoutInterval: 60); r.allowsExpensiveNetworkAccess = false; r.allowsConstrainedNetworkAccess = false; r.setValue("egg", forHTTPHeaderField: "User-Agent")
        let (d, a) = try await URLSession.shared.data(for: r); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw EggError.server((a as? HTTPURLResponse)?.statusCode ?? 0) }; return d }
    init(_ n: Net, _ c: Card) { net = n; card = c; if Self.complete { state = .ready } }
    /// Usable now: loaded, and the card is in.
    var ready: Bool { state == .ready && card.inside }
    /// Goes on until all is there. After a fault it waits a little longer each time; `now`: does not wait any more.
    func begin(now: Bool = false) {
        if now { job?.cancel(); job = nil }; guard job == nil, state != .ready else { return }
        job = Task { [weak self] in
            for pause in [20.0, 60, 300] + Array(repeating: 1800, count: 100) {
                do { try await self?.load(); return } catch { if Task.isCancelled { return }; self?.state = .waiting(error is URLError ? EggError.offline.localizedDescription : error.localizedDescription) }
                try? await Task.sleep(for: .seconds(pause)); if Task.isCancelled { return }
            } }
    }
    func load() async throws {
        var done = Self.all.filter(\.here).reduce(0) { $0 + $1.size }; func show() { state = .loading(Double(done) / Double(max(1, Self.bytes))) }; show()
        for p in Self.all where !p.here {
            guard card.inside else { throw CardError.out }; guard net.rate > 0 else { throw EggError.offline }; try await net.connect("sano"); let d = try await fetch(p.path)
            guard d.count == p.size, SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() == p.sum else { throw VoiceError.wrong }
            var left = d.count; while left > 0 { let n = min(left, 65_536); try await net.pay(n); left -= n; done += n; show() }
            try await card.write(d.count); try Task.checkCancellation()
            var root = Vault.url("sano"); try FileManager.default.createDirectory(at: p.url.deletingLastPathComponent(), withIntermediateDirectories: true); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? root.setResourceValues(v); try d.write(to: p.url, options: .atomic)
        }
        guard Self.complete else { throw VoiceError.engine }; state = .ready
    }
}

/// Sano runs as in a browser, in a page without a window that can reach nothing but its own files.
@MainActor final class SanoVoice: NSObject, WKURLSchemeHandler, WKNavigationDelegate {
    private static let names = ["de": "german-nano", "en": "amy-nano", "fr": "french-nano", "it": "italian-nano"]
    /// Its voices are quieter than the others, each by a different amount.
    private static let gain: [String: Float] = ["de": 2.2, "en": 1.6, "fr": 1.5, "it": 1.1]
    private var web: WKWebView?
    private static let page = """
    <!doctype html><meta charset=utf-8><meta http-equiv=Content-Security-Policy content="default-src 'none'; script-src sano: 'unsafe-inline' 'wasm-unsafe-eval'; connect-src sano:">
    <script src=snt_g2p_piper18.js></script><script type=module>
    import { loadPiperNanoVoice } from './nano_piper_voice.js';
    const file = async p => { const r = await fetch(p); if (!r.ok) throw new Error(p); return new Uint8Array(await r.arrayBuffer()) }, voices = {}; let g2p;
    window.say = async (text, name) => {
      g2p ??= SaanoG2PPiper18({ locateFile: f => f }); const m = await g2p, dir = 'voices/' + name + '/';
      voices[name] ??= loadPiperNanoVoice({ meta: JSON.parse(new TextDecoder().decode(await file(dir + 'meta.json'))), readFile: n => file(dir + n), g2p: m });
      const v = await voices[name], s = v.synthesize(text), b = new Uint8Array(new Int16Array(s.samples.map(x => Math.max(-32767, Math.min(32767, x * 32767)))).buffer);
      let t = ''; for (let i = 0; i < b.length; i += 32768) t += String.fromCharCode(...b.subarray(i, i + 32768)); return { rate: s.sampleRate, pcm: btoa(t) } };
    </script>
    """
    func say(_ t: String, _ lang: String) async throws -> AVAudioPCMBuffer {
        guard let name = Self.names[lang] else { throw VoiceError.engine }; let w = page(), gain = Self.gain[lang] ?? 1
        do {
            let r = try await limit(UIApplication.shared.applicationState == .background ? 3 : 12) { @MainActor in while w.isLoading { try await Task.sleep(for: .milliseconds(20)) }                      // a call before that would be lost with the empty page
                return try await w.callAsyncJavaScript("return await window.say(text, name)", arguments: ["text": t, "name": name], in: nil, contentWorld: .page) as? [String: Any] }
            guard let r, let rate = r["rate"] as? Double, let d = (r["pcm"] as? String).flatMap({ Data(base64Encoded: $0) }) else { throw VoiceError.engine }
            return try Voices.sound(d.withUnsafeBytes { b in b.bindMemory(to: Int16.self).map { max(-1, min(1, Float($0) / 32768 * gain)) } }, rate)
        } catch is CancellationError { throw CancellationError() } catch { web = nil; throw error as? VoiceError ?? .engine }                      // the next sentence gets a fresh page
    }
    private func page() -> WKWebView {
        if let web { return web }; let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.setURLSchemeHandler(self, forURLScheme: "sano"); let w = WKWebView(frame: .zero, configuration: c); w.navigationDelegate = self; web = w
        w.load(URLRequest(url: URL(string: "sano://voice/")!)); return w
    }
    /// iOS stops the page while the iPhone is locked, and then no answer comes.
    private func limit<T: Sendable>(_ secs: Double, _ f: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in let once = Once(); let t = Task { do { let v = try await f(); if once.first() { c.resume(returning: v) } } catch { if once.first() { c.resume(throwing: error) } } }
            Task { try? await Task.sleep(for: .seconds(secs)); if once.first() { t.cancel(); c.resume(throwing: VoiceError.late) } } }
    }
    private final class Once: @unchecked Sendable { private let l = NSLock(); private var done = false; func first() -> Bool { l.withLock { defer { done = true }; return !done } } }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { web = nil }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { a.request.url?.scheme == "sano" ? .allow : .cancel }
    func webView(_ w: WKWebView, start t: any WKURLSchemeTask) {
        let u = t.request.url!, p = u.path; var d: Data?
        if p == "/" || p.isEmpty { d = Data(Self.page.utf8) } else if let f = SanoFiles.all.first(where: { "/" + $0.path == p }) { d = try? Data(contentsOf: f.url, options: .mappedIfSafe) }
        let kind = p.hasSuffix(".js") ? "text/javascript" : p.hasSuffix(".wasm") ? "application/wasm" : p.hasSuffix(".json") ? "application/json" : p == "/" || p.isEmpty ? "text/html" : "application/octet-stream"
        t.didReceive(HTTPURLResponse(url: u, statusCode: d == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": kind, "Content-Length": "\(d?.count ?? 0)"])!); t.didReceive(d ?? Data()); t.didFinish()
    }
    func webView(_ w: WKWebView, stop t: any WKURLSchemeTask) {}
}

/// A voice from a service, as MP3 over the egg's link: Azure if it has a key, otherwise OpenAI with the key for questions.
@MainActor enum RemoteVoice {
    static let firstRegion = "switzerlandnorth", firstVoice = "de-DE-SeraphinaMultilingualNeural"
    static var region: String { Store.get("azRegion", firstRegion) }
    static var name: String { Store.get("azVoice", firstVoice) }
    /// OpenAI ends this kind of reading aloud that day.
    static let end = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .gmt, year: 2027, month: 1, day: 6).date!
    static func openAI(_ now: Date = Date()) -> Bool { Secret.get("aiKey") != nil && now < end && URL(string: Egg.aiURL)?.host() == "api.openai.com" }
    static var ready: Bool { Secret.get("azKey") != nil || openAI() }
    static func good(region r: String) -> Bool { r.wholeMatch(of: /[a-z0-9]{3,32}/) != nil }
    static func good(voice v: String) -> Bool { v.wholeMatch(of: /[a-z]{2,3}-[A-Z]{2}-[A-Za-z0-9:\-]{3,56}/) != nil }
    private static let others = ["de": "de-CH-LeniNeural", "en": "en-GB-SoniaNeural", "fr": "fr-CH-ArianeNeural", "it": "it-CH-FiammaNeural"]
    /// The chosen voice reads its own language, or any if it can; other languages get a voice of their own.
    static func voice(_ lang: String) -> String { let n = name; return good(voice: n) && (n.hasPrefix(lang + "-") || n.contains("Multilingual")) ? n : others[lang] ?? "de-DE-SeraphinaMultilingualNeural" }
    static func request(_ t: String, _ lang: String) throws -> URLRequest {
        var r: URLRequest
        if let k = Secret.get("azKey") {
            guard good(region: region), let u = URL(string: "https://\(region).tts.speech.microsoft.com/cognitiveservices/v1") else { throw EggError.empty }; r = URLRequest(url: u, timeoutInterval: 20); let v = voice(lang)
            r.setValue(k, forHTTPHeaderField: "Ocp-Apim-Subscription-Key"); r.setValue("application/ssml+xml", forHTTPHeaderField: "Content-Type"); r.setValue("audio-24khz-48kbitrate-mono-mp3", forHTTPHeaderField: "X-Microsoft-OutputFormat"); r.setValue("egg", forHTTPHeaderField: "User-Agent")
            let x = t.filter { c in c.unicodeScalars.allSatisfy { $0.value >= 32 || $0 == "\n" } }.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            r.httpBody = Data("<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='\(v.prefix(5))'><voice name='\(v)'>\(x)</voice></speak>".utf8)
        } else {
            guard openAI(), let k = Secret.get("aiKey") else { throw EggError.noKey }; r = URLRequest(url: URL(string: "https://api.openai.com/v1/audio/speech")!, timeoutInterval: 20)
            r.setValue("Bearer \(k)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.httpBody = try JSONSerialization.data(withJSONObject: ["model": "gpt-4o-mini-tts", "voice": "nova", "input": t, "response_format": "mp3"])
        }
        r.httpMethod = "POST"; return r
    }
    static func say(_ t: String, _ lang: String, _ net: Net) async throws -> AVAudioPCMBuffer {
        let r = try request(t, lang); try await net.connect(r.url!.host()!); try await net.pay((r.httpBody?.count ?? 0) + 400)
        let d: Data, a: URLResponse; do { (d, a) = try await URLSession.shared.data(for: r) } catch is CancellationError { throw CancellationError() } catch { throw EggError.offline }
        switch (a as? HTTPURLResponse)?.statusCode ?? 0 { case 200: break; case 401, 403: throw EggError.badKey; case 429: throw EggError.quota; case let c: throw EggError.server(c) }
        guard d.count < 5_000_000 else { throw VoiceError.big }; try await net.pay(d.count); return try await Task.detached { try open(d) }.value
    }
    nonisolated static func open(_ d: Data) throws -> AVAudioPCMBuffer {
        let u = FileManager.default.temporaryDirectory.appending(path: "voice-\(UUID().uuidString).mp3"); try d.write(to: u); defer { try? FileManager.default.removeItem(at: u) }
        let f = try AVAudioFile(forReading: u); guard f.length > 0, f.length < 24_000 * 600, let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)) else { throw VoiceError.engine }; try f.read(into: b); return b
    }
}

/// The choice in the settings, with a sentence to listen to.
struct VoiceSettings: View {
    @ObservedObject var egg: Egg
    @ObservedObject var sano: SanoFiles
    @State private var voice = VoiceKind.choice
    @State private var key = ""
    @State private var region = RemoteVoice.region
    @State private var name = RemoteVoice.name
    @State private var saved = Secret.get("azKey") != nil
    private func what(_ v: VoiceKind) -> String { switch v { case .phone: "Stimmen von iOS"; case .pico: "Auf dem Gerät, ohne Netz"; case .sano: !egg.card.inside ? "Braucht die Speicherkarte" : status; case .remote: "Dienst im Netz, braucht einen Schlüssel" } }
    private var status: String { switch sano.state { case .ready: "Auf dem Gerät, ohne Netz, klingt natürlicher"; case .loading(let p): "Lädt im Hintergrund, \(Int(p * 100)) %"; case .waiting(let w): "Noch nicht geladen" + (w.isEmpty ? "" : ": \(w)") } }
    private var idle: Bool { if case .waiting = sano.state { return true }; return false }
    var body: some View { Form {
        Section { ForEach(VoiceKind.allCases, id: \.self) { v in
            Button { voice = v; VoiceKind.choice = v; egg.sound.stopTalk() } label: { HStack { VStack(alignment: .leading) { Text(v.rawValue); Text(what(v)).font(.footnote).foregroundStyle(.secondary) }; Spacer(); if voice == v { Image(systemName: "checkmark").fontWeight(.semibold) } }.contentShape(Rectangle()) }.accessibilityAddTraits(voice == v ? .isSelected : []) }
            if idle { Button("Sano jetzt laden (12 MB)", systemImage: "arrow.down.circle") { sano.begin(now: true) } }
            Button("Probe hören", systemImage: "play.fill") { egg.sound.stopTalk(); if egg.silent { egg.note("Ton ist aus") }; egg.sound.say(Voices.trial, by: voice == .sano && !sano.ready ? .phone : voice); if voice == .sano, !sano.ready { egg.note("Sano ist noch nicht da") } }
        } footer: { Text("Gilt, wo das Ei vorliest. Die Gäste im Verkäuferlis und die Ansagen der laufenden Stoppuhr spricht immer das iPhone. Geht eine Stimme nicht, liest die des iPhones weiter. Bei gesperrtem iPhone kann Sano nicht rechnen. Welches Wort gerade dran ist, schätzt die App ausser bei «iPhone». Sano holt das Ei beim ersten Start selbst, im Hintergrund und nur im WLAN des iPhones. Bis dann liest das iPhone.") }
        if voice == .remote { Section {
            SecureField(saved ? "Azure-Schlüssel gespeichert" : "Azure-Schlüssel", text: $key); TextField("Region", text: $region).textInputAutocapitalization(.never).autocorrectionDisabled(); TextField("Stimme", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Speichern") { if !key.isEmpty { Secret.set("azKey", key.trimmingCharacters(in: .whitespacesAndNewlines)); key = ""; saved = true }; Store.set("azRegion", region); Store.set("azVoice", name) }.disabled(!RemoteVoice.good(region: region) || !RemoteVoice.good(voice: name))
            if saved { Button("Schlüssel löschen", role: .destructive) { Secret.set("azKey", nil); saved = false } }
        } header: { Text("Azure Speech") } footer: { Text((saved ? "" : RemoteVoice.openAI() ? "Ohne Azure-Schlüssel liest OpenAI, mit dem Schlüssel für Fragen. Das schaltet OpenAI am 6. Januar 2027 ab. " : "Ohne Schlüssel liest das iPhone. ") + "Was vorgelesen wird, geht an den Dienst. Darum bekommt er nur Allgemeines: Antworten auf allgemeine Fragen, Tenor, Bücher, Ausflug, Anlässe, Wetter, Kurse, Feiertage, Abfahrten, Rechnen und Stoppuhr. Alles andere, wie Mails, Chats, Termine, MATI und Codes, liest Pico auf dem Gerät.") } }
    }.navigationTitle("Stimme").onDisappear { egg.sound.stopTalk() } }
}

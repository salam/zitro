import UIKit
import MediaPlayer

/// Podcast, audiobook and radio share the ring, the big button and the background.
class Playing: App {
    override var rush: Bool { true }
    override var fps: Double { 4 }
    override var awake: Bool { false }
    var title = "", sub = "", demoAt: (CGFloat, String)?
    var skips: (Double, Double) { (-15, 30) }
    func face(_ s: Canvas, emoji: String? = nil, y: CGFloat = 264, time: Bool = true) {
        let p = egg.sound, on = demoAt != nil || p.playing; s.ring(demoAt?.0 ?? (p.length > 0 ? p.position / p.length : 0))
        if let emoji { s.emo(233, 112, emoji, 66); s.text(233, 192, title, 34, C.white, 600, fit: 390); s.text(233, 228, sub, 26, C.sub, 400, fit: 380) } else { s.text(233, 150, title, 34, C.white, 600, fit: 340); s.text(233, 190, sub, 26, C.sub, 400, fit: 380) }
        s.pause(233, y, on); s.hit(233, y, 58) { [self] in press() }
        for (x, d) in [(118.0, skips.0), (348.0, skips.1)] { s.text(x, y + 10, d < 0 ? "−\(Int(-d))" : "+\(Int(d))", 30, C.white, 500); s.hit(x, y, 48) { [egg] in egg.sound.seek(d) } }
        if time { s.text(233, max(362, y + 88), demoAt?.1 ?? (p.streamError ? "Verbindung weg" : p.waiting && !p.source.isEmpty ? "lädt …" : p.position > 0 ? span(p.position) : ""), 28, p.streamError ? C.red : C.sub, 400) }
    }
    override func press() { egg.sound.toggle() }
    override func more(_ i: Int?) -> More { More(title: title, acts: [Act("⏮️", "Von vorn") { [egg] in egg.sound.seek(-1e6) }, Act("⏭️", "5 min weiter") { [egg] in egg.sound.seek(300) }] + Act.sleep(egg), common: false) }
}
extension Act {
    /// Falling asleep to a sound: it ends by itself.
    @MainActor static func sleep(_ egg: Egg) -> [Act] { (egg.quietAt == nil ? [15, 30, 60].map { m in Act("😴", "Aus in \(m) min") { egg.quietAt = Date().addingTimeInterval(Double(m) * 60); egg.note("Aus um \(clockText(egg.quietAt!))") } } : [Act("☕", "Nicht ausschalten") { egg.quietAt = nil }]) }
}

final class Podcast: Playing {
    struct Show: Codable, Equatable { let name: String, feed: String }
    static let start = [Show(name: "Echo der Zeit", feed: "itunes:81345425")]
    var shows: [Show] = Store.get("shows", Podcast.start), n = 0, eps: [(String, String)] = [], e = 0
    override func open() { if demoAt == nil, !Egg.testing { load() } }
    private func load() {
        let show = shows[n]; title = show.name; sub = "lädt …"
        run { [self] in
            var feed = show.feed; if feed.hasPrefix("itunes:") { let j = try await egg.net.json("https://itunes.apple.com/lookup?id=\(feed.dropFirst(7))", asText: 400); guard let f = (j["results"] as? [[String: Any]])?.first?["feedUrl"] as? String else { throw EggError.empty }; feed = f }
            eps = Feed(try await egg.net.get(feed.replacingOccurrences(of: "http://", with: "https://"), asText: 6000)).items.compactMap { i in i.audio.map { (i.title, $0) } }; guard !eps.isEmpty else { throw EggError.empty }; e = 0; sub = eps[0].0; if !egg.sound.playing { play() } }
    }
    private func play() { guard e < eps.count else { return }; sub = eps[e].0; let key = "pos-\(eps[e].1)"; egg.sound.stream(eps[e].1, from: Store.get(key, 0.0), title: title) }
    override func draw(_ s: Canvas) { face(s); s.tabs() }
    override func tick() { if e < eps.count, egg.sound.source == eps[e].1, egg.sound.playing, Int(egg.sound.position) % 10 == 5 { Store.set("pos-\(eps[e].1)", egg.sound.position) } }
    override func next() { if !eps.isEmpty { e = (e + 1) % min(20, eps.count); play() } }
    override func swipe(_ dx: Int, _ dy: Int) { n = (n + (dx + dy < 0 ? 1 : shows.count - 1)) % shows.count; egg.sound.stopStream(); load() }
    /// Says a name: searched, added and played.
    override func heard(_ t: String) {
        let q = t.replacingOccurrences(of: "(?i)podcast|spiele|suche", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces); run { [self] in
            let j = try await egg.net.json("https://itunes.apple.com/search?media=podcast&country=ch&limit=1&term=\(q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 500)
            guard let r = (j["results"] as? [[String: Any]])?.first, let f = r["feedUrl"] as? String, let name = r["collectionName"] as? String else { throw EggError.empty }
            if egg.guardian.on, r["collectionExplicitness"] as? String == "explicit" { throw EggError.blocked }
            let s = Show(name: name, feed: f); shows.removeAll { $0.feed == f }; shows.insert(s, at: 0); shows = Array(shows.prefix(12)); Store.set("shows", shows); n = 0; egg.sound.stopStream(); load() }
    }
}

struct Aloud: Codable, Equatable { var title: String, parts: [String] }
final class AudioBook: Playing {
    // LibriVox recordings, public domain
    static let start = [Aloud(title: "Die Verwandlung", parts: (1...3).map { "https://archive.org/download/verwandlung_mw_0811_librivox/verwandlung_0\($0)_kafka_64kb.mp3" })]
    var all: [Aloud] = Store.get("aloud", AudioBook.start), n = 0, k = 0
    private var part: String { all[n].parts[min(k, all[n].parts.count - 1)] }
    override func open() { if demoAt == nil { pick(0) } }
    private func pick(_ i: Int) { n = i; k = min(Store.get("abPart-\(all[n].title)", 0), all[n].parts.count - 1); label(); if egg.sound.source != part { play() } }
    private func label() { title = all[n].title; sub = "Teil \(k + 1) von \(all[n].parts.count)" }
    private func play() { label(); Store.set("abPart-\(title)", k); egg.sound.stream(part, from: Store.get("ab-\(part)", 0.0), title: title) }
    override func tick() { if demoAt == nil, egg.sound.source == part, egg.sound.playing, Int(egg.sound.position) % 10 == 5 { Store.set("ab-\(part)", egg.sound.position) } }
    override func draw(_ s: Canvas) { face(s, emoji: "📖", y: 290); s.tabs() }
    override func next() { if demoAt == nil { k = (k + 1) % all[n].parts.count; play() } }
    override func swipe(_ dx: Int, _ dy: Int) { if all.count > 1 { pick((n + (dx + dy < 0 ? 1 : all.count - 1)) % all.count) } }
    /// A title or an author: searched among the German recordings of LibriVox.
    override func heard(_ t: String) {
        let q = t.replacingOccurrences(of: "(?i)hörbuch|spiele|suche|^such ", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces); egg.note("sucht …")
        run { [self] in
            let w = Words.list(q).filter { $0.count > 2 && !["die", "der", "das", "von"].contains($0) }.joined(separator: " AND "); guard !w.isEmpty else { throw EggError.empty }
            let ask = "collection:librivoxaudio AND language:(German OR ger OR deu) AND (title:(\(w)) OR creator:(\(w)))".addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            let j = try await egg.net.json("https://archive.org/advancedsearch.php?q=\(ask)&fl%5B%5D=identifier&fl%5B%5D=title&sort%5B%5D=downloads+desc&rows=1&output=json", asText: 400)
            guard let d = ((j["response"] as? [String: Any])?["docs"] as? [[String: Any]])?.first, let id = d["identifier"] as? String, let title = d["title"] as? String else { throw EggError.empty }
            let f = try await egg.net.json("https://archive.org/metadata/\(id)/files", asText: 3000), p = (f["result"] as? [[String: Any]] ?? []).filter { ($0["format"] as? String)?.contains("64Kbps MP3") == true }.compactMap { $0["name"] as? String }.sorted().compactMap { n in n.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed).map { "https://archive.org/download/\(id)/\($0)" } }
            guard !p.isEmpty else { throw EggError.empty }; let hit = (title, id)
            all.removeAll { $0.title == hit.0 }; all.insert(Aloud(title: hit.0, parts: p), at: 0); all = Array(all.prefix(12)); Store.set("aloud", all); pick(0) }
    }
}

struct Station: Codable, Equatable { var name: String, sub: String, url: String, kbps: Int }
final class Radio: App {
    override var rush: Bool { true }
    private static let srg = [("Radio 1", "SRF", "drs1"), ("Radio 2", "SRF Kultur", "drs2"), ("Radio 3", "SRF", "drs3"), ("Radio 4", "SRF News", "drs4news"), ("Virus", "SRF", "drsvirus"), ("Swiss Pop", "RSP", "rsp"), ("Swiss Classic", "RSC", "rsc_de"), ("Swiss Jazz", "RSJ", "rsj")].map { Station(name: $0.0, sub: $0.1, url: "https://stream.srg-ssr.ch/m/\($0.2)/mp3_128", kbps: 128) }
    /// Stations found by voice, kept in front of the fixed ones.
    static var found: [Station] = Store.get("stations", []) { didSet { Store.set("stations", found) } }
    static var all: [Station] { srg + found }
    var i: Int = Store.get("radio", 1), pos: CGFloat = 0, demo = false
    override var fps: Double { 6 }
    override func open() { i = min(i, Self.all.count - 1); pos = angle(i); if !demo { play() } }
    private func angle(_ k: Int) -> CGFloat { -91 + CGFloat(k) * 182 / CGFloat(max(7, Self.all.count - 1)) }
    private func play() { Store.set("radio", i); egg.sound.stream(Self.all[i].url, title: Self.all[i].name) }
    override func draw(_ s: Canvas) {
        for k in 0..<41 { let a = -100 + CGFloat(k) * 5; s.line([at(222, a), at(k % 5 == 0 ? 196 : 208, a)], k % 5 == 0 ? C.white : C.sub, 3) }
        s.line([at(228, pos), at(172, pos)], C.acc, 9); let r = Self.all[i]; s.text(233, 206, r.name, 60, fit: 330); s.text(233, 250, demo ? "Musik am Abend" : egg.sound.streamError ? "Kein Empfang" : egg.sound.waiting ? "lädt …" : r.sub, 28, egg.sound.streamError && !demo ? C.red : C.sub, 400)
        s.pause(233, 304, demo || egg.sound.playing, r: 34); s.hit(233, 304, 44) { [self] in press() }
        s.text(233, 374, "\(egg.net.mode == .wifi ? "WLAN" : "4G"): \(r.kbps * 9 / 20) MB pro Stunde", 24, egg.net.mode == .wifi ? C.sub : C.acc, 500); s.tabs()
    }
    override func drag(_ d: Drag) -> Bool {
        let p: CGPoint, end: Bool; switch d { case .began(let q): guard hypot(q.x - 233, q.y - 233) > 160, q.y < 290 else { return false }; p = q; end = false; case .moved(let q): p = q; end = false; case .ended(let q): p = q; end = true }
        pos = max(-100, min(100, atan2(p.x - 233, 233 - p.y) * 180 / .pi)); let k = (0..<Self.all.count).min { abs(angle($0) - pos) < abs(angle($1) - pos) }!; if k != i { i = k; egg.motor.buzz([0.03]) }; if end { pos = angle(i); play() }; return true
    }
    override func next() { i = (i + 1) % Self.all.count; pos = angle(i); play() }
    override func more(_ k: Int?) -> More { let r = Self.all[i], own = Self.found.contains(r); return More(title: r.name, acts: Act.sleep(egg) + (own ? [Act("🗑️", "Entfernen") { [self] in Self.found.removeAll { $0 == r }; i = 0; pos = angle(0); play() }] : []), common: false) }
    override func press() { if egg.sound.source.isEmpty || egg.sound.streamError { play() } else { egg.sound.toggle() } }
    /// One of the stations, or any other: searched in the free directory radio-browser.info.
    override func heard(_ t: String) {
        let l = t.lowercased(), known = Self.all.firstIndex { let n = $0.name.lowercased(); return l.contains(n) || l.contains(n.replacingOccurrences(of: "radio ", with: "srf ")) || l.contains(n.replacingOccurrences(of: "swiss ", with: "")) }
        if let k = known { i = k; pos = angle(k); play(); return }
        let q = l.replacingOccurrences(of: "^(spiele?|suche?|radio|sender) ", with: "", options: .regularExpression).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""; egg.note("sucht …")
        run { [self] in
            var hit: Station?
            for land in ["&countrycode=CH", ""] where hit == nil {
                let d = try await egg.net.get("https://all.api.radio-browser.info/json/stations/search?name=\(q)\(land)&hidebroken=true&order=clickcount&reverse=true&limit=20", asText: 400)
                hit = (try JSONSerialization.jsonObject(with: d) as? [[String: Any]] ?? []).compactMap { r in
                    guard let u = r["url_resolved"] as? String, u.hasPrefix("https://"), (r["hls"] as? Int ?? 0) == 0, ["MP3", "AAC", "AAC+"].contains(r["codec"] as? String ?? ""), let n = r["name"] as? String else { return nil }
                    let kb = r["bitrate"] as? Int ?? 0; return Station(name: String(n.trimmingCharacters(in: .whitespaces).prefix(28)), sub: r["state"] as? String ?? "", url: u, kbps: kb > 0 ? kb : 128) }.first
            }
            guard let hit else { throw EggError.empty }; Self.found = Array((Self.found.filter { $0.url != hit.url } + [hit]).suffix(6)); i = Self.all.count - 1; pos = angle(i); play() }
    }
}

/// Controls the phone's Music app, as the egg would over Bluetooth. No voice control, because of Spotify's rules.
final class Remote: App {
    override var rush: Bool { true }
    var demo = false; private var allowed = false; private var pl: MPMusicPlayerController { .systemMusicPlayer }
    override var fps: Double { 2 }
    override func open() { if demo || Egg.testing { return }; Task { allowed = await MPMediaLibrary.requestAuthorization() == .authorized; egg.dirty = true } }
    override func draw(_ s: Canvas) {
        let it = demo || !allowed ? nil : pl.nowPlayingItem, on = demo || allowed && pl.playbackState == .playing, t = allowed && !demo ? pl.currentPlaybackTime : 0
        s.ring(demo ? 0.52 : it.map { t.isFinite && $0.playbackDuration > 0 ? t / $0.playbackDuration : 0 } ?? 0, C.white, inset: 10, width: 8)
        if let a = it?.artwork?.image(at: CGSize(width: 120, height: 120)) { s.image(a, CGRect(x: 173, y: 62, width: 120, height: 120)) } else { s.rect(173, 62, 293, 182, rgb(196, 92, 60), 12); s.dot(233, 122, 30, rgb(240, 196, 110)) }
        s.text(233, 226, demo ? "Titel des Songs" : it?.title ?? (allowed ? "Nichts läuft" : "Musik nicht erlaubt"), 34, C.white, 600, fit: 390); s.text(233, 260, demo ? "Küche" : it?.artist ?? "Musik-App des iPhones", 26, C.sub, 400, fit: 350)
        s.pause(233, 321, on, r: 39); s.hit(233, 321, 50) { [self] in press() }
        for (x, k) in [(130.0, -1.0), (336.0, 1.0)] { s.poly([CGPoint(x: x - 14 * k, y: 304), CGPoint(x: x - 14 * k, y: 338), CGPoint(x: x + 12 * k, y: 321)], C.white); s.rect(x + 13 * k - 2, 304, x + 13 * k + 2, 338, C.white); s.hit(x, 321, 48) { [self] in guard allowed else { return }; k > 0 ? pl.skipToNextItem() : pl.skipToPreviousItem() } }
        s.tabs()
    }
    override func press() { guard allowed else { return }; pl.playbackState == .playing ? pl.pause() : pl.play() }
    override func next() { egg.open(Volume(egg)) }
    override func heard(_ t: String) { egg.note("Musik geht nur mit den Tasten") }
    override func more(_ i: Int?) -> More { More(title: "Musik", acts: [Act("🔊", "Lautstärke") { [egg] in egg.open(Volume(egg)) }, Act("⏮️", "Von vorn") { [self] in if allowed { pl.skipToBeginning() } }], common: false) }
}

final class Volume: App {
    var demo = false
    private var v: Float { demo ? 0.35 : egg.sound.volume }
    override var gist: String? { "Lautstärke \(Int((v * 100).rounded()))." }
    override func draw(_ s: Canvas) {
        s.arc(211, 225, 495, C.dark, 26); s.arc(211, 225, 225 + 270 * CGFloat(v), C.acc, 26); s.text(233, 142, demo ? "Wohnzimmer" : "Ei", 30, C.sub, 400); s.text(233, 270, "\(Int((v * 100).rounded()))", 130); s.text(233, 322, "Lautstärke", 28, C.sub, 400)
        for (x, t, d) in [(110.0, "−", -0.05), (356.0, "+", 0.05)] { s.text(x, 268, t, 64, C.white, 400); s.hit(x, 250, 50) { [self] in egg.sound.volume += Float(d); egg.sound.blip(900) } }
    }
    override func more(_ i: Int?) -> More { More(title: "Lautstärke", acts: [Act("🔇", egg.silent ? "Ton an" : "Stumm") { [egg] in egg.silent.toggle() }] + [25, 50, 75, 100].map { v in Act("🔊", "\(v)") { [egg] in egg.sound.volume = Float(v) / 100; egg.sound.blip(900) } }, common: false) }
    override func drag(_ d: Drag) -> Bool {
        let p: CGPoint; switch d { case .began(let q): guard hypot(q.x - 233, q.y - 233) > 165 else { return false }; p = q; case .moved(let q): p = q; case .ended(let q): p = q; egg.sound.blip(900) }
        var a = atan2(p.x - 233, 233 - p.y) * 180 / .pi + 135; if a < -45 { a += 360 }; egg.sound.volume = Float(max(0, min(270, a)) / 270); return true
    }
    override func heard(_ t: String) { let l = t.lowercased(); if let n = Words.list(l).compactMap({ Words.number($0) }).first { egg.sound.volume = Float(n / 100) } else if l.contains("lauter") { egg.sound.volume += 0.15 } else if l.contains("leiser") { egg.sound.volume -= 0.15 } else { egg.command(t) } }
}

final class Noise: App {
    override var rush: Bool { true }
    var kind = -1, until: Date?, mins: Int = Store.get("noiseMin", 30), demo = false
    override var fps: Double { 1 }
    override func open() { if !demo { kind = egg.sound.bedKind } }
    private func start(_ k: Int) { if kind == k { egg.sound.stopBed(); kind = -1; until = nil } else { kind = k; until = Date().addingTimeInterval(Double(mins) * 60); egg.sound.startBed(k); arm() } }
    /// Ends by itself, also when another program is open.
    private func arm() { let k = kind, e = egg; Task { try? await Task.sleep(for: .seconds(mins * 60)); if e.sound.bedKind == k { e.sound.stopBed() } } }
    override func draw(_ s: Canvas) {
        if !demo, egg.sound.bedKind != kind { kind = egg.sound.bedKind; until = nil }
        for (i, x) in [("🌧️", "Regen"), ("🌊", "Meer"), ("🔥", "Feuer"), ("🌲", "Wald")].enumerated() { let a = CGFloat(i) * 90 - 45; s.sector(88, 231, a, a + 90, i == kind ? rgb(52, 78, 132) : C.dark) { [self] in start(i) }; let p = at(160, CGFloat(i) * 90); s.emo(p.x, p.y - 12, x.0, 56); s.text(p.x, p.y + 44, x.1, 26, C.white, 500) }
        s.dot(233, 233, 82, C.black); s.text(233, 236, "\(demo ? 28 : until.map { max(0, Int($0.timeIntervalSinceNow / 60) + 1) } ?? mins) min", 38); s.text(233, 268, "dann still", 22, C.sub, 400); s.hit(233, 233, 80) { [self] in if kind < 0 { mins = [15: 30, 30: 60, 60: 90][mins] ?? 15; Store.set("noiseMin", mins) } }
    }
    override func press() { start(kind < 0 ? 0 : kind) }
    override func more(_ i: Int?) -> More { More(title: "Dauer", acts: [15, 30, 60, 90].map { m in Act("⏳", "\(m) min") { [self] in mins = m; Store.set("noiseMin", m); if kind >= 0, !demo { let k = kind; egg.sound.stopBed(); kind = -1; start(k) } } }, common: false) }
    override func next() { start((kind + 1) % 4) }
}

final class Metronome: App, Lit {
    override var rush: Bool { true }
    var bpm: Int = Store.get("bpm", 96), on = false
    override var fps: Double { on ? 30 : 6 }
    override var awake: Bool { on }
    private var beat: Double? { on ? egg.sound.beatAt(bpm) : nil }
    var lamp: UIColor? { if let b = beat, b.truncatingRemainder(dividingBy: 1) < 0.2 { return b < 1 ? C.acc : C.white }; return nil }
    override func draw(_ s: Canvas) {
        let k = beat.map { Int($0) } ?? 0; for i in 0..<4 { s.sector(196, 226, CGFloat(i) * 90 - 40, CGFloat(i) * 90 + 40, i == k ? C.acc : C.dark, gap: 0) }
        s.text(233, 262, "\(bpm)", 130); s.text(233, 306, "Schläge pro Minute", 24, C.sub, 400); s.text(233, 362, on ? "Knopf: Stopp" : "Knopf: Start", 26, C.acc, 500)
        for (x, t, d) in [(80.0, "−", -2), (386.0, "+", 2)] { s.text(x, 250, t, 60, C.white, 400); s.hit(x, 233, 52) { [self] in set(bpm + d) } }
    }
    private func set(_ v: Int) { bpm = max(30, min(240, v)); Store.set("bpm", bpm); if on { egg.sound.beat(bpm) } }
    override func more(_ i: Int?) -> More { More(title: "Tempo", acts: [("Largo", 50), ("Andante", 80), ("Moderato", 110), ("Allegro", 130), ("Presto", 180)].map { n, v in Act("🥁", "\(n) \(v)") { [self] in set(v) } }, common: false) }
    override func press() { on.toggle(); on ? egg.sound.beat(bpm) : egg.sound.stopTone() }
    override func swipe(_ dx: Int, _ dy: Int) { set(bpm + (dx - dy) * 10) }
    override func heard(_ t: String) { if let n = Words.list(t).compactMap({ Words.number($0) }).first { set(Int(n)); if !on { press() } } else { egg.command(t) } }
    override func close() { on = false; egg.sound.stopTone() }
}

final class Tuner: App {
    static let names = ["C", "C♯", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "H"]
    var hz = 0.0, demo = false
    override var ownMic: Bool { true }
    override var fps: Double { egg.listening ? 15 : 4 }
    /// Nearest note and the distance in cents, concert pitch 440 Hz.
    static func note(_ hz: Double) -> (String, Double) { let m = 69 + 12 * log2(hz / 440), n = m.rounded(); return (names[((Int(n) % 12) + 12) % 12], (m - n) * 100) }
    override func tick() { if egg.listening, egg.sound.pitch > 0 { hz = hz == 0 || abs(hz - egg.sound.pitch) > hz * 0.06 ? egg.sound.pitch : hz * 0.7 + egg.sound.pitch * 0.3 } }
    override func draw(_ s: Canvas) {
        let (n, c) = hz > 0 ? Self.note(hz) : ("–", 0), near = abs(c) < 5
        for i in -10...10 { s.line([at(226, CGFloat(i) * 9), at(i % 5 == 0 ? 190 : 206, CGFloat(i) * 9)], abs(i) < 2 ? C.green : C.sub, 5) }
        if hz > 0 { let a = CGFloat(max(-50, min(50, c))) * 1.8; s.line([at(182, a), at(118, a)], near ? C.green : C.acc, 9) }
        s.text(233, 282, n, 140); s.text(233, 326, hz == 0 ? "Halten und spielen" : near ? "stimmt" : c < 0 ? "etwas zu tief" : "etwas zu hoch", 30, near && hz > 0 ? C.green : C.acc, 500); if hz > 0 { s.text(233, 362, String(format: "%0.1f Hz", hz).replacingOccurrences(of: ".", with: ","), 24, C.sub, 400) }
        s.tabs(next: false, menu: false, back: .none, live: egg.listening || demo)
    }
    override func press() { hz = 0 }
    override func more(_ i: Int?) -> More { More(title: "Saiten", acts: [("E", 82.41), ("A", 110), ("D", 146.83), ("G", 196), ("H", 246.94), ("e", 329.63)].map { n, f in Act("🎸", n) { [egg] in egg.sound.note(f) } }, common: false) }
}

final class Memo: App {
    override var rush: Bool { true }
    struct Rec: Codable, Identifiable { var id = UUID(); var at = Date(); var secs: Double, text: String; var mute: Bool? }        // mute: no card was in, only the words are kept
    static var dir: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    static func url(_ id: UUID) -> URL { dir.appendingPathComponent("\(id).caf") }
    var list: [Rec] = Store.get("memos", []), i = -1, demo = false, playing = false
    override var ownMic: Bool { true }
    override var fps: Double { egg.listening ? 15 : 4 }
    override func draw(_ s: Canvas) {
        if demo || egg.listening {
            s.text(233, 128, "Memo", 28, C.sub, 400); s.text(233, 200, demo ? "0:07" : span(-egg.sound.began.timeIntervalSinceNow), 64); let l = egg.sound.levels.suffix(29)
            for k in 0..<29 { let v = demo ? (k < 20 ? abs(sin(Double(k) * 1.7) * cos(Double(k) * 0.43)) : 0.05) : k < l.count ? Double(min(1, l[l.startIndex + k] * 9)) : 0, h = 8 + 62 * v, x = 233 + CGFloat(k - 14) * 11; s.rect(x - 3, 270 - h / 2, x + 3, 270 + h / 2, k < (demo ? 20 : l.count) ? C.red : C.dark) }
            s.tabs(next: false, menu: false, back: .cancel, live: true); return
        }
        guard i >= 0, i < list.count else { s.emo(233, 130, "🎤", 66); s.para(list.isEmpty ? "Halten und sprechen. Loslassen beendet die Aufnahme." : "Halten für ein neues Memo.", 32, C.white, y: 214); if !list.isEmpty { s.text(233, 346, "\(list.count) gespeichert", 26, C.sub, 400) }; s.tabs(next: !list.isEmpty); return }
        let r = list[i]; s.text(233, 92, "\(dayText(r.at)), \(clockText(r.at))", 25, C.acc, 500); s.para(r.text.isEmpty ? "Ohne Text" : r.text, 30, r.text.isEmpty ? C.sub : C.white, y: 140, until: 270); s.pause(180, 338, playing, r: 34); s.hit(180, 338, 44) { [self] in press() }
        s.pill(300, 338, 130, 50, "Löschen", C.dark, 24) { [self] in guard egg.card.inside || r.mute == true else { egg.note(CardError.out.localizedDescription); return }; try? FileManager.default.removeItem(at: Self.url(r.id)); list.remove(at: i); Store.set("memos", list); i = min(i, list.count - 1) }; s.tabs()
    }
    override func micUp() {
        let secs = -egg.sound.began.timeIntervalSinceNow; let id = UUID(); guard egg.sound.taken else { egg.note(egg.sound.problem ?? "Zu kurz"); return }
        // the egg writes while it records (32 KB/s), so nothing is left to wait for at the end
        let kept = egg.card.inside && (try? FileManager.default.copyItem(at: egg.sound.clip, to: Self.url(id))) != nil; if !kept { egg.note("Ohne Karte nur als Text") }
        list.insert(Rec(id: id, secs: secs, text: "", mute: kept ? nil : true), at: 0); i = 0; Store.set("memos", list)
        run { [self] in let t = try await egg.sound.understood(); if let k = list.firstIndex(where: { $0.id == id }) { list[k].text = t; Store.set("memos", list) } }
    }
    override func press() { if i < 0 { i = list.isEmpty ? -1 : 0; return }; if playing { egg.sound.stopTone(); playing = false } else if i < list.count { guard list[i].mute != true else { egg.note("Nur der Text ist da"); return }; guard egg.card.inside else { egg.note(CardError.out.localizedDescription); return }; playing = true; egg.sound.play(file: Self.url(list[i].id)) { [weak self] in self?.playing = false; self?.egg.dirty = true } } }
    override func more(_ k: Int?) -> More { guard i >= 0, i < list.count else { return More(title: "Memo", acts: (list.isEmpty ? [] : [Act("▶️", "Letztes Memo") { [self] in i = 0; if !playing { press() } }]) + [Act("✏️", "Skizze") { [egg] in egg.open("sketch") }, Act("✅", "Aufgaben") { [egg] in egg.open("tasks") }], common: false) }; let r = list[i]; return More(title: dayText(r.at), acts: [Act("▶️", "Abspielen") { [self] in if !playing { press() } }], text: r.text, common: !r.text.isEmpty) }
    override func next() { playing = false; egg.sound.stopTone(); if !list.isEmpty { i = (i + 1) % list.count } }
}

/// Reads RSS: title, text, link and sound of every item.
final class Feed: NSObject, XMLParserDelegate {
    struct Item { var title = "", text = "", link = "", audio: String? }
    var items: [Item] = []; private var cur: Item?, buf = ""
    init(_ d: Data) { super.init(); let p = XMLParser(data: d); p.delegate = self; p.parse() }
    func parser(_ p: XMLParser, didStartElement e: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { buf = ""; if e == "item" { cur = Item() }; if e == "enclosure", a["type"]?.hasPrefix("audio") ?? true { cur?.audio = a["url"] } }
    func parser(_ p: XMLParser, foundCharacters s: String) { buf += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { buf += String(data: d, encoding: .utf8) ?? "" }
    func parser(_ p: XMLParser, didEndElement e: String, namespaceURI: String?, qualifiedName: String?) { let t = Feed.plain(buf); switch e { case "title": cur?.title = t; case "description": cur?.text = t; case "link": cur?.link = t; case "item": if let c = cur { items.append(c) }; cur = nil; default: break } }
    static func plain(_ s: String) -> String { var t = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression); for (a, b) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">")] { t = t.replacingOccurrences(of: a, with: b) }; return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines) }
}

import UIKit

// ---------------------------------------------------------------- Tenor.news, live
struct Topic: Codable { var emoji: String, name: String, text: String, from: String; var links: [String]?, sources: [String]? }
struct Edition: Codable { var list: [Topic], lang: String, stamp: String, at: Date }
@MainActor final class TenorFeed {
    static let editions: [(name: String, path: String, words: [String])] = [("Zürich", "api/news.json", ["zürich", "allgemein"]), ("Politik Schweiz", "politics/ch/api/news.json", ["politik"]), ("Technologie", "technology/api/news.json", ["technologie", "technik"]), ("FC Basel", "fcbasel/api/news.json", ["basel", "fcb"]), ("New York", "api/en/ny/news.json", ["york", "englisch"]), ("Paris", "api/fr/paris/news.json", ["paris", "französisch"])]
    static var which: Int = Store.get("tenorEdition", 0) { didSet { Store.set("tenorEdition", which) } }
    private static var kept: [String: Edition] = Vault.get("tenor.json", [:]) { didSet { Vault.set("tenor.json", kept) } }
    private static var path: String { editions[min(which, editions.count - 1)].path }
    static var now: Edition? { kept[path] }
    static var name: String { editions[min(which, editions.count - 1)].name }
    /// Only the study's pictures set the list by hand.
    static var drawn: [Topic] = []
    static var list: [Topic] { get { drawn.isEmpty ? now?.list ?? [] : drawn } set { drawn = newValue } }
    static var lang: String { drawn.isEmpty ? now?.lang ?? "de" : "de" }
    /// One line of the feed: emojis, topic, text and at the end the names of the sources.
    static func parse(_ s: String, _ src: [(String, String)] = []) -> Topic? {
        guard let c = s.range(of: " ?: ", options: .regularExpression), s.distance(from: s.startIndex, to: c.lowerBound) < 70 else { return nil }
        let head = s[..<c.lowerBound].split(separator: " "), signs = head.prefix { w in !w.contains { $0.isLetter || $0.isNumber } }, name = head.dropFirst(signs.count).joined(separator: " "); guard !name.isEmpty, let e = signs.first?.first else { return nil }
        var text = String(s[c.upperBound...]).trimmingCharacters(in: .whitespaces), from = ""
        if src.isEmpty { if let cut = text.range(of: "  ") { from = String(text[cut.upperBound...]).trimmingCharacters(in: .whitespaces); text = String(text[..<cut.lowerBound]) } }
        else {
            for x in src.reversed() { let t = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,;)")); if t.lowercased().hasSuffix(" " + x.0.lowercased()) || (x.0.hasSuffix(")") && (t + ")").lowercased().hasSuffix(" " + x.0.lowercased())) { text = String(t.dropLast(x.0.count - (t.hasSuffix(x.0) ? 0 : x.0.hasSuffix(")") ? 1 : 0))) } else { break } }
            text = text.replacingOccurrences(of: "\\s*\\(?(Quellen?|Sources?)\\s*:?\\s*$", with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            var seen = Set<String>(); from = src.map(\.0).filter { seen.insert($0.lowercased()).inserted }.joined(separator: ", ")
        }
        guard !text.isEmpty else { return nil }; return Topic(emoji: String(e), name: name, text: text, from: from, links: src.map(\.1), sources: src.map(\.0))
    }
    static func edition(_ j: [String: Any]) -> Edition {
        let t = j["tenor.news"] as? [String] ?? [], l = j["links"] as? [[[String: Any]]] ?? [], m = j["metadata"] as? [String: Any]
        return Edition(list: t.enumerated().compactMap { i, s in parse(s, i < l.count ? l[i].compactMap { x in (x["source"] as? String).flatMap { a in (x["url"] as? String).map { (a, $0) } } } : []) }, lang: String((m?["language"] as? String ?? "de").prefix(2)), stamp: m?["datetime"] as? String ?? "", at: Date())
    }
    static func load(_ egg: Egg) async throws {
        let p = path; if let n = now, n.at.timeIntervalSinceNow > -900, !n.list.isEmpty { return }
        do { let e = edition(try await egg.net.json("https://tenor.news/\(p)")); guard !e.list.isEmpty else { throw EggError.empty }; kept[p] = e } catch { if kept[p] == nil || error is CancellationError { throw error } }       // the last issue is still worth reading without a network
    }
    /// Next to every feed: the spoken issue as MP3, made on the first request.
    static var audio: String { "https://tenor.news/" + path.replacingOccurrences(of: "news.json", with: "audio.php") }
    /// Whether there is a recording, and from when ("Stand 17:46"); nil: none, or too slow.
    static func tape() async -> String? {
        guard let u = URL(string: audio) else { return nil }; var r = URLRequest(url: u, timeoutInterval: 15); r.setValue("bytes=0-1", forHTTPHeaderField: "Range"); r.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, a) = try? await URLSession.shared.data(for: r), let h = a as? HTTPURLResponse, [200, 206].contains(h.statusCode) else { return nil }; return tape(h.value(forHTTPHeaderField: "Content-Type") ?? "", h.value(forHTTPHeaderField: "Content-Disposition") ?? "")
    }
    static func tape(_ type: String, _ name: String) -> String? { guard type.hasPrefix("audio/") else { return nil }; guard let m = name.firstMatch(of: /audio-(\d{4})(\d{2})(\d{2})(\d{2})(\d{2})/) else { return "" }; return "Stand \(Int(m.3) ?? 0).\(Int(m.2) ?? 0). \(m.4):\(m.5)" }
    /// "27.12. 17:46", as the feed says it.
    static var stamp: String { guard drawn.isEmpty, let s = now?.stamp, s.count == 12 else { return "" }; let c = Array(s); return "\(Int(String(c[6...7])) ?? 0).\(Int(String(c[4...5])) ?? 0). \(String(c[8...9])):\(String(c[10...11]))" }
    private static let hard = ["krieg", "tote", "tot ", "getötet", "angriff", "anschlag", "mord", "starben", "waffen", "gewalt", " war", "killed", "dead", "attack", "murder", "weapon", "violence", "strike", "guerre", "tué", "mort", "attaque", "meurtre", "arme"]
    static func shown(_ g: Guardian) -> [Topic] { !g.on || !g.news ? list : list.filter { t in t.emoji != "⚔️" && !hard.contains { (" " + t.text.lowercased() + " ").contains($0) } } }
    /// Emojis become blanks of the same length: the voice skips them and the places of the words stay right.
    static func spoken(_ s: String) -> String { String(s.flatMap { c -> [Character] in let u = c.unicodeScalars.first!; return u.properties.isEmojiPresentation || c.unicodeScalars.count > 1 && u.properties.isEmoji && !c.isNumber ? Array(repeating: " ", count: String(c).utf16.count) : [c] }) }
}
final class TenorWheel: App {
    override var shares: Bool { true }
    var sel = 0, page = 0, busy = false
    override var fps: Double { busy ? 8 : 4 }
    override func open() { if !Egg.testing { TenorFeed.drawn = []; load() } }
    private func load() { busy = true; run { [self] in defer { busy = false }; try await TenorFeed.load(egg) } }
    private var l: [Topic] { TenorFeed.shown(egg.guardian) }
    private var pages: Int { max(1, (l.count + 8) / 9) }
    override func draw(_ s: Canvas) {
        page = min(page, pages - 1); let p = Array(l.dropFirst(page * 9).prefix(9)); guard !p.isEmpty else { s.text(233, 200, TenorFeed.name, 36, fit: 380); s.text(233, 250, busy || Egg.testing ? "Nachrichten laden …" : "Nichts da", 28, C.sub, 400); s.tabs(); return }; let w = 360 / CGFloat(p.count)
        for (i, t) in p.enumerated() { let a = CGFloat(i) * w; s.sector(140, 231, a - w / 2, a + w / 2, i == sel ? C.acc : C.dark, id: page * 9 + i) { [self] in if sel == i { egg.open(TenorStory(egg, page * 9 + i)) } else { sel = i; egg.motor.buzz([0.03]) } }; let q = at(186, a); s.emo(q.x, q.y, t.emoji, 54) }
        if !TenorFeed.stamp.isEmpty { s.text(233, 148, TenorFeed.name, 22, C.acc, 600, fit: 150) }
        s.para(p[min(sel, p.count - 1)].name, 38, C.white, 600, y: 216, margin: 110, lh: 42, until: 260); s.text(233, 296, TenorFeed.stamp.isEmpty ? "\(l.count) Themen" : TenorFeed.stamp, 24, C.sub, 400); s.hit(233, 220, 78) { [self] in egg.open(TenorStory(egg, page * 9 + sel)) }
        if !Egg.testing { s.emo(233, 336, "🔊", 38); s.hit(233, 338, 34) { [self] in press() } }
    }
    override func next() { if page + 1 < pages { page += 1; sel = 0 } else { turn(1) } }
    override func more(_ k: Int?) -> More {
        let turned = Act("🌍", "Andere Ausgabe") { [self] in turn(1) }; guard let k, k < l.count else { return More(title: TenorFeed.name, acts: [Act("🔊", "Alles vorlesen") { [self] in sel = 0; page = 0; press() }, turned], text: l.map { "\($0.name): \($0.text)" }.joined(separator: "\n"), common: false) }; let t = l[k]
        return More(title: t.name, acts: [Act("📖", "Lesen") { [egg] in egg.open(TenorStory(egg, k)) }, Act("🔗", "Quelle") { [egg] in let a = TenorStory(egg, k); egg.open(a); a.source() }], text: t.text) }
    /// Another edition of Tenor.news.
    func turn(_ d: Int) { let n = TenorFeed.editions.count; TenorFeed.which = (TenorFeed.which + d + n) % n; page = 0; sel = 0; egg.note(TenorFeed.name); if !Egg.testing { load() } }
    override func swipe(_ dx: Int, _ dy: Int) { turn(dx + dy < 0 ? 1 : -1) }
    /// Front button: reads everything aloud, from the chosen topic on.
    override func press() { if !l.isEmpty { let a = TenorListen(egg); a.i = page * 9 + sel; egg.open(a) } }
    override func heard(_ t: String) { let q = t.lowercased()
        if let i = l.firstIndex(where: { n in n.name.lowercased().split(whereSeparator: { !$0.isLetter }).contains { $0.count > 3 && q.contains($0) } }) { let a = TenorStory(egg, i); egg.open(a); if Self.aloud(q) { a.press() } }
        else if let k = TenorFeed.editions.firstIndex(where: { $0.words.contains { q.contains($0) } }) { turn(k - TenorFeed.which); if Self.aloud(q) { listen() } } else if Self.aloud(q) { listen() } else { egg.command(t) } }
    static func aloud(_ q: String) -> Bool { ["vorlesen", "lies", "lesen", "hören", "vor "].contains { q.contains($0) } }
    /// Waits for the news if they are still on the way.
    func listen() { run { [self] in try await TenorFeed.load(egg); guard egg.top === self else { return }; egg.open(TenorListen(egg)) } }
}
final class TenorStory: App {
    override var shares: Bool { true }
    var i: Int, page = 0; private var pages = 1, lit = -1; init(_ e: Egg, _ i: Int) { self.i = i; super.init(e) }
    private var l: [Topic] { TenorFeed.shown(egg.guardian) }
    private let per = 6
    private func lines(_ t: Topic) -> [(String, CGFloat)] { Canvas.wrap(t.text, 30, y: 122, lh: 40, column: 330) }
    override var fps: Double { egg.sound.speaking ? 8 : 4 }
    override func draw(_ s: Canvas) {
        guard i < l.count else { return }; let t = l[i]; s.emo(233, 62, t.emoji, 46); let all = lines(t); pages = (all.count + per - 1) / per; page = min(page, max(0, pages - 1))
        for (k, x) in all.dropFirst(page * per).prefix(per).enumerated() { let y = 128 + CGFloat(k) * 40, on = page * per + k == lit; if on { s.rect(48, y - 30, 418, y + 10, C.acc, 12) }; s.text(233, y, x.0, 30, on ? C.ink : C.white, 400) }; if page == pages - 1 { s.text(233, 128 + CGFloat(all.count - page * per) * 40 + 8, t.from, 24, C.acc, 500, fit: 280) }; s.tabs() }
    override func next() { hush(); if page + 1 < pages { page += 1 } else { i = (i + 1) % max(1, l.count); page = 0 } }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { next() } else { hush(); page = 0; i = (i + l.count - 1) % max(1, l.count) } }
    override func hush() { egg.sound.stopTalk(); lit = -1 }
    /// Reads this topic with the spoken line marked, then goes on with the next one.
    override func press() { if egg.sound.speaking { hush() } else { read() } }
    private func read() {
        guard i < l.count else { return }; let t = l[i], all = lines(t); var from: [Int] = [], n = 0; for x in all { from.append(n); n += (x.0 as NSString).length + 1 }; let text = TenorFeed.spoken(all.map(\.0).joined(separator: " "))
        egg.sound.say(text, lang: TenorFeed.lang, range: { [weak self] r in guard let self, let k = from.lastIndex(where: { $0 <= r.location }), k != self.lit else { return }; self.lit = k; self.page = k / self.per; self.egg.dirty = true },
                      then: { [weak self] in guard let self else { return }; self.lit = -1; self.egg.dirty = true; if self.i + 1 < self.l.count { self.i += 1; self.page = 0; self.read() } })
    }
    override func more(_ k: Int?) -> More { guard i < l.count else { return More() }; let t = l[i]; return More(title: t.name, acts: (t.sources ?? []).prefix(2).enumerated().map { k, n in Act("🔗", n) { [self] in source(k) } }, text: t.text) }
    /// The original article, as text.
    func source(_ k: Int = 0) { guard i < l.count, let u = l[i].links, k < u.count else { egg.note("Keine Quelle dabei"); return }; Store.set("webMode", 0); egg.open(WebPage(egg, u[k])) }
    override func heard(_ t: String) { guard i < l.count else { return }; let q = t.lowercased(); if q.contains("quelle") || q.contains("artikel") { source() } else if TenorWheel.aloud(q + " ") { if !egg.sound.speaking { read() } } else { egg.open(Answer(egg, t, about: "Nachricht (\(l[i].from)): \(l[i].text)")) } }
    override func close() { hush() }
}
/// The whole issue to listen to, also with a dark screen: the recording of Tenor.news, or, if there is none, the voice of the egg.
final class TenorListen: App {
    override var shares: Bool { true }
    override var rush: Bool { true }
    enum Way { case look, tape, voice }
    var i = 0, on = true, way = Way.look; private var l: [Topic] { TenorFeed.shown(egg.guardian) }; private var job: Task<Void, Never>?, tapeStamp = ""
    override var fps: Double { way == .look ? 10 : 4 }
    override var awake: Bool { way == .look }
    override func open() { guard on, way != .tape else { return }; if way == .voice { say(); return }; i == 0 && !Egg.testing && egg.openIsReal && !filtered ? find() : voice() }
    /// The recording has all topics, so with the child filter on the egg reads the allowed ones itself.
    private var filtered: Bool { egg.guardian.on && egg.guardian.news }
    /// The server may first have to make the recording; after 15 seconds the egg starts by itself.
    private func find() { way = .look; job = Task { [self] in
        let t = await TenorFeed.tape(); guard !Task.isCancelled, way == .look else { return }; if let t, egg.net.mode != .off { tapeStamp = t; way = .tape; on = true; egg.sound.stream(TenorFeed.audio, title: "Tenor.news") } else { voice() }; egg.dirty = true } }
    private func voice() { job?.cancel(); egg.sound.stopStream(); way = .voice; say() }
    private func say() { guard i < l.count else { on = false; i = 0; egg.sound.stopTalk(); return }; on = true; let t = l[i]; egg.sound.say(TenorFeed.spoken("\(t.name). \(t.text)"), lang: TenorFeed.lang, then: { [weak self] in guard let self, self.on, self.way == .voice else { return }; self.i += 1; self.say(); self.egg.dirty = true }) }
    override func tick() { guard way == .tape else { return }; let p = egg.sound; if p.streamError { voice(); return }; if on, p.length > 1, p.position > p.length - 0.3 { on = false } }
    private func mark(_ s: Canvas, _ x: CGFloat, _ t: String, _ d: Double) { s.dot(x, 252, 34, C.dark); s.text(x, 261, t, 25); s.hit(x, 252, 42) { [egg] in egg.sound.seek(d) } }
    override func draw(_ s: Canvas) {
        let n = max(1, l.count); s.text(233, 136, TenorFeed.stamp.isEmpty ? "Nachrichten" : TenorFeed.name, 32, fit: 280)
        switch way {
        case .look: s.text(233, 174, "sucht die Aufnahme", 25, C.sub, 400); for k in 0..<3 { s.dot(233 + CGFloat(k - 1) * 30, 252, 7 + 4 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(k) * 0.7)), C.acc) }; s.pill(233, 340, 210, 50, "Ei liest selbst", C.dark, 25) { [self] in voice() }; s.tabs(menu: false)
        case .tape: let p = egg.sound.position, e = egg.sound.length, left = max(0, Int(e - p)); s.ring(e > 0 ? CGFloat(p / e) : 0); s.text(233, 174, "Aufnahme von Tenor.news", 23, C.sub, 400, fit: 290); s.pause(233, 252, on); s.hit(233, 252, 52) { [self] in press() }; mark(s, 128, "−15", -15); mark(s, 338, "+15", 15)
            s.text(233, 344, e > 0 ? "noch \(left / 60):\(String(format: "%02d", left % 60))" : "lädt …", 26, C.sub, 400); s.text(233, 376, tapeStamp, 21, C.sub, 400); s.tabs(menu: false)
        case .voice: s.ring(CGFloat(i + 1) / CGFloat(n)); for k in 0..<n { s.dot(at(188, CGFloat(k) * 360 / CGFloat(n)), 8, k <= i ? C.acc : rgb(70, 74, 84)) }
            s.text(233, 174, i < l.count ? "\(i + 1) von \(n): \(l[i].name)" : "", 25, C.sub, 400, fit: 290); s.pause(233, 252, on); s.hit(233, 252, 60) { [self] in press() }; s.text(233, 344, "noch \(max(1, l.dropFirst(i).reduce(0) { $0 + $1.text.count } / 850)) min", 26, C.sub, 400); s.tabs(menu: false)
        }
    }
    override func press() { switch way { case .look: voice(); case .tape: if !on, egg.sound.length > 1, egg.sound.position > egg.sound.length - 0.5 { egg.sound.seek(-1e6) }; on.toggle(); if on != egg.sound.playing { egg.sound.toggle() }; case .voice: if on { on = false; egg.sound.stopTalk() } else { say() } } }
    override func next() { if way == .tape { egg.sound.seek(15) } else { way == .look ? voice() : (); i = (i + 1) % max(1, l.count); say() } }
    override func swipe(_ dx: Int, _ dy: Int) { if way == .tape { egg.sound.seek(Double(-dx - dy) * 15) } else if way == .voice { i = max(0, min(l.count - 1, i - dx - dy)); say() } }
    override func more(_ k: Int?) -> More {
        if way != .voice { return More(title: TenorFeed.name, acts: [Act("⏮️", "Von vorn") { [egg] in egg.sound.seek(-1e6) }, Act("🗂️", "Nach Themen") { [self] in voice() }] + Act.sleep(egg), common: false) }
        guard i < l.count else { return More() }; return More(title: l[i].name, acts: [Act("📖", "Lesen") { [self] in egg.open(TenorStory(egg, i)) }, Act("⏭️", "Nächstes") { [self] in next() }, Act("🎙️", "Aufnahme") { [self] in egg.sound.stopTalk(); if filtered { egg.note("Kinderfilter ist an"); say() } else { find() } }], text: l[i].text) }
    override func heard(_ t: String) { let q = t.lowercased(); if q.contains("stopp") || q.contains("pause") { if on { press() } } else if q.contains("weiter") || q.contains("nächst") { if way == .tape, !on { press() } else { next() } } else if q.contains("themen") || q.contains("einzeln") { voice() } else if way == .voice, i < l.count { on = false; egg.open(Answer(egg, t, about: "Nachricht (\(l[i].from)): \(l[i].text)")) } else { if on { press() }; egg.open(Answer(egg, t, about: "Nachrichten von heute:\n" + l.map { "\($0.name): \($0.text)" }.joined(separator: "\n"))) } }
    override func close() { job?.cancel(); if way == .look { way = .voice }; if way == .tape, !egg.keeps(self) { egg.sound.stopStream() }; if way == .tape { egg.sound.pause() }; egg.sound.stopTalk(); on = false }
}

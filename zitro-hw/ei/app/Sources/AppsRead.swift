import UIKit
import WebKit

/// Long text that runs into the round edge, moved with the finger, with a thin bar for the place.
class Scroller: App {
    var lines: [(String, Int)] = [], y: CGFloat = 0, head = "", lit = -1, px: CGFloat = 35, last: CGFloat = 0, speed: CGFloat = 0, finger = false
    var lh: CGFloat { px * 1.29 }
    override var fps: Double { abs(speed) > 0.5 || finger ? 30 : egg.sound.speaking ? 8 : 4 }
    override var awake: Bool { egg.sound.speaking }
    private var end: CGFloat { max(0, CGFloat(lines.count - 4) * lh) }
    /// Second value: position of the line in the joined text, for reading aloud.
    func set(_ t: String, column: CGFloat = 312) {
        var out: [(String, Int)] = [], pos = 0, cur = "", w: CGFloat = 0; let sp = Canvas.width(" ", px, 400)
        for (n, par) in t.components(separatedBy: "\n").filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }).enumerated() { if n > 0 { out.append(("", pos)) }
            for wd in par.split(separator: " ") { let ww = Canvas.width(String(wd), px, 400); if cur.isEmpty || w + sp + ww <= column { cur += cur.isEmpty ? wd : " " + wd; w += (cur.count == wd.count ? 0 : sp) + ww } else { out.append((cur, pos)); pos += (cur as NSString).length + 1; cur = String(wd); w = ww } }
            if !cur.isEmpty { out.append((cur, pos)); pos += (cur as NSString).length + 1; cur = ""; w = 0 } }
        lines = out
    }
    func text(_ s: Canvas, top: CGFloat = 150) {
        let first = max(0, Int((y - 90) / lh)); for n in first..<min(lines.count, first + 11) { let b = top + CGFloat(n) * lh - y; if b < 20 || b > 490 { continue }
            if n == lit { s.rect(64, b - px, 402, b + px * 0.35, C.acc, 12) }; s.text(233, b, lines[n].0, px, n == lit ? C.ink : lit >= 0 && n < lit ? rgb(130, 126, 116) : rgb(240, 228, 205), 400) }
        if end > 0 { s.arc(223, 70, 128, rgb(58, 62, 70), 6); let p = min(1, y / end); s.arc(223, 70 + 52 * p, 76 + 52 * p, C.acc, 6) }
    }
    override func tick() { if !finger, abs(speed) > 0.5 { y = min(end, max(0, y + speed)); speed *= 0.93 } }
    override func drag(_ d: Drag) -> Bool {
        switch d { case .began(let p): last = p.y; finger = true; speed = 0; from = p; case .moved(let p): speed = last - p.y; y = min(end, max(0, y + speed)); last = p.y; case .ended(let p): finger = false; if hypot(p.x - from.x, p.y - from.y) < 14 { speed = 0; egg.tap(p) }; moved() }; return true
    }
    private var from = CGPoint.zero
    override func drop() { finger = false; speed = 0 }
    /// The text from the first line on the screen.
    var visible: String { let a = max(0, Int((y / lh).rounded())); return lines.dropFirst(a).prefix(9).map { $0.0 }.filter { !$0.isEmpty }.joined(separator: " ") }
    func moved() {}
    func ended() {}
    override func next() { y = min(end, y + 5 * lh); moved() }
    func aloud() {
        if egg.sound.speaking { egg.sound.stopTalk(); lit = -1; return }
        let a = min(lines.count - 1, max(0, Int((y / lh).rounded()))); guard a >= 0 else { return }; let part = lines[a..<min(lines.count, a + 60)].filter { !$0.0.isEmpty }, base = part.first?.1 ?? 0
        egg.sound.say(part.map { $0.0 }.joined(separator: " "), range: { [weak self] r in guard let self else { return }; let at = base + r.location; if let n = self.lines.lastIndex(where: { $0.1 <= at && !$0.0.isEmpty }), n != self.lit { self.lit = n; self.y = min(self.end, CGFloat(max(0, n - 2)) * self.lh); self.moved(); self.egg.dirty = true } },
                      then: { [weak self] in guard let self else { return }; let more = a + 60 < self.lines.count; self.lit = -1; if more { self.y = CGFloat(a + 60) * self.lh; self.aloud() } else { self.ended() } })
    }
    override func press() { aloud() }
    override func hush() { egg.sound.stopTalk(); lit = -1 }
    override func close() { egg.sound.stopTalk(); lit = -1 }
}

struct Book: Codable, Equatable { var title: String, by: String, file: String; var id: Int? }
final class Reader: Scroller {
    /// Free books from Project Gutenberg, loaded once and kept, as on the egg's memory card; own books come through the import.
    static let start = [Book(title: "Die Verwandlung", by: "Franz Kafka", file: "buch22367.txt", id: 22367), Book(title: "Alice im Wunderland", by: "Lewis Carroll", file: "buch19778.txt", id: 19778), Book(title: "Effi Briest", by: "Theodor Fontane", file: "buch5323.txt", id: 5323)]
    static var books: [Book] = Store.get("books", start) { didSet { Store.set("books", books) } }
    var file: String = Store.get("bookFile", Reader.start[0].file), choose = false, page = 0, demo = false
    override var shares: Bool { book.id != nil }          // an own file stays here
    private var book: Book { Self.books.first { $0.file == file } ?? Self.books.first ?? Self.start[0] }
    override func open() { if !demo, !Egg.testing { load() } }
    private func load() {
        let b = book; file = b.file; Store.set("bookFile", file); lines = []; let f = Vault.url(b.file)
        run { [self] in
            let d: Data; if egg.card.inside, FileManager.default.fileExists(atPath: f.path) { try await egg.card.read(Card.size(f)); d = try Data(contentsOf: f) }
            else if let n = b.id { d = try await egg.net.get("https://www.gutenberg.org/cache/epub/\(n)/pg\(n).txt", most: 900_000); if egg.card.inside { do { try await egg.card.write(d.count); try d.write(to: f) } catch { egg.note(error.localizedDescription) } } }        // without a card it is read from the network each time
            else { throw egg.card.inside ? EggError.empty : CardError.out }
            let raw = String(data: d, encoding: .utf8) ?? "", text = await Task.detached { Reader.clean(raw) }.value; guard b.file == file else { return }; set(text); y = Store.get("read-\(b.file)", 0) }
    }
    /// A title or an author: searched at Project Gutenberg, German books only.
    override func heard(_ t: String) {
        if t.lowercased().contains("vorlesen") || t.lowercased().hasPrefix("lies") { choose = false; aloud(); return }
        let q = t.replacingOccurrences(of: "(?i)^(suche|such|buch|bücher|öffne) (nach |von )?", with: "", options: .regularExpression); egg.note("sucht …")
        run { [self] in
            let w = (q + " l.de").addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "", d = try await egg.net.get("https://www.gutenberg.org/ebooks/search.opds/?query=\(w)", asText: 900)
            let l = (Node.parse(d)?.all("entry") ?? []).compactMap { e -> Book? in guard let m = e.at("id")?.firstMatch(of: /ebooks\/(\d+)\.opds/), let n = Int(m.1), let t = e.at("title") else { return nil }; return Book(title: t.replacingOccurrences(of: " (German)", with: ""), by: e.at("content") ?? "", file: "buch\(n).txt", id: n) }.prefix(9)
            guard !l.isEmpty else { throw EggError.empty }; Self.books = Array((l + Self.books.filter { b in !l.contains { $0.file == b.file } }).prefix(30)); page = 0; choose = true; egg.sound.stopTalk() }
    }
    nonisolated static func clean(_ r: String) -> String {
        var t = r.replacingOccurrences(of: "\r", with: ""); if let a = t.range(of: "*** START OF"), let n = t[a.upperBound...].range(of: "\n") { t = String(t[n.upperBound...]) }; if let z = t.range(of: "*** END OF") { t = String(t[..<z.lowerBound]) }
        return t.components(separatedBy: "\n\n").map { $0.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "[_=]", with: "", options: .regularExpression).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("[") }.joined(separator: "\n")
    }
    override func draw(_ s: Canvas) {
        if choose {
            s.text(233, 90, "Bücher", 28, C.sub, 400)
            for (i, x) in Self.books.dropFirst(page * 3).prefix(3).enumerated() { let y = 160 + CGFloat(i) * 82; if x.file == file { s.rect(46, y - 40, 420, y + 36, C.dark, 34) }; s.text(233, y - 4, x.title, 33, fit: 340); s.text(233, y + 24, x.by, 22, C.sub, 400, fit: 330); s.hit(CGRect(x: 40, y: y - 40, width: 386, height: 78), id: page * 3 + i) { [self] in choose = false; egg.sound.stopTalk(); if file != x.file || lines.isEmpty { file = x.file; load() } } }
            s.tabs(next: Self.books.count > 3); return
        }
        if lines.isEmpty { s.text(233, 210, book.title, 38, fit: 400); s.text(233, 256, book.id == nil && !egg.card.inside ? "Keine Speicherkarte" : "lädt …", 28, C.sub, 400) } else { text(s) }; if egg.sound.speaking || demo && lit >= 0 { s.rect(222, 66, 229, 94, C.white, 3); s.rect(237, 66, 244, 94, C.white, 3) }
        s.hit(CGRect(x: 0, y: 0, width: 466, height: 466)) { [self] in if egg.sound.speaking { aloud() } }; s.tabs()
    }
    override func more(_ i: Int?) -> More {
        if choose { guard let i, i < Self.books.count else { return More(title: "Bücher", common: false) }; let b = Self.books[i]; return More(title: b.title, acts: [Act("⬆️", "Zuerst") { [self] in Self.books.insert(Self.books.remove(at: i), at: 0); page = 0 }] + (Self.books.count > 1 && b.file != file ? [Act("🗑️", "Entfernen") { [self] in guard egg.card.inside else { egg.note(CardError.out.localizedDescription); return }; try? FileManager.default.removeItem(at: Vault.url(b.file)); Self.books.removeAll { $0.file == b.file }; page = 0 }] : []), common: false) }
        let k = "mark-\(file)", m = Store.get(k, -1.0 as CGFloat); return More(title: book.title, acts: [Act("🔖", "Merkzeichen") { [self] in Store.set(k, y); egg.note("Stelle gemerkt") }] + (m >= 0 ? [Act("↩️", "Zum Zeichen") { [self] in y = m; moved() }] : []) + [Act("⏮️", "Zum Anfang") { [self] in y = 0; moved() }], text: visible) }
    override func moved() { if !demo { Store.set("read-\(file)", y) } }
    override func next() { if choose { page = (page + 1) * 3 < Self.books.count ? page + 1 : 0 } else { super.next() } }
    override func back() -> Bool { if choose { return false }; choose = true; egg.sound.stopTalk(); lit = -1; return true }
}

final class WebStart: App {
    static let sites = [("📺", "SRF", "https://www.srf.ch/news"), ("📚", "Wikipedia", "https://de.wikipedia.org/wiki/Spezial:Zuf%C3%A4llige_Seite"), ("🗞️", "20 Min", "https://www.20min.ch"), ("🌦️", "Meteo", "https://www.meteoschweiz.admin.ch"), ("🛍️", "Digitec", "https://www.digitec.ch"), ("🚆", "SBB", "https://www.sbb.ch/de")]
    /// Pages kept with a long touch; they take the place of the last fixed ones.
    static var marks: [[String]] { get { Store.get("marks", []) } set { Store.set("marks", newValue) } }
    private var list: [(String, String, String)] { egg.guardian.on && egg.guardian.web ? Self.sites.filter { ["SRF", "Wikipedia", "Meteo"].contains($0.1) } : Array((Self.marks.map { ("⭐", $0[0], $0[1]) } + Self.sites).prefix(8)) }
    override func more(_ i: Int?) -> More { let l = list; guard let i, i < l.count else { return More(title: "Web", common: false) }; let x = l[i]; return More(title: x.1, acts: [Act("▶️", "Öffnen") { [egg] in egg.open(WebPage(egg, x.2)) }] + (x.0 == "⭐" ? [Act("🗑️", "Entfernen") { Self.marks.removeAll { $0[1] == x.2 } }] : []), common: false) }
    override func draw(_ s: Canvas) {
        let l = list, w = 360 / CGFloat(l.count); for (i, x) in l.enumerated() { let a = CGFloat(i) * w; s.sector(92, 232, a - w / 2, a + w / 2, C.dark, id: i) { [self] in egg.open(WebPage(egg, x.2)) }; let p = at(164, a); s.emo(p.x, p.y - 14, x.0, 52); s.text(p.x, p.y + 38, x.1, 24, C.white, 500, fit: 110) }
        s.text(233, 224, "Web", 38); s.text(233, 258, "oder suchen", 22, C.sub, 400); s.tabs(next: false, menu: false, back: .none)
    }
    override func heard(_ t: String) {
        let l = t.lowercased(); if let x = list.first(where: { l.contains($0.1.lowercased()) }) { egg.open(WebPage(egg, x.2)); return }
        let q = t.replacingOccurrences(of: "(?i)^(suche|such|was ist|wer ist|wikipedia) (nach )?", with: "", options: .regularExpression); egg.open(WebPage(egg, "https://de.wikipedia.org/w/index.php?title=Spezial:Suche&go=Seite&search=\(q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")")) }
}

/// One browser with four views. The phone plays the server: it runs the real page and sends the egg either text or a picture.
final class WebPage: Scroller, @preconcurrency WKNavigationDelegate {
    enum Mode: Int { case text, wide, square, circle }
    let start: String; var mode = Mode(rawValue: Store.get("webMode", 0)) ?? .text, pic: UIImage?, bg = C.black, site = "", links: [(String, String)] = [], busy = true, bytes = 0, fixed = false
    private var web: WKWebView?, loaded: CheckedContinuation<Void, Never>?
    init(_ e: Egg, _ url: String) { start = url; super.init(e); px = 31 }
    static func box(_ m: Mode) -> CGSize { m == .wide ? CGSize(width: 373, height: 280) : m == .square ? CGSize(width: 329, height: 329) : CGSize(width: 466, height: 466) }
    override func open() { if fixed || web != nil || Egg.testing { return }; let c = WKWebViewConfiguration(); c.websiteDataStore = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "5A1720E1-0000-4000-8000-000000000001")!); c.mediaTypesRequiringUserActionForPlayback = .all
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 320), configuration: c); w.navigationDelegate = self; w.customUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"; web = w
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.insertSubview(w, at: 0); go(start) }
    override func close() { super.close(); if !egg.keeps(self) { web?.removeFromSuperview(); web = nil; loaded?.resume(); loaded = nil } }
    private func go(_ u: String) {
        guard let url = URL(string: u), let web else { return }; if !allowed(url) { egg.note("Gesperrt"); return }; busy = true; site = url.host?.replacingOccurrences(of: "www.", with: "") ?? ""
        run { [self] in defer { busy = false }; try await egg.net.connect("zitro"); await withCheckedContinuation { c in loaded = c; web.load(URLRequest(url: url, timeoutInterval: 20)) }; try await show() } }
    private func allowed(_ u: URL) -> Bool { let g = egg.guardian; guard g.on, g.web, let h = u.host else { return true }; return ["wikipedia.org", "srf.ch", "admin.ch", "wikimedia.org"].contains { h == $0 || h.hasSuffix("." + $0) } }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { loaded?.resume(); loaded = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) { loaded?.resume(); loaded = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { loaded?.resume(); loaded = nil }
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction) async -> WKNavigationActionPolicy { guard let u = a.request.url, a.targetFrame?.isMainFrame ?? true else { return .allow }; return allowed(u) && ["http", "https", "about"].contains(u.scheme ?? "") ? .allow : .cancel }
    private func show() async throws {
        guard let web else { return }; site = web.url?.host?.replacingOccurrences(of: "www.", with: "") ?? site; try? await Task.sleep(for: .milliseconds(500))
        if mode == .text {
            let js = "(()=>{const v=e=>e.offsetParent!==null;const t=(document.querySelector('h1')||{}).innerText||document.title;const p=[...document.querySelectorAll('article p,main p,#mw-content-text p')].map(e=>e.innerText.trim()).filter(x=>x.length>50);const seen={};const l=[...document.querySelectorAll('a[href]')].filter(v).map(a=>[(a.querySelector('h1,h2,h3,h4')||a).innerText.trim().replace(/\\s+/g,' '),a.href]).filter(x=>x[0].length>24&&x[0].length<160&&!seen[x[0]]&&(seen[x[0]]=1)).slice(0,24);return JSON.stringify({t,p,l})})()"
            guard let s = try await web.evaluateJavaScript(js) as? String, let j = try JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any] else { throw EggError.empty }
            let p = j["p"] as? [String] ?? [], t = (j["t"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines), l = (j["l"] as? [[String]] ?? []).map { ($0[0], $0[1]) }; links = p.count >= 3 || l.isEmpty ? [] : l; y = 0
            let body = p.joined(separator: "\n").replacingOccurrences(of: "\\[[0-9a-z ]+\\]", with: "", options: .regularExpression); bytes = links.isEmpty ? body.utf8.count : links.reduce(0) { $0 + $1.0.utf8.count + 60 }; try await egg.net.pay(min(bytes, 40_000)); set(links.isEmpty ? (p.isEmpty ? "\(t)\nDiese Seite geht als Text nicht." : t + "\n" + body) : t)
        } else {
            let b = Self.box(mode); web.frame = CGRect(x: 0, y: 0, width: 320, height: 320 * b.height / b.width); try? await Task.sleep(for: .milliseconds(150)); let c = WKSnapshotConfiguration(); c.afterScreenUpdates = true; let im = try await web.takeSnapshot(configuration: c)
            let small = UIGraphicsImageRenderer(size: b, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; return f }()).image { _ in im.draw(in: CGRect(origin: .zero, size: b)) }; bytes = small.jpegData(compressionQuality: 0.5)?.count ?? 25_000; try await egg.net.pay(bytes); pic = small; bg = web.themeColor ?? Self.corner(small) }
        egg.dirty = true
    }
    static func corner(_ im: UIImage) -> UIColor { guard let c = im.cgImage?.cropping(to: CGRect(x: 2, y: 2, width: 1, height: 1)) else { return C.black }; var p = [UInt8](repeating: 0, count: 4); CGContext(data: &p, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.draw(c, in: CGRect(x: 0, y: 0, width: 1, height: 1)); return rgb(Int(p[0]), Int(p[1]), Int(p[2])) }
    override func draw(_ s: Canvas) {
        if mode == .text {
            if links.isEmpty { text(s, top: 158) } else { for (i, l) in links.enumerated() { let yy = 150 + CGFloat(i) * 96 - y; if yy < -60 || yy > 520 { continue }; let w = Canvas.wrap(l.0, 28, 500, y: yy, lh: 34, column: 330); for (k, x) in w.prefix(2).enumerated() { s.text(233, yy + CGFloat(k) * 34, k == 1 && w.count > 2 ? x.0 + " …" : x.0, 28, C.white, 500, fit: 340) }; s.rect(140, yy + 50, 326, yy + 51.5, C.dark); s.hit(CGRect(x: 50, y: yy - 34, width: 366, height: 84), id: i) { [self] in go(l.1) } } }
            s.rect(110, 0, 356, 108, C.black); s.text(233, 90, site, 24, C.acc, 500, fit: 210)
        } else {
            let b = Self.box(mode), r = CGRect(x: (466 - b.width) / 2, y: (466 - b.height) / 2, width: b.width, height: b.height); var g: CGFloat = 0, w: CGFloat = 0; bg.getWhite(&g, alpha: &w); let light = g > 0.55
            s.rect(0, 0, 466, 466, bg); if let pic { s.image(pic, r) }
            if mode != .circle { s.text(233, r.minY - 18, site, 24, light ? C.ink : C.white, 500, fit: 230); let m = light ? rgb(80, 84, 92) : rgb(200, 204, 212), d = (466 - b.width) / 4; s.tri(d, 233, 9, "left", m); s.tri(466 - d, 233, 9, "right", m) }
            s.hit(r) { [self] in click(egg.point) }
        }
        if busy, !fixed { s.dot(233, 233, 34, UIColor(white: 0, alpha: 0.75)); let a = CGFloat(Date().timeIntervalSince1970 * 300).truncatingRemainder(dividingBy: 360); s.arc(24, a, a + 90, C.acc, 6) }
        if mode == .text { s.tabs() } else { s.tabs(next: false, menu: false, back: .none, a: mode != .circle) }
    }
    override var fps: Double { busy ? 12 : super.fps }
    override func more(_ i: Int?) -> More {
        if mode == .text, let i, i < links.count { let l = links[i]; return More(title: "Link", acts: [Act("▶️", "Öffnen") { [self] in go(l.1) }], text: l.0) }
        let look = Act("🖼️", mode == .text ? "Als Bild" : "Als Text") { [self] in mode = mode == .text ? .circle : .text; Store.set("webMode", mode.rawValue); if web != nil { busy = true; run { [self] in defer { busy = false }; try await show() } } }
        return More(title: site, acts: [Act("⭐", "Merken") { [self] in guard let u = web?.url?.absoluteString else { return }; let t = web?.title ?? ""; WebStart.marks = Array(([[t.isEmpty ? site : String(t.prefix(24)), u]] + WebStart.marks.filter { $0[1] != u }).prefix(4)); egg.note("Unter «Web» gemerkt") }, look], text: mode == .text ? visible : nil, common: mode == .text) }
    private func scroll(_ k: Double) { guard let web, !busy else { return }; busy = true; run { [self] in defer { busy = false }; _ = try? await web.evaluateJavaScript("window.scrollBy(0,innerHeight*\(k * 0.85))"); try await egg.net.connect("zitro"); try await show() } }
    /// Right button: further down. The left one goes back a page, and holding A without speaking changes nothing.
    override func next() { mode == .text ? super.next() : scroll(1) }
    override func back() -> Bool { guard let web, web.canGoBack, !busy else { return false }; busy = true; run { [self] in defer { busy = false }; await withCheckedContinuation { c in loaded = c; web.goBack(); Task { try? await Task.sleep(for: .seconds(3)); loaded?.resume(); loaded = nil } }; try await show() }; return true }
    override func press() { if mode == .text, links.isEmpty, egg.sound.speaking { aloud(); return }; mode = Mode(rawValue: (mode.rawValue + 1) % 4)!; Store.set("webMode", mode.rawValue); egg.note(["Nur Text", "Breit", "Quadrat", "Kreis"][mode.rawValue]); if web != nil { busy = true; run { [self] in defer { busy = false }; try await show() } } }
    override func drag(_ d: Drag) -> Bool { mode == .text ? super.drag(d) : false }
    override func swipe(_ dx: Int, _ dy: Int) { if dy != 0 { scroll(Double(-dy)) } }
    override func double(_ p: CGPoint) -> Bool { false }
    override var wantsDouble: Bool { false }
    func click(_ p: CGPoint) { guard let web, !busy, mode != .text else { return }; let b = Self.box(mode), x = (p.x - (466 - b.width) / 2) * 320 / b.width, y = (p.y - (466 - b.height) / 2) * 320 / b.width; busy = true; run { [self] in defer { busy = false }; _ = try? await web.evaluateJavaScript("(()=>{const e=document.elementFromPoint(\(x),\(y));if(e){e.focus&&e.focus();e.click()}})()"); try? await Task.sleep(for: .seconds(1.2)); try await show() } }
    override func heard(_ t: String) { if t.lowercased().contains("vorlesen") || t.lowercased().contains("lies") { aloud() } else { let w = WebStart(egg); w.heard(t) } }
}
extension Egg { func keeps(_ a: App) -> Bool { stack.contains { $0 === a } } }

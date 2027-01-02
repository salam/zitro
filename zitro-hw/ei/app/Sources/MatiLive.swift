import UIKit
import WebKit

/// A real MATI board. A hidden web view speaks the board's own protocol (Yjs), as a Zitro server would do for the egg; the egg pays for what it gets.
@MainActor final class MatiLive: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    struct Item { let id: String, type: String, title: String, body: String, color: UIColor, by: String, r: CGRect, z: Double }
    struct File { let id: String, name: String, size: Int; var picture: Bool { ["png", "jpg", "jpeg", "gif", "webp"].contains((name as NSString).pathExtension.lowercased()) } }
    struct Peer { let id: String, name: String, role: String, color: UIColor }
    static var shared: MatiLive?
    /// The connection for the board in the settings; a new one if the words or the address changed.
    static func now(_ egg: Egg) -> MatiLive? {
        guard !Mati.join.isEmpty else { shared?.stop(); shared = nil; return nil }
        if let s = shared, s.code == Mati.join, s.origin == Mati.origin { return s }; shared?.stop(); let s = MatiLive(egg); shared = s; return s
    }
    let code = Mati.join, origin = Mati.origin; private unowned let egg: Egg; private var web: WKWebView?
    private(set) var items: [Item] = [], peers: [Peer] = [], cursors: [(CGPoint, String, UIColor)] = [], stills: [String: (UIImage, Date)] = [:], new: [String] = [], files: [File] = [], lane = "", copyDay: String?
    private var trouble = "verbindet …", joined = false, synced = false, first = true, frameAt: [String: Date] = [:], past: Mati.Past, late: [String: Any]?, access = "", undo = false, reborn = false, checked = false, old: Mati.Copy?
    var state: String { egg.net.mode == .off ? "Kein Netz" : trouble }
    var ready: Bool { state.isEmpty }
    var page: WKWebView? { web }
    var canUndo: Bool { undo }
    private init(_ e: Egg) {
        egg = e; past = Mati.boards.first { $0.code == Mati.join && $0.origin == Mati.origin } ?? Mati.Past(code: Mati.join, origin: Mati.origin); super.init(); past.at = Date(); Mati.remember(past); connect()
    }
    private func connect() {
        guard let js = Bundle.main.url(forResource: "mati", withExtension: "js").flatMap({ try? String(contentsOf: $0, encoding: .utf8) }), let u = URL(string: origin), ["https", "http"].contains(u.scheme ?? "") else { trouble = "Adresse stimmt nicht"; return }
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent(); c.userContentController.add(Weak(self), name: "egg"); c.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 2, height: 2), configuration: c); web = w; w.navigationDelegate = self; (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.windows.first?.insertSubview(w, at: 0); w.loadHTMLString("<!doctype html><title>Zitro</title>", baseURL: u)
    }
    private final class Weak: NSObject, WKScriptMessageHandler { weak var to: MatiLive?; init(_ t: MatiLive) { to = t }; func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { to?.userContentController(c, didReceive: m) } }
    /// iOS ends the hidden page when it needs memory, mostly in the background: start again, the board is still there or in the copy.
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { guard w === web else { return }; stop(); trouble = "verbindet …"; joined = false; synced = false; first = true; connect(); egg.dirty = true }
    func stop() { web?.configuration.userContentController.removeAllScriptMessageHandlers(); web?.removeFromSuperview(); web = nil }
    static func colour(_ s: String) -> UIColor { guard s.hasPrefix("#"), s.count >= 7, let v = Int(s.dropFirst().prefix(6), radix: 16) else { return C.acc }; return rgb(v >> 16, v >> 8 & 255, v & 255) }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
        guard let s = m.body as? String, let j = try? JSONSerialization.jsonObject(with: Data(s.utf8)) as? [String: Any], let t = j["t"] as? String else { return }
        switch t {
        case "ready": web?.callAsyncJavaScript("mati.go(o, c, n, p)", arguments: ["o": origin, "c": code, "n": Mati.me, "p": Secret.get(Mati.key(code, origin)) ?? ""], in: nil, in: .page)
        case "joined": joined = true; begin()
        case "synced": synced = true; access = j["access"] as? String ?? ""; reborn = j["fresh"] as? Bool == true; old = Mati.copy(code, at: origin); checked = false; begin()
        case "copy": if let c = j["data"] as? String, c.utf8.count < 8_000_000, checked { Mati.keep(code, at: origin, copyDay == nil ? c : Self.merged(old?.data ?? "", c)); past.n = j["n"] as? Int ?? 0; Mati.remember(past) }
        case "status": if j["v"] as? String == "disconnected" { trouble = "Verbindung weg" } else if j["v"] as? String == "connected", trouble == "Verbindung weg" { trouble = "" }
        case "error": trouble = ["BOARD_LOCKED": "Board ist gesperrt", "ROOM_FULL": "Board ist voll", "INVALID_ROOM": "Dieses Board gibt es nicht", "ROOM_NOT_FOUND": "Dieses Board gibt es nicht", "BAD_PASSWORD": "Passwort stimmt nicht", "OFFLINE": "Board nicht erreichbar"][j["v"] as? String ?? ""] ?? "Beitritt abgelehnt"
        case "frame":
            // a picture at most every four seconds, as in the study
            guard let id = j["id"] as? String, egg.top is MatiLiveBoard, -(frameAt[id] ?? .distantPast).timeIntervalSinceNow > 4, let d = (j["data"] as? String).flatMap({ Data(base64Encoded: $0) }), let im = UIImage(data: d) else { return }; frameAt[id] = Date()
            Task { do { try await egg.net.pay(min(d.count, 30_000)); stills[id] = (im, Date()); egg.dirty = true } catch {} }
        default: if egg.net.mode == .off { late = j } else { take(j) }
        }
        egg.dirty = true
    }
    private func begin() { guard joined, synced else { return }; trouble = ""; flush() }
    /// What arrived while the simulated network was off.
    func catchUp() { if egg.net.mode != .off, let j = late { late = nil; take(j); flush() } }
    private func take(_ j: [String: Any]) {
            func n(_ d: [String: Any], _ k: String) -> CGFloat { CGFloat(truncating: d[k] as? NSNumber ?? 0) }
            let l = (j["items"] as? [[String: Any]] ?? []).map { d in Item(id: d["id"] as? String ?? "", type: d["type"] as? String ?? "", title: d["title"] as? String ?? "", body: d["body"] as? String ?? "", color: Self.colour(d["color"] as? String ?? ""), by: d["by"] as? String ?? "", r: CGRect(x: n(d, "x"), y: n(d, "y"), width: max(40, n(d, "w")), height: max(40, n(d, "h"))), z: Double(n(d, "z"))) }.sorted { $0.z < $1.z }
            for d in j["items"] as? [[String: Any]] ?? [] { if let s = d["image"] as? String, let k = s.firstIndex(of: ","), let id = d["id"] as? String, let b = Data(base64Encoded: String(s[s.index(after: k)...])), let im = UIImage(data: b) { stills[id] = (im, Date()) } }
            cursors = (j["cursors"] as? [[String: Any]] ?? []).map { (CGPoint(x: n($0, "x"), y: n($0, "y")), $0["name"] as? String ?? "", Self.colour($0["color"] as? String ?? "")) }; peers = (j["peers"] as? [[String: Any]] ?? []).map { Peer(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "?", role: $0["role"] as? String ?? "", color: Self.colour($0["color"] as? String ?? "")) }
            files = (j["files"] as? [[String: Any]] ?? []).map { File(id: $0["id"] as? String ?? "", name: $0["name"] as? String ?? "", size: $0["size"] as? Int ?? 0) }; lane = j["lane"] as? String ?? ""
            for p in peers { past.names[p.id] = p.name }; if let m = j["me"] as? String, !m.isEmpty { past.names[m] = Mati.me; mine.insert(m) }
            // new is what this egg has not seen in this state yet, also from earlier visits
            let sum = { (x: Item) in x.type == "postit" ? Self.sum(x.body) : 0 }, fresh = l.filter { past.seen[$0.id] != sum($0) }.map(\.id), other = l.filter { fresh.contains($0.id) && !own.contains($0.id) }.map(\.id)
            new = new.filter { q in l.contains { $0.id == q } } + other.filter { !new.contains($0) }; if !first, !other.isEmpty, egg.top is MatiApp { egg.motor.buzz([0.06]) }; first = false; own = []
            for x in l { past.seen[x.id] = sum(x) }; past.seen = past.seen.filter { q in l.contains { $0.id == q.key } }; past.names = past.names.filter { q in l.contains { $0.by == q.key } || peers.contains { $0.id == q.key } || mine.contains(q.key) }
            for id in stills.keys where !l.contains(where: { $0.id == id }) { stills[id] = nil }; let bytes = 80 + fresh.count * 300; items = l; check(); Mati.remember(past); Task { try? await egg.net.pay(bytes) }
    }
    /// MATI forgets a board when the last person leaves. If none of the kept notes is there any more, it was such a new start; if some are, the others were deleted on purpose.
    private func check() {
        guard synced, !checked else { return }; checked = true; guard let o = old else { return }; let k = Self.notes(o.data).compactMap { $0["id"] as? String }, there = Set(items.map(\.id))
        if reborn || !k.isEmpty && !k.contains(where: there.contains) { copyDay = o.day } }
    private static func notes(_ d: String) -> [[String: Any]] { ((try? JSONSerialization.jsonObject(with: Data(d.utf8))) as? [String: Any])?["notes"] as? [[String: Any]] ?? [] }
    /// The kept notes and the new ones: nothing is lost while nobody has decided about the copy.
    static func merged(_ a: String, _ b: String) -> String {
        let n = notes(b), have = Set(n.compactMap { $0["id"] as? String }), text = [a, b].map { ((try? JSONSerialization.jsonObject(with: Data($0.utf8))) as? [String: Any])?["lane"] as? String ?? "" }
        let all = notes(a).filter { !have.contains($0["id"] as? String ?? "") } + n, l = text[1].contains(text[0]) ? text[1] : text[0].contains(text[1]) ? text[0] : text[0] + "\n" + text[1]
        return (try? JSONSerialization.data(withJSONObject: ["notes": all, "lane": l])).flatMap { String(data: $0, encoding: .utf8) } ?? b }
    func dismiss() { copyDay = nil; old = nil; egg.dirty = true }
    private var mine = Set<String>(), own = Set<String>()
    /// The same for the same text on every start, unlike hashValue.
    static func sum(_ t: String) -> Int { Int(t.utf8.reduce(UInt32(5381)) { ($0 << 5) &+ $0 &+ UInt32($1) }) }

    // ---- writing
    private func call(_ js: String, _ a: [String: Any], up: Int, _ done: String, failed: (() -> Void)? = nil, then: (() -> Void)? = nil) {        // `then` stays last: a trailing closure goes there
        guard ready, let web else { egg.note(state); return }
        web.callAsyncJavaScript("return " + js, arguments: a, in: nil, in: .page) { [egg] r in if case .success(let v) = r, v as? Bool == true { egg.motor.buzz([0.05]); if !done.isEmpty { egg.note(done) }; then?() } else { failed?(); egg.note("Hat nicht geklappt") } }; Task { try? await egg.net.server(up: up + 200, down: 100, think: 0.05) }
    }
    private func flush() { guard ready else { return }; let l = Mati.waiting; Mati.waiting = []; for x in l { send(x.0, x.1) } }
    /// Right of everything that is there, eight in a column.
    private var free: CGPoint { let n = items.filter { $0.type == "postit" }; guard let r = items.map(\.r.maxX).max() else { return CGPoint(x: 160, y: 160) }; let top = items.map(\.r.minY).min() ?? 160
        if let last = n.max(by: { $0.r.minX < $1.r.minX }) { let col = n.filter { abs($0.r.minX - last.r.minX) < 30 }, y = (col.map(\.r.maxY).max() ?? top) + 30; if y - top < 700, !items.contains(where: { $0.r.intersects(CGRect(x: last.r.minX, y: y, width: 240, height: 180)) }) { return CGPoint(x: last.r.minX, y: y) } }; return CGPoint(x: r + 40, y: top) }
    private func send(_ t: String, _ im: UIImage?) {
        var a: [String: Any] = ["b": String(t.prefix(4096)), "x": free.x, "y": free.y, "c": "", "p": "", "s": 0], up = t.utf8.count; let id = UUID().uuidString.lowercased(); a["i"] = id
        // the board takes PNG up to 900'000 characters
        if let im { for n in [640, 466, 360, 240] as [CGFloat] { if let d = Atelier.square(im, n).pngData(), d.count * 4 / 3 < 880_000 { a["p"] = "data:image/png;base64," + d.base64EncodedString(); a["s"] = Int(n); up += d.count; break } } }
        own.insert(id); items.append(Item(id: id, type: "postit", title: "", body: t, color: Self.colour("#fff8b0"), by: "", r: CGRect(x: free.x, y: free.y, width: im == nil ? 240 : 320, height: im == nil ? 180 : 400), z: 1e6))        // its place is taken at once
        call("mati.note(i, b, x, y, c, p, s)", a, up: up, "Angeheftet", failed: { [self] in items.removeAll { $0.id == id }; Mati.waiting.append((t, im)) }) }
    func pin(_ t: String, _ im: UIImage? = nil) { if ready { send(t, im) } else { Mati.waiting.append((t, im)); egg.note("Kommt ans Board, sobald es offen ist") } }
    func body(_ id: String, _ t: String, _ done: String = "Geändert") { own.insert(id); call("mati.edit(i, {body: b})", ["i": id, "b": String(t.prefix(4096))], up: t.utf8.count, done) }
    func paint(_ id: String, _ hex: String) { call("mati.edit(i, {color: c})", ["i": id, "c": hex], up: 20, "") }
    func move(_ id: String, _ p: CGPoint) { call("mati.edit(i, {x: x, y: y})", ["i": id, "x": p.x, "y": p.y], up: 40, "Verschoben") }
    func remove(_ id: String) { call("mati.remove(i)", ["i": id], up: 20, "Gelöscht") { [self] in undo = true } }
    func back() { call("mati.undo()", [:], up: 200, "Wieder da") { [self] in undo = false } }
    func write(_ t: String) { call("mati.write(b)", ["b": t], up: t.utf8.count, "Im Notizblock") }
    func restore() { guard let c = old ?? Mati.copy(code, at: origin) else { return }; call("mati.restore(d)", ["d": c.data], up: min(c.data.utf8.count, 200_000), "Kopie ist am Board") { [self] in dismiss() } }
    /// One line of a list on a note: open or done.
    func tick(_ id: String, _ line: Int) { guard let x = items.first(where: { $0.id == id }) else { return }; body(id, Self.ticked(x.body, line), "") }
    static func ticked(_ t: String, _ line: Int) -> String { var l = t.components(separatedBy: "\n"); guard line < l.count else { return t }; if let r = l[line].range(of: "[ ]") { l[line].replaceSubrange(r, with: "[x]") } else if let r = l[line].range(of: "[x]", options: .caseInsensitive) { l[line].replaceSubrange(r, with: "[ ]") }; return l.joined(separator: "\n") }
    /// The lines of a note that can be ticked off.
    static func boxes(_ t: String) -> [(Int, Bool, String)] { t.components(separatedBy: "\n").enumerated().compactMap { i, x in guard let m = x.firstMatch(of: /^\s*(?:[-*]\s*)?\[([ xX])\]\s*(.*)$/) else { return nil }; return (i, m.1 != " ", plain(String(m.2))) } }
    /// Without the marks for bold and italic.
    static func plain(_ t: String) -> String { t.replacingOccurrences(of: "(?<![\\w*])\\*([^*\n]+)\\*(?![\\w*])", with: "$1", options: .regularExpression).replacingOccurrences(of: "(?<![\\w_])_([^_\n]+)_(?![\\w_])", with: "$1", options: .regularExpression).replacingOccurrences(of: "\\[ \\]", with: "☐", options: .regularExpression).replacingOccurrences(of: "\\[[xX]\\]", with: "☑", options: .regularExpression) }
    func data(_ f: File) async throws -> Data { guard let u = URL(string: "\(origin)/api/rooms/\(code)/files/\(f.id)") else { throw EggError.empty }; try await egg.net.server(up: 200, down: min(f.size, 60_000), think: 0.05); var r = URLRequest(url: u, timeoutInterval: 30); r.setValue(access, forHTTPHeaderField: "X-Board-Access"); let (d, a) = try await URLSession.shared.data(for: r); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw EggError.empty }; return d }
    func file(_ f: File) async throws -> UIImage { guard let i = FilePaper.picture(try await data(f)) else { throw EggError.empty }; return i }
    /// The board in words, for reading aloud and for questions.
    var words: String { let n = items.filter { $0.type == "postit" }.map { x in "\(name(x.by).isEmpty ? "" : name(x.by) + ": ")\(Self.plain(x.body).replacingOccurrences(of: "\n", with: ", "))\(stills[x.id] == nil ? "" : " (mit Bild)")" }, w = items.filter { $0.type != "postit" && !$0.title.isEmpty }.map { "Fenster: \($0.title)" }; return (n + w + (lane.isEmpty ? [] : ["Notizblock: \(lane)"])).joined(separator: "\n") }
    func name(_ id: String) -> String { peers.first { $0.id == id }?.name ?? past.names[id] ?? "" }
    func read(_ id: String) { new.removeAll { $0 == id } }
}

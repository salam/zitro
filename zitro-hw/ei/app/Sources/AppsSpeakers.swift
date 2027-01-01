import UIKit
import Network

/// Sonos speakers on the same WiFi, through their own local interface (UPnP over HTTP, port 1400): no account, nothing leaves the house.
/// Whoever is on the WiFi can pretend to be a speaker, so every address is checked and every answer is only text until proven otherwise.

// ---------------------------------------------------------------- answers
/// A small tree out of XML. No document types and entities of their own, limited in size, depth and number.
final class Twig: NSObject, XMLParserDelegate {
    let name: String, at: [String: String]; private(set) var text = "", kids: [Twig] = []
    private var open: [Twig] = [], count = 0, bad = false
    private init(_ n: String, _ a: [String: String] = [:]) { name = n; at = a }
    static func read(_ t: String) -> Twig? {
        // the head goes: an odd encoding named there could hide what is looked for here
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "^<\\?xml[^>]*\\?>", with: "", options: .regularExpression)
        guard !s.isEmpty, s.utf8.count <= Sonos.most, s.range(of: "<!DOCTYPE", options: .caseInsensitive) == nil, s.range(of: "<!ENTITY", options: .caseInsensitive) == nil else { return nil }
        let root = Twig(""); root.open = [root]; let p = XMLParser(data: Data(s.utf8)); p.shouldResolveExternalEntities = false; p.delegate = root; guard p.parse(), !root.bad else { return nil }; root.open = []; return root.kids.first
    }
    private static func bare(_ n: String) -> String { n.components(separatedBy: ":").last ?? n }
    func parser(_ p: XMLParser, didStartElement n: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String] = [:]) {
        count += 1; guard count <= 4000, open.count <= 24 else { bad = true; p.abortParsing(); return }; let t = Twig(Self.bare(n), a); open.last?.kids.append(t); open.append(t)
    }
    func parser(_ p: XMLParser, didEndElement n: String, namespaceURI: String?, qualifiedName: String?) { if open.count > 1 { open.removeLast() } }
    func parser(_ p: XMLParser, foundCharacters s: String) { open.last?.text += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { open.last?.text += String(decoding: d, as: UTF8.self) }
    func all(_ n: String) -> [Twig] { (name == n ? [self] : []) + kids.flatMap { $0.all(n) } }
    func first(_ n: String) -> Twig? { if name == n { return self }; for k in kids { if let f = k.first(n) { return f } }; return nil }
}

// ---------------------------------------------------------------- the speakers
@MainActor enum Sonos {
    nonisolated static let most = 300_000, real = "_sonos._tcp"
    /// Tests run their own speaker on this Mac. While the test library is loaded no other address can be reached at all: there may be real speakers in the house.
    nonisolated static let tested = NSClassFromString("XCTestCase") != nil
    static var port = 1400, fixed: [String]?
    enum Trouble: LocalizedError { case foreign, closed, gone, fault(Int), odd
        var errorDescription: String? { switch self { case .foreign: "Keine Adresse im WLAN"; case .closed: "Die Box nimmt keine Befehle an"; case .gone: "Box nicht erreichbar"; case .fault(let c): c == 701 ? "Das geht gerade nicht" : "Die Box lehnt ab (\(c))"; case .odd: "Unklare Antwort der Box" } } }
    /// Only addresses that exist inside a house, written as four plain numbers.
    nonisolated static func local(_ ip: String, tested t: Bool = tested) -> Bool {
        let p = ip.split(separator: ".", omittingEmptySubsequences: false), n = p.compactMap { (q: Substring) -> Int? in !q.isEmpty && q.count <= 3 && q.utf8.allSatisfy { $0 >= 48 && $0 <= 57 } && (q == "0" || q.first != "0") ? Int(q) : nil }.filter { $0 < 256 }
        guard p.count == 4, n.count == 4 else { return false }; if t { return ip == "127.0.0.1" }
        return n[0] == 10 || n[0] == 192 && n[1] == 168 || n[0] == 172 && (16...31).contains(n[1]) || n[0] == 169 && n[1] == 254
    }
    /// Never follows to another address.
    private final class Stay: NSObject, URLSessionTaskDelegate { func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil } }
    nonisolated private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 4; c.timeoutIntervalForResource = 8; c.connectionProxyDictionary = [:]; c.httpShouldSetCookies = false; c.waitsForConnectivity = false; return URLSession(configuration: c, delegate: Stay(), delegateQueue: nil) }()
    nonisolated private static func fetch(_ r: URLRequest) async throws -> (Data, Int) {
        do { let (b, a) = try await session.bytes(for: r); guard a.expectedContentLength <= most else { throw Trouble.odd }; var d = Data(); for try await x in b { d.append(x); if d.count > most { throw Trouble.odd } }; return (d, (a as? HTTPURLResponse)?.statusCode ?? 0) }
        catch let e as Trouble { throw e } catch is CancellationError { throw CancellationError() } catch { throw Trouble.gone }
    }

    enum Service: String { case topology = "ZoneGroupTopology", transport = "AVTransport", group = "GroupRenderingControl"; var path: String { self == .topology ? "/ZoneGroupTopology/Control" : "/MediaRenderer/\(rawValue)/Control" } }
    /// One order to one speaker. `args` are only fixed words and numbers of this file, nothing from outside.
    static func ask(_ ip: String, _ s: Service, _ action: String, _ args: [(String, String)] = [], _ net: Net) async throws -> [String: String] {
        guard local(ip), let u = URL(string: "http://\(ip):\(port)\(s.path)") else { throw Trouble.foreign }; let kind = "urn:schemas-upnp-org:service:\(s.rawValue):1"
        var r = URLRequest(url: u); r.httpMethod = "POST"; r.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type"); r.setValue("\"\(kind)#\(action)\"", forHTTPHeaderField: "SOAPACTION"); let all = (s == .topology ? [] : [("InstanceID", "0")]) + args
        r.httpBody = Data("<?xml version=\"1.0\" encoding=\"utf-8\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:\(action) xmlns:u=\"\(kind)\">\(all.map { "<\($0.0)>\($0.1)</\($0.0)>" }.joined())</u:\(action)></s:Body></s:Envelope>".utf8)
        try await net.pay(600); let (d, code) = try await fetch(r); try await net.pay(d.count); guard let x = String(data: d, encoding: .utf8).flatMap(Twig.read) else { throw code == 200 ? Trouble.odd : Trouble.closed }
        if code != 200 { if let f = x.first("errorCode").flatMap({ Int($0.text) }) { throw Trouble.fault(f) }; throw Trouble.closed }
        guard let o = x.first("\(action)Response") else { throw Trouble.odd }; return Dictionary(o.kids.map { ($0.name, $0.text) }) { a, _ in a }
    }

    struct Group: Equatable { let id: String, ip: String, rooms: [String]; var name: String { rooms[0] + (rooms.count > 1 ? " + \(rooms.count - 1)" : "") } }
    /// The rooms that play together, and how many groups there are in all. Only groups whose leading speaker answered the search itself: an address that merely stands in an answer is never contacted.
    static func groups(_ xml: String, known: Set<String>) -> (list: [Group], all: Int) {
        let l = (Twig.read(xml)?.all("ZoneGroup") ?? []).prefix(32); return (l.compactMap { g in
            guard let id = g.at["Coordinator"], !id.isEmpty, id.count < 64, let m = g.kids.first(where: { $0.at["UUID"] == id }), m.at["Invisible"] != "1", let ip = m.at["Location"].flatMap({ URL(string: $0)?.host }), known.contains(ip), local(ip) else { return nil }
            func name(_ t: Twig) -> String { let n = Cabs.tidy(t.at["ZoneName"], 40); return n.isEmpty ? "Box" : n }
            var r = [name(m)]; for k in g.kids where k.name == "ZoneGroupMember" && k.at["Invisible"] != "1" && !r.contains(name(k)) { r.append(name(k)) }; return Group(id: id, ip: ip, rooms: r) }.sorted { $0.name < $1.name }, l.count)
    }
    struct Now: Equatable { var on = false, title = "", by = "", volume = 0, mute = false, can: Set<String> = [] }
    /// Title and artist. Stations send theirs as one line, some of them as TITLE …|ARTIST ….
    static func track(_ xml: String?) -> (String, String) {
        guard let x = xml.flatMap(Twig.read) else { return ("", "") }; func t(_ n: String) -> String { Cabs.tidy(x.first(n)?.text, 120) }; let live = t("streamContent")
        if live.contains("TITLE ") { let p = live.components(separatedBy: "|"); func f(_ k: String) -> String { p.first { $0.hasPrefix(k) }.map { String($0.dropFirst(k.count)) } ?? "" }; return (f("TITLE "), f("ARTIST ")) }
        if !live.isEmpty { return (live, "") }; let n = t("title"); return n.contains("://") || n.contains(".m3u") || n.contains("?") && !n.contains(" ") ? ("", "") : (n, t("creator"))          // some stations put their address there
    }
    static func now(_ g: Group, _ net: Net) async throws -> Now {
        var n = Now(); let s = try await ask(g.ip, .transport, "GetTransportInfo", [], net)["CurrentTransportState"] ?? ""; n.on = s == "PLAYING" || s == "TRANSITIONING"
        guard let v = Int(try await ask(g.ip, .group, "GetGroupVolume", [], net)["CurrentVolume"] ?? "") else { throw Trouble.odd }; n.volume = max(0, min(100, v)); n.mute = (try? await ask(g.ip, .group, "GetGroupMute", [], net)["CurrentMute"]) == "1"
        n.can = Set(((try? await ask(g.ip, .transport, "GetCurrentTransportActions", [], net)["Actions"]) ?? "").components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        (n.title, n.by) = track(try? await ask(g.ip, .transport, "GetPositionInfo", [], net)["TrackMetaData"]); if n.title.isEmpty { n.title = track(try? await ask(g.ip, .transport, "GetMediaInfo", [], net)["CurrentURIMetaData"]).0 }; return n
    }
    /// The most that one order may raise. Down is free.
    nonisolated static let step = 10
    nonisolated static func tame(_ by: Int) -> Int { max(-100, min(step, by)) }
    /// Louder or quieter by so much, counted from what the speaker has now and not from what this screen believes: an old number here can never make it loud.
    static func turn(_ g: Group, _ by: Int, _ net: Net) async throws -> Int {
        let d = tame(by); _ = try await ask(g.ip, .group, "SnapshotGroupVolume", [], net)          // keeps the rooms of a group in proportion
        guard let v = Int(try await ask(g.ip, .group, "SetRelativeGroupVolume", [("Adjustment", "\(d)")], net)["NewVolume"] ?? "") else { throw Trouble.odd }; return max(0, min(100, v))
    }
}

/// Finds speakers by Bonjour. (The older way, SSDP, needs a permission for multicast that Apple grants one by one.)
@MainActor final class Finder {
    private let kind: String, loop: Bool; private var browser: NWBrowser?, lines: [NWConnection] = [], seen = Set<String>()
    private(set) var hosts = Set<String>(), denied = false; var found: () -> Void = {}
    init(_ k: String = Sonos.real, loop l: Bool = false) { kind = k; loop = l }
    /// In the simulator and in tests real speakers are never looked for: it runs in somebody's network.
    var may: Bool {
        #if targetEnvironment(simulator)
        return kind != Sonos.real
        #else
        return kind != Sonos.real || !Sonos.tested
        #endif
    }
    func start() {
        guard may, browser == nil else { return }; let p = NWParameters(); if loop { p.requiredInterfaceType = .loopback } else { p.prohibitedInterfaceTypes = [.cellular] }; let b = NWBrowser(for: .bonjour(type: kind, domain: "local."), using: p); browser = b
        b.stateUpdateHandler = { [weak self] s in Task { @MainActor in guard let self else { return }; if case .waiting(.dns(let c)) = s, c == -65570 { self.denied = true; self.found() } else if case .ready = s, self.denied { self.denied = false; self.found() } } }          // no «local network», or not yet: the question may still be on the screen
        b.browseResultsChangedHandler = { [weak self] l, _ in Task { @MainActor in for r in l.prefix(40) { self?.look(r.endpoint) } } }; b.start(queue: .main)
    }
    /// The name stands for an address: a connection finds it out and is closed at once.
    private func look(_ e: NWEndpoint) {
        guard browser != nil, seen.insert("\(e)").inserted else { return }; let t = NWProtocolTCP.Options(); t.connectionTimeout = 4; let p = NWParameters(tls: nil, tcp: t); (p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4; if loop { p.requiredInterfaceType = .loopback } else { p.prohibitedInterfaceTypes = [.cellular] }
        let c = NWConnection(to: e, using: p); lines.append(c)
        c.stateUpdateHandler = { [weak self, weak c] s in
            switch s {
            case .ready: if case .hostPort(.ipv4(let a), _)? = c?.currentPath?.remoteEndpoint { let ip = a.rawValue.map { String($0) }.joined(separator: "."); Task { @MainActor in guard let self, self.browser != nil, Sonos.local(ip) else { return }; if self.hosts.insert(ip).inserted { self.found() } } }; c?.cancel()
            case .failed, .waiting: c?.cancel()
            default: break }
        }
        c.start(queue: .main)
    }
    func stop() { browser?.cancel(); browser = nil; for c in lines { c.cancel() }; lines = [] }
}

// ---------------------------------------------------------------- the program
final class Speakers: App {
    enum State { case search, none, denied, offline, rooms, play }
    var state = State.search, groups: [Sonos.Group] = [], g: Sonos.Group?, now = Sonos.Now(), sel = 0, demo = false, trouble = ""
    /// What the speaker itself said is here; before that the screen shows no number.
    private(set) var loaded = false
    private var finder: Finder?, known = Set<String>(), turn = 0, since = Date(), polled = Date.distantPast, asking = false, mapping = false, lost = 0, wish: (String, Date)?
    override var rush: Bool { state == .play }
    override var fps: Double { state == .search ? 6 : 4 }

    // ---- search
    override func open() { if !demo { begin() } }
    override func close() { turn += 1; finder?.stop(); finder = nil; want = 0; grip = nil }
    private func begin() {
        guard !Egg.testing || Sonos.fixed != nil else { state = .none; return }; turn += 1; finder?.stop(); finder = nil; known = []; groups = []; g = nil; loaded = false; lost = 0; trouble = ""; asking = false; mapping = false; want = 0; since = Date(); egg.dirty = true
        guard egg.net.mode == .wifi else { state = .offline; return }; state = .search; if let f = Sonos.fixed { known = Set(f.filter { Sonos.local($0) }); map(); return }
        let f = Finder(); guard f.may else { state = .none; trouble = "Hier im Simulator suche ich keine echten Boxen."; return }; finder = f
        f.found = { [weak self, weak f] in guard let self, let f, f === finder else { return }; heardOf(denied: f.denied); if f.hosts != known { known = f.hosts; map() } }; f.start()
    }
    /// The wearer may allow it after all: then the search starts anew instead of insisting on the no.
    func heardOf(denied d: Bool) { if d, known.isEmpty { state = .denied } else if !d, state == .denied { state = .search; since = Date() }; egg.dirty = true }
    /// Asks one of the speakers who plays with whom.
    private func map() {
        guard !mapping else { return }; mapping = true; let my = turn, asked = known
        Task {
            for ip in asked.sorted() {
                do { let x = try await Sonos.ask(ip, .topology, "GetZoneGroupState", [], egg.net)["ZoneGroupState"] ?? ""; guard my == turn else { return }; let (l, n) = Sonos.groups(x, known: known); guard !l.isEmpty else { continue }; set(l, alone: n == 1); break }
                catch { guard my == turn else { return }; trouble = error.localizedDescription; if case Sonos.Trouble.closed = error { trouble = "Die Box nimmt keine Befehle an. Vielleicht ist UPnP in der Sonos-App aus." } }
            }
            guard my == turn else { return }; mapping = false; egg.dirty = true; if known != asked { map() } else if groups.isEmpty, state == .search, !trouble.isEmpty { state = .none }
        }
    }
    private func set(_ l: [Sonos.Group], alone: Bool) {
        let marked = sel < groups.count ? groups[sel].id : ""; groups = l; trouble = ""; sel = l.firstIndex { $0.id == marked } ?? 0
        if let o = g { g = l.first { $0.id == o.id } ?? l.first { $0.rooms.contains(o.rooms[0]) }; if g == nil { state = .rooms; want = 0 }; return }
        let last = Store.get("speaker", ""); if let r = wish.flatMap({ room($0.0) }) ?? (alone ? l[0] : l.first { $0.rooms.contains(last) }) { pick(r) } else { state = .rooms }
    }
    private func pick(_ r: Sonos.Group) { if r.id != g?.id { now = Sonos.Now(); loaded = false }; want = 0; g = r; sel = groups.firstIndex(of: r) ?? 0; lost = 0; state = .play; trouble = ""; if !demo { Store.set("speaker", r.rooms[0]); polled = .distantPast; poll() }; egg.dirty = true }
    override func tick() {
        guard !demo, !Egg.testing || Sonos.fixed != nil else { return }; if state == .search, -since.timeIntervalSinceNow > 7 { state = .none; egg.dirty = true }
        if state == .offline, egg.net.mode == .wifi { begin() } else if state != .offline, egg.net.mode != .wifi { turn += 1; finder?.stop(); finder = nil; want = 0; state = .offline; egg.dirty = true }
        if state == .play, !sending, grip == nil, -polled.timeIntervalSinceNow > 3 { poll() }
    }
    private func poll() {
        guard let r = g, !asking else { return }; asking = true; polled = Date(); let my = turn, v = told
        Task {
            do { let n = try await Sonos.now(r, egg.net); guard my == turn else { return }; if r.id == g?.id { let old = now.volume; now = n; if v != told { now.volume = old }; lost = 0; trouble = ""; loaded = true; if let w = wish { wish = nil; if -w.1.timeIntervalSinceNow < 15 { obey(w.0) } } } }
            catch { guard my == turn else { return }; if r.id == g?.id { lost += 1; if lost > 1 { trouble = error.localizedDescription }; if lost % 3 == 0 { map() } } }
            asking = false; polled = r.id == g?.id ? Date() : .distantPast; egg.dirty = true          // another room was chosen meanwhile: ask again at once
        }
    }

    // ---- orders
    private func order(_ a: String, _ args: [(String, String)] = [], _ done: @escaping () -> Void = {}) {
        if demo { done(); return }; guard let r = g else { return }; let my = turn
        Task { do { _ = try await Sonos.ask(r.ip, .transport, a, args, egg.net); guard my == turn else { return }; done(); egg.dirty = true; try? await Task.sleep(for: .milliseconds(400)) } catch { if my == turn { egg.note(error.localizedDescription) } }; if my == turn { polled = .distantPast; poll() } }
    }
    /// Live radio often knows no pause, only stop.
    private func play(_ on: Bool) { order(on ? "Play" : now.can.contains("Stop") && !now.can.contains("Pause") ? "Stop" : "Pause", on ? [("Speed", "1")] : []) { [self] in now.on = on } }
    private func skip(_ d: Int) { let a = d > 0 ? "Next" : "Previous"; guard demo || now.can.isEmpty || now.can.contains(a) else { egg.note(d > 0 ? "Hier geht kein Weiter" : "Hier geht kein Zurück"); return }; order(a) { [egg] in egg.motor.buzz([0.03]) } }
    private func hush(_ on: Bool) { if demo { now.mute = on; return }; guard let r = g else { return }; let my = turn; Task { do { _ = try await Sonos.ask(r.ip, .group, "SetGroupMute", [("DesiredMute", on ? "1" : "0")], egg.net); if my == turn { now.mute = on } } catch { if my == turn { egg.note(error.localizedDescription) } }; egg.dirty = true } }

    // ---- volume: one order at a time, and never more than ten up within half a second, however fast the finger is
    private(set) var want = 0; private var told = 0, sending = false, grip: CGFloat?, loose: CGFloat = 0, raised: [(Date, Int)] = []
    static let window = 0.5
    func louder(_ by: Int) {
        if demo { now.volume = max(0, min(100, now.volume + Sonos.tame(by))); return }; guard g != nil, state == .play else { return }; if by < 0, want > 0 { want = 0 }; want = Sonos.tame(want + by); flush()
    }
    private func flush() {
        guard !sending, want != 0, let r = g else { return }; var d = want; let my = turn
        if d > 0 { raised.removeAll { -$0.0.timeIntervalSinceNow > Self.window }; d = min(d, Sonos.step - raised.reduce(0) { $0 + $1.1 }); if d <= 0 { Task { try? await Task.sleep(for: .milliseconds(120)); if my == turn { flush() } }; return } }
        want -= d; sending = true
        Task {
            do { let v = try await Sonos.turn(r, d, egg.net); if d > 0 { raised.append((Date(), d)) }; if my == turn, r.id == g?.id { now.volume = v; told += 1 }; egg.dirty = true }
            catch { if d > 0 { raised.append((Date(), d)) }; want = 0; if my == turn { egg.note(error.localizedDescription) } }          // not sent again: it may have arrived, and two steps are one too many
            sending = false; if my == turn { flush() } else { want = 0 }
        }
    }
    /// The ring is a knob: what counts is how far it is turned, not where the finger lands.
    override func drag(_ d: Drag) -> Bool {
        func angle(_ p: CGPoint) -> CGFloat { atan2(p.x - 233, 233 - p.y) * 180 / .pi }
        switch d {
        case .began(let p): let r = hypot(p.x - 233, p.y - 233); guard state == .play, demo || loaded, r > 164, r < 228, p.y < 400 else { return false }; grip = angle(p); loose = 0
        case .moved(let p): guard let o = grip else { return true }; var x = angle(p) - o; if x > 180 { x -= 360 }; if x < -180 { x += 360 }; grip = angle(p); loose += x / 2.7; let n = Int(loose); if n != 0 { loose -= CGFloat(n); louder(n) }
        case .ended: grip = nil; want = min(0, want)          // nothing gets louder once the finger is gone
        }
        return true
    }
    override func drop() { grip = nil; want = min(0, want) }

    // ---- buttons and words
    override func press() { switch state { case .play: play(!now.on); case .rooms: if sel < groups.count { pick(groups[sel]) }; case .offline: wifi(); case .search: break; default: begin() } }
    private func wifi() { egg.net.mode = .wifi; begin() }
    override func next() { switch state { case .play: skip(1); case .rooms: if !groups.isEmpty { sel = (sel + 1) % groups.count }; default: break } }
    override func back() -> Bool { if state == .play, groups.count > 1 { state = .rooms; want = 0; return true }; return false }
    override func swipe(_ dx: Int, _ dy: Int) {
        guard !groups.isEmpty else { return }; let d = dx + dy < 0 ? 1 : groups.count - 1; if state == .rooms { sel = (sel + d) % groups.count } else if state == .play, groups.count > 1 { pick(groups[(sel + d) % groups.count]) } }
    override func more(_ i: Int?) -> More {
        let new = demo ? [] : [Act("🔄", "Neu suchen") { [self] in begin() }]; guard state == .play, let g else { return More(title: "Boxen", acts: new, common: false) }
        return More(title: g.name, acts: [Act("⏮️", "Zurück") { [self] in skip(-1) }, Act("⏭️", "Weiter") { [self] in skip(1) }, Act(now.mute ? "🔊" : "🔇", now.mute ? "Ton an" : "Stumm") { [self] in hush(!now.mute) }] + (groups.count > 1 ? [Act("🏠", "Anderer Raum") { [self] in state = .rooms; want = 0 }] : []) + new, common: false)
    }
    override var gist: String? {
        switch state { case .play: return "\(g?.rooms.joined(separator: " und ") ?? "Box"). " + (!trouble.isEmpty ? trouble + "." : !loaded && !demo ? "Ich frage die Box noch." : (now.title.isEmpty ? now.on ? "Es läuft etwas ohne Titel." : "Es läuft nichts." : "\(now.title)\(now.by.isEmpty ? "" : " von \(now.by)").") + " Lautstärke \(now.volume)\(now.mute ? ", stumm" : "").")
        case .rooms: return "Welcher Raum? " + groups.map(\.name).joined(separator: ", ") + "."; default: return says }
    }
    /// Titles come from outside: they only go along as material, marked as foreign by `Egg.foreign`.
    override var knows: String? { state == .play && loaded ? "Auf den Boxen (\(g?.name ?? "")) läuft: \(now.title)\(now.by.isEmpty ? "" : " von \(now.by)"), Lautstärke \(now.volume)." : nil }
    override var hints: [String] { ["lauter", "leiser", "Pause", "nächstes Lied"] + groups.flatMap(\.rooms) }

    /// Sentences about the speakers in the room. The egg's own volume keeps «lauter» and «Lautstärke» without them.
    private static let names = ["boxen", "sonos", "box", "lautsprecher", "lautsprechern"]
    static func takes(_ t: String) -> Bool {
        let w = Words.list(t), l = t.lowercased(); guard w.count <= 10, w.contains(where: names.contains), let f = w.first else { return false }
        if ["aufgabe", "erinner", "kostet", "preis", "einkauf", "liste", "termin", "gehe", "training", "kampf", "brauchen"].contains(where: { l.contains($0) }) { return false }
        if w.contains("box"), !w.contains("sonos"), read(t) == nil { return false }          // a box alone can be anything
        return l.contains("läuft") || !["was", "wer", "warum", "wieso", "wie", "wann", "wo", "erkläre", "erklär"].contains(f)
    }
    enum Wish: Equatable { case by(Int), to(Int), play(Bool), skip(Int), mute(Bool), tell }
    static func read(_ t: String) -> Wish? {
        let l = t.lowercased(), w = Words.list(l); func has(_ s: String...) -> Bool { s.contains { l.contains($0) } }; func word(_ s: String...) -> Bool { s.contains { w.contains($0) } }
        if w.count > 10 || has("timer", "wecker", "weck", "erinner", "aufgabe", "notiz", "radio", "podcast", "hörbuch", "termin", "stoppuhr") { return nil }; let named = w.contains(where: names.contains), near = named || w.count <= 2          // short words count only when it is clear what they mean
        if has("was läuft", "welches lied", "wie heisst das lied") { return .tell }; if has("ton an", "nicht mehr stumm", "stumm aus") { return .mute(false) }; if word("stumm") || has("ton aus") { return .mute(true) }
        let much = word("viel"); if word("lauter") { return .by(much ? 10 : 5) }; if word("leiser") { return .by(much ? -15 : -5) }
        if has("nächste", "überspring") || word("next") { return .skip(1) }; if has("vorherige", "voriges", "vorige", "letztes lied") || near && word("zurück") { return .skip(-1) }
        if has("lautstärke") || word("auf") && named, let n = w.compactMap({ Words.number($0) }).last, n >= 0, n <= 100 { return .to(Int(n)) }
        if near || has("musik") { if has("pause", "pausier", "stopp") || word("stop", "aus", "aufhören") { return .play(false) }; if has("abspielen", "weiterspielen") || word("play", "spiel", "spiele", "start", "an", "ein") { return .play(true) }; if word("weiter") { return .skip(0) } }
        return nil
    }
    private func room(_ t: String) -> Sonos.Group? { let l = " " + Words.list(t).joined(separator: " ") + " "; return groups.first { $0.rooms.contains { let n = Words.list($0).joined(separator: " "); return !n.isEmpty && l.contains(" \(n) ") } } }
    override func heard(_ t: String) {
        let does = Self.read(t) != nil, mine = Self.takes(t), r = room(t); egg.dirty = true
        if let r, r.id != g?.id || state != .play { wish = does ? (t, Date()) : nil; pick(r); return }
        if state != .play { guard mine || does && state == .rooms else { egg.command(t); return }; wish = (t, Date()); if state == .rooms { egg.note("Welcher Raum?") }; return }
        if does { if demo || loaded { obey(t) } else { wish = (t, Date()) } } else if r == nil, !mine { egg.command(t) }
    }
    private func obey(_ t: String) {
        switch Self.read(t) {
        case .by(let n): louder(n)
        case .to(let n): let d = n - now.volume; louder(d); if d > Sonos.step { egg.note("Höchstens \(Sonos.step) lauter aufs Mal") }
        case .play(let on): play(on)
        case .skip(let d): d == 0 ? now.on ? skip(1) : play(true) : skip(d)
        case .mute(let on): hush(on)
        case .tell: egg.sound.say(gist ?? "")
        case nil: break }
    }

    // ---- pictures
    private var says: String {
        switch state { case .search: "Boxen suchen …"; case .denied: "Das iPhone erlaubt die Suche nicht: Einstellungen, Apps, Zitro Ei, Lokales Netzwerk."; case .offline: "Boxen gehen nur im gleichen WLAN."
        case .none: trouble.isEmpty ? "Keine Sonos-Box gefunden. Sind iPhone und Box im gleichen WLAN?" : trouble; default: "" }
    }
    override func draw(_ s: Canvas) {
        switch state { case .play: player(s); s.tabs(); case .rooms: list(s); s.tabs(next: groups.count > 1)
        default: s.emo(233, 116, "🔊", 76); s.para(says, 30, C.white, 500, y: 200, lh: 38, until: 320); if state == .offline { s.pill(233, 316, 210, 54, "WLAN ein", C.btn, 28) { [self] in wifi() } } else if state != .search { s.text(233, 384, "Knopf: nochmals suchen", 24, C.acc, 500) }; s.tabs(next: false) }
    }
    /// Shorter rather than smaller: below 22 pixels nobody can read it.
    private static func cut(_ t: String) -> String { guard Canvas.width(t, 22.5, 400) > 308 else { return t }; var x = t; while x.count > 1, Canvas.width(x + "…", 22.5, 400) > 308 { x.removeLast() }; return x.trimmingCharacters(in: .whitespaces) + "…" }
    private func player(_ s: Canvas) {
        let v = CGFloat(now.volume) / 100, c = now.mute ? C.grey : C.acc, live = loaded || demo; s.arc(194, 225, 495, C.dark, 18); if live { s.arc(194, 225, 225 + 270 * v, c, 18); s.dot(at(185, 225 + 270 * v), 15, C.ink); s.dot(at(185, 225 + 270 * v), 13, C.white) }
        s.text(233, 108, g?.name ?? "", 30, C.acc, 600, fit: 220); if groups.count > 1 { s.hit(CGRect(x: 120, y: 74, width: 226, height: 52)) { [self] in state = .rooms; want = 0 } }
        if !trouble.isEmpty { s.text(233, 176, trouble, 28, C.white, 500, fit: 310) }
        else { let t = !live ? "…" : !now.title.isEmpty ? now.title : now.on ? "Ohne Titel" : "Es läuft nichts"; s.text(233, now.by.isEmpty ? 182 : 168, t, 34, C.white, 600, fit: 310); if !now.by.isEmpty { s.text(233, 202, Self.cut(now.by), 26, C.sub, 400, fit: 310) } }
        s.pause(233, 264, now.on, r: 40); s.hit(233, 264, 50) { [self] in press() }
        for (x, k) in [(132.0, -1), (334.0, 1)] { let d = CGFloat(k), q = demo || now.can.isEmpty || now.can.contains(k > 0 ? "Next" : "Previous") ? C.white : C.key; s.poly([CGPoint(x: x - 14 * d, y: 246), CGPoint(x: x - 14 * d, y: 282), CGPoint(x: x + 13 * d, y: 264)], q); s.rect(x + 14 * d - 2.5, 246, x + 14 * d + 2.5, 282, q); s.hit(x, 264, 46) { [self] in skip(k) } }
        s.text(233, 364, live ? "\(now.volume)" : "–", 50, c, 600); s.text(233, 394, now.mute ? "stumm" : "Lautstärke", 22, C.sub, 400)
        for (x, t, d) in [(160.0, "−", -5), (306.0, "+", 5)] { s.text(x, 366, t, 54, C.white, 400); s.hit(x, 350, 36) { [self] in louder(d) } }
    }
    private func list(_ s: Canvas) {
        s.text(233, 82, "Welcher Raum?", 28, C.sub, 400, fit: 240); let first = sel / 4 * 4
        for (k, r) in groups.dropFirst(first).prefix(4).enumerated() { let y = 144 + CGFloat(k) * 66, i = first + k, w: CGFloat = k == 0 ? 286 : k == 3 ? 320 : 370; s.rect(233 - w / 2, y - 30, 233 + w / 2, y + 28, i == sel ? C.btn : C.dark, 29); s.text(233, y + 10, r.rooms.joined(separator: ", "), 30, C.white, 500, fit: w - 36); s.hit(CGRect(x: 233 - w / 2, y: y - 33, width: w, height: 66), id: i) { [self] in pick(r) } }
        if groups.count > 4 { s.text(233, 408, "\(first / 4 + 1) von \((groups.count + 3) / 4)", 23, C.sub, 400) }
    }

    /// A filled example for the study list and the picture tests: no search, no speaker.
    static func sample(_ e: Egg) -> Speakers {
        let a = Speakers(e); a.demo = true; a.groups = [.init(id: "1", ip: "", rooms: ["Küche"]), .init(id: "2", ip: "", rooms: ["Stube", "Balkon"])]; a.pick(a.groups[1]); a.now = .init(on: true, title: "Titel des Songs", by: "Beispiel", volume: 32); return a
    }
}

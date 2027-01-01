import XCTest
import Network
@testable import ZitroEi

/// A speaker played by the test, on 127.0.0.1 only. It answers like a Sonos (as documented at sonos.svrooij.io) and writes down what it was told.
private final class FakeBox: @unchecked Sendable {
    private let line = DispatchQueue(label: "box"); private var listener: NWListener!
    private var _log: [(String, String, Date)] = [], _volume = 20, _on = false, _mute = false
    var groups = "", track = "", media = "", actions = "Set, Stop, Pause, Play, Next, Previous", raw: [String: (Int, String)] = [:], delay = 0.0
    var log: [(String, String, Date)] { line.sync { _log } }; var volume: Int { get { line.sync { _volume } } set { line.sync { _volume = newValue } } }; var on: Bool { line.sync { _on } }
    func sent(_ a: String) -> [String] { log.filter { $0.0 == a }.map(\.1) }
    func clear() { line.sync { _log = [] } }
    static func esc(_ t: String) -> String { t.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
    static func group(_ id: String, _ ip: String, _ rooms: [String], more: String = "") -> String { "<ZoneGroup Coordinator=\"\(id)\" ID=\"\(id):1\">" + rooms.enumerated().map { "<ZoneGroupMember UUID=\"\($0.offset == 0 ? id : id + "-\($0.offset)")\" Location=\"http://\(ip):1400/xml/device_description.xml\" ZoneName=\"\(esc($0.element))\"/>" }.joined() + more + "</ZoneGroup>" }
    static func zones(_ g: String) -> String { "<ZoneGroupState><ZoneGroups>\(g)</ZoneGroups><VanishedDevices/></ZoneGroupState>" }
    static func song(_ t: String, _ by: String, live: String = "") -> String { "<DIDL-Lite xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\" xmlns:r=\"urn:schemas-rinconnetworks-com:metadata-1-0/\" xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\"><item id=\"-1\"><r:streamContent>\(esc(live))</r:streamContent><dc:title>\(esc(t))</dc:title><dc:creator>\(esc(by))</dc:creator></item></DIDL-Lite>" }

    func start(service: String? = nil) async throws -> Int {
        let p = NWParameters.tcp; if service == nil { p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any) } else { p.requiredInterfaceType = .loopback }
        let l = try NWListener(using: p); listener = l; if let service { l.service = .init(name: "Probe-\(UUID().uuidString.prefix(6))", type: service) }
        l.newConnectionHandler = { [weak self] c in guard let self else { return }; c.start(queue: line); take(c, Data()) }
        return try await withCheckedThrowingContinuation { k in var done = false; l.stateUpdateHandler = { s in guard !done else { return }; if case .ready = s { done = true; k.resume(returning: Int(l.port!.rawValue)) } else if case .failed(let e) = s { done = true; k.resume(throwing: e) } }; l.start(queue: line) }
    }
    func stop() { listener?.cancel() }
    private func take(_ c: NWConnection, _ old: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] d, _, end, _ in
            guard let self else { return }; let all = old + (d ?? Data()); guard let t = String(data: all, encoding: .utf8), let h = t.range(of: "\r\n\r\n") else { if end { c.cancel() } else { take(c, all) }; return }
            let head = t[..<h.lowerBound], body = String(t[h.upperBound...]), n = head.firstMatch(of: /(?i)content-length: (\d+)/).flatMap { Int($0.1) } ?? 0; if body.utf8.count < n { take(c, all); return }
            let a = head.firstMatch(of: /(?i)soapaction: "[^#]*#(\w+)"/).map { String($0.1) } ?? "?"; let (code, x) = answer(a, body), out = Data(x.utf8)
            line.asyncAfter(deadline: .now() + delay) { c.send(content: Data("HTTP/1.1 \(code) X\r\nContent-Type: text/xml\r\nLocation: http://127.0.0.1:9/\r\nContent-Length: \(out.count)\r\nConnection: close\r\n\r\n".utf8) + out, completion: .contentProcessed { _ in c.cancel() }) }
        }
    }
    private func answer(_ a: String, _ b: String) -> (Int, String) {
        func arg(_ n: String) -> String { b.components(separatedBy: "<\(n)>").dropFirst().first?.components(separatedBy: "</").first ?? "" }
        _log.append((a, arg("Adjustment") + arg("Speed") + arg("DesiredMute"), Date())); if let r = raw[a] { return r }; var o = ""
        switch a {
        case "GetZoneGroupState": o = "<ZoneGroupState>\(Self.esc(groups))</ZoneGroupState>"
        case "GetTransportInfo": o = "<CurrentTransportState>\(_on ? "PLAYING" : "PAUSED_PLAYBACK")</CurrentTransportState>"
        case "GetGroupVolume": o = "<CurrentVolume>\(_volume)</CurrentVolume>"
        case "GetGroupMute": o = "<CurrentMute>\(_mute ? 1 : 0)</CurrentMute>"
        case "GetCurrentTransportActions": o = "<Actions>\(actions)</Actions>"
        case "GetPositionInfo": o = "<Track>1</Track><TrackMetaData>\(Self.esc(track))</TrackMetaData>"
        case "GetMediaInfo": o = "<CurrentURIMetaData>\(Self.esc(media))</CurrentURIMetaData>"
        case "SetRelativeGroupVolume": _volume = max(0, min(100, _volume + (Int(arg("Adjustment")) ?? 0))); o = "<NewVolume>\(_volume)</NewVolume>"
        case "SetGroupMute": _mute = arg("DesiredMute") == "1"
        case "Play": _on = true; case "Pause", "Stop": _on = false
        default: break }
        return (200, "<?xml version=\"1.0\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body><u:\(a)Response xmlns:u=\"urn:x\">\(o)</u:\(a)Response></s:Body></s:Envelope>")
    }
}

/// Only against the speaker above. No real one is looked for or spoken to here: `Sonos.local` lets nothing but 127.0.0.1 through while tests run.
@MainActor final class SpeakersTests: XCTestCase {
    var egg: Egg!; private var box: FakeBox!
    override func setUp() async throws {
        Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b; egg = Egg(); egg.net.mode = .wifi
        box = FakeBox(); box.groups = FakeBox.zones(FakeBox.group("RINCON_A", "127.0.0.1", ["Küche"])); box.track = FakeBox.song("Zeit & Raum", "Die Probe"); Sonos.port = try await box.start(); Sonos.fixed = ["127.0.0.1"]
    }
    override func tearDown() async throws { egg.home(); box.stop(); Sonos.fixed = nil; Sonos.port = 1400 }
    private func until(_ n: String, _ s: Double = 6, _ f: () -> Bool) async { let t = Date(); while !f(), -t.timeIntervalSinceNow < s { egg.step(); try? await Task.sleep(for: .milliseconds(20)) }; XCTAssertTrue(f(), n) }
    private func wait(_ s: Double) async { let t = Date(); while -t.timeIntervalSinceNow < s { egg.step(); try? await Task.sleep(for: .milliseconds(20)) } }
    private func ready() async -> Speakers { egg.open("speakers"); let a = egg.top as! Speakers; await until("verbunden") { a.loaded }; return a }

    func testAddresses() {
        XCTAssertTrue(Sonos.tested); XCTAssertTrue(Sonos.local("127.0.0.1")); for x in ["192.168.1.20", "10.0.0.5", "8.8.8.8"] { XCTAssertFalse(Sonos.local(x), x) }          // here nothing else can be reached
        for x in ["192.168.1.20", "10.0.0.5", "172.16.0.1", "172.31.255.1", "169.254.3.4"] { XCTAssertTrue(Sonos.local(x, tested: false), x) }
        for x in ["127.0.0.1", "8.8.8.8", "172.32.0.1", "192.169.1.1", "0.0.0.0", "192.168.1", "192.168.1.256", "192.168.1.1.evil.com", "192.168.01.1", "0xC0.168.1.1", "3232235777", "::1", "sonos.local", "192.168.1.1:80", "192.168.1.١", ""] { XCTAssertFalse(Sonos.local(x, tested: false), x) }
        let f = Finder(); XCTAssertFalse(f.may); f.start(); XCTAssertTrue(f.hosts.isEmpty)
    }
    func testXML() {
        XCTAssertNil(Twig.read("<!DOCTYPE a [<!ENTITY x \"y\">]><a>&x;</a>")); XCTAssertNil(Twig.read("<?xml version=\"1.0\"?><!doctype a><a/>")); XCTAssertNil(Twig.read(String(repeating: "<a>", count: 60) + String(repeating: "</a>", count: 60))); XCTAssertNil(Twig.read("<a>" + String(repeating: "<b/>", count: 5000) + "</a>")); XCTAssertNil(Twig.read("<a>" + String(repeating: "x", count: Sonos.most) + "</a>")); XCTAssertNil(Twig.read("<a><b></a>")); XCTAssertNil(Twig.read("")); XCTAssertEqual(Twig.read("<s:a x=\"1\"><b>c &amp; d</b></s:a>")?.first("b")?.text, "c & d")
        let g = FakeBox.group("A", "127.0.0.1", ["Stube", "Balkon"], more: "<ZoneGroupMember UUID=\"S\" Location=\"http://127.0.0.1/\" ZoneName=\"Sub\" Invisible=\"1\"/>") + FakeBox.group("B", "192.168.7.7", ["Fremd"]) + FakeBox.group("C", "evil.com", ["Böse"])
        let (l, n) = Sonos.groups(FakeBox.zones(g), known: ["127.0.0.1"]); XCTAssertEqual(l.map(\.rooms), [["Stube", "Balkon"]]); XCTAssertEqual(l.first?.name, "Stube + 1"); XCTAssertEqual(n, 3); XCTAssertTrue(Sonos.groups("Unsinn", known: ["127.0.0.1"]).list.isEmpty)
        func t(_ x: String) -> [String] { let r = Sonos.track(x); return [r.0, r.1] }; XCTAssertEqual(t(FakeBox.song("A\u{202e}\nB", "C")), ["AB", "C"]); XCTAssertEqual(t(FakeBox.song("x.mp3?a=1", "", live: "TYPE=SNG|TITLE Lied|ARTIST Band|ALBUM X")), ["Lied", "Band"]); XCTAssertEqual(t(FakeBox.song("stream?sid=1", "")), ["", ""]); XCTAssertEqual(t("NOT_IMPLEMENTED"), ["", ""]); XCTAssertEqual(Sonos.track(FakeBox.song(String(repeating: "W", count: 999), "")).0.count, 120)
    }
    func testWhatIsSaid() {
        for (t, w) in [("Boxen lauter", .by(5)), ("viel lauter", .by(10)), ("Boxen in der Küche leiser", .by(-5)), ("Boxen auf 20", .to(20)), ("Lautstärke zwanzig", .to(20)), ("Pause", .play(false)), ("Musik an", .play(true)), ("Mach die Boxen aus", .play(false)), ("nächstes Lied", .skip(1)), ("weiter", .skip(0)), ("stumm", .mute(true)), ("Ton an", .mute(false)), ("Was läuft auf den Boxen", .tell)] as [(String, Speakers.Wish)] { XCTAssertEqual(Speakers.read(t), w, t) }
        for t in ["Timer weiter", "Spiele Radio SRF 3", "Erinnere mich an die Pause", "Wie wird das Wetter an der Aare", "Lass uns spielen gehen"] { XCTAssertNil(Speakers.read(t), t) }
        for t in ["Boxen", "Sonos", "Boxen Pause", "Lautsprecher in der Stube leiser", "Was läuft auf den Boxen"] { XCTAssertTrue(Speakers.takes(t), t) }; for t in ["Was kosten Boxen", "Was kostet eine Box", "Ich gehe boxen", "Box", "Lauter", "Lautstärke", "Aufgabe Boxen kaufen"] { XCTAssertFalse(Speakers.takes(t), t) }
        Sonos.fixed = nil; for t in ["Lautstärke", "Lauter", "Leiser"] { egg.home(); egg.command(t); XCTAssertTrue(egg.top is Volume, t) }; for t in ["Boxen", "Sonos", "Lautsprecher", "Boxen lauter"] { egg.home(); egg.command(t); XCTAssertTrue(egg.top is Speakers, t); XCTAssertEqual(egg.openID, "speakers") }
    }
    func testPlaying() async {
        let a = await ready(); XCTAssertTrue(a.state == .play); XCTAssertEqual(a.now.title, "Zeit & Raum"); XCTAssertEqual(a.now.volume, 20); XCTAssertEqual(a.g?.name, "Küche")
        egg.keyDown(.a); egg.keyUp(.a); await until("spielt") { box.on }; XCTAssertEqual(box.sent("Play"), ["1"]); await until("zeigt es") { a.now.on }; a.press(); await until("Pause") { !box.on }; a.next(); await until("nächstes") { box.sent("Next").count == 1 }; a.heard("vorheriges Lied"); await until("voriges") { box.sent("Previous").count == 1 }
        a.heard("stumm"); await until("stumm") { a.now.mute }; XCTAssertEqual(box.sent("SetGroupMute"), ["1"]); XCTAssertTrue(a.gist!.contains("stumm")); XCTAssertTrue(a.knows!.contains("Zeit & Raum"))
        box.actions = "Set, Stop, Play"; await until("neue Möglichkeiten") { !a.now.can.contains("Next") }; a.next(); a.press(); await until("läuft") { box.on }; await until("weiss es") { a.now.on }; a.press(); await until("Stop statt Pause") { box.sent("Stop").count == 1 }; XCTAssertEqual(box.sent("Next").count, 1)
    }
    /// Whatever the finger, the button, the voice or a stale number ask for: at most ten louder in half a second.
    func testNothingGetsLoudAtOnce() async {
        let a = await ready(); func ups() -> [(Int, Date)] { box.log.filter { $0.0 == "SetRelativeGroupVolume" }.map { (Int($0.1)!, $0.2) } }
        a.heard("Lautstärke 100"); await until("ein Schritt") { a.now.volume == 30 }; await wait(1); XCTAssertEqual(ups().map(\.0), [10]); XCTAssertEqual(box.volume, 30)
        box.volume = 5; a.heard("Lautstärke 35"); await until("gerechnet von der Box aus") { box.volume == 10 }; XCTAssertEqual(a.now.volume, 10)          // the screen still believed 30
        for _ in 0..<20 { a.louder(5) }; await wait(0.3); XCTAssertLessThanOrEqual(box.volume, 20); await wait(1.5); XCTAssertLessThanOrEqual(box.volume, 30); let l = ups().filter { $0.0 > 0 }; for (_, t) in l { XCTAssertLessThanOrEqual(l.filter { $0.1 >= t && $0.1.timeIntervalSince(t) < 0.45 }.reduce(0) { $0 + $1.0 }, 10) }
        box.volume = 20; box.clear(); _ = egg.render(); let p = { (d: CGFloat) in at(190, d) }; egg.touch(.began(p(45))); await wait(0.3); XCTAssertTrue(ups().isEmpty)                    // laid on far up the ring: nothing
        for d in stride(from: CGFloat(45), through: 130, by: 5) { egg.touch(.moved(p(d))) }; egg.touch(.ended(p(130))); await wait(1.2); XCTAssertLessThanOrEqual(box.volume, 30); XCTAssertGreaterThan(box.volume, 20)          // a flick over a third of the ring
        let v = box.volume; egg.touch(.began(p(45))); for d in stride(from: CGFloat(45), through: -60, by: -5) { egg.touch(.moved(p(d))) }; egg.touch(.ended(p(-60))); await until("leiser geht sofort") { box.volume <= max(0, v - 30) }
        XCTAssertTrue(box.sent("SetGroupVolume").isEmpty); XCTAssertEqual(box.sent("SnapshotGroupVolume").count, ups().count)
    }
    func testFailedStepIsNotRepeated() async {
        let a = await ready(); box.raw["SetRelativeGroupVolume"] = (500, "<s:Envelope xmlns:s=\"x\"><s:Body><s:Fault><detail><UPnPError><errorCode>402</errorCode></UPnPError></detail></s:Fault></s:Body></s:Envelope>"); a.louder(5); await wait(1.5); XCTAssertEqual(box.sent("SetRelativeGroupVolume"), ["5"]); XCTAssertEqual(box.volume, 20); XCTAssertEqual(a.now.volume, 20)
    }
    func testRooms() async {
        box.groups = FakeBox.zones(FakeBox.group("RINCON_A", "127.0.0.1", ["Küche"]) + FakeBox.group("RINCON_B", "127.0.0.1", ["Stube", "Balkon"]) + FakeBox.group("RINCON_C", "192.168.77.77", ["Nachbar"]))
        egg.command("Boxen leiser"); let a = egg.top as! Speakers; await until("Auswahl") { a.state == .rooms }; XCTAssertEqual(a.groups.map(\.name), ["Küche", "Stube + 1"]); XCTAssertTrue(box.sent("SetRelativeGroupVolume").isEmpty)
        a.next(); a.press(); XCTAssertEqual(a.g?.id, "RINCON_B"); await until("der Wunsch gilt noch") { box.volume == 15 }; XCTAssertTrue(a.back()); XCTAssertTrue(a.state == .rooms); a.heard("Küche"); XCTAssertEqual(a.g?.id, "RINCON_A")
        egg.home(); egg.command("Boxen in der Stube leiser"); let b = egg.top as! Speakers; await until("Stube") { b.g?.id == "RINCON_B" && box.volume == 10 }; egg.home(); egg.open("speakers"); let c = egg.top as! Speakers; await until("weiss den Raum noch") { c.g?.id == "RINCON_B" }; XCTAssertFalse(c.back() && c.state == .play)
    }
    /// The system asks for the local network while the search already runs: «allow» must take the message away again.
    func testAllowedLate() { Sonos.fixed = nil; let a = Speakers(egg); a.heardOf(denied: true); XCTAssertTrue(a.state == .denied); a.heardOf(denied: false); XCTAssertTrue(a.state == .search); a.state = .play; a.heardOf(denied: false); XCTAssertTrue(a.state == .play) }
    func testTrouble() async {
        box.raw["GetZoneGroupState"] = (403, ""); egg.open("speakers"); let a = egg.top as! Speakers; await until("zu") { a.state == .none }; XCTAssertTrue(a.gist!.contains("UPnP")); box.raw["GetZoneGroupState"] = (200, String(repeating: "x", count: Sonos.most + 10)); a.press(); await until("zu gross") { a.state == .none }
        box.raw["GetZoneGroupState"] = (302, ""); a.press(); await until("keine Umleitung") { a.state == .none }; box.raw = [:]; a.press(); await until("geht wieder") { a.loaded }; box.raw["Play"] = (500, "<e><errorCode>701</errorCode></e>"); a.press(); await wait(0.5); XCTAssertFalse(a.now.on)
        egg.net.mode = .lte; egg.step(); await until("Mobilfunk") { a.state == .offline }; let n = box.log.count; await wait(0.5); XCTAssertEqual(box.log.count, n); a.press(); await until("WLAN") { a.loaded }; box.stop(); await until("weg", 15) { !a.trouble.isEmpty }; XCTAssertEqual(a.trouble, "Box nicht erreichbar")
        egg.home(); Sonos.fixed = ["192.168.1.1", "8.8.8.8"]; egg.open("speakers"); let b = egg.top as! Speakers; await until("nichts gefunden", 9) { b.state == .none }
    }
    /// Finding by Bonjour, with a service name of its own on the loopback interface: real speakers cannot turn up.
    func testFinding() async throws {
        let other = FakeBox(); _ = try await other.start(service: "_zitroprobe._tcp"); defer { other.stop() }; let f = Finder("_zitroprobe._tcp", loop: true); XCTAssertTrue(f.may); f.start(); defer { f.stop() }; let t = Date(); while f.hosts.isEmpty, -t.timeIntervalSinceNow < 8 { try await Task.sleep(for: .milliseconds(50)) }; print("LIVE Bonjour (Probe): \(f.hosts)"); XCTAssertEqual(f.hosts, ["127.0.0.1"])
    }
    func testShots() async throws {
        guard let out = ProcessInfo.processInfo.environment["SHOTS"] else { throw XCTSkip("kein Ordner") }
        func shot(_ n: String) throws { egg.dirty = true; try UIImage(cgImage: egg.render()!).pngData()!.write(to: URL(fileURLWithPath: "\(out)/boxen-\(n).png")) }
        func show(_ f: (Speakers) -> Void, _ n: String) throws { let a = Speakers.sample(egg); f(a); egg.home(); egg.open(a); try shot(n); egg.home() }
        try show({ _ in }, "1-spielt"); try show({ $0.now = .init(on: false, volume: 0) }, "2-nichts"); try show({ $0.now = .init(on: true, title: "Klavierkonzert Nr. 21 in C-Dur, Köchelverzeichnis 467, Andante", by: "Symphonieorchester des Bayerischen Rundfunks", volume: 100, mute: true); $0.g = .init(id: "x", ip: "", rooms: ["Kinderzimmer Obergeschoss", "b", "c"]) }, "3-lang"); try show({ $0.trouble = "Box nicht erreichbar" }, "4-weg")
        try show({ $0.state = .rooms; $0.sel = 1 }, "5-raeume"); try show({ $0.state = .rooms; $0.sel = 5; $0.groups = ["Bad", "Büro", "Esszimmer", "Garten", "Schlafzimmer Eltern im Dachgeschoss", "Küche", "Stube"].map { .init(id: $0, ip: "", rooms: [$0]) } }, "6-viele"); try show({ $0.state = .search }, "7-sucht"); try show({ $0.state = .none }, "8-keine"); try show({ $0.state = .denied }, "9-verboten"); try show({ $0.state = .offline }, "10-mobilfunk")
        try show({ $0.state = .none; $0.trouble = "Die Box nimmt keine Befehle an. Vielleicht ist UPnP in der Sonos-App aus." }, "11-upnp"); let a = await ready(); try shot("12-probebox"); egg.lay(Wheel(egg, "Küche", a.more(nil).acts)); try shot("13-rad"); egg.lay(nil); egg.worn = true; try shot("14-hals"); a.state = .rooms; try shot("15-hals-raeume"); egg.worn = false
    }
}

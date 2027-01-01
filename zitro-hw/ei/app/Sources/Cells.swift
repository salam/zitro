import UIKit
import CoreLocation
import MapKit

/// Where the egg is, told by the cell towers alone: the modem planned for it has no GPS. iOS shows no app which cells the iPhone hears, so the
/// first half of this file plays the radio: from the iPhone's real place and the real antennas of the federal register (BAKOM) it works out what
/// the egg's modem would hear. The second half knows only that, as a server for the egg would, and has to make a place of it.
struct Mast: Codable, Equatable { let lat: Double, lon: Double, power: Double; var place: CLLocation { CLLocation(latitude: lat, longitude: lon) } }
struct Cell4G: Codable { let mast: Mast, dBm: Double }
struct Fix: Codable {
    var lat: Double, lon: Double, radius: Double, at: Date, cells: [Cell4G], rough = false
    var place: CLLocation { CLLocation(coordinate: .init(latitude: lat, longitude: lon), altitude: 0, horizontalAccuracy: radius, verticalAccuracy: -1, timestamp: at) }
}

@MainActor enum Cells {
    static let nets = ["Swisscom", "Sunrise", "Salt"]
    /// Whose SIM is in the egg: it hears only that network.
    static var net: String { get { Store.get("simNet", "Swisscom") } set { Store.set("simNet", newValue); tiles = [:] } }

    // ---- the played radio (knows the real place)
    /// Loss in a town at 2 GHz (3GPP macro cell); what one reference signal of a 20 MHz cell gets of the power.
    static func loss(_ m: Double) -> Double { 128.1 + 37.6 * log10(max(30, m) / 1000) }
    static let share = 31.0
    /// Houses, hills, the direction of the antenna: 7 dB up or down, always the same for one antenna and one 100 m field, so that the place does not jump.
    nonisolated static func shade(_ m: Mast, _ p: CLLocation) -> Double {
        var h: UInt64 = 14_695_981_039_346_656_037; for v in [m.lat * 1e5, m.lon * 1e5, (p.coordinate.latitude * 1000).rounded(), (p.coordinate.longitude * 700).rounded()] { h = (h ^ UInt64(bitPattern: Int64(v))) &* 1_099_511_628_211; h ^= h >> 29 }
        let a = Double(h & 0xFFFFF) / 1_048_576, b = Double(h >> 24 & 0xFFFFF) / 1_048_576; return 7 * sqrt(-2 * log(max(a, 1e-6))) * cos(2 * .pi * b)
    }
    /// The own cell first, then up to five neighbours, as strong as the modem still reports them.
    static func hear(_ p: CLLocation, _ l: [Mast]) -> [Cell4G] {
        let all = l.map { Cell4G(mast: $0, dBm: $0.power - share - loss($0.place.distance(from: p)) + shade($0, p)) }.filter { $0.dBm > -120 }.sorted { $0.dBm > $1.dBm }
        return Array(all.prefix(6)).filter { $0.dBm > all[0].dBm - 20 }
    }

    // ---- the place (knows only the cells)
    /// The strength gives a rough distance, and the antennas pull the more the nearer they seem. That is no triangulation: LTE gives the modem no
    /// running times of the neighbours. The radius holds the real place in about four of five cases (tried with real antennas from Zürich to Graubünden).
    static func locate(_ c: [Cell4G], at: Date = Date()) -> Fix? {
        guard !c.isEmpty else { return nil }; let d = c.map { 1000 * pow(10, (64 - share - 128.1 - $0.dBm) / 37.6) }, w = d.map { pow($0, -1.5) }, all = w.reduce(0, +)
        return Fix(lat: zip(c, w).reduce(0) { $0 + $1.0.mast.lat * $1.1 } / all, lon: zip(c, w).reduce(0) { $0 + $1.0.mast.lon * $1.1 } / all, radius: max(150, d.min()! * 1.7), at: at, cells: c)
    }

    // ---- the register
    private static var tiles: [String: [Mast]] = [:]
    static func masts(_ d: Data, _ net: String) -> (all: Int, mine: [Mast]) {
        let l = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["results"] as? [[String: Any]] ?? []
        return (l.count, l.compactMap { x in
            guard let p = x["properties"] as? [String: Any], (p["station"] as? String ?? "").hasPrefix(net), (p["techno_de"] as? String ?? "").contains("4G"), (p["typ_de"] as? String ?? "").hasPrefix("Outdoor"), let c = ((x["geometry"] as? [String: Any])?["coordinates"] as? [[Double]])?.first, c.count > 1 else { return nil }
            let k = p["power_de"] as? String ?? ""; return Mast(lat: c[1], lon: c[0], power: k.contains("sehr klein") ? 33 : k.contains("klein") ? 54 : k.contains("mittel") ? 64 : 67) })
    }
    /// Antennas around a place that is rounded to about 2 km. This is the iPhone playing the world, so the egg does not pay for it.
    private static func around(_ p: CLLocation, wide: Bool) async throws -> [Mast] {
        let g = wide ? 0.1 : 0.02, x = (p.coordinate.longitude / g).rounded() * g, y = (p.coordinate.latitude / g).rounded() * g, dx = wide ? 0.25 : 0.06, dy = wide ? 0.16 : 0.04, k = String(format: "%@ %.2f %.2f %@", net, x, y, wide ? "w" : "n"); if let t = tiles[k] { return t }
        var l: [Mast] = [], n = 200, off = 0; let who = net                      // a page at a time
        while n == 200, off < 3000 {
            let q = String(format: "geometryType=esriGeometryEnvelope&geometry=%.3f,%.3f,%.3f,%.3f&sr=4326&layers=all:ch.bakom.standorte-mobilfunkanlagen&tolerance=0&mapExtent=0,0,1,1&imageDisplay=1,1,96&returnGeometry=true&geometryFormat=geojson&lang=de&limit=200&offset=%d", locale: Locale(identifier: "en_US_POSIX"), x - dx, y - dy, x + dx, y + dy, off)
            let (d, a) = try await URLSession.shared.data(for: URLRequest(url: URL(string: "https://api3.geo.admin.ch/rest/services/all/MapServer/identify?" + q)!, timeoutInterval: 15)); guard (a as? HTTPURLResponse)?.statusCode == 200 else { throw EggError.server((a as? HTTPURLResponse)?.statusCode ?? 0) }
            let m = masts(d, who); l += m.mine; n = m.all; off += 200
        }
        if who == net { tiles[k] = l; if tiles.count > 8 { tiles = [k: l] } }; return l
    }
    static func fix(_ p: CLLocation) async throws -> Fix? {
        var c = hear(p, try await around(p, wide: false)); if c.count < 4 { c = hear(p, try await around(p, wide: true)) }; return locate(c)
    }
}

/// A street map and the place in its middle: the one zitro.spot draws for the real egg, in the look of the Swiss national map (docs/EGG_LOCATION.md).
/// Apple's map stands in abroad, without the key or when the server is silent.
struct Plan { let image: UIImage, at: CGPoint, lat: Double, lon: Double, metres: Double, swiss: Bool
    static let server = "https://zitro.spot/api/map.php", closest = 40.0 / 118, widest = 20_000.0 / 118       // metres for one pixel
    static var key: String? { Secret.get("eggKey") }
    /// Where the server has tiles without holes, as in map_lib.php.
    static func covers(_ p: CLLocationCoordinate2D) -> Bool { p.latitude >= 45.7 && p.latitude <= 47.95 && p.longitude >= 5.8 && p.longitude <= 10.65 }
    @MainActor static func make(_ p: CLLocationCoordinate2D, metres: Double) async throws -> Plan { let m = max(closest, min(widest, metres)); 
        if let k = key, covers(p) { for i in 0..<3 { do { return try await drawn(p, m, k) } catch EggError.server(503) where i < 2 { try await Task.sleep(for: .milliseconds(1500)) } catch { break } } }      // the host says «busy» now and then, and is not a moment later
        return try await apple(p, m)
    }
    static func drawn(_ p: CLLocationCoordinate2D, _ metres: Double, _ key: String) async throws -> Plan {
        var q = URLRequest(url: URL(string: server)!, timeoutInterval: 15); q.httpMethod = "POST"; q.setValue(key, forHTTPHeaderField: "X-Zitro-Egg"); q.setValue("application/json", forHTTPHeaderField: "Content-Type")
        q.httpBody = try JSONSerialization.data(withJSONObject: ["lat": p.latitude, "lon": p.longitude, "radius": metres * 118, "y": 233]); let (d, a) = try await URLSession.shared.data(for: q), h = a as? HTTPURLResponse
        guard h?.statusCode == 200, let i = UIImage(data: d), let m = Double(h?.value(forHTTPHeaderField: "X-Metres-Per-Pixel") ?? ""), m > 0 else { throw EggError.server(h?.statusCode ?? 0) }
        return Plan(image: i, at: CGPoint(x: 233, y: 233), lat: p.latitude, lon: p.longitude, metres: m, swiss: true)
    }
    @MainActor private static func apple(_ p: CLLocationCoordinate2D, _ m: Double) async throws -> Plan {
        let o = MKMapSnapshotter.Options(); o.size = CGSize(width: 466, height: 580); o.traitCollection = UITraitCollection { $0.displayScale = 1; $0.userInterfaceStyle = .light }
        o.region = MKCoordinateRegion(center: p, latitudinalMeters: m * 580, longitudinalMeters: m * 466); let c = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default); c.pointOfInterestFilter = .excludingAll; o.preferredConfiguration = c
        let s = try await MKMapSnapshotter(options: o).start(), a = s.point(for: p), b = s.point(for: CLLocationCoordinate2D(latitude: p.latitude + 100 / 110_574, longitude: p.longitude)); return Plan(image: s.image, at: a, lat: p.latitude, lon: p.longitude, metres: 100 / (a.y - b.y), swiss: false)
    }
}

/// «Wo bin ich?»: what the towers say on a map, with the honest circle around it and the address nearest to its middle. Two fingers, the slider on the rim or two taps
/// zoom, out to the globe and on to the planets.
final class Where: App {
    var fix: Fix?, street = "", town = "", stops: [String] = [], page = 0, busy = false, demo = false
    private(set) lazy var zoom = Zoom(egg)
    /// A neighbouring antenna: violet, which the map has nowhere.
    static let mast = rgb(142, 52, 178)
    var plan: Plan? { zoom.shots.last }
    private var worn = false, grab = 0, from = CGPoint.zero, last = CGPoint.zero, apart = 1.0, slid = false, lastTap = (Date.distantPast, CGPoint.zero)
    override var fps: Double { page == 0 && zoom.moving ? 30 : busy || zoom.loading ? 6 : 1 }
    override func open() { if !demo, !Egg.testing { load() } }
    override func tick() { if page == 0 { if worn != egg.worn { worn = egg.worn; if fix != nil { let a = zoom.away; zoom.home = start; if !a { zoom.goHome(start, fly: false) } } }; let m = zoom.moving; zoom.step(); if m { egg.dirty = true } } }
    /// The view that opens: the circle fills half the screen and the place leaves room for the address.
    var start: Zoom.Cam { guard let f = fix else { return Zoom.Cam() }; let m = max(40, min(20_000, f.radius)) / 118; return Zoom.Cam(lat: f.lat + (spot - 233) * m / Gaze.earth * 180 / .pi, lon: f.lon, z: Zoom.level(m)) }
    /// A new place: the view follows, unless the user is elsewhere.
    func found(_ f: Fix) { fix = f; worn = egg.worn; let a = zoom.away; zoom.home = start; if !a { zoom.goHome(start, fly: false) } }
    private func load() {
        busy = true; run { [self] in defer { busy = false }; let l = await egg.place.here(fresh: true); guard !egg.place.denied else { throw EggError.blocked }; fix = egg.place.gps ? Fix(lat: l.coordinate.latitude, lon: l.coordinate.longitude, radius: max(10, l.horizontalAccuracy), at: Date(), cells: []) : egg.place.fix; guard let f = fix else { throw EggError.offline }; found(f); let m = (try? await MKReverseGeocodingRequest(location: CLLocation(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude))?.mapItems)?.first      // the bare point: told the accuracy, Apple leaves the house number out
            town = m?.addressRepresentations?.cityName ?? "Hier"; street = Self.street(m?.address?.shortAddress, town)
            let j = try await egg.net.json("https://transport.opendata.ch/v1/locations?type=station&x=\((l.coordinate.latitude * 1000).rounded() / 1000)&y=\((l.coordinate.longitude * 1000).rounded() / 1000)", asText: 400)
            stops = (j["stations"] as? [[String: Any]] ?? []).filter { $0["id"] is String }.compactMap { $0["name"] as? String } }
    }
    static func far(_ m: Double) -> String { m < 100 ? "\(Int(m)) m" : m >= 950 ? String(format: m < 9500 ? "%.1f km" : "%.0f km", locale: Locale(identifier: "de_CH"), m / 1000) : "\(Int((m / 50).rounded()) * 50) m" }
    static func ago(_ d: Date) -> String { let m = Int(-d.timeIntervalSinceNow / 60); return m < 2 ? "" : m < 60 ? "vor \(m) min" : "vor \(m / 60) h" }
    /// «Bahnhofstrasse 43, Aarau» without the town.
    static func street(_ a: String?, _ town: String) -> String { let s = (a ?? "").components(separatedBy: ",")[0].trimmingCharacters(in: .whitespaces); return s == town ? "" : s }
    /// The nearest address is only as good as the circle: beyond 50 m it is a hint, not the place.
    var address: String { street.isEmpty ? town : (fix?.radius ?? 0) > 50 ? "nahe \(street)" : street }
    var middle: String { guard let f = fix else { return "" }; return String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"), f.lat, f.lon) }
    var line: String { guard let f = fix else { return "" }; return "\(street.isEmpty ? "" : address + ", ")\(town), auf etwa \(Self.far(f.radius)) genau" }
    override func draw(_ s: Canvas) {
        if page == 0, zoom.free { chart(s); return }
        guard let f = fix else { s.emo(233, 150, "📍", 70); s.para(busy ? "Funkzellen hören …" : egg.place.denied ? "Das iPhone gibt den Ort nicht frei." : "Noch kein Ort. Knopf drücken.", 32, C.white, 500, y: 240); s.tabs(next: false); return }
        switch page { case 1: map(s, f); case 2: list(s, f); case 3: near(s); default: chart(s); return }; s.tabs(next: true)
    }
    /// Where the place lies on the screen; around the neck the address is at the top.
    private var spot: CGFloat { egg.worn ? 268 : 196 }
    private func chart(_ s: Canvas) {
        let g = zoom.gaze, away = zoom.away, top: CGFloat = egg.worn ? 60 : 322, box = CGRect(x: 75, y: top, width: 316, height: 82); let me = fix.flatMap { g.screen($0.lat, $0.lon) }; zoom.draw(s, taken: [box] + (me.map { [CGRect(x: $0.x - 13, y: $0.y - 4, width: 26, height: 17)] } ?? []))
        if let f = fix, zoom.cam.body == .earth, g.r > 110, zoom.cam.z < Zoom.leaves, let o = g.screen(f.lat, f.lon) {
            let r = f.radius / g.metres
            if r > 15, r < 900 { s.dot(o, r, C.btn.withAlphaComponent(0.20)); s.arc(r, 0, 360, C.btn, 3, centre: o) }
            // the antennas the place was worked out from: small, and gone before they melt into one spot
            if r > 12 { for (i, c) in f.cells.enumerated().reversed() { guard let p = g.screen(c.mast.lat, c.mast.lon), hypot(p.x - 233, p.y - 233) < 240 else { continue }; s.dot(p, i == 0 ? 11 : 8.5, C.white); if i == 0 { s.dot(p, 9.5, C.ink) }; s.dot(p, i == 0 ? 7 : 6, i == 0 ? C.acc : Self.mast) } }
            s.dot(o, 13, C.white); s.dot(o, 9, C.btn)
        }
        func sign(_ a: String, _ b: String) { s.rect(box.minX, box.minY, box.maxX, box.maxY, UIColor(white: 0, alpha: 0.78), 24); s.text(233, top + 34, a, 30, C.white, 600, fit: 290); s.text(233, top + 68, b, 26, C.acc, 600, fit: 280) }
        if !away, let f = fix { let t = Self.ago(f.at); sign(address.isEmpty ? "Hier" : address, (street.isEmpty ? "" : town + "  ") + (f.rough ? "grob " : "") + "± \(Self.far(f.radius))" + (t.isEmpty ? "" : ", \(t)")) }
        else if zoom.inSpace { let y: CGFloat = egg.worn ? 54 : 374; s.rect(143, y, 323, y + 36, UIColor(white: 0, alpha: 0.7), 18); s.text(233, y + 26, "Planeten heute", 24, C.acc, 600) }
        else if g.r < 233 { sign(zoom.cam.body.name, zoom.cam.body.line(zoom.now)) }
        let a = arc; s.arc(221, a, a + 52, UIColor(white: 0, alpha: 0.45), 13); s.arc(219, a, a + 52, rgb(150, 156, 168), 9); s.dot(at(214.5, a + 52 * (1 - zoom.part)), 15, C.ink); s.dot(at(214.5, a + 52 * (1 - zoom.part)), 13, C.acc); s.tabs(next: true)
    }
    /// The slider: closest at its upper end. Worn, the next button lies further down.
    private var arc: CGFloat { egg.worn ? 56 : 72 }
    private func angle(_ p: CGPoint) -> CGFloat { atan2(p.x - 233, 233 - p.y) * 180 / .pi }
    private var live: Bool { page == 0 && (fix != nil || zoom.free) }
    override func drag(_ d: Drag) -> Bool {
        guard live else { return false }
        switch d {
        case .began(let p): from = p; last = p; slid = false; let a = angle(p); grab = hypot(p.x - 233, p.y - 233) > 178 && a > arc - 9 && a < arc + 61 ? 1 : 2
        case .moved(let p): if hypot(p.x - from.x, p.y - from.y) > 12, !slid { slid = true; last = p }; guard slid || grab == 1 else { return true }; zoom.touch(true); if grab == 1 { zoom.part = max(0, min(1, 1 - (angle(p) - arc) / 52)) } else if grab == 2 { zoom.pan(p.x - last.x, p.y - last.y) }; last = p
        case .ended(let p): let g = grab; grab = 0; zoom.touch(false); if slid { return true }; if g == 1 { zoom.part = max(0, min(1, 1 - (angle(p) - arc) / 52)); return true }; if g == 2 { tapped(p) }
        }
        return true
    }
    /// The finger stayed and became a long touch.
    override func drop() { grab = 0; zoom.touch(false) }
    private func tapped(_ p: CGPoint) {
        if let (b, q, r) = zoom.other, hypot(p.x - q.x, p.y - q.y) < max(34, r + 12) { zoom.fly(.body(b)); return }
        if zoom.inSpace { if let b = zoom.nearest(p, within: 34) { zoom.fly(.body(b)) }; return }
        let two = -lastTap.0.timeIntervalSinceNow < 0.4 && hypot(p.x - lastTap.1.x, p.y - lastTap.1.y) < 50; lastTap = (two ? .distantPast : Date(), p); if two { zoom.zoom(-2, at: p) }
    }
    /// Two fingers: what lies between them stays there, and the zoom runs a little ahead of the fingers, or it would take ten pinches to the globe.
    override func pinch(_ d: Pinch) -> Bool {
        guard live else { return false }
        switch d { case .began(let m, let w): grab = 0; last = m; apart = max(20, w); zoom.touch(true); case .moved(let m, let w): zoom.touch(true); zoom.zoom(-1.6 * log2(max(20, w) / apart), at: last, to: m); last = m; apart = max(20, w); case .ended: zoom.touch(false) }
        return true
    }
    /// The heard towers around the estimate.
    private func map(_ s: Canvas, _ f: Fix) {
        let here = f.place, far = f.cells.map { $0.mast.place.distance(from: here) }.max() ?? 0, k = 150 / max(f.radius * 1.15, min(far, f.radius * 2.6)), o = CGPoint(x: 233, y: 224), r = f.radius * k
        func pt(_ m: Mast) -> CGPoint { let dx = (m.lon - f.lon) * 111_320 * cos(f.lat * .pi / 180) * k, dy = (m.lat - f.lat) * 110_574 * k, l = hypot(dx, dy), q = l > 168 ? 168 / l : 1; return CGPoint(x: o.x + dx * q, y: o.y - dy * q) }
        s.dot(o, r, C.btn.withAlphaComponent(0.30)); s.arc(r, 0, 360, C.btn, 2, centre: o)
        for (i, c) in f.cells.enumerated().reversed() { let p = pt(c.mast); s.line([o, p], i == 0 ? C.acc : C.grey, i == 0 ? 3 : 1.5); s.poly([CGPoint(x: p.x, y: p.y - 13), CGPoint(x: p.x - 9, y: p.y + 9), CGPoint(x: p.x + 9, y: p.y + 9)], i == 0 ? C.acc : C.sub) }
        s.dot(o, 9, C.white); s.dot(o, 6, C.btn)
        s.rect(233 - 150, 60, 233 + 150, 100, UIColor(white: 0, alpha: 0.6), 18); s.text(233, 91, town, 31, C.white, 600, fit: 280)
        s.rect(233 - 140, 366, 233 + 140, 402, UIColor(white: 0, alpha: 0.7), 16); let t = Self.ago(f.at); s.text(233, 393, (f.rough ? "grob, " : "") + "± \(Self.far(f.radius))" + (t.isEmpty ? "" : ", \(t)"), 27, C.acc, 600, fit: 260)
    }
    private func list(_ s: Canvas, _ f: Fix) {
        s.text(233, 88, "Gehörte Zellen", 26, C.sub, 400); if f.cells.isEmpty { s.para(egg.place.gps ? "Der Ort kommt vom GPS." : "Hier kennt das Verzeichnis keine Antennen. Es gilt nur für die Schweiz.", 30, C.white, y: 200); return }
        for (i, c) in f.cells.prefix(5).enumerated() { let y = 142 + CGFloat(i) * 52; s.text(76, y, i == 0 ? "Eigene" : "Nachbar \(i)", 28, i == 0 ? C.acc : C.white, 500, .left); s.text(312, y, "\(Int(c.dBm)) dBm".replacingOccurrences(of: "-", with: "−"), 23, C.sub, 400, .right); s.text(404, y, Self.far(c.mast.place.distance(from: f.place)), 28, C.white, 500, .right) }
        s.text(233, 394, "Abstand zum Zentrum", 20, C.sub, 400); s.text(233, 420, middle, 20, C.sub, 400)
    }
    private func near(_ s: Canvas) {
        s.text(233, 88, "Haltestellen", 26, C.sub, 400); if stops.isEmpty { s.para("Keine gefunden", 30, C.white, y: 220); return }
        for (i, n) in stops.prefix(4).enumerated() { let y = 160 + CGFloat(i) * 62; s.rect(60, y - 38, 406, y + 16, C.dark, 26); s.text(233, y, n, 28, C.white, 500, fit: 310); s.hit(CGRect(x: 60, y: y - 40, width: 346, height: 60), id: i) { [egg] in let d = Departures(egg); d.stop = n; egg.open(d, id: "departures") } }
    }
    override func next() { page = (page + 1) % 4 }
    override func back() -> Bool { guard page == 0, zoom.away, zoom.home != nil else { return false }; zoom.fly(start, free: false); return true }
    override func press() { if page == 0, zoom.free, zoom.inSpace || zoom.gaze.r < 233 { if egg.sound.speaking { egg.sound.stopTalk(); return }; egg.sound.say(zoom.inSpace ? "Das sind die acht Planeten, so wie sie heute um die Sonne stehen. Grössen und Abstände sind nicht massstäblich. Tippe auf einen." : zoom.cam.body.speech(zoom.now)); return }; if fix == nil { if !busy { load() } } else { egg.sound.say("Du bist ungefähr hier: \(line).") } }
    override func more(_ i: Int?) -> More {
        if page == 0, zoom.free, zoom.away { return More(title: zoom.inSpace ? "Sonnensystem" : zoom.cam.body.name, acts: [Act("📍", "Zu mir") { [self] in if fix == nil { load() } else { zoom.fly(start, free: false) } }, Act("🌍", "Weltkugel") { [self] in zoom.fly(.globe) }, Act("🪐", "Planeten") { [self] in zoom.fly(.planets) }], common: false) }
        return More(title: town.isEmpty ? "Ort" : town, acts: [Act("🔄", "Neu suchen") { [self] in page = 0; load() }, Act("🌍", "Weltkugel") { [self] in page = 0; zoom.fly(.globe) }, Act("🪐", "Planeten") { [self] in page = 0; zoom.fly(.planets) }], text: line)
    }
    override func heard(_ t: String) {
        let q = t.lowercased(); if let w = Body.wish(t) { page = 0; zoom.fly(w); return }
        if live, q.firstMatch(of: /^(näher|zoom rein|rein ?zoomen|grösser|größer)/) != nil { zoom.zoom(-2, at: CGPoint(x: 233, y: 233)); return }; if live, q.firstMatch(of: /^(weiter weg|zoom raus|raus ?zoomen|kleiner)/) != nil { zoom.zoom(2, at: CGPoint(x: 233, y: 233)); return }
        if fix != nil, q.contains("wo bin ich") || q.contains("zu mir") { page = 0; zoom.fly(start, free: false); return }; super.heard(t)
    }
}

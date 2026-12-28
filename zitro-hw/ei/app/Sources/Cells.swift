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

/// «Wo bin ich?»: what the towers say, with the honest circle around it.
final class Where: App {
    var fix: Fix?, town = "", stops: [String] = [], page = 0, busy = false, demo = false
    override var fps: Double { busy ? 6 : 1 }
    override func open() { if !demo, !Egg.testing { load() } }
    private func load() {
        busy = true; run { [self] in defer { busy = false }; let l = await egg.place.here(fresh: true); guard !egg.place.denied else { throw EggError.blocked }; fix = egg.place.gps ? Fix(lat: l.coordinate.latitude, lon: l.coordinate.longitude, radius: max(10, l.horizontalAccuracy), at: Date(), cells: []) : egg.place.fix; guard fix != nil else { throw EggError.offline }; town = await Weather.town(l)
            let j = try await egg.net.json("https://transport.opendata.ch/v1/locations?type=station&x=\((l.coordinate.latitude * 1000).rounded() / 1000)&y=\((l.coordinate.longitude * 1000).rounded() / 1000)", asText: 400)
            stops = (j["stations"] as? [[String: Any]] ?? []).filter { $0["id"] is String }.compactMap { $0["name"] as? String } }
    }
    static func far(_ m: Double) -> String { m < 100 ? "\(Int(m)) m" : m >= 950 ? String(format: m < 9500 ? "%.1f km" : "%.0f km", locale: Locale(identifier: "de_CH"), m / 1000) : "\(Int((m / 50).rounded()) * 50) m" }
    static func ago(_ d: Date) -> String { let m = Int(-d.timeIntervalSinceNow / 60); return m < 2 ? "" : m < 60 ? "vor \(m) min" : "vor \(m / 60) h" }
    var line: String { guard let f = fix else { return "" }; return "\(town), auf etwa \(Self.far(f.radius)) genau" }
    override func draw(_ s: Canvas) {
        guard let f = fix else { s.emo(233, 150, "📍", 70); s.para(busy ? "Funkzellen hören …" : egg.place.denied ? "Das iPhone gibt den Ort nicht frei." : "Noch kein Ort. Knopf drücken.", 32, C.white, 500, y: 240); s.tabs(next: false); return }
        switch page { case 1: list(s, f); case 2: near(s); default: map(s, f) }; s.tabs(next: true)
    }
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
        s.text(233, 400, "Abstand zum geschätzten Ort", 20, C.sub, 400)
    }
    private func near(_ s: Canvas) {
        s.text(233, 88, "Haltestellen", 26, C.sub, 400); if stops.isEmpty { s.para("Keine gefunden", 30, C.white, y: 220); return }
        for (i, n) in stops.prefix(4).enumerated() { let y = 160 + CGFloat(i) * 62; s.rect(60, y - 38, 406, y + 16, C.dark, 26); s.text(233, y, n, 28, C.white, 500, fit: 310); s.hit(CGRect(x: 60, y: y - 40, width: 346, height: 60), id: i) { [egg] in let d = Departures(egg); d.stop = n; egg.open(d, id: "departures") } }
    }
    override func next() { page = (page + 1) % 3 }
    override func press() { if fix == nil { if !busy { load() } } else { egg.sound.say("Du bist ungefähr hier: \(line).") } }
    override func more(_ i: Int?) -> More { More(title: town.isEmpty ? "Ort" : town, acts: [Act("🔄", "Neu suchen") { [self] in page = 0; load() }, Act("🚉", "Haltestellen") { [self] in page = 2 }, Act("📶", "Zellen") { [self] in page = 1 }], text: line) }
}

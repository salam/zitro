import CoreLocation
import UIKit

/// One thing on a map. `id` stays the same when the list is sorted anew; `mark`: a number or letter in place of the picture.
struct Pin: Equatable { var id: String, lat: Double, lon: Double, emoji = "📍", mark: String? = nil, name = "", line = "", color = C.key; var place: CLLocation { CLLocation(latitude: lat, longitude: lon) } }

/// The map as a part that any program can use: pins, the own place with its circle, a field for the chosen pin, one finger moves, two fingers zoom.
/// A program hands it out as `mapView` while its map is on the screen, fills it with `show` and draws it with `draw`; the egg does the rest.
/// A program without a page for it opens `MapPage`. «Ort» has its own, out to the planets.
@MainActor final class MapView {
    unowned let egg: Egg
    private(set) lazy var zoom = Zoom(egg)
    /// `me`: the own place, with a dot; `focus`: where somebody searched instead, which only counts for the view.
    private(set) var pins: [Pin] = [], me: CLLocationCoordinate2D?, focus: CLLocationCoordinate2D?, rough = 0.0
    /// The chosen pin, drawn big and named in the field.
    private(set) var pick: String?
    /// With a field for the chosen pin; without one a touch on a pin is all there is, and everything is fitted to the whole glass.
    let field: Bool
    /// What stands in the field while nothing is chosen, and the small line for the source.
    var hint = "Tippe auf einen Punkt", note = "", noteColor = C.sub
    /// A touch on a pin (true: done, nothing is chosen), and one on the field or once more on the chosen pin.
    var onPin: ((String) -> Bool)?, onField: ((String) -> Void)?
    private var aim: Aim = .none, worn = false, spots: [(id: String, at: CGPoint, on: Bool)] = []
    private enum Aim: Equatable { case none, all, one(String) }
    private var from = CGPoint.zero, last = CGPoint.zero, slid = false, apart = 1.0, lastTap = (Date.distantPast, CGPoint.zero)
    init(_ e: Egg, field f: Bool = true) { egg = e; field = f; worn = e.worn }

    var chosen: Pin? { pick.flatMap { p in pins.first { $0.id == p } } }
    var fps: Double { zoom.moving ? 30 : zoom.loading ? 6 : 1 }
    /// Where the pins were drawn, in the order of the list.
    var drawn: [CGPoint] { pins.compactMap { p in spots.first { $0.id == p.id }?.at } }

    // ---- what is on it
    /// Everything anew; the view only follows when other things are on it or the own place has left it, and never while somebody looks elsewhere.
    func show(_ l: [Pin], me m: CLLocationCoordinate2D?, rough r: Double = 0, focus f: CLLocationCoordinate2D? = nil) {
        focus = f; let other = Set(l.map(\.id)) != Set(pins.map(\.id)); pins = l; me = m; rough = r; if let p = pick, !l.contains(where: { $0.id == p }) { pick = nil; if aim == .one(p) { aim = .none } }
        let gone = m.flatMap { zoom.gaze.screen($0.latitude, $0.longitude) }.map { hypot($0.x - 233, $0.y - 233) > 205 } ?? (m != nil); if aim == .none || aim == .all && (other || gone) && !zoom.away { fit() }
    }
    /// All pins and the own place.
    func fit(fly: Bool = false) { guard let c = frame(pins.map { ($0.lat, $0.lon) }) else { aim = .none; return }; aim = .all; worn = egg.worn; zoom.goHome(c, fly: fly) }
    /// One pin and the own place.
    func choose(_ id: String?, fly: Bool = false) {
        guard let id, let p = pins.first(where: { $0.id == id }) else { pick = nil; fit(fly: fly); return }; pick = id; aim = .one(id); worn = egg.worn; if let c = frame([(p.lat, p.lon)]) { zoom.goHome(c, fly: fly) }
    }
    /// The next time it is shown, it begins anew.
    func forget() { aim = .none; pick = nil }
    /// The next pin of the list, for the button.
    func next() { guard !pins.isEmpty else { return }; let i = pins.firstIndex { $0.id == pick }.map { ($0 + 1) % pins.count } ?? 0; choose(pins[i].id, fly: true) }
    /// The view in which all these places and the own one fit; the field keeps the lower part, around the neck the upper one.
    private func frame(_ l: [(Double, Double)]) -> Zoom.Cam? {
        let l = l + ((me ?? focus).map { [($0.latitude, $0.longitude)] } ?? []); guard let a = l.map(\.0).min(), let b = l.map(\.0).max(), let c = l.map(\.1).min(), let d = l.map(\.1).max() else { return nil }; let lat = (a + b) / 2, lon = (c + d) / 2
        let r = l.map { hypot(($0.1 - lon) * 111_320 * cos(lat * .pi / 180), ($0.0 - lat) * 110_574) }.max()!, m = r < 5 ? max(3, rough / 100) : max(0.9, r / (field ? 102 : 155)), up = field ? (egg.worn ? 40.0 : -40) : 0
        return Zoom.Cam(lat: lat + up * m / Gaze.earth * 180 / .pi, lon: lon, z: min(13, Zoom.level(m)))
    }
    /// As far out as two fingers get: the whole globe. The planets are only in «Ort».
    static let most = 17.6
    private func scale(_ d: Double, at p: CGPoint, to q: CGPoint? = nil) { zoom.zoom(min(d, Self.most - zoom.cam.z), at: p, to: q) }
    /// Back to what was shown at first; false: that is already what one sees.
    func home() -> Bool { guard zoom.away, let h = zoom.home else { return false }; zoom.fly(h, free: false); return true }
    /// «Zoom raus», for whoever has no second finger free.
    func heard(_ t: String) -> Bool {
        let l = t.lowercased(); guard l.contains("zoom") || l.contains("weltkugel") || l.contains("karte") && (l.contains("grösser") || l.contains("kleiner") || l.contains("näher")) else { return false }; let c = CGPoint(x: 233, y: 233)
        if l.contains("weltkugel") { zoom.fly(.globe) } else { scale(l.contains("raus") || l.contains("weg") || l.contains("kleiner") ? 2 : -2, at: c) }; egg.dirty = true; return true
    }

    // ---- time and fingers
    func step() {
        if worn != egg.worn { worn = egg.worn; let away = zoom.away; switch aim { case .none: break; case .all: if !away { fit() }; case .one(let p): if !away { choose(p) } }; egg.dirty = true }
        let m = zoom.moving; zoom.step(); if m { egg.dirty = true }
    }
    private var top: CGFloat { egg.worn ? 60 : 318 }
    private var box: CGRect { CGRect(x: 75, y: top, width: 316, height: 84) }
    func drag(_ d: Drag) -> Bool {
        switch d {
        case .began(let p): from = p; last = p; slid = false
        case .moved(let p): if hypot(p.x - from.x, p.y - from.y) > 12, !slid { slid = true; last = p }; if slid { zoom.touch(true); zoom.pan(p.x - last.x, p.y - last.y); last = p }
        case .ended(let p): zoom.touch(false); if !slid { tap(p) }
        }
        return true
    }
    private func tap(_ p: CGPoint) {
        if field, box.contains(p) { if let pick { onField?(pick) }; return }
        if let (id, r) = spots.map({ ($0.id, hypot($0.at.x - p.x, $0.at.y - p.y)) }).min(by: { $0.1 < $1.1 }), r < 40 { egg.motor.buzz([0.03]); if onPin?(id) == true { return }; if id == pick { onField?(id) } else { pick = id }; return }
        let two = -lastTap.0.timeIntervalSinceNow < 0.4 && hypot(p.x - lastTap.1.x, p.y - lastTap.1.y) < 50; lastTap = (two ? .distantPast : Date(), p); if two { scale(-2, at: p) }
    }
    /// The finger stayed and became a long touch.
    func drop() { zoom.touch(false) }
    /// The zoom runs a little ahead of the fingers, as in «Ort».
    func pinch(_ d: Pinch) -> Bool {
        switch d {
        case .began(let m, let w): last = m; apart = max(20, w); zoom.touch(true)
        case .moved(let m, let w): zoom.touch(true); scale(-1.6 * log2(max(20, w) / apart), at: last, to: m); last = m; apart = max(20, w)
        case .ended: zoom.touch(false)
        }
        return true
    }
    /// For the wheel of a long touch.
    var acts: [Act] { [Act("🗺️", "Alles zeigen") { [self] in pick = nil; fit(fly: true) }] + (me.map { m in [Act("📍", "Zu mir") { [self] in zoom.fly(Zoom.Cam(lat: m.latitude, lon: m.longitude, z: min(zoom.cam.z, Zoom.level(max(3, rough / 100))))) }] } ?? []) }

    // ---- pictures
    func draw(_ s: Canvas) {
        zoom.draw(s, taken: field ? [box] : []); let g = zoom.gaze, own = me.flatMap { g.screen($0.latitude, $0.longitude) }, q = s.quiet
        if let o = own { let r = rough / g.metres; if r > 15, r < 900 { s.dot(o, r, C.btn.withAlphaComponent(0.20)); s.arc(r, 0, 360, C.btn, 3, centre: o) }; s.dot(o, 13, C.white); s.dot(o, 9, C.btn) }
        place(g, own); let true1 = Dictionary(pins.compactMap { p in g.screen(p.lat, p.lon).map { (p.id, $0) } }, uniquingKeysWith: { a, _ in a })
        for x in spots { if let t = true1[x.id], hypot(x.at.x - t.x, x.at.y - t.y) > 10 { s.line([t, x.at], C.ink, 3); s.dot(t, 5, C.ink) } }
        for x in spots.reversed().filter({ !$0.on }) + spots.filter(\.on) {
            guard let i = pins.firstIndex(where: { $0.id == x.id }) else { continue }; let p = pins[i], r: CGFloat = p.mark != nil ? 21 : x.on ? 24 : 17; s.dot(x.at, r + (p.mark != nil ? 2 : 3), C.ink); s.dot(x.at, r, x.on ? C.acc : p.color); s.quiet = true
            if let m = p.mark { s.text(x.at.x, x.at.y + 10, m, 28, C.ink, 700) } else { s.emo(x.at.x, x.at.y, p.emoji, x.on ? 33 : 24) }; s.quiet = q; s.hit(x.at.x, x.at.y, r + 6, id: i) { [weak self] in self?.tap(x.at) }
        }
        if field {
            s.rect(box.minX, box.minY, box.maxX, box.maxY, UIColor(white: 0, alpha: 0.8), 24); s.hit(box) { [weak self] in self.map { $0.tap(CGPoint(x: $0.box.midX, y: $0.box.midY)) } }
            if let p = chosen { s.text(233, top + (p.line.isEmpty ? 52 : 34), p.name, 29, C.white, 600, fit: 290); if !p.line.isEmpty { s.text(233, top + 68, p.line, 24, C.acc, 600, fit: 290) } } else { s.text(233, top + 52, hint, 27, C.white, 600, fit: 290) }
        }
        let late = zoom.street && zoom.shots.isEmpty && !Egg.testing ? zoom.failed ? "Keine Karte" : "Karte kommt …" : nil, t = late ?? note
        if !t.isEmpty { let y: CGFloat = egg.worn || !field ? 428 : 62, w = min(200, Canvas.width(t, 22) + 28); s.rect(233 - w / 2, y - 24, 233 + w / 2, y + 8, UIColor(white: 0, alpha: 0.7), 16); s.quiet = true; s.text(233, y, t, 22, late == nil ? noteColor : C.acc, 400, fit: 180); s.quiet = q }
    }
    /// Pins that cover each other move apart and keep a line to their place. With very many it would take too long and help nobody; then one zooms.
    private func place(_ g: Gaze, _ own: CGPoint?) {
        let big = pins.contains { $0.mark != nil }, gap: CGFloat = big ? 48 : 40, still = !zoom.away
        let shown = pins.compactMap { p -> (Pin, CGPoint)? in g.screen(p.lat, p.lon).flatMap { hypot($0.x - 233, $0.y - 233) < 250 ? (p, $0) : nil } }; var l = shown.map(\.1)
        func apart1(_ i: Int, _ o: CGPoint, _ want: CGFloat, _ part: CGFloat) -> Bool {
            let dx = l[i].x - o.x, dy = l[i].y - o.y, d = hypot(dx, dy); guard d < want - 0.5 else { return false }
            let a: CGFloat = d < 1 ? CGFloat(i) * 2.4 : atan2(dy, dx), m: CGFloat = (want - d) * part; l[i].x += m * cos(a); l[i].y += m * sin(a); return true
        }
        if l.count <= 30, g.metres < 4000 { for _ in 0..<40 {
            var calm = true
            for i in l.indices {
                for j in l.indices where j != i { if apart1(i, l[j], gap, 0.5) { calm = false } }
                if let own, apart1(i, own, gap * 0.7, 1) { calm = false }
                let r = hypot(l[i].x - 233, l[i].y - 233); if still, r > 188 { l[i] = CGPoint(x: 233 + (l[i].x - 233) * 188 / r, y: 233 + (l[i].y - 233) * 188 / r) }
            }
            if calm { break }
        } }
        spots = zip(shown, l).map { ($0.0.id, $1, $0.0.id == pick) }
    }
}

/// The map as a program of its own, for programs that have no page for it. Whether its words may go to a service with a voice, and whether an AI may know them, is up to the program that opens it.
final class MapPage: App {
    let title: String, map: MapView; private let open1: ((String) -> Void)?, public1: Bool, secret: Bool
    init(_ e: Egg, _ t: String, _ pins: [Pin], me: CLLocationCoordinate2D? = nil, rough: Double = 0, pick: String? = nil, note: String = "", shares s: Bool = false, sealed x: Bool = false, open o: ((String) -> Void)? = nil) {
        title = t; map = MapView(e); open1 = o; public1 = s && !x; secret = x; super.init(e); map.note = note; map.show(pins, me: me, rough: rough); if let pick { map.choose(pick) }; map.onField = { [weak self] in self?.enter($0) }
    }
    override var mapView: MapView? { map }
    override var shares: Bool { public1 }
    override var sealed: Bool { secret }
    private static func say(_ p: Pin) -> String { p.line.isEmpty ? p.name : "\(p.name), \(p.line)" }
    override var gist: String? { if let p = map.chosen { return Self.say(p) + "." }; let l: [String] = map.pins.prefix(5).map(Self.say); return "\(title): " + l.joined(separator: "; ") + "." }
    override var knows: String? { if secret || map.pins.isEmpty { return nil }; let l: [String] = map.pins.prefix(30).map { "- " + Self.say($0) }; return "\(title), auf der Karte:\n" + l.joined(separator: "\n") }
    private func enter(_ id: String) { if let open1 { open1(id) } else { press() } }
    override func press() { if let p = map.pick, let open1 { open1(p); return }; egg.sound.speaking ? egg.sound.stopTalk() : { _ = egg.sound.say(gist!) }() }
    override func next() { map.next() }
    override func back() -> Bool { map.home() }
    override func more(_ i: Int?) -> More {
        let p: Pin? = i.flatMap { map.pins.indices.contains($0) ? map.pins[$0] : nil } ?? map.chosen; var a = map.acts; if let p, open1 != nil { a.insert(Act("ℹ️", "Öffnen") { [self] in enter(p.id) }, at: 0) }
        return More(title: p?.name ?? title, acts: a, text: p.map(Self.say) ?? gist, secret: secret)
    }
    override func draw(_ s: Canvas) { map.draw(s); s.tabs(next: map.pins.count > 1, back: .back) }
}

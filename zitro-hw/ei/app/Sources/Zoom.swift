import UIKit
import simd
import CoreLocation

/// One zoom from the street to the farthest planet, for a round screen. `z` counts doublings of the distance: up to 9 the street map, up to about 14 the atlas,
/// around 16.5 the globe, from 20 the solar system. Beyond the globe the empty space is cut short, or one would pinch for ages through nothing.
@MainActor final class Zoom {
    struct Cam { var lat = 46.8, lon = 8.23, z = 11.0, body = Body.earth, x = 0.0, y = 0.0 }          // x, y: middle of the solar system view, in astronomical units
    static let near = 0.34, last = 24.0, leaves = 18.3, space = 20.2, skin = 15.5, whole = 16.6
    unowned let egg: Egg
    init(_ e: Egg) { egg = e }
    var cam = Cam(), home: Cam?, shots: [Plan] = [], loading = false, failed = false
    /// The user has set out from home; then a new place does not pull the view back.
    var free = false
    private(set) var moved = Date.distantPast
    private var legs: [(from: Cam, to: Cam, time: Double)] = [], since = Date(), tried: (Double, Double, Double)?, triedAt = Date.distantPast, hold = false
    var now: Date = Date()

    // ---- scale
    static func metres(_ z: Double) -> Double { near * pow(2, z) }
    static func level(_ m: Double) -> Double { log2(m / near) }
    /// Radius of the ball in pixels; the other planets as large as the Earth at the same level.
    static func radius(_ z: Double) -> Double { Gaze.earth / metres(z) }
    var gaze: Gaze { Gaze(cam.lat, cam.lon, Self.radius(cam.z)) }
    var metres: Double { Self.metres(cam.z) }
    var street: Bool { cam.body == .earth && metres < Plan.widest }
    var inSpace: Bool { cam.z >= Self.space }
    /// Pixels for one astronomical unit, and the power that pulls the outer planets in: true distances near the Sun, all eight planets on the screen at the end.
    static func sky(_ z: Double) -> (k: Double, g: Double) { let t = max(0, min(1, (z - 21.7) / 2.3)); return z <= 21.7 ? (80 * pow(2, 1.6 * (21.7 - z)), 1) : (80 * pow(32 / 80, t), 1 - 0.5 * t) }
    static func bend(_ p: SIMD2<Double>, _ g: Double) -> SIMD2<Double> { let l = simd_length(p); return l < 1e-9 ? .zero : p * pow(l, g - 1) }
    private func flat(_ b: Body, _ turn: Double = 0) -> SIMD2<Double> { let p = b.place(now, turn: turn); return [p.x, p.y] }
    /// Where a point of the solar system lies on the screen.
    func spot(_ p: SIMD2<Double>) -> CGPoint { let (k, g) = Self.sky(cam.z), d = (Self.bend(p, g) - Self.bend([cam.x, cam.y], g)) * k; return CGPoint(x: 233 + d.x, y: 233 - d.y) }
    func spot(_ b: Body) -> CGPoint { spot(flat(b)) }
    func size(_ b: Body) -> Double { let t = max(0, min(1, (cam.z - 21.7) / 2.3)), i = b.dot * (b.rawValue < 5 ? 1 - 0.45 * t : 1); return b == cam.body ? max(i, Self.radius(cam.z)) : i }

    // ---- movement
    var flying: Bool { !legs.isEmpty }
    var moving: Bool { flying || hold || -moved.timeIntervalSinceNow < 0.4 || pulling }
    private var pulling: Bool { let p = flat(cam.body); return cam.z < Self.space && simd_distance([cam.x, cam.y], p) * Self.sky(cam.z).k > 0.5 }
    private func limit() {
        cam.z = max(cam.body == .earth ? 0 : Self.skin, min(Self.last, cam.z)); cam.lat = max(-89, min(89, cam.lat)); cam.lon = (cam.lon + 540).truncatingRemainder(dividingBy: 360) - 180
        if cam.z >= Self.space { if cam.body == .moon { cam.body = .earth }; let (k, g) = Self.sky(cam.z), c = Self.bend([cam.x, cam.y], g), most = max(0, pow(31, g) - 182 / k), l = simd_length(c); if l > most { set(c * (most / max(l, 1e-9)), g) } }
        else if cam.z < Self.leaves { let p = flat(cam.body); cam.x = p.x; cam.y = p.y }
    }
    private func set(_ bent: SIMD2<Double>, _ g: Double) { let c = Self.bend(bent, 1 / g); cam.x = c.x; cam.y = c.y }
    private func touched() { moved = Date(); legs = []; free = true }
    /// Moves what lies under the finger by so many pixels.
    func pan(_ dx: Double, _ dy: Double) {
        touched(); if cam.z >= Self.space { let (k, g) = Self.sky(cam.z); set(Self.bend([cam.x, cam.y], g) - SIMD2(dx, -dy) / k, g) } else { shift(dx, dy) }; limit()
    }
    private func shift(_ dx: Double, _ dy: Double) { let r = Self.radius(cam.z), d = 180 / .pi / max(r, 60); cam.lat += dy * d; cam.lon -= dx * d / max(0.15, cos(cam.lat * .pi / 180)); cam.lat = max(-89, min(89, cam.lat)) }
    /// Zooms by `d` levels (less than 0: closer) and keeps the point `p` of the screen where it is.
    func zoom(_ d: Double, at p: CGPoint, to q: CGPoint? = nil) {
        touched(); let q = q ?? p, was = cam.z, z = max(cam.body == .earth || was >= Self.space ? 0 : Self.skin, min(Self.last, was + d))
        if was >= Self.space {
            if z < Self.space { cam.body = nearest(p) ?? cam.body; if cam.body != .earth { cam.lat = cam.body.tilt } }
            let (k, g) = Self.sky(was), under = Self.bend(SIMD2(p.x - 233, 233 - p.y) / k + Self.bend([cam.x, cam.y], g), 1 / g); cam.z = z; let (k2, g2) = Self.sky(z); set(Self.bend(under, g2) - SIMD2(q.x - 233, 233 - q.y) / k2, g2)
        } else {
            let g = gaze.ground(p); cam.z = z; if metresLess(15_000), let g { for _ in 0..<3 { guard let n = gaze.screen(g.lat, g.lon) else { break }; shift(q.x - n.x, q.y - n.y) } } else if p != q { shift(q.x - p.x, q.y - p.y) }
        }
        limit()
    }
    private func metresLess(_ m: Double) -> Bool { Self.metres(cam.z) < m }
    /// The planet a finger means.
    func nearest(_ p: CGPoint, within: Double = .infinity) -> Body? { let l = Body.allCases.filter { $0 != .moon }.map { (b: Body) -> (Body, Double) in let s = spot(b); return (b, hypot(s.x - p.x, s.y - p.y) - size(b) * 0.7) }; return l.min { $0.1 < $1.1 }.flatMap { $0.1 <= within ? $0.0 : nil } }
    /// Part of the slider: 1 closest, 0 farthest.
    var part: Double { get { 1 - cam.z / Self.last } set { touched(); cam.z = (1 - newValue) * Self.last; limit() } }

    /// Flies there. To another planet the way leads through the solar system.
    func fly(_ to: Cam, free f: Bool = true) {
        var to = to; let p = flat(to.body); if to.z < Self.space { to.x = p.x; to.y = p.y }; var l: [(Cam, Cam)] = [], from = cam
        if from.body != to.body, from.z < Self.space, to.z < Self.space { var mid = from; mid.z = 21.5; let a = flat(from.body), b = flat(to.body); mid.x = (a.x + b.x) / 2; mid.y = (a.y + b.y) / 2; l.append((from, mid)); from = mid }
        if from.z >= Self.space { from.body = to.body; if to.z < Self.space { from.lat = to.lat; from.lon = to.lon } }; l.append((from, to)); legs = l.map { ($0.0, $0.1, min(2.2, 0.45 + 0.13 * abs($0.1.z - $0.0.z))) }; since = Date(); free = f; if Egg.testing { while flying { step(late: 99) } }
    }
    func fly(_ w: Body.Wish) { switch w { case .globe: var c = home ?? Cam(); c.z = Self.whole; if cam.body == .earth { c.lat = cam.lat; c.lon = cam.lon }; fly(c); case .planets: var c = cam; c.z = Self.last; c.x = 0; c.y = 0; fly(c); case .body(let b): b == .earth ? fly(.globe) : fly(Cam(lat: b.tilt, lon: 0, z: b == .saturn ? 17.6 : Self.whole, body: b)) } }
    /// To the place itself, with it at the height the page wants.
    func goHome(_ c: Cam, fly f: Bool = true) { home = c; if f { fly(c, free: false) } else { cam = c; limit(); legs = []; free = false } }
    var away: Bool { guard free, let h = home else { return free }; guard cam.body == .earth, abs(cam.z - h.z) < 0.3, let p = gaze.screen(h.lat, h.lon) else { return true }; return hypot(p.x - 233, p.y - 233) > 40 }

    /// Thirty times a second.
    func step(late: Double? = nil) {
        now = Egg.testing ? now : Date()
        if let l = legs.first {
            let t = min(1, (late ?? -since.timeIntervalSinceNow) / l.time), s = t * t * (3 - 2 * t); var c = l.to; c.z = l.from.z + (l.to.z - l.from.z) * s
            // the way over the ground shrinks with the scale, so that the target does not shoot past
            let a = Self.metres(l.from.z), b = Self.metres(l.to.z), k = abs(l.to.z - l.from.z) < 0.5 ? s : (Self.metres(c.z) - a) / (b - a), turn = (l.to.lon - l.from.lon + 540).truncatingRemainder(dividingBy: 360) - 180
            if l.from.body == l.to.body { c.lat = l.from.lat + (l.to.lat - l.from.lat) * k; c.lon = l.from.lon + turn * k } else { c.body = l.from.body }
            let m = min(1, s / 0.6), (_, g) = Self.sky(c.z), x = Self.bend([l.from.x, l.from.y], g) + (Self.bend([l.to.x, l.to.y], g) - Self.bend([l.from.x, l.from.y], g)) * m; cam = c; set(x, g); limit()
            moved = Date(); if t >= 1 { cam = l.to; limit(); legs.removeFirst(); since = Date() }
        } else if pulling { let p = flat(cam.body); cam.x += (p.x - cam.x) * 0.3; cam.y += (p.y - cam.y) * 0.3 }
        if !flying, !hold, -moved.timeIntervalSinceNow > 0.35 { fetch() } else if hold, street, !Egg.testing, !loading, -ahead.timeIntervalSinceNow > 1, !shots.contains(where: { covers($0, 1) }) { ahead = Date(); load(metres * 5) }
    }
    func touch(_ on: Bool) { hold = on; moved = Date() }

    // ---- street maps
    private func fits(_ p: Plan) -> Bool { guard let q = gaze.screen(p.lat, p.lon) else { return false }; let k = p.metres / max(Plan.closest, min(Plan.widest, metres)); return k > 0.8 && k < 1.25 && hypot(q.x - 233, q.y - 233) < 24 }
    private func fetch() {
        guard street, !loading, !Egg.testing, !shots.contains(where: fits) else { return }; let t = (cam.lat, cam.lon, cam.z); if let o = tried, o == t, -triedAt.timeIntervalSinceNow < 12 { return }; tried = t; triedAt = Date(); load(metres)
    }
    /// The whole screen lies on this map.
    private func covers(_ p: Plan, _ k: Double) -> Bool { guard let q = gaze.screen(p.lat, p.lon) else { return false }; return p.metres / metres * 233 * k > 233 + max(abs(q.x - 233), abs(q.y - 233)) }
    private var ahead = Date.distantPast
    /// While two fingers draw the map together, one a good deal wider is fetched at once, so that there is no blank around the old one for long.
    private func load(_ m: Double) {
        loading = true; let at = CLLocationCoordinate2D(latitude: cam.lat, longitude: cam.lon)
        Task { [weak self] in
            let p = try? await Plan.make(at, metres: m); guard let self else { return }; loading = false; failed = p == nil; egg.dirty = true; guard let p else { return }
            do { try await egg.net.connect("zitro"); try await egg.net.pay(p.image.jpegData(compressionQuality: 0.7)?.count ?? 0) } catch { failed = true; return }
            shots.append(p); if shots.count > 10 { shots.removeFirst() }; egg.dirty = true
        }
    }

    // ---- drawing
    private static let stars: [(CGPoint, CGFloat, CGFloat)] = { var h: UInt64 = 7; func r() -> CGFloat { h = h &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return CGFloat(h >> 40) / 16_777_216 }; return (0..<110).map { _ in (CGPoint(x: r() * 466, y: r() * 466), 0.7 + r() * 0.9, 0.35 + r() * 0.6) } }()
    private static func smooth(_ x: Double, _ a: Double, _ b: Double) -> Double { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
    func draw(_ s: Canvas, taken: [CGRect] = []) {
        let r = Self.radius(cam.z); if r < 330 || cam.body != .earth { s.rect(0, 0, 466, 466, C.black); for (p, d, a) in Self.stars { s.dot(p, d, UIColor(white: 1, alpha: a)) } }
        let far = Self.smooth(cam.z, Self.leaves, 19.6); if far > 0 { sun(s, far) }
        if cam.z < Self.space { let o = spot(cam.body); if cam.body == .earth, r > 233 { earth(s, taken) } else { ball(s, cam.body, r: max(size(cam.body), 1), at: o, big: true, taken); pair(s, r, o, far) } }
    }
    /// The solar system seen from its north, as it stands today.
    private func sun(_ s: Canvas, _ a: Double) {
        let c = s.cg, k = Self.sky(cam.z).k; c.saveGState(); c.setAlpha(a); defer { c.restoreGState() }; let was = s.quiet; s.quiet = true; defer { s.quiet = was }
        for b in Body.allCases where b != .sun && b != .moon { let n = 180, near = spot(b); var p: [CGPoint] = []; for i in 0...n { p.append(spot(flat(b, Double(i) * 360 / Double(n)))) }; if k < 700 || hypot(near.x - 233, near.y - 233) < 600 { s.line(p, b.paint.withAlphaComponent(0.45), 1.3) } }
        var full: [CGRect] = [CGRect(x: 133, y: egg.worn ? 54 : 374, width: 200, height: 36), CGRect(x: 420, y: egg.worn ? 113 : 160, width: 46, height: 196), CGRect(x: 190, y: egg.worn ? 0 : 420, width: 86, height: 46)]; let l = Body.allCases.filter { $0 != .moon }
        for b in l { let p = spot(b), d = size(b); if b != cam.body || inSpace, p.x > -40, p.x < 506, p.y > -40, p.y < 506 { ball(s, b, r: d, at: p, big: false) }; full.append(CGRect(x: p.x - d, y: p.y - d, width: 2 * d, height: 2 * d)) }
        guard cam.z > 19.6 else { return }
        for b in l.reversed() { let p = spot(b), d = size(b), w = Canvas.width(b.name, 23, 600); guard hypot(p.x - 233, p.y - 233) < 222 else { continue }
            // beside its planet where there is room: above, below, right, left
            for (x, y) in [(p.x, p.y - d - 6), (p.x, p.y + d + 21), (p.x + d + 6 + w / 2, p.y + 8), (p.x - d - 6 - w / 2, p.y + 8), (p.x - w / 2, p.y + d + 21), (p.x - w / 2, p.y - d - 6), (p.x + w / 2, p.y + d + 21), (p.x + w / 2, p.y - d - 6)] { let q = CGRect(x: x - w / 2 - 2, y: y - 18, width: w + 4, height: 23); if full.contains(where: { $0.intersects(q) }) || [q.minX, q.maxX].contains(where: { hypot($0 - 233, q.midY - 233) > 226 }) { continue }; full.append(q); s.text(x, y, b.name, 23, C.white, 600, edge: 2.2); break } }
    }
    private var kept: [String: UIImage] = [:]
    private func ball(_ s: Canvas, _ b: Body, r: Double, at o: CGPoint, big: Bool, _ taken: [CGRect] = []) {
        let g = Gaze(big ? cam.lat : b.tilt, big ? cam.lon : 0, r); if b == .sun { for i in 1...4 { s.dot(o, r + CGFloat(i) * (big ? 6 : 3), UIColor(red: 1, green: 0.75, blue: 0.2, alpha: 0.10)) } }
        if b == .saturn { ring(s, g, o, behind: true) }
        if !big || r < 24 { let k = "\(b)\(Int(r * 2))"; if kept[k] == nil, let (i, q) = Skin.of(b.skin)?.ball(Gaze(b.tilt, 0, (r * 2).rounded() / 2), at: CGPoint(x: 60, y: 60), b == .sun ? .own : .eye) { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false; if kept.count > 60 { kept = [:] }; kept[k] = UIGraphicsImageRenderer(size: CGSize(width: 120, height: 120), format: f).image { _ in UIImage(cgImage: i).draw(in: q) } }; kept[k]?.draw(at: CGPoint(x: o.x - 60, y: o.y - 60), blendMode: .normal, alpha: 1) }
        else if let (i, q) = Skin.of(b.skin)?.ball(g, at: o, b == .sun ? .own : b == .earth ? .sun(Body.noon(now)) : .eye) { UIImage(cgImage: i).draw(in: q); if b == .earth { s.arc(r + 1.5, 0, 360, rgb(120, 180, 255).withAlphaComponent(0.5), 2.5, centre: o); if r > 120, let a = Atlas.shared { a.borders(s, g, UIColor(white: 1, alpha: 0.4), 1); a.names(s, g, over: true, taken: taken) } } }
        if b == .saturn { ring(s, g, o, behind: false) }
    }
    private static let bands: [(CGFloat, UIColor)] = { guard let u = Bundle.main.url(forResource: "ring", withExtension: "png"), let i = UIImage(contentsOfFile: u.path)?.cgImage, let c = CGContext(data: nil, width: 256, height: 1, bitsPerComponent: 8, bytesPerRow: 1024, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        c.draw(i, in: CGRect(x: 0, y: 0, width: 256, height: 1)); let p = c.data!.assumingMemoryBound(to: UInt8.self); return stride(from: 2, to: 256, by: 4).map { x in let a = max(1, CGFloat(p[x * 4 + 3])); return (1.24 + 1.03 * CGFloat(x) / 256, UIColor(red: min(1, CGFloat(p[x * 4]) / a), green: min(1, CGFloat(p[x * 4 + 1]) / a), blue: min(1, CGFloat(p[x * 4 + 2]) / a), alpha: a / 255)) } }()
    /// Saturn's ring reaches from 1.24 to 2.27 times its radius; the half behind the ball first.
    private func ring(_ s: Canvas, _ g: Gaze, _ o: CGPoint, behind: Bool) {
        let c = s.cg, f = sin(g.lat * .pi / 180), up = f >= 0; c.saveGState(); defer { c.restoreGState() }; c.clip(to: CGRect(x: -400, y: behind == up ? -900 : o.y, width: 1300, height: behind == up ? 900 + o.y : 1300))
        let w = max(0.8, g.r * 1.03 / 64 * 1.15); c.setLineWidth(w); let flat = max(0.012, abs(f)); for (q, k) in Self.bands { let a = q * g.r; c.saveGState(); c.translateBy(x: o.x, y: o.y); c.scaleBy(x: 1, y: flat); c.setStrokeColor(k.cgColor); c.strokeEllipse(in: CGRect(x: -a, y: -a, width: 2 * a, height: 2 * a)); c.restoreGState() }
    }
    /// Earth and Moon side by side once there is room; the Moon really is 60 Earth radii away.
    var other: (Body, CGPoint, Double)? { let r = Self.radius(cam.z); guard cam.body == .earth || cam.body == .moon, r < 115, cam.z < 19.4 else { return nil }; let m = cam.body == .earth ? Body.moon : .earth, k = cam.body == .earth ? 0.27 : 3.67, d = min(165, r * 1.5 + 50); return (m, CGPoint(x: 233 - d * 0.98, y: 233 - d * 0.2), min(55, max(4, r * k))) }
    private func pair(_ s: Canvas, _ r: Double, _ o: CGPoint, _ far: Double) {
        guard let (b, p, d) = other else { return }; let a = 1 - Self.smooth(r, 85, 115), c = s.cg, was = s.quiet; c.saveGState(); c.setAlpha(a * (1 - far)); s.quiet = true; ball(s, b, r: d, at: p, big: false); s.text(p.x, p.y - d - 7, b.name, 22, C.white, 600, edge: 2.2); s.quiet = was; c.restoreGState()
    }
    /// Street maps over the atlas over the globe, each fading into the next.
    private func earth(_ s: Canvas, _ taken: [CGRect]) {
        let g = gaze, m = metres, photo = Self.smooth(log2(m), log2(4000), log2(9500)), sheet = 1 - Self.smooth(log2(m), log2(112), log2(Plan.widest)), atlas = Atlas.shared
        if photo < 1 { if m > 25, let atlas { atlas.ground(s, g) } else { s.rect(0, 0, 466, 466, rgb(250, 251, 251)) } }
        if photo > 0, let (i, q) = Skin.of("earth")?.ball(g, at: CGPoint(x: 233, y: 233), .sun(Body.noon(now))) { UIImage(cgImage: i).draw(in: q, blendMode: .normal, alpha: photo); atlas?.borders(s, g, UIColor(white: 1, alpha: 0.45 * photo), 1.2) }
        if sheet > 0 { let best = shots.last(where: fits), l = shots.filter { best == nil || $0.metres > best!.metres * 1.25 }.sorted { $0.metres > $1.metres } + (best.map { [$0] } ?? [])
            for p in l { guard p.metres / m < 40, let q = g.screen(p.lat, p.lon) else { continue }; let k = p.metres / m, w = p.image.size.width * k, h = p.image.size.height * k; p.image.draw(in: CGRect(x: q.x - p.at.x * k, y: q.y - p.at.y * k, width: w, height: h), blendMode: .normal, alpha: sheet) } }
        if sheet < 0.5 || (m > 55 && !shots.contains { $0.metres / m > 0.5 && g.screen($0.lat, $0.lon).map { hypot($0.x - 233, $0.y - 233) < 200 } ?? false }) { atlas?.names(s, g, over: photo > 0.5, taken: taken) }
    }
}

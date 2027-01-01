import SwiftUI

/// The case, in millimetres from tools/design.py: egg 46 x 60, narrow end up, screen centre 6 mm above the middle.
enum Shell {
    static let w: CGFloat = 46, h: CGFloat = 60, screen = CGPoint(x: 0, y: 6), active: CGFloat = 36.35 / 2, glass: CGFloat = 19.6
    static let a = CGPoint(x: 0, y: -18), centreV: CGFloat = -3, lamps: [CGFloat] = [-128, -50, 0, 56, 143], b: CGFloat = 37, c: CGFloat = -34, slide: CGFloat = -148
    static let outline: [CGPoint] = {
        func bez(_ p: [CGPoint], _ t: CGFloat) -> CGPoint { let u = 1 - t, k = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t]; return CGPoint(x: zip(k, p).reduce(0) { $0 + $1.0 * $1.1.x }, y: zip(k, p).reduce(0) { $0 + $1.0 * $1.1.y }) }
        let T = -h / 2, B = h / 2, up = [CGPoint(x: 0, y: T), CGPoint(x: 0.36 * w, y: T), CGPoint(x: 0.5 * w, y: T + 0.4 * h), CGPoint(x: 0.5 * w, y: T + 0.6 * h)]
        let lo = [CGPoint(x: 0.5 * w, y: T + 0.6 * h), CGPoint(x: 0.5 * w, y: T + 0.86 * h), CGPoint(x: 0.28 * w, y: B), CGPoint(x: 0, y: B)]
        var r = (0..<60).map { bez(up, CGFloat($0) / 60) } + (0...60).map { bez(lo, CGFloat($0) / 60) }; r = r.map { CGPoint(x: $0.x, y: -$0.y) }
        return r + r.dropFirst().dropLast().reversed().map { CGPoint(x: -$0.x, y: $0.y) }
    }()
    /// Point on the rim in a direction (degrees from up, clockwise) and the outward direction there.
    static func rim(_ angle: CGFloat) -> (CGPoint, CGFloat) {
        let n = outline.count, i = (0..<n).min { d(outline[$0], angle) < d(outline[$1], angle) }!, p = outline[i], q = outline[(i + n - 1) % n], r = outline[(i + 1) % n]
        var nx = r.y - q.y, ny = -(r.x - q.x); if nx * p.x + ny * (p.y - centreV) < 0 { nx = -nx; ny = -ny }; return (p, atan2(nx, ny) * 180 / .pi)
    }
    private static func d(_ p: CGPoint, _ a: CGFloat) -> CGFloat { var x = abs(atan2(p.x, p.y - centreV) * 180 / .pi - a); if x > 180 { x = 360 - x }; return x }
    /// Points on this phone per real millimetre.
    static var pointsPerMM: CGFloat {
        let s = UIScreen.main, ppi: CGFloat = [1334: 326, 1792: 326, 2340: 476, 1920: 401][Int(s.nativeBounds.height)] ?? 460; return ppi / 25.4 / s.nativeScale
    }
}

/// How one looks at the egg: on the table from the front or the back, or hanging on the neck.
enum Side: String, CaseIterable { case front = "Vorne", back = "Hinten", neck = "Am Hals" }

/// Lays the square picture of the panel onto any four corners, and finds the pixel under a finger.
struct Quad {
    private let m: [CGFloat], inv: [CGFloat]                        // 3 x 3, row by row; the unit square (0,0) (1,0) (1,1) (0,1) goes to the corners
    init(_ q: [CGPoint]) {
        let dx1 = q[1].x - q[2].x, dx2 = q[3].x - q[2].x, sx = q[0].x - q[1].x + q[2].x - q[3].x, dy1 = q[1].y - q[2].y, dy2 = q[3].y - q[2].y, sy = q[0].y - q[1].y + q[2].y - q[3].y
        let d = dx1 * dy2 - dx2 * dy1, g = (sx * dy2 - dx2 * sy) / d, h = (dx1 * sy - sx * dy1) / d
        let a = q[1].x - q[0].x + g * q[1].x, b = q[3].x - q[0].x + h * q[3].x, c = q[0].x, e = q[1].y - q[0].y + g * q[1].y, f = q[3].y - q[0].y + h * q[3].y, i = q[0].y
        m = [a, b, c, e, f, i, g, h, 1]; inv = [f - i * h, c * h - b, b * i - c * f, i * g - e, a - c * g, c * e - a * i, e * h - f * g, b * g - a * h, a * f - b * e]
    }
    private func go(_ k: [CGFloat], _ p: CGPoint) -> CGPoint { let w = k[6] * p.x + k[7] * p.y + k[8]; return CGPoint(x: (k[0] * p.x + k[1] * p.y + k[2]) / w, y: (k[3] * p.x + k[4] * p.y + k[5]) / w) }
    func out(_ p: CGPoint) -> CGPoint { go(m, p) }
    func into(_ p: CGPoint) -> CGPoint { go(inv, p) }
    /// For a layer of `n` points with its corner at the origin.
    func transform(_ n: CGFloat) -> CATransform3D { var t = CATransform3DIdentity; t.m11 = m[0] / n; t.m21 = m[1] / n; t.m41 = m[2]; t.m12 = m[3] / n; t.m22 = m[4] / n; t.m42 = m[5]; t.m14 = m[6] / n; t.m24 = m[7] / n; t.m44 = m[8]; return t }
}

/// Where screen and buttons are in each computed picture (film/app_views.py), in units of 22 px from its middle, y up; on the table a unit is a millimetre.
struct Scenery: Decodable {
    let screen: [[CGFloat]]?, keys: [String: [CGFloat]], boxes: [String: [CGFloat]]
    static let all: [String: Scenery] = { var l = Bundle.main.url(forResource: "views", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Scenery].self, from: $0) } ?? [:]
        let r = Shell.active, c = Shell.screen; func rim(_ a: CGFloat) -> [CGFloat] { let (q, n) = Shell.rim(a), t = n * .pi / 180; return [q.x + 1.5 * sin(t), q.y + 1.5 * cos(t)] }
        l["front"] = Scenery(screen: [[-r, c.y + r], [r, c.y + r], [r, c.y - r], [-r, c.y - r]], keys: ["a": [Shell.a.x, Shell.a.y], "b": rim(Shell.b), "c": rim(Shell.c), "s": rim(Shell.slide)], boxes: Dictionary(uniqueKeysWithValues: Plate.parts.map { ($0.0, [$0.1.x, $0.1.y]) })); return l }()
    static let step = 6
    /// The picture for an angle about the long axis: the two rests have sharp ones of their own.
    static func turned(_ a: CGFloat) -> (String, Scenery) { let k = Int((a / CGFloat(step)).rounded()) * step, d = ((k % 360) + 360) % 360, n = d == 0 ? "front" : d == 180 ? "back" : String(format: "turn%03d", d); return (n, all[n] ?? all["front"]!) }
}

struct EggFace: UIViewRepresentable {
    @ObservedObject var egg: Egg; var mm: CGFloat; @Binding var side: Side
    func makeUIView(context: Context) -> EggView { let v = EggView(egg); v.show(side, still: true); return v }
    func updateUIView(_ v: EggView, context: Context) { v.mm = mm; v.turnedTo = { side = $0 }; if v.side != side { v.show(side) } }
}

/// The printed case in translucent PETG, computed beforehand from the real print files and the placed board (film/app_shell.py). The LEDs are a
/// layer of light of their own: multiplied by the colour of the moment and added as light adds, so the case and the table glow as in the render.
@MainActor final class Plate {
    static let px: CGFloat = 22, size = CGSize(width: 80, height: 160), ledMax: CGFloat = 4
    /// Where the pressed buttons and the pushed slide go: lower left corner in millimetres from the middle.
    static let parts: [(String, CGPoint)] = [("a", CGPoint(x: -5, y: -23)), ("b", CGPoint(x: 11.4607, y: 13.8441)), ("c", CGPoint(x: -20.6411, y: 15.1889)), ("s", CGPoint(x: -18.1725, y: -29.6808))]
    static let shared = Plate()
    private let ci = CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB)!, .cacheIntermediates: false]); private var raw: [String: CIImage] = [:], made: [(String, CGImage)] = []
    private func image(_ n: String) -> CIImage? {
        if let i = raw[n] { return i }; guard let u = Bundle.main.url(forResource: n, withExtension: n.contains("_") ? "png" : "heic") else { return nil }; let i = CIImage(contentsOf: u, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]); if !n.hasPrefix("turn") { raw[n] = i }; return i
    }
    static func linear(_ c: UIColor) -> (CGFloat, CGFloat, CGFloat) { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a); func f(_ v: CGFloat) -> CGFloat { let x = max(0, v); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }; return (f(r) * a, f(g) * a, f(b) * a) }
    /// `down`: which of a, b, c, s are pressed.
    func picture(_ view: String = "front", dark: Bool, lamp: UIColor?, down: String) -> CGImage? {
        let own = view == "front" ? "" : view + "-", key = "\(view) \(dark) \(lamp.map { "\(Self.linear($0))" } ?? "-") \(down)"; if let i = made.firstIndex(where: { $0.0 == key }) { let m = made.remove(at: i); made.append(m); return m.1 }
        let room = own + (dark ? "night" : "day"); guard var i = image(room) else { return nil }; let all = i.extent
        for (n, at) in Scenery.all[view]?.boxes ?? [:] where down.contains(n) { if let p = image("\(room)_\(n)") { i = p.transformed(by: CGAffineTransform(translationX: ((at[0] + Self.size.width / 2) * Self.px).rounded(), y: ((at[1] + Self.size.height / 2) * Self.px).rounded())).composited(over: i) } }
        if dark { i = i.applyingFilter("CIExposureAdjust", parameters: ["inputEV": 0.7]) }
        if let lamp, let light = image(own + "led") { let (r, g, b) = Self.linear(lamp), k = Self.ledMax * (dark ? 0.75 : 0.65), w = 0.05 * max(r, g, b)              // no LED is one pure colour, and a bright core looks pale
            let v = { (c: CGFloat, x: Int) in CIVector(x: x == 0 ? (c + w) * k : 0, y: x == 1 ? (c + w) * k : 0, z: x == 2 ? (c + w) * k : 0, w: 0) }
            i = light.applyingFilter("CIColorMatrix", parameters: ["inputRVector": v(r, 0), "inputGVector": v(g, 1), "inputBVector": v(b, 2)]).applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: i]) }
        guard let o = ci.createCGImage(i, from: all, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }; if view.hasPrefix("turn") { return o }; made.append((key, o)); if made.count > 4 { made.removeFirst() }; return o
    }
}

/// Shows the case and takes every finger: any number on the buttons, one on the glass.
final class EggView: UIView {
    let egg: Egg, glass = CALayer(), shell = CALayer(); private var glow: UIColor?, link: CADisplayLink?, roles: [UITouch: Role] = [:], look = ""
    var mm: CGFloat = 6 { didSet { if mm != oldValue { setNeedsLayout() } } }
    enum Role: Equatable { case key(Key), glass, pinch, slide, none }
    init(_ e: Egg) {
        egg = e; super.init(frame: .zero); isMultipleTouchEnabled = true; layer.addSublayer(shell); layer.addSublayer(glass); glass.masksToBounds = true; glass.backgroundColor = UIColor.black.cgColor
        glass.magnificationFilter = .linear; glass.minificationFilter = .trilinear; glass.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "transform": NSNull(), "hidden": NSNull(), "cornerRadius": NSNull(), "anchorPoint": NSNull()]; glass.allowsEdgeAntialiasing = true; shell.actions = glass.actions
        isAccessibilityElement = true; accessibilityIdentifier = "egg"; accessibilityTraits = .allowsDirectInteraction
    }
    required init?(coder: NSCoder) { nil }
    override var accessibilityLabel: String? { get { "Zitro Ei, \(side.rawValue)" } set {} }
    override var accessibilityValue: String? { get { egg.alert != nil ? "klingelt" : egg.asleep ? "aus" : String(describing: type(of: egg.top)) } set {} }
    override func didMoveToWindow() { link?.invalidate(); link = nil; if window != nil { let l = CADisplayLink(target: self, selector: #selector(tick)); l.preferredFrameRateRange = .init(minimum: 15, maximum: 30, preferred: 30); l.add(to: .main, forMode: .common); link = l } }
    @objc private func tick() { egg.step(); turn(); if (glass.contents as AnyObject?) !== egg.picture { glass.contents = egg.picture }; paint() }
    /// Points per unit of the picture; on the neck at least so many that the jumper fills the screen.
    private var k: CGFloat { guard side == .neck, let w = window else { return mm }; let y = convert(CGPoint(x: 0, y: bounds.midY), to: nil).y; return max(mm, max(y, w.bounds.height - y) / 80 + 0.02, w.bounds.width / 80) }
    private func pt(_ p: [CGFloat]) -> CGPoint { CGPoint(x: bounds.midX + p[0] * k, y: bounds.midY - p[1] * k) }

    // ---- turning
    private(set) var side = Side.front; var turnedTo: (Side) -> Void = { _ in }
    /// Degrees about the long axis: 0 front, 180 back.
    private(set) var angle: CGFloat = 0
    private var spin: (from: CGFloat, to: CGFloat, since: Date)?, grip: (UITouch, CGFloat, CGFloat)?, quad: Quad?
    private var scene: (String, Scenery) { side == .neck ? ("neck", Scenery.all["neck"] ?? Scenery.all["front"]!) : Scenery.turned(angle) }
    func show(_ s: Side, still: Bool = false) {
        guard s != side || still else { return }; let was = side; side = s; egg.worn = s == .neck; roles = [:]; if two != nil { two = nil; _ = egg.pinch(.ended) }; grip = nil; spin = nil
        if was == .neck || s == .neck || still { angle = s == .back ? 180 : 0; if window != nil { let f = CATransition(); f.type = .fade; f.duration = 0.35; layer.add(f, forKey: "side") } } else { rest(at: s == .back ? 180 : 0) }
        setNeedsLayout()
    }
    /// Lets it turn on to the nearest place with that side up.
    private func rest(at a: CGFloat) { let to = a + ((angle - a) / 360).rounded() * 360; spin = (angle, to, Date()) }
    private func turn() {
        guard let s = spin else { return }; let x = min(1, -s.since.timeIntervalSinceNow / (0.15 + 0.45 * Double(abs(s.to - s.from)) / 180)); angle = s.from + (s.to - s.from) * CGFloat(x * x * (3 - 2 * x))
        if x >= 1 { angle = ((s.to.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360); spin = nil }
    }
    override func layoutSubviews() {
        look = ""; paint()
    }
    private func paint() {
        let shake = egg.motor.until > Date() && Int(Date().timeIntervalSince1970 * 30) % 2 == 0; transform = shake ? CGAffineTransform(translationX: 0.7, y: 0) : .identity
        guard bounds.width > 0 else { return }; let dark = traitCollection.userInterfaceStyle == .dark, lamp = egg.lamp, worn = side == .neck, down = [(0, "a"), (1, worn ? "c" : "b"), (2, worn ? "b" : "c")].filter { egg.down.contains($0.0) }.map(\.1).joined() + (egg.slide ? "s" : ""), (name, view) = scene
        let now = "\(name) \(k) \(down) \(dark) \(lamp?.description ?? "-") \(bounds.size)"; guard now != look else { return }; look = now
        if lamp != glow, window != nil { let f = CATransition(); f.type = .fade; f.duration = 0.12; shell.add(f, forKey: "glow") }; glow = lamp
        shell.frame = CGRect(x: bounds.midX - Plate.size.width / 2 * k, y: bounds.midY - Plate.size.height / 2 * k, width: Plate.size.width * k, height: Plate.size.height * k)
        shell.minificationFilter = .trilinear; shell.contents = Plate.shared.picture(name, dark: dark, lamp: lamp, down: down)
        // the wearer sees the case upside down; the picture is turned for them, so its upper left corner lies at the lower right of the panel
        quad = view.screen.map { l in let c = l.map(pt); return Quad(worn ? [c[2], c[3], c[0], c[1]] : c) }; glass.isHidden = quad == nil
        if let quad { glass.transform = CATransform3DIdentity; glass.anchorPoint = .zero; glass.bounds = CGRect(x: 0, y: 0, width: 466, height: 466); glass.position = .zero; glass.cornerRadius = 233; glass.transform = quad.transform(466) }
    }

    /// What a finger at a point touches. On the neck left and right follow the turned picture, so the button at the lower right is «next».
    func role(_ p: CGPoint) -> Role {
        guard spin == nil else { return .none }; let v = scene.1; if side != .neck, v.keys.isEmpty { return .none }
        if let q = quad { let u = q.into(p); if hypot(u.x - 0.5, u.y - 0.5) <= 0.5 { return .glass } }
        let reach = max(3.6, 22 / k), worn = side == .neck, all: [(String, Role)] = [("a", .key(.a)), ("b", .key(worn ? .c : .b)), ("c", .key(worn ? .b : .c)), ("s", .slide)]
        let l = all.compactMap { n, r in v.keys[n].map { (hypot(p.x - pt($0).x, p.y - pt($0).y) / k, r) } }; guard let best = l.min(by: { $0.0 < $1.0 }) else { return .none }
        return best.0 < reach + 2 ? best.1 : .none
    }
    private var two: (UITouch, UITouch)?
    private func mid(_ a: UITouch, _ b: UITouch) -> CGPoint { let p = px(a), q = px(b); return CGPoint(x: (p.x + q.x) / 2, y: (p.y + q.y) / 2) }
    private func apart(_ a: UITouch, _ b: UITouch) -> Double { let p = px(a), q = px(b); return hypot(p.x - q.x, p.y - q.y) }
    private func px(_ t: UITouch) -> CGPoint { let u = quad?.into(t.location(in: self)) ?? .zero; return CGPoint(x: u.x * 466, y: u.y * 466) }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) {
        for t in ts {
            var r = role(t.location(in: self))
            // Two fingers zoom where the program can, also when one of them, or both, land beside the small glass (the real panel needs two-finger firmware for that).
            if r == .glass || r == .none, two == nil, quad != nil, let a = roles.first(where: { $0.value == .glass })?.key ?? grip?.0, egg.pinch(.began(mid(a, t), apart(a, t))) {
                two = (a, t); roles[a] = .pinch; r = .pinch; if grip != nil { grip = nil; if side != .neck { rest(at: side == .back ? 180 : 0) } }
            } else if r == .glass, roles.values.contains(where: { $0 == .glass || $0 == .pinch }) { r = .pinch }           // elsewhere only the first finger counts
            roles[t] = r
            switch r { case .key(let k): egg.keyDown(k); case .glass: egg.touch(.began(px(t))); case .pinch: break; case .slide: egg.setSlide(!egg.slide)
            case .none: if side != .neck, grip == nil, roles.count == 1 { spin = nil; grip = (t, t.location(in: self).x, angle) } }                       // beside the case: take it and turn it
        }
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) {
        if let (a, b) = two, ts.contains(a) || ts.contains(b) { _ = egg.pinch(.moved(mid(a, b), apart(a, b))) }
        for t in ts { if roles[t] == .glass { egg.touch(.moved(px(t))) } else if let g = grip, g.0 === t { angle = g.2 + (t.location(in: self).x - g.1) / (24 * mm) * 180 / .pi } }
    }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) {
        if let (a, b) = two, ts.contains(a) || ts.contains(b) { two = nil; _ = egg.pinch(.ended) }                 // the finger that stays does nothing until it is lifted
        for t in ts {
            switch roles.removeValue(forKey: t) { case .key(let k): egg.keyUp(k); case .glass: egg.touch(.ended(px(t))); default: break }
            guard let g = grip, g.0 === t else { continue }; grip = nil; let moved = angle - g.2, back = Int((g.2 / 180).rounded())                      // a third of the way is enough
            let n = back + (abs(moved) < 50 ? 0 : max(1, Int((abs(moved) / 180).rounded())) * (moved > 0 ? 1 : -1)); spin = (angle, CGFloat(n) * 180, Date()); side = n % 2 == 0 ? .front : .back; turnedTo(side)
        }
    }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { touchesEnded(ts, with: e) }
}

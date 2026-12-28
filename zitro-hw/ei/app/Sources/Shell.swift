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

struct EggFace: UIViewRepresentable {
    @ObservedObject var egg: Egg; var mm: CGFloat
    func makeUIView(context: Context) -> EggView { EggView(egg) }
    func updateUIView(_ v: EggView, context: Context) { v.mm = mm }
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
        if let i = raw[n] { return i }; guard let u = Bundle.main.url(forResource: n, withExtension: n.contains("_") ? "png" : "heic") else { return nil }; let i = CIImage(contentsOf: u, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]); raw[n] = i; return i
    }
    static func linear(_ c: UIColor) -> (CGFloat, CGFloat, CGFloat) { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a); func f(_ v: CGFloat) -> CGFloat { let x = max(0, v); return x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4) }; return (f(r) * a, f(g) * a, f(b) * a) }
    /// `down`: which of a, b, c, s are pressed.
    func picture(dark: Bool, lamp: UIColor?, down: String) -> CGImage? {
        let key = "\(dark) \(lamp.map { "\(Self.linear($0))" } ?? "-") \(down)"; if let i = made.firstIndex(where: { $0.0 == key }) { let m = made.remove(at: i); made.append(m); return m.1 }
        let room = dark ? "night" : "day"; guard var i = image(room) else { return nil }; let all = i.extent
        for (n, at) in Self.parts where down.contains(n) { if let p = image("\(room)_\(n)") { i = p.transformed(by: CGAffineTransform(translationX: ((at.x + Self.size.width / 2) * Self.px).rounded(), y: ((at.y + Self.size.height / 2) * Self.px).rounded())).composited(over: i) } }
        if dark { i = i.applyingFilter("CIExposureAdjust", parameters: ["inputEV": 0.7]) }
        if let lamp, let light = image("led") { let (r, g, b) = Self.linear(lamp), k = Self.ledMax * (dark ? 0.75 : 0.65), w = 0.05 * max(r, g, b)              // no LED is one pure colour, and a bright core looks pale
            let v = { (c: CGFloat, x: Int) in CIVector(x: x == 0 ? (c + w) * k : 0, y: x == 1 ? (c + w) * k : 0, z: x == 2 ? (c + w) * k : 0, w: 0) }
            i = light.applyingFilter("CIColorMatrix", parameters: ["inputRVector": v(r, 0), "inputGVector": v(g, 1), "inputBVector": v(b, 2)]).applyingFilter("CIAdditionCompositing", parameters: [kCIInputBackgroundImageKey: i]) }
        guard let o = ci.createCGImage(i, from: all, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) else { return nil }; made.append((key, o)); if made.count > 4 { made.removeFirst() }; return o
    }
}

/// Shows the case and takes every finger: any number on the buttons, one on the glass.
final class EggView: UIView {
    let egg: Egg, glass = CALayer(), shell = CALayer(); private var glow: UIColor?, link: CADisplayLink?, roles: [UITouch: Role] = [:], look = ""
    var mm: CGFloat = 6 { didSet { if mm != oldValue { setNeedsLayout() } } }
    enum Role: Equatable { case key(Key), glass, slide, none }
    init(_ e: Egg) {
        egg = e; super.init(frame: .zero); isMultipleTouchEnabled = true; layer.addSublayer(shell); layer.addSublayer(glass); glass.masksToBounds = true; glass.backgroundColor = UIColor.black.cgColor
        glass.magnificationFilter = .linear; glass.minificationFilter = .trilinear; glass.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]; shell.actions = glass.actions
        isAccessibilityElement = true; accessibilityIdentifier = "egg"; accessibilityLabel = "Zitro Ei"; accessibilityTraits = .allowsDirectInteraction
    }
    required init?(coder: NSCoder) { nil }
    override var accessibilityValue: String? { get { egg.alert != nil ? "klingelt" : egg.asleep ? "aus" : String(describing: type(of: egg.top)) } set {} }
    override func didMoveToWindow() { link?.invalidate(); link = nil; if window != nil { let l = CADisplayLink(target: self, selector: #selector(tick)); l.preferredFrameRateRange = .init(minimum: 15, maximum: 30, preferred: 30); l.add(to: .main, forMode: .common); link = l } }
    @objc private func tick() { egg.step(); if (glass.contents as AnyObject?) !== egg.picture { glass.contents = egg.picture }; paint() }
    private func pt(_ p: CGPoint) -> CGPoint { CGPoint(x: bounds.midX + p.x * mm, y: bounds.midY - p.y * mm) }
    override func layoutSubviews() {
        let c = pt(Shell.screen), r = Shell.active * mm; glass.frame = CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r); glass.cornerRadius = r; look = ""; paint()
    }
    private func paint() {
        let shake = egg.motor.until > Date() && Int(Date().timeIntervalSince1970 * 30) % 2 == 0; transform = shake ? CGAffineTransform(translationX: 0.7, y: 0) : .identity
        guard bounds.width > 0 else { return }; let dark = traitCollection.userInterfaceStyle == .dark, lamp = egg.lamp, down = [(0, "a"), (1, "b"), (2, "c")].filter { egg.down.contains($0.0) }.map(\.1).joined() + (egg.slide ? "s" : "")
        let now = "\(mm) \(down) \(dark) \(lamp?.description ?? "-") \(bounds.size)"; guard now != look else { return }; look = now
        if lamp != glow, window != nil { let f = CATransition(); f.type = .fade; f.duration = 0.12; shell.add(f, forKey: "glow") }; glow = lamp
        shell.frame = CGRect(x: bounds.midX - Plate.size.width / 2 * mm, y: bounds.midY - Plate.size.height / 2 * mm, width: Plate.size.width * mm, height: Plate.size.height * mm)
        shell.minificationFilter = .trilinear; shell.contents = Plate.shared.picture(dark: dark, lamp: lamp, down: down)
    }

    private func role(_ p: CGPoint) -> Role {
        let v = CGPoint(x: (p.x - bounds.midX) / mm, y: (bounds.midY - p.y) / mm), reach = max(3.6, 22 / mm)
        let s = hypot(v.x - Shell.screen.x, v.y - Shell.screen.y)
        if s <= Shell.active { return .glass }
        var best: (CGFloat, Role) = (hypot(v.x - Shell.a.x, v.y - Shell.a.y), .key(.a))
        for (ang, k) in [(Shell.b, Role.key(.b)), (Shell.c, .key(.c)), (Shell.slide, .slide)] { let (q, n) = Shell.rim(ang), t = n * .pi / 180, d = hypot(v.x - q.x - 1.5 * sin(t), v.y - q.y - 1.5 * cos(t)); if d < best.0 { best = (d, k) } }
        return best.0 < reach + 2 ? best.1 : .none
    }
    private func px(_ t: UITouch) -> CGPoint { let p = t.location(in: self), k = 466 / (2 * Shell.active * mm); return CGPoint(x: (p.x - glass.frame.minX) * k, y: (p.y - glass.frame.minY) * k) }
    override func touchesBegan(_ ts: Set<UITouch>, with e: UIEvent?) {
        for t in ts {
            var r = role(t.location(in: self)); if r == .glass, roles.values.contains(.glass) { r = .none }        // the panel only follows one finger reliably
            roles[t] = r
            switch r { case .key(let k): egg.keyDown(k); case .glass: egg.touch(.began(px(t))); case .slide: egg.setSlide(!egg.slide); case .none: break }
        }
    }
    override func touchesMoved(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts where roles[t] == .glass { egg.touch(.moved(px(t))) } }
    override func touchesEnded(_ ts: Set<UITouch>, with e: UIEvent?) { for t in ts { switch roles.removeValue(forKey: t) { case .key(let k): egg.keyUp(k); case .glass: egg.touch(.ended(px(t))); default: break } } }
    override func touchesCancelled(_ ts: Set<UITouch>, with e: UIEvent?) { touchesEnded(ts, with: e) }
}

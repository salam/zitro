import UIKit

func rgb(_ r: Int, _ g: Int, _ b: Int) -> UIColor { UIColor(red: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1) }

/// The colours of the study's drawings (make_mocks.py).
enum C {
    static let white = UIColor.white, black = UIColor.black, ink = rgb(17, 17, 17)
    static let sub = rgb(165, 170, 180), acc = rgb(242, 183, 5), btn = rgb(60, 108, 201), tab = rgb(44, 47, 53), dark = rgb(40, 42, 48), key = rgb(66, 70, 80)
    static let green = rgb(76, 175, 80), red = rgb(214, 64, 56), blue = rgb(90, 160, 235)
    static let food = rgb(22, 163, 74), foodText = rgb(74, 210, 120), mati = rgb(255, 183, 77), bank = rgb(110, 180, 255)
    static let paper = rgb(250, 246, 236), felt = rgb(28, 48, 42), tile = rgb(248, 249, 252), pink = rgb(250, 190, 220), grey = rgb(90, 96, 108)
}

func mix(_ a: UIColor, _ b: UIColor, _ t: CGFloat) -> UIColor {
    func parts(_ c: UIColor) -> [CGFloat] { var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0; c.getRed(&r, green: &g, blue: &b, alpha: &a); return [r, g, b] }
    let p = parts(a), q = parts(b)
    return UIColor(red: p[0] + (q[0] - p[0]) * t, green: p[1] + (q[1] - p[1]) * t, blue: p[2] + (q[2] - p[2]) * t, alpha: 1)
}

/// Point at radius r and angle a, clockwise from 12 o'clock, on the 466 px screen.
func at(_ r: CGFloat, _ a: CGFloat) -> CGPoint { let t = (a - 90) * .pi / 180; return CGPoint(x: 233 + r * cos(t), y: 233 + r * sin(t)) }

/// The panel: 466 x 466 real pixels, RGB565. Everything the egg shows is drawn here, then the finished picture is scaled into the case,
/// so text is exactly as sharp or coarse as on the panel. Whatever can be tapped is registered while it is drawn.
final class Canvas {
    static let n = 466
    enum Anchor { case left, mid, right }
    struct Hit { let path: CGPath; let act: () -> Void; var id: Int? = nil }
    let cg: CGContext
    private(set) var hits: [Hit] = [], marks: [(CGPath, Int)] = []
    /// What the picture says, in the order it was drawn: for reading aloud, asking and pinning.
    private(set) var said: [String] = []; var quiet = false
    #if DEBUG
    /// Where each text stands, so that a test can tap it by its words.
    private(set) var spots: [(String, CGPoint)] = []
    #endif
    /// What of it is worth saying: words, times and amounts, but no single keys and signs.
    var spoken: [String] { said.filter { $0.contains(where: \.isLetter) && ($0.count > 1) || $0.count > 2 && $0.contains(where: \.isNumber) } }
    private static var fonts: [String: UIFont] = [:]

    init() {
        cg = CGContext(data: nil, width: Self.n, height: Self.n, bitsPerComponent: 8, bytesPerRow: Self.n * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        cg.translateBy(x: 0, y: CGFloat(Self.n)); cg.scaleBy(x: 1, y: -1)
    }

    func frame(_ draw: (Canvas) -> Void) {
        hits = []; marks = []; said = []; quiet = false
        #if DEBUG
        spots = []
        #endif
        UIGraphicsPushContext(cg); cg.saveGState()
        fill(CGRect(x: 0, y: 0, width: 466, height: 466), C.black)
        draw(self)
        cg.restoreGState(); UIGraphicsPopContext()
    }

    /// The finished picture, reduced to the panel's 65,536 colours.
    func image() -> CGImage? {
        let p = cg.data!.bindMemory(to: UInt32.self, capacity: Self.n * Self.n)
        for i in 0..<Self.n * Self.n { let v = p[i] & 0xFFF8FCF8; p[i] = v | ((v >> 5) & 0x00070007) | ((v >> 6) & 0x00000300) }
        return cg.makeImage()
    }

    // ---- shapes
    func fill(_ r: CGRect, _ c: UIColor, radius: CGFloat = 0) {
        cg.setFillColor(c.cgColor)
        if radius > 0 { cg.addPath(CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2, r.height / 2), cornerHeight: min(radius, r.width / 2, r.height / 2), transform: nil)); cg.fillPath() } else { cg.fill(r) }
    }
    func rect(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ c: UIColor, _ radius: CGFloat = 0) { fill(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0), c, radius: radius) }
    func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: UIColor) { cg.setFillColor(c.cgColor); cg.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)) }
    func dot(_ p: CGPoint, _ r: CGFloat, _ c: UIColor) { dot(p.x, p.y, r, c) }
    func line(_ p: [CGPoint], _ c: UIColor, _ w: CGFloat, round: Bool = false) {
        guard let f = p.first else { return }
        cg.setStrokeColor(c.cgColor); cg.setLineWidth(w); cg.setLineCap(round ? .round : .butt); cg.setLineJoin(.round)
        cg.move(to: f); for q in p.dropFirst() { cg.addLine(to: q) }; if p.count == 1 { cg.addLine(to: f) }
        cg.strokePath()
    }
    func poly(_ p: [CGPoint], _ c: UIColor) { cg.setFillColor(c.cgColor); cg.addLines(between: p); cg.closePath(); cg.fillPath() }
    /// Arc with its outer edge at radius r; angles clockwise from 12 o'clock.
    func arc(_ r: CGFloat, _ a0: CGFloat, _ a1: CGFloat, _ c: UIColor, _ w: CGFloat, centre: CGPoint = CGPoint(x: 233, y: 233)) {
        guard a1 > a0 else { return }
        cg.setStrokeColor(c.cgColor); cg.setLineWidth(w); cg.setLineCap(.butt)
        cg.addArc(center: centre, radius: r - w / 2, startAngle: (a0 - 90) * .pi / 180, endAngle: (a1 - 90) * .pi / 180, clockwise: false); cg.strokePath()
    }
    func ring(_ part: CGFloat, _ c: UIColor = C.acc, inset: CGFloat = 10, width: CGFloat = 12) {
        arc(233 - inset, 0, 360, C.dark, width); arc(233 - inset, 0, 360 * min(1, max(0, part)), c, width)
    }
    static func sectorPath(_ r0: CGFloat, _ r1: CGFloat, _ a0: CGFloat, _ a1: CGFloat, gap: CGFloat = 5) -> CGPath {
        let p = CGMutablePath(), n = max(12, Int((a1 - a0) / 3)); var pts: [CGPoint] = []
        for (r, rev) in [(r1, false), (r0, true)] {
            let g = gap / 2 / max(r, 1) * 180 / .pi
            for i in 0...n { let k = CGFloat(rev ? n - i : i) / CGFloat(n); pts.append(at(r, a0 + g + (a1 - a0 - 2 * g) * k)) }
        }
        p.addLines(between: pts); p.closeSubpath(); return p
    }
    func sector(_ r0: CGFloat, _ r1: CGFloat, _ a0: CGFloat, _ a1: CGFloat, _ c: UIColor, gap: CGFloat = 5, id: Int? = nil, tap: (() -> Void)? = nil) {
        let p = Self.sectorPath(r0, r1, a0, a1, gap: gap); cg.setFillColor(c.cgColor); cg.addPath(p); cg.fillPath()
        if let tap { hit(p, id: id, tap) }
    }
    func tri(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ dir: String, _ c: UIColor) {
        switch dir {
        case "right": poly([CGPoint(x: x - r + 1, y: y - r), CGPoint(x: x - r + 1, y: y + r), CGPoint(x: x + r, y: y)], c)
        case "left": poly([CGPoint(x: x + r - 1, y: y - r), CGPoint(x: x + r - 1, y: y + r), CGPoint(x: x - r, y: y)], c)
        default: poly([CGPoint(x: x - r, y: y - r + 1), CGPoint(x: x + r, y: y - r + 1), CGPoint(x: x, y: y + r)], c)
        }
    }
    func pause(_ x: CGFloat, _ y: CGFloat, _ playing: Bool, r: CGFloat = 50) {
        dot(x, y, r, C.white)
        if playing { rect(x - r * 0.36, y - r * 0.44, x - r * 0.14, y + r * 0.44, C.ink); rect(x + r * 0.14, y - r * 0.44, x + r * 0.36, y + r * 0.44, C.ink) }
        else { poly([CGPoint(x: x - r * 0.3, y: y - r * 0.45), CGPoint(x: x - r * 0.3, y: y + r * 0.45), CGPoint(x: x + r * 0.5, y: y)], C.ink) }
    }
    func tick(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ on: Bool) {
        dot(x, y, r, on ? C.green : C.key)
        if on { line([CGPoint(x: x - r * 0.45, y: y), CGPoint(x: x - r * 0.1, y: y + r * 0.38), CGPoint(x: x + r * 0.48, y: y - r * 0.36)], C.white, 5) }
    }

    // ---- text
    static func font(_ px: CGFloat, _ w: CGFloat = 600) -> UIFont {
        let k = "\(px)-\(w)"; if let f = fonts[k] { return f }
        let d = UIFontDescriptor(name: "Roboto", size: px).addingAttributes([UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [2003265652: w]])
        let f = UIFont(descriptor: d, size: px); fonts[k] = f; return f
    }
    static func width(_ t: String, _ px: CGFloat, _ w: CGFloat = 600) -> CGFloat { (t as NSString).size(withAttributes: [.font: font(px, w)]).width }
    /// Text with its baseline at y. `fit`: greatest width; the text shrinks to 70 % at most and is then cut.
    func text(_ x: CGFloat, _ y: CGFloat, _ t: String, _ px: CGFloat, _ c: UIColor = C.white, _ w: CGFloat = 600, _ a: Anchor = .mid, fit: CGFloat? = nil, font custom: UIFont? = nil, edge: CGFloat = 0, rim: UIColor = C.ink) {
        if !quiet, custom == nil, !t.isEmpty { said.append(t) }
        #if DEBUG
        spots.append((t, CGPoint(x: a == .left ? x + 12 : a == .mid ? x : x - 12, y: y - px * 0.35)))
        #endif
        var t = t, px = px, wd = custom.map { (t as NSString).size(withAttributes: [.font: $0]).width } ?? Self.width(t, px, w)
        if let fit, wd > fit {
            px *= max(0.7, fit / wd * 0.995); wd = Self.width(t, px, w)     // a hair smaller, or rounding would cut the text
            if wd > fit { while t.count > 1, Self.width(t + "…", px, w) > fit { t.removeLast() }; t = t.trimmingCharacters(in: .whitespaces) + "…"; wd = Self.width(t, px, w) }
        }
        let f = custom ?? Self.font(px, w); var at: [NSAttributedString.Key: Any] = [.font: f, .foregroundColor: c]
        let p = CGPoint(x: a == .left ? x : a == .mid ? x - wd / 2 : x - wd, y: y - f.ascender)
        if edge > 0 { at[.strokeColor] = rim; at[.strokeWidth] = edge * 200 / f.pointSize; (t as NSString).draw(at: p, withAttributes: at); at[.strokeColor] = nil; at[.strokeWidth] = nil }
        (t as NSString).draw(at: p, withAttributes: at)
    }
    private static var emojis: [String: UIImage] = {
        #if targetEnvironment(simulator)
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: "/System/Library/Fonts/Apple Color Emoji.ttc") as CFURL, .process, nil)     // this simulator comes without the emoji font; the Mac has it
        #endif
        return [:]
    }()
    /// Emoji, drawn once and kept as a picture.
    func emo(_ x: CGFloat, _ y: CGFloat, _ e: String, _ px: CGFloat, dim: Bool = false) {
        if let n = Self.icon(e) { pic(n, x, y, px * 1.08, dim: dim); return }
        let k = "\(e)\(px)"
        let im = Self.emojis[k] ?? {
            let t = NSAttributedString(string: e, attributes: [.font: UIFont(name: "AppleColorEmoji", size: px * 0.86) ?? .systemFont(ofSize: px * 0.86)]), z = t.size(), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
            let i = UIGraphicsImageRenderer(size: CGSize(width: ceil(z.width), height: ceil(z.height)), format: f).image { _ in t.draw(at: .zero) }
            Self.emojis[k] = i; return i
        }()
        im.draw(at: CGPoint(x: x - im.size.width / 2, y: y - im.size.height / 2), blendMode: .normal, alpha: dim ? 0.35 : 1)
    }
    /// Our own cut-paper picture for an emoji, or the icon of a service by its name, as in «app-mati», or a picture that no emoji has, as in «x-cave» (Resources/icons, named after its code points), also for its variants in skin tone and gender; nil: none drawn yet, and the emoji itself is shown.
    static func icon(_ e: String) -> String? {
        if let n = icons[e] { return n.isEmpty ? nil : n }; if e.hasPrefix("app-") || e.hasPrefix("x-") { icons[e] = e; return e }; let u = e.unicodeScalars.filter { $0.value != 0xFE0F }, plain = u.filter { !(0x1F3FB...0x1F3FF).contains($0.value) }
        func name(_ l: some Sequence<Unicode.Scalar>) -> String { l.map { String($0.value, radix: 16) }.joined(separator: "-") }
        let n = [name(u), twins[name(u)], name(plain), twins[name(plain)]].compactMap { $0 }.first { Bundle.main.url(forResource: $0, withExtension: "png") != nil } ?? ""; icons[e] = n; return n.isEmpty ? nil : n
    }
    private static var icons: [String: String] = [:]
    private static let twins: [String: String] = Bundle.main.url(forResource: "icon-twins", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    private static var pics: [String: UIImage] = [:]
    /// A picture of the app by its name, its longer side `px` wide, scaled once and kept.
    func pic(_ n: String, _ x: CGFloat, _ y: CGFloat, _ px: CGFloat, dim: Bool = false) {
        let k = "\(n)\(px)"; if Self.pics[k] == nil, let i = UIImage(named: n) {
            let z = px / max(i.size.width, i.size.height), f = UIGraphicsImageRendererFormat(), to = CGSize(width: i.size.width * z, height: i.size.height * z); f.scale = 1; f.opaque = false
            Self.pics[k] = UIGraphicsImageRenderer(size: to, format: f).image { c in c.cgContext.interpolationQuality = .high; i.draw(in: CGRect(origin: .zero, size: to)) }
        }
        guard let im = Self.pics[k] else { return }; im.draw(at: CGPoint(x: x - im.size.width / 2, y: y - im.size.height / 2), blendMode: .normal, alpha: dim ? 0.35 : 1)
    }
    /// Usable width of the circle for a line of text with its baseline at y.
    static func chord(_ y: CGFloat, _ margin: CGFloat, _ px: CGFloat) -> CGFloat {
        let r = 233 - margin; return [y - px * 0.41, y - px * 1.05].map { let d = abs($0 - 233); return d >= r ? 0 : 2 * sqrt(r * r - d * d) }.min()!
    }
    /// Lines as wide as the circle allows at their height, or as wide as `column`.
    static func wrap(_ t: String, _ px: CGFloat, _ w: CGFloat = 400, y: CGFloat, margin: CGFloat = 34, lh: CGFloat, column: CGFloat? = nil) -> [(String, CGFloat)] {
        var out: [(String, CGFloat)] = [], cur = "", y = y
        for wd in t.split(whereSeparator: { $0.isWhitespace }) {
            let n = cur.isEmpty ? String(wd) : cur + " " + wd
            if cur.isEmpty || width(n, px, w) <= (column ?? max(60, chord(y, margin, px))) { cur = n } else { out.append((cur, y)); cur = String(wd); y += lh }
        }
        if !cur.isEmpty { out.append((cur, y)) }
        return out
    }
    /// Centred paragraph in the circle; returns the baseline below the last line.
    @discardableResult func para(_ t: String, _ px: CGFloat, _ c: UIColor = C.white, _ w: CGFloat = 400, y: CGFloat, margin: CGFloat = 34, lh: CGFloat? = nil, until: CGFloat = 400) -> CGFloat {
        let lh = lh ?? px * 1.3, all = Self.wrap(t, px, w, y: y, margin: margin, lh: lh), shown = all.filter { $0.1 <= until }; var last = y
        let n = said.count; defer { if said.count > n { said.replaceSubrange(n..., with: [t]) } }                 // whole, not line by line, for reading aloud
        for (i, l) in shown.enumerated() { text(233, l.1, i == shown.count - 1 && shown.count < all.count ? l.0 + " …" : l.0, px, c, w, fit: i == shown.count - 1 ? 440 : nil); last = l.1 }
        return last + lh
    }

    // ---- touch
    /// `id`: which thing of the program lies there, for the long touch.
    /// «Hold and speak» with an arrow towards the blue button.
    func talk(_ y: CGFloat, up: Bool, px: CGFloat = 26) {
        let t = "Halten und sprechen", w = Self.width(t, px, 500), x = 233 - (w + 54) / 2, m = y - px * 0.36, h: CGFloat = up ? -1 : 1
        line([CGPoint(x: x + 7, y: m - 11 * h), CGPoint(x: x + 7, y: m + 10 * h)], C.white, 3); line([CGPoint(x: x, y: m + 3 * h), CGPoint(x: x + 7, y: m + 11 * h), CGPoint(x: x + 14, y: m + 3 * h)], C.white, 3)
        dot(x + 34, m, 11, C.btn); text(x + 54, y, t, px, C.white, 500, .left)
    }
    func hit(_ p: CGPath, id: Int? = nil, _ act: @escaping () -> Void) { hits.append(Hit(path: p, act: act, id: id)) }
    func hit(_ r: CGRect, id: Int? = nil, _ act: @escaping () -> Void) { hit(CGPath(rect: r, transform: nil), id: id, act) }
    func hit(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, id: Int? = nil, _ act: @escaping () -> Void) { hit(CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil), id: id, act) }
    func mark(_ r: CGRect, _ i: Int) { marks.append((CGPath(rect: r, transform: nil), i)) }
    func thing(_ p: CGPoint) -> Int? { hits.last { $0.id != nil && $0.path.contains(p) }?.id ?? marks.last { $0.0.contains(p) }?.1 }
    func pill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ t: String, _ c: UIColor, _ px: CGFloat = 30, ink: UIColor = C.white, _ act: @escaping () -> Void) {
        let r = CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h); fill(r, c, radius: min(30, h / 2)); text(x, y + px * 0.35, t, px, ink, 600, fit: w - 16); hit(r.insetBy(dx: -4, dy: -6), act)
    }

    // ---- the marks beside the three buttons, as in the study
    enum Mark { case none, back, cancel }
    /// Worn on the neck the picture stands on its head: next and back lie at the lower right and left, the front button at the top.
    var worn = false
    var nextAt: CGFloat { worn ? 116 : 30 }
    var backAt: CGFloat { worn ? 210 : 296 }
    static let u: CGFloat = 0.1275 / (36.35 / 466)
    func tabs(next: Bool = true, menu: Bool = true, back: Mark = .back, a: Bool = true, live: Bool = false, mic: UIColor = C.btn, ask: Bool = false) {
        let band = 22 * Self.u, mid = 233 - band / 2
        if next || menu {
            arc(233, nextAt, nextAt + 34, C.tab, band)
            if next { let p = at(mid, nextAt + (worn && menu ? 25 : 9)); if ask { let q = quiet; quiet = true; text(p.x, p.y + 10, "?", 28, C.white, 700); quiet = q } else { tri(p.x, p.y, 5 * Self.u, "right", C.white) } }
            if menu { let p = at(mid, nextAt + (next ? worn ? 9 : 25 : 17)); for k in [-1, 0, 1] as [CGFloat] { dot(p.x + k * 6.5, p.y + k * 3.9, 2.2, C.white) } }
        }
        if back != .none {
            arc(233, backAt, backAt + 34, C.tab, band); let p = at(mid, backAt + 17), r: CGFloat = 6.5
            if back == .back { tri(p.x, p.y, 5 * Self.u, "left", C.white) }
            else { line([CGPoint(x: p.x - r, y: p.y - r), CGPoint(x: p.x + r, y: p.y + r)], C.white, 3); line([CGPoint(x: p.x - r, y: p.y + r), CGPoint(x: p.x + r, y: p.y - r)], C.white, 3) }
        }
        if a {
            let y: CGFloat = worn ? 0 : 466; if live { dot(233, y, 58, mix(C.black, mic, 0.35)) }
            dot(233, y, live ? 48 : 36, mic); micIcon(233, worn ? 15 : 448, 1.55, C.white)
        }
    }
    func micIcon(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ c: UIColor) {
        rect(x - 2 * s, y - 5 * s, x + 2 * s, y + 2 * s, c, 2 * s); arc(4.4 * s, 90, 270, c, s, centre: CGPoint(x: x, y: y)); line([CGPoint(x: x, y: y + 4 * s), CGPoint(x: x, y: y + 6 * s)], c, s)
    }
    func image(_ im: UIImage, _ r: CGRect) { im.draw(in: r) }

    // ---- along the rim
    /// Turns everything drawn inside around the middle of the screen: what is drawn at 12 o'clock appears at `a` degrees.
    func turned(_ a: CGFloat, _ f: () -> Void) { cg.saveGState(); cg.translateBy(x: 233, y: 233); cg.rotate(by: a * .pi / 180); cg.translateBy(x: -233, y: -233); f(); cg.restoreGState() }
    static func degrees(_ px: CGFloat, _ r: CGFloat) -> CGFloat { px / r * 180 / .pi }
    /// Text bent along the circle, its baseline at radius r and its middle at angle a.
    func bent(_ t: String, _ r: CGFloat, _ a: CGFloat, _ px: CGFloat, _ c: UIColor = C.white, _ w: CGFloat = 600) {
        let was = quiet; quiet = true; let all = Self.degrees(Self.width(t, px, w), r), l = Array(t); var x: CGFloat = 0
        let low = a > 90 && a < 270                                                 // in the lower half the letters stand the other way round
        for (i, ch) in l.enumerated() { let n = Self.width(String(l[...i]), px, w), q = Self.degrees((x + n) / 2, r) - all / 2; turned(low ? a - q + 180 : a + q) { text(233, low ? 233 + r + px * 0.7 : 233 - r, String(ch), px, c, w) }; x = n }
        quiet = was
    }
    /// Stairs as on the iPhone: the reached ones white, the others dark.
    func stairs(_ on: Int, _ a: CGFloat, _ c: UIColor = C.white) { for i in 0..<4 { let h = 8 + CGFloat(i) * 5; turned(a + Self.degrees(CGFloat(i) * 8 - 12, 214)) { rect(230, 30 - h, 236, 30, i < on ? c : C.key, 2) } } }
    /// WiFi: a dot and three pieces of circles around it.
    func waves(_ on: Int, _ a: CGFloat, _ c: UIColor = C.white) { turned(a) { let o = CGPoint(x: 233, y: 29); dot(o.x, o.y - 1, 3.2, on > 0 ? c : C.key); for i in 0..<3 { arc(10 + CGFloat(i) * 6.5, -43, 43, i < on ? c : C.key, 4, centre: o) } } }
    /// No internet: the globe, crossed out.
    func offline(_ a: CGFloat, _ c: UIColor = C.white) {
        turned(a) {
            let o = CGPoint(x: 233, y: 21), r: CGFloat = 13; cg.setStrokeColor(c.cgColor); cg.setLineWidth(1.8)
            cg.strokeEllipse(in: CGRect(x: o.x - r, y: o.y - r, width: 2 * r, height: 2 * r)); cg.strokeEllipse(in: CGRect(x: o.x - 5.5, y: o.y - r, width: 11, height: 2 * r)); for y in [-5, 5] as [CGFloat] { line([CGPoint(x: o.x - 12, y: o.y + y), CGPoint(x: o.x + 12, y: o.y + y)], c, 1.8) }
            struck(o)
        }
    }
    /// Silent: the loudspeaker, crossed out.
    func muted(_ a: CGFloat, _ c: UIColor = C.white) {
        turned(a) {
            let o = CGPoint(x: 233, y: 21); poly([(-13, -5.5), (-7, -5.5), (3, -13), (3, 13), (-7, 5.5), (-13, 5.5)].map { CGPoint(x: o.x + $0.0, y: o.y + $0.1) }, c)
            for r in [9, 14] as [CGFloat] { arc(r, 50, 130, c, 2.2, centre: o) }
            struck(o, 4.6, 2.2)
        }
    }
    private func struck(_ o: CGPoint, _ gap: CGFloat = 6, _ w: CGFloat = 2.8) { let p = [CGPoint(x: o.x - 12, y: o.y - 12), CGPoint(x: o.x + 12, y: o.y + 12)]; line(p, C.black, gap, round: true); line(p, C.acc, w, round: true) }
    /// [▮▮▯] bent along the rim, middle at angle a.
    func cell(_ level: Int, _ a: CGFloat, low: Bool = false, charging: Bool = false) {
        let h: CGFloat = 7.2, line = low ? C.red : C.sub; cg.setStrokeColor(line.cgColor); cg.setLineWidth(2); cg.setLineJoin(.round); cg.addPath(Self.sectorPath(203, 224, a - h, a + h, gap: 0)); cg.strokePath(); arc(218, a + h + 0.5, a + h + 1.5, line, 9)
        for i in 0..<3 { let x = a - h + 0.95 + CGFloat(i) * 4.45; arc(220.5, x, x + 4, i < level ? charging ? C.green : low ? C.red : C.white : C.dark, 14) }
        if charging { turned(a) { poly([(236, 9), (227, 21), (233, 21), (230, 31), (240, 18), (234, 18)].map { CGPoint(x: $0.0, y: $0.1) }, C.white) } }
    }
}

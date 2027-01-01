import UIKit
import simd

/// The eye above a ball: which point of it lies in the middle of the screen, and how many pixels its radius has. The same for a street and for the whole globe.
struct Gaze {
    static let earth = 6_378_137.0
    var lat: Double, lon: Double, r: Double
    let e: SIMD3<Double>, n: SIMD3<Double>, u: SIMD3<Double>
    init(_ lat: Double, _ lon: Double, _ r: Double) {
        self.lat = lat; self.lon = lon; self.r = r; let a = lat * .pi / 180, o = lon * .pi / 180
        e = [-sin(o), cos(o), 0]; n = [-sin(a) * cos(o), -sin(a) * sin(o), cos(a)]; u = [cos(a) * cos(o), cos(a) * sin(o), sin(a)]
    }
    static func unit(_ lat: Double, _ lon: Double) -> SIMD3<Double> { let a = lat * .pi / 180, o = lon * .pi / 180; return [cos(a) * cos(o), cos(a) * sin(o), sin(a)] }
    /// On the screen; nil: behind the ball.
    func screen(_ v: SIMD3<Double>) -> CGPoint? { simd_dot(v, u) <= 0 ? nil : CGPoint(x: 233 + simd_dot(v, e) * r, y: 233 - simd_dot(v, n) * r) }
    func screen(_ lat: Double, _ lon: Double) -> CGPoint? { screen(Self.unit(lat, lon)) }
    /// Latitude and longitude under a point of the screen; nil: beside the ball.
    func ground(_ p: CGPoint) -> (lat: Double, lon: Double)? {
        let x = (p.x - 233) / r, y = (233 - p.y) / r, q = x * x + y * y; guard q < 1 else { return nil }
        let v = e * x + n * y + u * (1 - q).squareRoot(); return (asin(max(-1, min(1, v.z))) * 180 / .pi, atan2(v.y, v.x) * 180 / .pi)
    }
    /// Metres on the Earth for one pixel in the middle.
    var metres: Double { Self.earth / r }
}

/// Coasts, lakes, rivers, borders and names between the street map and the globe: Natural Earth, made by tools/atlas_data.py.
final class Atlas: @unchecked Sendable {
    struct Path { let layer: UInt8, zoom: Double, from: Int, to: Int, mid: SIMD3<Float>, reach: Float }
    struct Name { let text: String, at: SIMD3<Double>, zoom: Double, city: Bool }
    private(set) var points: [SIMD3<Float>] = [], paths: [Path] = [], names: [Name] = []
    static let land = rgb(246, 244, 232), sea = rgb(176, 217, 246), lake = rgb(176, 217, 246), shore = rgb(60, 150, 210), border = rgb(150, 90, 130), ink = rgb(20, 20, 20)
    /// Read in the background at the first use, about 0.1 s.
    nonisolated(unsafe) private static var kept: Atlas?; nonisolated(unsafe) private static var asked = false
    @MainActor static var shared: Atlas? { if kept == nil, !asked { asked = true; Task.detached(priority: .userInitiated) { let a = Atlas(); await MainActor.run { kept = a } } }; return kept }
    @MainActor static func now() -> Atlas { if let k = kept { return k }; let a = Atlas(); kept = a; return a }

    init() {
        guard let u = Bundle.main.url(forResource: "atlas", withExtension: "bin"), let d = try? Data(contentsOf: u), d.count > 8, d.prefix(4) == Data("ZATL".utf8) else { return }
        d.withUnsafeBytes { b in
            var i = 8; func at<T: FixedWidthInteger>(_ t: T.Type) -> Int { defer { i += MemoryLayout<T>.size }; return Int(T(littleEndian: b.loadUnaligned(fromByteOffset: i, as: t))) }
            let all = Int(UInt32(littleEndian: b.loadUnaligned(fromByteOffset: 4, as: UInt32.self))); paths.reserveCapacity(all); points.reserveCapacity(d.count / 4)
            for _ in 0..<all {
                guard i + 16 <= b.count else { return }; let layer = at(UInt8.self), zoom = at(UInt8.self); i += 2; let n = at(UInt32.self); guard n > 0, i + 4 + 4 * n <= b.count else { return }
                var x = at(Int32.self), y = at(Int32.self), sum = SIMD3<Float>(); let from = points.count
                for k in 0..<n { if k > 0 { x += at(Int16.self); y += at(Int16.self) }; let v = SIMD3<Float>(Gaze.unit(Double(y) / 2000, Double(x) / 2000)); points.append(v); sum += v }
                let mid = simd_length(sum) > 1e-6 ? simd_normalize(sum) : [0, 0, 1]; var c: Float = 1; for v in points[from...] { c = min(c, simd_dot(v, mid)) }
                paths.append(Path(layer: UInt8(layer), zoom: Double(zoom) / 10, from: from, to: points.count, mid: mid, reach: acos(max(-1, min(1, c)))))
            }
        }
        if let u = Bundle.main.url(forResource: "names", withExtension: "json"), let d = try? Data(contentsOf: u), let l = (try? JSONSerialization.jsonObject(with: d)) as? [[Any]] {
            names = l.compactMap { x in guard x.count > 4, let t = x[0] as? String, let a = x[1] as? Double, let o = x[2] as? Double, let z = x[3] as? Double, let k = x[4] as? Int else { return nil }; return Name(text: t, at: Gaze.unit(a, o), zoom: z, city: k == 1) }
        }
    }

    /// One outline on the screen. Points outside are left out as long as they all lie beyond the same edge, and so are points closer than a pixel to the last one;
    /// what lies behind the ball is pushed to its rim, which is why outlines are only filled while the rim is off the screen.
    func trace(_ q: Path, _ g: Gaze, into to: CGMutablePath, line: Bool) {
        let e = SIMD3<Float>(g.e), n = SIMD3<Float>(g.n), u = SIMD3<Float>(g.u), r = Float(g.r), low: Float = -12, high: Float = 478
        var run: UInt8 = 0, open = false, wait: SIMD2<Float>?, last = SIMD2<Float>(1e9, 1e9), rim: SIMD2<Float>?, before = SIMD3<Float>()
        func put(_ p: SIMD2<Float>) { let c = CGPoint(x: Double(p.x), y: Double(p.y)); if open { to.addLine(to: c) } else { to.move(to: c); open = true }; last = p }
        func feed(_ p: SIMD2<Float>) {
            let c: UInt8 = (p.x < low ? 1 : p.x > high ? 2 : 0) | (p.y < low ? 4 : p.y > high ? 8 : 0)
            if open, c != 0, run & c != 0 { run &= c; wait = p; return }
            if let w = wait { put(w); wait = nil }; if open, c == 0, run == 0, simd_distance_squared(p, last) < 2.5 { return }; put(p); run = c
        }
        for i in q.from..<q.to {
            let v = points[i]; defer { before = v }
            // the outlines are cut at 180° and at the pole: that cut is no coast
            if line, q.layer == 0, i > q.from, (abs(v.y) < 2e-5 && v.x < 0 && abs(before.y) < 2e-5 && before.x < 0) || (v.z < -0.9999) { open = false; wait = nil; run = 0; rim = nil }
            var p = SIMD2<Float>(simd_dot(v, e), simd_dot(v, n)); let back = simd_dot(v, u) < 0
            if back {
                if line { if let w = wait { put(w) }; open = false; wait = nil; run = 0; continue }
                let l = simd_length(p); p = l > 1e-6 ? p / l : [1, 0]; if let o = rim, simd_dot(o, p) < 0 { let m = o + p, k = simd_length(m); let h = k > 1e-3 ? m / k : SIMD2(-p.y, p.x); feed([233 + h.x * r, 233 - h.y * r]) }; rim = p
            } else { rim = nil }
            feed([233 + p.x * r, 233 - p.y * r])
        }
        if let w = wait { put(w) }; if open, !line { to.closeSubpath() }
    }
    private func seen(_ q: Path, _ g: Gaze) -> Bool { let half = Float(asin(min(1, 335 / g.r))), a = acos(max(-1, min(1, simd_dot(q.mid, SIMD3<Float>(g.u))))); return a < q.reach + half + 0.0005 && Double(q.reach) * g.r > 0.8 }
    /// The zoom of web maps that shows about as much.
    static func zoom(_ g: Gaze) -> Double { log2(156_543 * max(0.2, cos(g.lat * .pi / 180)) / g.metres) }

    @MainActor func ground(_ s: Canvas, _ g: Gaze) {
        let c = s.cg, z = Self.zoom(g), l = paths.filter { ($0.layer == 0 || $0.layer > 2 || $0.zoom <= z + ($0.layer == 2 && z < 6 ? -0.3 : 0.5)) && seen($0, g) }; s.rect(0, 0, 466, 466, Self.sea); c.setLineJoin(.round); c.setLineCap(.round)
        let land = CGMutablePath(); for q in l where q.layer == 0 { trace(q, g, into: land, line: false) }; c.setFillColor(Self.land.cgColor); c.addPath(land); c.fillPath(using: .evenOdd)
        stroke(s, l, g, 0, Self.shore, 1.2); stroke(s, l, g, 2, Self.shore, z > 6.5 ? 1.8 : 1)
        c.setFillColor(Self.lake.cgColor); for q in l where q.layer == 1 { let p = CGMutablePath(); trace(q, g, into: p, line: false); c.addPath(p); c.fillPath() }; stroke(s, l, g, 1, Self.shore, 1)
        borders(s, g, Self.border, 2)
    }
    private func stroke(_ s: Canvas, _ l: [Path], _ g: Gaze, _ layer: UInt8, _ c: UIColor, _ w: CGFloat) { let p = CGMutablePath(); for q in l where q.layer == layer { trace(q, g, into: p, line: true) }; s.cg.setStrokeColor(c.cgColor); s.cg.setLineWidth(w); s.cg.addPath(p); s.cg.strokePath() }
    @MainActor func borders(_ s: Canvas, _ g: Gaze, _ c: UIColor, _ w: CGFloat) { let l = paths.filter { $0.layer > 2 && seen($0, g) }; stroke(s, l, g, 3, c, w); s.cg.setLineDash(phase: 0, lengths: [5, 4]); stroke(s, l, g, 4, c, w); s.cg.setLineDash(phase: 0, lengths: []) }
    /// Names by weight, none over another one.
    @MainActor func names(_ s: Canvas, _ g: Gaze, over dark: Bool, taken: [CGRect]) {
        let z = Self.zoom(g), was = s.quiet; var full = taken, left = 24; s.quiet = true; defer { s.quiet = was }
        for x in names where x.zoom <= z + (x.city ? -0.2 : 0.3) && (x.city || z < 6.8) {
            guard simd_dot(x.at, g.u) > 0.3, let p = g.screen(x.at), hypot(p.x - 233, p.y - 233) < 218 else { continue }; let px: CGFloat = x.city ? 22 : 24, w = Canvas.width(x.text, px, x.city ? 500 : 700), y = x.city ? p.y - 9 : p.y + 8, r = CGRect(x: p.x - w / 2 - 3, y: y - px * 0.8, width: w + 6, height: px)
            guard [CGPoint(x: r.minX, y: r.midY), CGPoint(x: r.maxX, y: r.midY)].allSatisfy({ hypot($0.x - 233, $0.y - 233) < 228 }), !full.contains(where: { $0.intersects(r) }) else { continue }; full.append(r)
            if x.city { s.dot(p, 4.5, dark ? C.ink : C.white); s.dot(p, 3, dark ? C.white : Self.ink) }; s.text(p.x, y, x.text, px, dark ? C.white : Self.ink, x.city ? 500 : 700, edge: 2.4, rim: dark ? C.ink : C.white); left -= 1; if left == 0 { return }
        }
    }
}

/// The picture around a ball, as a flat sheet: longitude to the right, latitude up.
final class Skin: @unchecked Sendable {
    let w: Int, h: Int, px: [UInt32]
    nonisolated(unsafe) private static var kept: [String: Skin] = [:]
    @MainActor static func of(_ n: String) -> Skin? { if let k = kept[n] { return k }; guard let k = Skin(n) else { return nil }; kept[n] = k; return k }
    init?(_ n: String) {
        guard let u = Bundle.main.url(forResource: n, withExtension: "jpg"), let i = UIImage(contentsOfFile: u.path)?.cgImage else { return nil }; w = i.width; h = i.height; var l = [UInt32](repeating: 0, count: w * h)
        let ok = l.withUnsafeMutableBytes { b in guard let c = CGContext(data: b.baseAddress, width: i.width, height: i.height, bitsPerComponent: 8, bytesPerRow: i.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return false }; c.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)); return true }; guard ok else { return nil }; px = l
    }
    enum Light { case own, eye, sun(SIMD3<Double>) }
    /// The ball seen by `g` with its middle at `o`, only as far as it lies on the screen. `sun`: where it stands above the ball.
    func ball(_ g: Gaze, at o: CGPoint, _ light: Light) -> (CGImage, CGRect)? {
        let r = Float(g.r), box = CGRect(x: o.x - g.r - 1, y: o.y - g.r - 1, width: 2 * g.r + 2, height: 2 * g.r + 2).intersection(CGRect(x: 0, y: 0, width: 466, height: 466)).integral; guard !box.isNull, box.width >= 1, box.height >= 1 else { return nil }
        let bw = Int(box.width), bh = Int(box.height), x0 = Float(box.minX - o.x) + 0.5, y0 = Float(o.y - box.minY) - 0.5, e = SIMD3<Float>(g.e), n = SIMD3<Float>(g.n), u = SIMD3<Float>(g.u), sw = Float(w), sh = Float(h), w = w, h = h
        var mode = 0, sun = SIMD3<Float>(); if case .sun(let s) = light { mode = 2; sun = SIMD3<Float>(s) } else if case .eye = light { mode = 1; sun = simd_normalize(u * 0.86 + n * 0.36 - e * 0.36) }
        let d = UnsafeMutableRawPointer.allocate(byteCount: bw * bh * 4, alignment: 16), out = d.assumingMemoryBound(to: UInt32.self), parts = max(1, min(6, bh / 24)); nonisolated(unsafe) let to = out
        px.withUnsafeBufferPointer { src in nonisolated(unsafe) let src = src
            DispatchQueue.concurrentPerform(iterations: parts) { part in
                for row in (bh * part / parts)..<(bh * (part + 1) / parts) { for col in 0..<bw {
                    let X = x0 + Float(col), Y = y0 - Float(row), l = (X * X + Y * Y).squareRoot(), edge = min(1, r - l + 0.5); guard edge > 0 else { to[row * bw + col] = 0; continue }
                    let k = l > r - 0.01 ? (r - 0.01) / l : 1, x = X * k / r, y = Y * k / r, z = max(0, 1 - x * x - y * y).squareRoot(), v = e * x + n * y + u * z
                    var a = (atan2f(v.y, v.x) / (2 * .pi) + 0.5) * sw - 0.5; if a < 0 { a += sw }; let b = max(0, min(sh - 1.001, (0.5 - asinf(max(-1, min(1, v.z))) / .pi) * sh - 0.5))
                    let ia = Int(a), ib = Int(b), fa = a - Float(ia), fb = b - Float(ib), ja = ia % w, ka = (ia + 1) % w, jb = min(h - 1, ib), kb = min(h - 1, ib + 1)
                    @inline(__always) func c(_ i: Int, _ j: Int) -> SIMD3<Float> { let p = src[j * w + i]; return [Float(p >> 16 & 255), Float(p >> 8 & 255), Float(p & 255)] }
                    var q = (c(ja, jb) * (1 - fa) + c(ka, jb) * fa) * (1 - fb) + (c(ja, kb) * (1 - fa) + c(ka, kb) * fa) * fb
                    if mode == 0 { q *= 0.72 + 0.28 * z } else if mode == 1 { q *= min(1.06, 0.16 + 1.0 * max(0, simd_dot(v, sun))) } else { let t = max(0, min(1, (simd_dot(v, sun) + 0.1) / 0.25)); q = (q + 10) * 1.4 * (0.5 + 0.5 * t * t * (3 - 2 * t)) }
                    q = simd_min(q, SIMD3(repeating: 255)) * edge; to[row * bw + col] = UInt32(edge * 255) << 24 | UInt32(q.x) << 16 | UInt32(q.y) << 8 | UInt32(q.z)
                } }
            }
        }
        guard let p = CGDataProvider(dataInfo: nil, data: d, size: bw * bh * 4, releaseData: { _, d, _ in UnsafeMutableRawPointer(mutating: d).deallocate() }), let i = CGImage(width: bw, height: bh, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: bw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: p, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return (i, box)
    }
}

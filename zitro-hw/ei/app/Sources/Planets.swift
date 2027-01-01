import UIKit
import simd

/// Sun, Moon and planets: where they stand and what there is to say about them.
enum Body: Int, CaseIterable {
    case sun, mercury, venus, earth, mars, jupiter, saturn, uranus, neptune, moon
    var name: String { ["Sonne", "Merkur", "Venus", "Erde", "Mars", "Jupiter", "Saturn", "Uranus", "Neptun", "Mond"][rawValue] }
    var skin: String { "\(self)" }
    var she: Bool { self == .sun || self == .venus || self == .earth }
    /// Size of the dot in the solar system: the order is right, the scale is not.
    var dot: Double { [15, 7, 9.5, 10, 8.5, 17, 14, 12, 12, 5][rawValue] }
    var paint: UIColor { [rgb(255, 200, 60), rgb(170, 160, 150), rgb(230, 200, 140), rgb(90, 150, 230), rgb(210, 110, 70), rgb(215, 180, 140), rgb(225, 200, 150), rgb(160, 220, 225), rgb(80, 120, 220), rgb(200, 200, 200)][rawValue] }
    /// The latitude one looks down on at first: Saturn shows its ring.
    var tilt: Double { self == .saturn ? 18 : self == .sun ? 0 : 8 }

    // NASA planetary fact sheet: diameter in km, solar day in hours, year in days, mean temperature in °C
    var km: Double { [1_391_400, 4879, 12_104, 12_756, 6792, 142_984, 120_536, 51_118, 49_528, 3475][rawValue] }
    var day: Double { [0, 4222.6, 2802, 24, 24.7, 9.9, 10.7, 17.2, 16.1, 708.7][rawValue] }
    var year: Double { [0, 88, 224.7, 365.2, 687, 4331, 10_747, 30_589, 59_800, 27.3][rawValue] }
    var degrees: Int { [5500, 167, 464, 15, -65, -110, -140, -195, -200, -20][rawValue] }

    // JPL, «Approximate Positions of the Planets», table 1 (1800 to 2050): a, e, i, L, long. of perihelion, long. of node, each with its change in a century
    private static let paths: [[Double]] = [[],
        [0.38709927, 0.20563593, 7.00497902, 252.25032350, 77.45779628, 48.33076593, 0.00000037, 0.00001906, -0.00594749, 149472.67411175, 0.16047689, -0.12534081],
        [0.72333566, 0.00677672, 3.39467605, 181.97909950, 131.60246718, 76.67984255, 0.00000390, -0.00004107, -0.00078890, 58517.81538729, 0.00268329, -0.27769418],
        [1.00000261, 0.01671123, -0.00001531, 100.46457166, 102.93768193, 0, 0.00000562, -0.00004392, -0.01294668, 35999.37244981, 0.32327364, 0],
        [1.52371034, 0.09339410, 1.84969142, -4.55343205, -23.94362959, 49.55953891, 0.00001847, 0.00007882, -0.00813131, 19140.30268499, 0.44441088, -0.29257343],
        [5.20288700, 0.04838624, 1.30439695, 34.39644051, 14.72847983, 100.47390909, -0.00011607, -0.00013253, -0.00183714, 3034.74612775, 0.21252668, 0.20469106],
        [9.53667594, 0.05386179, 2.48599187, 49.95424423, 92.59887831, 113.66242448, -0.00125060, -0.00050991, 0.00193609, 1222.49362201, -0.41897216, -0.28867794],
        [19.18916464, 0.04725744, 0.77263783, 313.23810451, 170.95427630, 74.01692503, -0.00196176, -0.00004397, -0.00242939, 428.48202785, 0.40805281, 0.04240589],
        [30.06992276, 0.00859048, 1.77004347, -55.12002969, 44.96476227, 131.78422574, 0.00026291, 0.00005105, 0.00035372, 218.45945325, -0.32241464, -0.00508664]]
    static func julian(_ d: Date) -> Double { d.timeIntervalSince1970 / 86400 + 2_440_587.5 }
    /// Place around the Sun in astronomical units, x and y in the plane of the Earth's path, seen from the north. `turn`: another point of the same path, in degrees ahead.
    func place(_ d: Date, turn: Double = 0) -> SIMD3<Double> {
        if self == .sun { return .zero }; if self == .moon { return Body.earth.place(d) }
        let t = (Self.julian(d) - 2_451_545) / 36525, p = Self.paths[rawValue], v = (0..<6).map { p[$0] + p[$0 + 6] * t }, rad = Double.pi / 180, w = (v[4] - v[5]) * rad, o = v[5] * rad, i = v[2] * rad
        let m = ((v[3] - v[4] + turn).truncatingRemainder(dividingBy: 360)) * rad; var x = m + v[1] * sin(m); for _ in 0..<8 { x -= (x - v[1] * sin(x) - m) / (1 - v[1] * cos(x)) }
        let a = v[0] * (cos(x) - v[1]), b = v[0] * (1 - v[1] * v[1]).squareRoot() * sin(x)
        return [(cos(w) * cos(o) - sin(w) * sin(o) * cos(i)) * a + (-sin(w) * cos(o) - cos(w) * sin(o) * cos(i)) * b, (cos(w) * sin(o) + sin(w) * cos(o) * cos(i)) * a + (-sin(w) * sin(o) + cos(w) * cos(o) * cos(i)) * b, sin(w) * sin(i) * a + cos(w) * sin(i) * b]
    }
    /// Where on Earth the Sun stands overhead.
    static func noon(_ d: Date) -> SIMD3<Double> {
        let s = -simd_normalize(Body.earth.place(d)), q = 23.43928 * .pi / 180, v = SIMD3(s.x, s.y * cos(q) - s.z * sin(q), s.y * sin(q) + s.z * cos(q)), g = (280.46061837 + 360.98564736629 * (julian(d) - 2_451_545)).truncatingRemainder(dividingBy: 360) * .pi / 180
        return [v.x * cos(g) + v.y * sin(g), -v.x * sin(g) + v.y * cos(g), v.z]
    }

    static let unit = 149.5978707                                                   // million km
    /// Million kilometres from the Earth now.
    func far(_ d: Date) -> Double { self == .moon ? 0.3844 : simd_distance(place(d), Body.earth.place(d)) * Self.unit }
    static func number(_ v: Double, _ digits: Int = 0) -> String { let f = NumberFormatter(); f.locale = Locale(identifier: "de_CH"); f.numberStyle = .decimal; f.groupingSeparator = " "; f.decimalSeparator = ","; f.maximumFractionDigits = digits; return f.string(from: v as NSNumber) ?? "" }
    func line(_ d: Date) -> String { self == .earth ? "Tag und Nacht wie jetzt" : self == .moon ? "im Mittel 384 400 km weg" : "heute \(Self.number(far(d))) Mio. km weg" }
    func speech(_ d: Date) -> String {
        let it = she ? "Sie" : "Er", the = she ? "die" : "der", size = Self.number(km < 100_000 ? (km / 100).rounded() * 100 : (km / 1000).rounded() * 1000)
        var l = ["Das ist \(the) \(name)."]; if self == .earth { return "Das ist die Erde. Hell ist es dort, wo jetzt Tag ist. Sie misst \(size) Kilometer im Durchmesser." }
        if self == .moon { l.append("Er ist im Mittel 384 400 Kilometer von uns weg.") } else { let m = far(d) / 17.98755, h = Int(m) / 60; l.append("\(it) ist heute \(Self.number(far(d))) Millionen Kilometer von uns weg. Das Licht braucht dafür \(m < 90 ? "\(Int(m.rounded())) Minuten" : "\(h) \(h == 1 ? "Stunde" : "Stunden") und \(Int(m) % 60) Minuten").") }
        l.append("\(it) misst \(size) Kilometer im Durchmesser, die Erde \(Self.number(12_800))."); if self == .sun { l.append("Aussen ist sie etwa 5500 Grad heiss."); return l.joined(separator: " ") }
        l.append("Ein Tag dauert dort \(day < 48 ? "\(Self.number(day, 1)) Stunden" : "\(Self.number(day / 24)) Erdentage")" + (self == .moon ? "." : ", ein Jahr \(year < 700 ? "\(Self.number(year)) Tage" : "\(Self.number(year / 365.25)) Erdenjahre").")); l.append("Im Mittel sind es \(degrees < 0 ? "minus " : "")\(abs(degrees)) Grad.")
        return l.joined(separator: " ")
    }

    enum Wish: Equatable { case globe, planets, body(Body) }
    /// «Zeig mir den Mars», «Flieg zum Saturn», «Weltkugel», «Planeten». Questions about a planet are left to the AI.
    static func wish(_ t: String) -> Wish? {
        let w = Words.list(t); guard let z = w.last, w.count <= 6 else { return nil }; let small: Set<String> = ["mir", "uns", "bitte", "mal", "den", "die", "das", "der", "dem", "zu", "zum", "zur", "nach", "auf", "alle", "ganze"]
        guard let v = w.first, w.count == 1 || (["zeig", "zeige", "flieg", "fliege", "geh", "gehe", "zoom", "zoome"].contains(v) && w.dropFirst().dropLast().allSatisfy(small.contains)) || w.dropLast().allSatisfy(small.contains) else { return nil }
        if ["weltkugel", "erdkugel", "globus", "erde"].contains(z) { return .globe }; if ["planeten", "sonnensystem", "weltall"].contains(z) { return .planets }
        guard w.count > 1, let b = allCases.first(where: { $0.name.lowercased() == z }) else { return nil }; return .body(b)
    }
}

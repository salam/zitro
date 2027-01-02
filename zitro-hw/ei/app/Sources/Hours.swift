import Foundation

/// Opening hours as they stand in OpenStreetMap. Only the common forms are understood; of everything else it says that it does not know, instead of guessing.
struct Hours {
    enum State: Equatable { case open(Date?), shut(Date?)        // until when, and when again; nil: always, or not within a week
        var isOpen: Bool { if case .open = self { true } else { false } } }
    private struct Rule { let days: Set<Int>, feast: Bool, adds: Bool, spans: [(Int, Int)] }        // 0 = Monday; minutes from midnight, the end may lie behind the next one
    private var rules: [Rule] = []
    private static let names = ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]

    init?(_ text: String) {
        let t = text.replacingOccurrences(of: "\"[^\"]*\"", with: "", options: .regularExpression).replacingOccurrences(of: "–", with: "-"); guard t.utf8.count <= 400, !t.contains("||") else { return nil }
        let day = "(?:Mo|Tu|We|Th|Fr|Sa|Su|PH|SH)", time = "[0-9]{1,2}:[0-9]{2}\\s*-\\s*[0-9]{1,2}:[0-9]{2}\\+?|[0-9]{1,2}:[0-9]{2}\\+"
        let form = try! NSRegularExpression(pattern: "^[\\s,]*((?:\(day)(?:\\s*-\\s*\(day))?)(?:\\s*,\\s*\(day)(?:\\s*-\\s*\(day))?)*)?\\s*:?\\s*(24/7|off|closed|(?:\(time))(?:\\s*,\\s*(?:\(time)))*)")
        for part in t.split(separator: ";") {
            var rest = String(part).trimmingCharacters(in: .whitespaces), first = true; if rest.isEmpty { continue }
            while !rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,")).isEmpty {
                let n = rest as NSString; guard let m = form.firstMatch(in: rest, range: NSRange(location: 0, length: n.length)) else { return nil }
                let d = m.range(at: 1).location == NSNotFound ? "" : n.substring(with: m.range(at: 1)), v = n.substring(with: m.range(at: 2)); var days = Set<Int>(), feast = false, school = false
                for x in d.split(separator: ",") { let e = x.split(separator: "-").map { $0.trimmingCharacters(in: .whitespaces) }
                    if e == ["PH"] { feast = true } else if e == ["SH"] { school = true } else if let a = Self.names.firstIndex(of: e[0]), let b = Self.names.firstIndex(of: e.last!) { var i = a; days.insert(i); while i != b { i = (i + 1) % 7; days.insert(i) } } else { return nil } }
                if d.isEmpty { days = Set(0...6) }; var spans: [(Int, Int)] = []
                if v == "24/7" { spans = [(0, 1440)] } else if v != "off" && v != "closed" {
                    for s in v.split(separator: ",") { let e = s.split(separator: "-").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " +")).split(separator: ":").compactMap { Int($0) } }
                        guard e.allSatisfy({ $0.count == 2 && $0[0] <= 48 && $0[1] < 60 }) else { return nil }; let a = e[0][0] * 60 + e[0][1]; guard a < 1440 else { return nil }
                        guard e.count == 2 else { return nil }; var b = e[1][0] * 60 + e[1][1]; if b <= a { b += 1440 }; guard b <= a + 1440 else { return nil }; spans.append((a, b)) } }
                if !(school && days.isEmpty && !feast) { rules.append(Rule(days: days, feast: feast, adds: !first, spans: spans)) }
                first = false; rest = n.substring(from: m.range.location + m.range.length)
            }
        }
        if rules.isEmpty { return nil }
    }
    private func spans(_ day: Int, _ feast: Bool) -> [(Int, Int)] {
        var l: [(Int, Int)] = []; let own = feast && rules.contains(where: \.feast)
        for r in rules where own ? r.feast : r.days.contains(day) { l = r.adds ? l + r.spans : r.spans }; return l
    }
    /// `sure` is false on a holiday if that makes a difference, or if nothing is said about holidays.
    func at(_ now: Date, _ cal: Calendar = .current) -> (state: State, sure: Bool) {
        let may = Feast.may(now, cal), plain = state(now, cal, feast: false); guard may, plain != .open(nil) else { return (plain, true) }
        let other = state(now, cal, feast: true), known = rules.contains(where: \.feast)
        return Feast.everywhere(now, cal) ? (other, known || other.isOpen == false) : (plain, known && plain.isOpen == other.isOpen || !plain.isOpen && !other.isOpen)
    }
    private func state(_ now: Date, _ cal: Calendar, feast: Bool) -> State {
        let start = cal.startOfDay(for: now); var l: [(Date, Date)] = []
        for k in -1...8 { guard let d = cal.date(byAdding: .day, value: k, to: start) else { continue }; let w = (cal.component(.weekday, from: d) + 5) % 7
            for s in spans(w, feast && k == 0) { func point(_ m: Int) -> Date { let day = cal.date(byAdding: .day, value: m / 1440, to: d)!; return cal.date(bySettingHour: m % 1440 / 60, minute: m % 60, second: 0, of: day) ?? day.addingTimeInterval(Double(m % 1440) * 60) }; l.append((point(s.0), point(s.1))) } }
        l.sort { $0.0 < $1.0 }; var all: [(Date, Date)] = []; for s in l { if let z = all.last, s.0 <= z.1 { all[all.count - 1].1 = max(z.1, s.1) } else { all.append(s) } }
        if let s = all.first(where: { $0.0 <= now && now < $0.1 }) { return .open(s.1.timeIntervalSince(now) > 7 * 86400 ? nil : s.1) }
        return .shut(all.first { $0.0 > now }?.0)
    }
}

/// Swiss holidays. Four are kept in the whole country, the others only in some cantons.
enum Feast {
    static func easter(_ y: Int) -> (Int, Int) { let a = y % 19, b = y / 100, c = y % 100, h = (19 * a + b - b / 4 - (b - (b + 8) / 25 + 1) / 3 + 15) % 30, l = (32 + 2 * (b % 4) + 2 * (c / 4) - h - c % 4) % 7, m = (a + 11 * h + 22 * l) / 451, n = h + l - 7 * m + 114; return (n / 31, n % 31 + 1) }
    private static func after(_ d: Date, _ cal: Calendar) -> Int? { let y = cal.component(.year, from: d), e = easter(y); return cal.date(from: DateComponents(year: y, month: e.0, day: e.1)).flatMap { cal.dateComponents([.day], from: $0, to: cal.startOfDay(for: d)).day } }
    static func everywhere(_ d: Date, _ cal: Calendar = .current) -> Bool { let c = cal.dateComponents([.month, .day], from: d); return [[1, 1], [8, 1], [12, 25]].contains([c.month!, c.day!]) || after(d, cal) == 39 }
    static func may(_ d: Date, _ cal: Calendar = .current) -> Bool { let c = cal.dateComponents([.month, .day], from: d); return everywhere(d, cal) || [[1, 2], [5, 1], [12, 26]].contains([c.month!, c.day!]) || [-2, 1, 50].contains(after(d, cal) ?? 99) }
}

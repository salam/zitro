import Foundation

/// Understands the few German phrases that need no AI: durations, times of day, sums.
enum Words {
    /// A length of time as one says it.
    static func lasts(_ t: Double) -> String { let s = max(0, Int(t.rounded())), l = [(s / 3600, "Stunde", "Stunden"), (s / 60 % 60, "Minute", "Minuten"), (s >= 3600 ? 0 : s % 60, "Sekunde", "Sekunden")].filter { $0.0 > 0 }; return l.isEmpty ? "0 Sekunden" : l.map { $0.0 == 1 ? "eine \($0.1)" : "\($0.0) \($0.2)" }.joined(separator: " ") }
    static let small: [String: Double] = ["null": 0, "ein": 1, "eins": 1, "eine": 1, "einer": 1, "einem": 1, "einen": 1, "zwei": 2, "drei": 3, "vier": 4, "fünf": 5, "sechs": 6, "sieben": 7, "acht": 8, "neun": 9, "zehn": 10, "elf": 11, "zwölf": 12,
        "fünfzehn": 15, "zwanzig": 20, "dreissig": 30, "dreißig": 30, "vierzig": 40, "fünfundvierzig": 45, "fünfzig": 50, "sechzig": 60, "neunzig": 90]
    static func number(_ w: String) -> Double? { small[w] ?? Double(w.replacingOccurrences(of: ",", with: ".")) }
    static func list(_ t: String) -> [String] { t.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "," && $0 != ":" && $0 != "." }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",.:")) } }
    /// "in 5 Minuten", "anderthalb Stunden", "eine halbe Stunde", "2 Stunden 10 Minuten": seconds.
    static func duration(_ t: String) -> Double? {
        let w = list(t.replacingOccurrences(of: "([0-9])([a-zA-Z])", with: "$1 $2", options: .regularExpression)); var s = 0.0
        for (i, x) in w.enumerated() {
            let unit: Double = x.hasPrefix("sekunde") || x == "s" ? 1 : x.hasPrefix("minute") || x == "min" ? 60 : x.hasPrefix("stunde") || x == "h" ? 3600 : 0; guard unit > 0, i > 0 else { continue }
            let p = w[i - 1]; s += unit * (p == "halbe" ? 0.5 : p == "viertel" ? 0.25 : p == "dreiviertel" ? 0.75 : p == "anderthalb" || p == "eineinhalb" ? 1.5 : number(p) ?? 0)
        }
        return s > 0 ? s : nil
    }
    /// "7:30", "7 Uhr 30", "halb acht", "viertel nach sieben", with morgens/abends: hour and minute.
    static func time(_ t: String) -> (Int, Int)? {
        let l = t.lowercased(), w = list(l); var r: (Int, Int)?
        if let m = l.firstMatch(of: /(\d{1,2})[:.](\d{2})/), let h = Int(m.1), let n = Int(m.2), h < 24, n < 60 { r = (h, n) }
        else if let i = w.firstIndex(of: "halb"), i + 1 < w.count, let h = number(w[i + 1]) { r = ((Int(h) + 23) % 24, 30) }
        else if let i = w.firstIndex(of: "viertel"), i + 2 < w.count, let h = number(w[i + 2]) { r = w[i + 1] == "vor" ? ((Int(h) + 23) % 24, 45) : (Int(h) % 24, 15) }
        else if let i = w.firstIndex(of: "uhr"), i > 0, let h = number(w[i - 1]), h < 25 { r = (Int(h) % 24, i + 1 < w.count ? Int(number(w[i + 1]) ?? 0) % 60 : 0) }
        else if let i = w.firstIndex(of: "um"), i + 1 < w.count, let h = number(w[i + 1]), h < 25 { r = (Int(h) % 24, 0) }
        if var (h, m) = r { if h < 12, l.contains("abend") || l.contains("nachmittag") { h += 12 }; _ = m; m = r!.1; return (h, m) }
        return nil
    }
    /// A day and time in the future, and the words that are left as the subject.
    static func when(_ t: String, now: Date = Date()) -> (Date, String)? {
        let l = t.lowercased(), c = Calendar.current; var date: Date?
        let days = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"], bare = l.replacingOccurrences(of: "morgens", with: "")
        if let d = duration(l), l.contains("in ") { date = now.addingTimeInterval(d) }
        else {
            let tm = time(l); var base = now, named = false
            if bare.contains("übermorgen") { base = c.date(byAdding: .day, value: 2, to: now)!; named = true } else if bare.contains("morgen") { base = c.date(byAdding: .day, value: 1, to: now)!; named = true }
            else if let i = days.firstIndex(where: { l.contains($0) }) { let today = (c.component(.weekday, from: now) + 5) % 7; base = c.date(byAdding: .day, value: (i - today + 7) % 7 == 0 ? 7 : (i - today + 7) % 7, to: now)!; named = true }
            guard tm != nil || named else { return nil }; let (h, m) = tm ?? (8, 0); var d = c.date(bySettingHour: h, minute: m, second: 0, of: base)!
            if d <= now { d = c.date(byAdding: .day, value: 1, to: d)! }; date = d
        }
        let drop: Set<String> = Set(days + ["erinnere", "erinner", "erinnern", "mich", "bitte", "daran", "an", "am", "um", "uhr", "morgen", "übermorgen", "heute", "in", "minuten", "minute", "stunden", "stunde", "halb", "viertel", "nach", "vor", "abend", "früh", "morgens", "abends", "den", "die", "das", "der", "dass", "ich", "zu", "kannst", "du", "halbe", "einer", "zitro"])
        let left = t.split(separator: " ").map(String.init).filter { let x = $0.lowercased().trimmingCharacters(in: .punctuationCharacters); return !drop.contains(x) && number(x) == nil && x.firstMatch(of: /^\d+[:.]?\d*$/) == nil }
        return date.map { ($0, left.joined(separator: " ")) }
    }
    /// "17 mal 24", "3,5 plus 2": the sum as the calculator writes it.
    static func sum(_ t: String) -> String? {
        var s = " " + t.lowercased() + " "
        for (a, b) in [("geteilt durch", "÷"), ("durch", "÷"), ("/", "÷"), (":", "÷"), ("multipliziert mit", "×"), (" mal ", "×"), (" x ", "×"), ("*", "×"), ("plus", "+"), ("und", "+"), ("minus", "−"), ("-", "−"), ("weniger", "−"), ("was ist", ""), ("wie viel ist", ""), ("wieviel ist", ""), ("rechne", ""), ("gibt", ""), ("=", ""), ("?", ""), ("prozent von", "% ×"), ("% von", "% ×")] { s = s.replacingOccurrences(of: a, with: b) }
        let parts = s.replacingOccurrences(of: "([÷×+−%])", with: " $1 ", options: .regularExpression).split(separator: " ").map { number(String($0)).map { Sum.show($0) } ?? String($0) }
        let e = parts.joined(); return parts.count >= 3 && Sum.value(e) != nil && parts.contains(where: { "÷×+−".contains($0) }) ? e : nil
    }
}

enum Sum {
    static func show(_ v: Double) -> String {
        guard v.isFinite else { return "Geht nicht" }
        let f = NumberFormatter(); f.locale = Locale(identifier: "de_CH"); f.usesGroupingSeparator = false; f.decimalSeparator = ","; f.maximumFractionDigits = abs(v) >= 1e6 ? 2 : 6; f.minusSign = "−"
        if abs(v) >= 1e12 { f.numberStyle = .scientific; f.maximumFractionDigits = 4 }; return f.string(from: v as NSNumber) ?? "?"
    }
    /// Points before lines, left to right; % divides by 100.
    static func value(_ s: String) -> Double? {
        var nums: [Double] = [], ops: [Character] = [], cur = "", expectSign = true
        func push() -> Bool { guard let v = Double(cur.replacingOccurrences(of: ",", with: ".")) else { return false }; nums.append(v); cur = ""; return true }
        for c in s { 
            if c.isNumber || c == "," { cur.append(c); expectSign = false } else if c == "−", expectSign { cur = "-"; expectSign = false }
            else if c == "%" { if !cur.isEmpty { guard push() else { return nil } }; guard !nums.isEmpty else { return nil }; nums[nums.count - 1] /= 100 }
            else if "+−×÷".contains(c) { if !cur.isEmpty { guard push() else { return nil } }; guard nums.count == ops.count + 1 else { return nil }; ops.append(c); expectSign = true } else { return nil }
        }
        if !cur.isEmpty { guard push() else { return nil } }; guard nums.count == ops.count + 1 else { return nil }
        var i = 0; while i < ops.count { if ops[i] == "×" || ops[i] == "÷" { nums[i] = ops[i] == "×" ? nums[i] * nums[i + 1] : nums[i] / nums[i + 1]; nums.remove(at: i + 1); ops.remove(at: i) } else { i += 1 } }
        return zip(ops, nums.dropFirst()).reduce(nums[0]) { $1.0 == "+" ? $0 + $1.1 : $0 - $1.1 }
    }
}

func clockText(_ d: Date) -> String { let c = Calendar.current.dateComponents([.hour, .minute], from: d); return String(format: "%02d:%02d", c.hour!, c.minute!) }
func dayText(_ d: Date, short: Bool = true) -> String {
    let c = Calendar.current; if c.isDateInToday(d) { return "Heute" }; if c.isDateInTomorrow(d) { return "Morgen" }
    let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = short ? "EE d. MMM" : "EEEE, d. MMMM"; return f.string(from: d)
}
func span(_ s: Double) -> String { let t = max(0, Int(s.rounded())); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }

import Foundation
import CoreLocation

/// What an event can be about: the questions, the spoken wishes and the order of the list all use these nine.
enum EventKind: String, CaseIterable, Codable {
    case music, party, stage, art, fair, kids, food, sport, nature
    var name: String { switch self { case .music: "Musik"; case .party: "Party"; case .stage: "Bühne"; case .art: "Kunst"; case .fair: "Märkte"; case .kids: "Kinder"; case .food: "Essen"; case .sport: "Sport"; case .nature: "Natur" } }
    var emoji: String { switch self { case .music: "🎵"; case .party: "🪩"; case .stage: "🎭"; case .art: "🎨"; case .fair: "🎡"; case .kids: "🧸"; case .food: "🍽️"; case .sport: "⚽"; case .nature: "🌳" } }
    /// After «Nichts …» and in the heading.
    var wish: String { switch self { case .music: "mit Musik"; case .party: "zum Feiern"; case .stage: "auf einer Bühne"; case .art: "mit Kunst"; case .fair: "mit Markt oder Fest"; case .kids: "für Kinder"; case .food: "zum Essen"; case .sport: "mit Sport"; case .nature: "in der Natur" } }
    /// Whole words or parts of them in titles and categories. German glues words together (Neujahrskonzert), so most match inside a word.
    private var pattern: String { switch self {
        case .music: #"konzert|concert|musik|musique|\bjazz|\bblues|\brock\b|\bpop\b|\bfolk|\bindie|\bpunk|\bmetal\b|klassik|orchest|\bchor\b|\bchöre|sinfon|symphon|\boper\b|hip.?hop|\brap\b|\bsoul\b|\bfunk\b|\bband\b|openair|open air|\blive\b"#
        case .party: #"party|\bdjs?\b|disco|\brave\b|techno|\bhouse\b|electro|clubnacht|\bclub\b|tanznacht|silvester|karaoke|\bquiz\b"#
        case .stage: #"theat|bühne|comedy|kabarett|cabaret|\bslam\b|lesung|lecture|zirkus|circus|cirque|musical|\bfilm|kino|cinema|ballett|\btanz\b|\bdanse\b|spoken word|impro|erzähl|spectacle|humor|satire"#
        case .art: #"ausstellung|exposition|\bkunst|galerie|museum|musée|vernissage|finissage|fotogra|photogra|\barts?\b|malerei|atelier"#
        case .fair: #"markt\b|märkte|\bmesse\b|marché|\bfest\b|dorffest|stadtfest|volksfest|festival|\bchilbi|kilbi|fasnacht|brocante|flohmarkt|börse|basar|\bumzug\b"#
        case .kids: #"kinder|\bkids\b|famili|\benfants?\b|märchen|kasper|puppentheater|jugendliche|\bbaby|\bschüler|spielnachmittag"#
        case .food: #"\bessen\b|speis|brunch|degustation|dégustation|kulinar|\bwein|\bbier\b|znacht|zmorge|risotto|fondue|dinner|\bmenu\b|gastro|koch(kurs|en)"#
        case .sport: #"\bsport|turnier|fussball|eishockey|handball|unihockey|\blauf\b|marathon|\bcup\b|\bleague\b|\bliga\b|\bfc\b|\behc\b|\bhc\b|meisterschaft|\bdarts\b|yoga|\bski|reiten|\bchi\b|hallenmaster"#
        case .nature: #"\bnatur|wander|wald(?!shut)|\bvögel|vogel|exkursion|\bgarten|botan|\btiere?\b|rando|balade|umwelt|stern(en|warte)"# } }
    /// What people call it when they ask.
    private var spoken: String { switch self {
        case .music: #"konzert|musik|jazz|klassik|\brock\b|\boper\b|\bbands?\b"#; case .party: #"part(y|ie)|disco|\bclubs?\b|feiern|ausgehen|ausgang|tanzen"#
        case .stage: #"theater|bühne|kino|\bfilm|comedy|kabarett|lesung|zirkus|musical"#; case .art: #"ausstellung|\bkunst|museum|museen|vernissage|galerie"#
        case .fair: #"markt\b|märkte|\bfeste?\b|festival|\bmesse\b|chilbi|kilbi|fasnacht"#; case .kids: #"kinder|familie|\bkids\b|tochter|\bsohn|kleinen"#
        case .food: #"\bessen\b|brunch|degustation|kulinar|\bwein"#; case .sport: #"\bsport|fussball|hockey|turnier|\bmatch"#; case .nature: #"\bnatur|wander|exkursion|\btiere"# } }
    static func of(_ t: String) -> [EventKind] { let l = t.lowercased(); return allCases.filter { l.range(of: $0.pattern, options: .regularExpression) != nil } }
    static func asked(_ t: String) -> [EventKind] { let l = t.lowercased(); return allCases.filter { l.range(of: $0.spoken, options: .regularExpression) != nil } }
}

/// One thing that is on, from whatever source.
struct Happening: Codable, Equatable {
    var id: String, title: String, start: Date
    var end: Date?
    /// False: the source names only the day.
    var timed = true
    var place = "", zip = "", town = ""
    var lat: Double?, lon: Double?
    /// True: only the middle of the town, worked out from the postcode.
    var centre: Bool?
    var topics: [EventKind] = []
    var text = ""
    /// As the source writes it; nil: not known.
    var price: String?
    var free: Bool?
    /// The page of the event, and the page that sells tickets for it.
    var link = "", buy: String?
    var source: String
    var full: Bool?
    var spot: CLLocation? { lat.flatMap { a in lon.map { CLLocation(latitude: a, longitude: $0) } } }
    /// Who sells: the site behind the ticket link.
    var seller: String { Happening.site(buy ?? link) }
    static func site(_ u: String) -> String {
        let h = URL(string: u)?.host()?.replacingOccurrences(of: "^(www|tickets?|shop)\\.", with: "", options: .regularExpression) ?? ""
        return ["petzi.ch": "PETZI", "eventfrog.ch": "Eventfrog", "ticketpark.ch": "Ticketpark", "ticketcorner.ch": "Ticketcorner", "ticketino.com": "Ticketino", "starticket.ch": "Starticket", "seetickets.ch": "See Tickets", "ticketmaster.ch": "Ticketmaster"][h] ?? h
    }
    /// The same event from two sources, or on two evenings.
    var name: String { title.lowercased().filter { $0.isLetter || $0.isNumber } }
    func over(_ now: Date) -> Bool { let c = Calendar.current; return timed ? (end ?? start.addingTimeInterval(3 * 3600)) <= now : max(end ?? start, c.date(byAdding: .day, value: 1, to: c.startOfDay(for: start))!) <= now }
    mutating func settle() { if lat == nil, let t = EventTowns.at(zip) { lat = t.1.coordinate.latitude; lon = t.1.coordinate.longitude; centre = true; if town.isEmpty { town = t.0 } } }
}

/// Swiss postcodes with their places, from the official register (swisstopo), so that nobody has to be asked where something is.
enum EventTowns {
    private static let rows: [(zip: String, name: String, lat: Double, lon: Double)] = {
        guard let u = Bundle.main.url(forResource: "events-plz", withExtension: "csv"), let t = try? String(contentsOf: u, encoding: .utf8) else { return [] }
        return t.split(separator: "\n").compactMap { let p = $0.split(separator: ";"); guard p.count == 4, let a = Double(p[2]), let o = Double(p[3]) else { return nil }; return (String(p[0]), String(p[1]), a, o) } }()
    private static let byZip = Dictionary(rows.map { ($0.zip, $0) }, uniquingKeysWith: { a, _ in a })
    private static let byName: [String: (String, CLLocation)] = {
        // the lowest postcode is the centre of a town; «Buchs AG» also counts as «Buchs» as long as it is the first of that name
        var d: [String: (String, CLLocation)] = [:]; for r in rows { let v = (r.name, CLLocation(latitude: r.lat, longitude: r.lon)), k = r.name.lowercased(); if d[k] == nil { d[k] = v }; let s = k.replacingOccurrences(of: " [a-z]{2}$", with: "", options: .regularExpression); if d[s] == nil { d[s] = v } }; return d }()
    /// Postcodes for post boxes (3000, 8201) are not in the register: the next ones of the same town are.
    static func at(_ zip: String) -> (String, CLLocation)? {
        guard let n = Int(zip), zip.count == 4 else { return nil }
        for k in 0..<8 { if let r = byZip[String(n + k)] ?? byZip[String(n - k)], k == 0 || String(r.zip.prefix(2)) == String(zip.prefix(2)) { return (r.name, CLLocation(latitude: r.lat, longitude: r.lon)) } }; return nil
    }
    /// The register writes each town in its own language, and the small Wil comes before the big one.
    private static let alias = ["genf": "Genève", "freiburg": "Fribourg", "neuenburg": "Neuchâtel", "biel": "Biel/Bienne", "bienne": "Biel/Bienne", "sitten": "Sion", "siders": "Sierre", "delsberg": "Delémont", "pruntrut": "Porrentruy", "wil": "Wil SG", "st gallen": "St. Gallen", "sankt gallen": "St. Gallen"]
    static func named(_ n: String) -> (String, CLLocation)? { let k = n.lowercased(); return byName[(alias[k] ?? n).lowercased()].map { alias[k] == nil || k.contains("gallen") || k == "wil" ? $0 : (n, $0.1) } }
    static func near(_ l: CLLocation) -> String { let a = l.coordinate.latitude, o = l.coordinate.longitude; return rows.min { hypot($0.lat - a, ($0.lon - o) * 0.68) < hypot($1.lat - a, ($1.lon - o) * 0.68) }?.name.replacingOccurrences(of: " \\d+$", with: "", options: .regularExpression) ?? "" }
    /// «in Zürich», «um La Chaux-de-Fonds herum»: a place only counts after such a word, because Wald, Egg or Au are places too.
    static func said(_ t: String) -> (String, CLLocation)? {
        let w = t.split(whereSeparator: { $0.isWhitespace || ",.?!".contains($0) }).map(String.init)
        for (i, x) in w.enumerated() where ["in", "um", "bei", "nahe", "nähe"].contains(x.lowercased()) {
            let from = i + 1 < w.count && ["von", "rund", "um"].contains(w[i + 1].lowercased()) ? i + 2 : i + 1
            for n in [3, 2, 1] where from + n <= w.count { let s = w[from..<from + n].joined(separator: " "); if s.first?.isUppercase == true, let r = named(s) { return r } }
        }
        return nil
    }
}

/// The days somebody asks about.
struct EventDays: Equatable {
    var from: Date, to: Date, name: String
    static let c = Calendar.current
    /// At the beginning of a sentence.
    var phrase: String { switch name { case "Wochenende": "Am Wochenende"; case "7 Tage", "14 Tage": "In den nächsten \(name)n"; case "Nächstes Wochenende": "Am nächsten Wochenende"; case let n where n.hasSuffix("Tage"): "In den nächsten \(n)n"; case let n where Self.names.contains(n.lowercased()) || n.first?.isNumber == true: "Am \(n)"; default: name } }
    static func day(_ d: Date, _ n: String) -> EventDays { let s = c.startOfDay(for: d); return EventDays(from: s, to: c.date(byAdding: .day, value: 1, to: s)!, name: n) }
    static func plus(_ n: Int, _ now: Date, _ name: String) -> EventDays { EventDays(from: now, to: c.date(byAdding: .day, value: n, to: c.startOfDay(for: now))!, name: name) }
    /// Friday evening to Sunday night; on those days what is left of it.
    static func weekend(_ now: Date, later: Int = 0) -> EventDays {
        let w = (c.component(.weekday, from: now) + 5) % 7, fri = c.date(byAdding: .day, value: 4 - w + 7 * later, to: c.startOfDay(for: now))!, start = c.date(bySettingHour: 17, minute: 0, second: 0, of: fri)!
        return EventDays(from: max(start, later > 0 ? start : now), to: c.date(byAdding: .day, value: 3, to: fri)!, name: later > 0 ? "Nächstes Wochenende" : "Wochenende")
    }
    enum Choice: String, CaseIterable, Codable { case today = "Heute", week = "7 Tage", weekend = "Wochenende", fortnight = "14 Tage"
        func days(_ now: Date) -> EventDays { switch self { case .today: plus(1, now, "Heute"); case .weekend: EventDays.weekend(now); case .week: plus(7, now, "7 Tage"); case .fortnight: plus(14, now, "14 Tage") } } }
    /// What the lists go by: something without a time counts for its whole day.
    func has(_ e: Happening) -> Bool { let s = e.timed ? e.start : Self.c.startOfDay(for: e.start); return e.timed ? s < to && (e.end ?? s.addingTimeInterval(3600)) > from && s >= Self.c.startOfDay(for: from) : s < to && s >= Self.c.startOfDay(for: from) }
    static let names = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"], months = ["januar", "februar", "märz", "april", "mai", "juni", "juli", "august", "september", "oktober", "november", "dezember"]
    static func said(_ t: String, now: Date = Date()) -> EventDays? {
        let l = t.lowercased(), bare = l.replacingOccurrences(of: "morgens|am morgen|sonntagmorgen|samstagmorgen", with: "", options: .regularExpression)
        func add(_ n: Int) -> Date { c.date(byAdding: .day, value: n, to: now)! }
        if let m = l.firstMatch(of: /(\d{1,2})\. ?(januar|februar|märz|april|mai|juni|juli|august|september|oktober|november|dezember)/), let d = Int(m.1), let k = months.firstIndex(of: String(m.2)) {
            var p = DateComponents(year: c.component(.year, from: now), month: k + 1, day: d); guard var x = c.date(from: p) else { return nil }; if x < c.startOfDay(for: now) { p.year! += 1; x = c.date(from: p) ?? x }; return day(x, "\(d). \(m.2.prefix(1).uppercased())\(m.2.dropFirst())")
        }
        if l.contains("übermorgen") { return day(add(2), "Übermorgen") }; if bare.contains("morgen") { return day(add(1), "Morgen") }
        if l.contains("heute") { var d = plus(1, now, "Heute"); if l.contains("abend"), let e = c.date(bySettingHour: 17, minute: 0, second: 0, of: now) { d.from = max(now, e); d.name = "Heute Abend" }; return d }
        if l.contains("wochenende") { return weekend(now, later: l.contains("nächste") || l.contains("übernächste") ? 1 : 0) }
        if let i = names.firstIndex(where: { l.contains($0) }) { let w = (c.component(.weekday, from: now) + 5) % 7, n = (i - w + 7) % 7; var d = day(add(n), names[i].prefix(1).uppercased() + names[i].dropFirst()); if n == 0 { d.from = now }; return d }
        if let m = l.firstMatch(of: /(\d+|sieben|zehn|vierzehn) tage/) { let n = Int(m.1) ?? ["sieben": 7, "zehn": 10, "vierzehn": 14][String(m.1)]!; return plus(max(1, min(60, n)), now, "\(n) Tage") }
        if l.contains("zwei wochen") { return plus(14, now, "14 Tage") }
        if l.contains("nächste woche") || l.contains("nächster woche") { let w = (c.component(.weekday, from: now) + 5) % 7, mo = c.startOfDay(for: add(7 - w)); return EventDays(from: mo, to: c.date(byAdding: .day, value: 7, to: mo)!, name: "Nächste Woche") }
        if l.contains("diese woche") || l.contains("dieser woche") { let w = (c.component(.weekday, from: now) + 5) % 7; return plus(7 - w, now, "Diese Woche") }
        return nil
    }
}

/// A spoken wish, understood without any AI: what, when, where, and whether it may cost something.
struct EventWish: Equatable {
    var topics: [EventKind] = [], free = false, days: EventDays?, town: String?, at: CLLocation?
    static func == (a: EventWish, b: EventWish) -> Bool { a.topics == b.topics && a.free == b.free && a.days == b.days && a.town == b.town }
    var empty: Bool { topics.isEmpty && !free && days == nil && town == nil }
    private static let gratis = #"gratis|kostenlos|umsonst|nichts kostet|freier eintritt|eintritt frei"#
    init(_ t: String, now: Date = Date()) { topics = EventKind.asked(t); free = t.lowercased().range(of: Self.gratis, options: .regularExpression) != nil; days = EventDays.said(t, now: now); if let p = EventTowns.said(t) { town = p.0; at = p.1 } }
    init() {}
    /// «Und am Sonntag?» keeps the rest of the question before.
    func after(_ o: EventWish) -> EventWish { var n = self; if topics.isEmpty { n.topics = o.topics }; if !free { n.free = o.free }; if days == nil { n.days = o.days }; if town == nil { n.town = o.town; n.at = o.at }; return n }

    /// These belong to other programs, whatever else is in the sentence: calendar, trains, weather, alarms, music, shopping, tickets one already has.
    private static let other = #"termin|kalender|trag\b|eintrag|\bzug\b|züge|\btram|\bbus\b|abfahrt|fahrplan|verbindung|wie komme|wie kommen|fährt|fahren|\bweg (nach|zu)|haltestelle|bahnhof|wetter|regne|schnei|wie (warm|kalt)|erinner|\bweck|timer|stoppuhr|spiel(e|)\b.*(musik|lied|song|radio|podcast)|^spiel|podcast|\bradio|fernseh|hörbuch|kostet (?!nichts|es nichts)|\bpreis|aktion|einkauf|brauchen|\bliste\b|aufgabe|\bruf\b|anrufen|feiertag|ferien|nachricht|\bnews\b|\bmeine? tickets?|tickets? (zeig|öffne)|zeig.*ticket|billett|\bcodes?\b|notiz|skizze|\bboard\b|wikipedia|^wer\b|gewonnen|verloren|gesungen|was ist (ein|eine|der|die|das)\b|sehenswürdig|ausflug|ausflüge"#
    private static let plain = #"veranstaltung|anlässe|\banlass\b|\bevents?\b|was läuft|was ist .{0,20}\blos\b|was geht (heute|am|morgen|in)|was kann (man|ich) .{0,30}(machen|unternehmen)|etwas unternehmen|wohin .{0,20}(heute|am wochenende)"#
    static func foreign(_ t: String) -> Bool { t.lowercased().range(of: other, options: .regularExpression) != nil }
    /// Whether a sentence said anywhere is a question for this program. A word like «Konzert» alone is not enough: it needs a day, a place or «gibt es».
    static func fits(_ t: String) -> Bool {
        let l = t.lowercased(); if foreign(t) { return false }
        if l.range(of: plain, options: .regularExpression) != nil { return true }
        let w = EventWish(t); guard !w.topics.isEmpty, w.topics != [.food] || !l.hasPrefix("was ") else { return false }      // «Was gibt es heute zum Essen?» is for the kitchen
        // «Welcher Film hat …?» is a question for the AI; only «gibt es» and «such» stand on their own
        if l.range(of: #"was .*für (die )?(kinder|familie)|\bfind|\bwelche|\bwo (ist|sind|hat|findet|läuft)|in der nähe|hat es"#, options: .regularExpression) != nil, w.days != nil || w.town != nil || l.contains("nähe") { return true }
        if l.range(of: #"gibt es|gibt's|\bsuche?\b"#, options: .regularExpression) != nil { return w.days != nil || w.town != nil || l.contains("nähe") || w.topics != [.kids] && w.topics != [.food] && w.topics != [.nature] }
        // «Konzerte in Zürich am Samstag»: short, and nothing but what, where and when
        return (w.days != nil || w.town != nil) && Words.list(t).count <= 8 && w.topics != [.food]
    }
}

/// What this person likes. It stays on the device.
struct EventTaste: Codable, Equatable {
    var likes: [EventKind] = [], free = false, when = EventDays.Choice.weekend, km = 25.0
    /// Learned from keeping and dismissing.
    var topics: [String: Double] = [:], places: [String: Double] = [:], gone: [String] = []
    /// How well something fits, for the order of the list. Equal things go by day.
    func score(_ e: Happening, from here: CLLocation, now: Date = Date()) -> Double {
        let hit = e.topics.filter(likes.contains).count, known = e.topics.reduce(0.0) { $0 + (topics[$1.rawValue] ?? 0) }
        var s = hit > 0 ? 4 + Double(min(hit, 3) - 1) : 0; s += max(-3, min(3, known)) + max(-2, min(2, places[e.place] ?? 0)); if free, e.free == true { s += 3 }
        if let d = e.spot?.distance(from: here) { s -= 2 * min(1.5, d / 1000 / max(5, km)) } else { s -= 1 }
        s -= 0.08 * max(0, e.start.timeIntervalSince(now) / 86400); if e.full == true { s -= 3 }; return s
    }
    mutating func keep(_ e: Happening, _ on: Bool) { let d = on ? 1.0 : -1.0; for t in e.topics { topics[t.rawValue, default: 0] += 0.5 * d }; if !e.place.isEmpty { places[e.place, default: 0] += 0.7 * d } }
    mutating func dismiss(_ e: Happening) { gone = Array((gone.filter { $0 != e.name } + [e.name]).suffix(400)); for t in e.topics { topics[t.rawValue, default: 0] -= 0.4 }; if !e.place.isEmpty { places[e.place, default: 0] -= 0.7 } }
    mutating func back(_ e: Happening) { gone.removeAll { $0 == e.name }; for t in e.topics { topics[t.rawValue, default: 0] += 0.4 }; if !e.place.isEmpty { places[e.place, default: 0] += 0.7 } }
}

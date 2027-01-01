import Foundation

/// A sentence taken apart: what about, when and where. Everything is compared word by word: Windisch is a town and Regensdorf too.
struct WeatherAsk: Equatable {
    enum Topic { case wind, gust, rain, snow, thunder, uv, sun, moon, temp, feels, damp, dew, press, zero, cloud, sight, air, pollen, station, spot, days, all }
    /// `part`: day, first and last hour, and how to say it. `soon`: in so many seconds; which hour that is depends on the place.
    enum When: Equatable { case open, day(Int), part(Int, Int, Int, String), soon(Double), gone }
    var topic: Topic?, when = When.open, place: String?
    /// Needs thinking, not a value: goes to the AI.
    var hard = false
    /// A whole region was named, with a town in it: the weather is only known for a point, and the register finds Tessin in Mecklenburg.
    var region: (name: String, town: String)?
    static func == (a: WeatherAsk, b: WeatherAsk) -> Bool { a.topic == b.topic && a.when == b.when && a.place == b.place && a.hard == b.hard && a.region?.name == b.region?.name }
    var day: Int { switch when { case .day(let i), .part(let i, _, _, _): i; default: 0 } }

    private static let names: [(Topic, Set<String>)] = [
        (.pollen, ["pollen", "pollenflug", "heuschnupfen", "gräserpollen", "birkenpollen", "pollenbelastung", "ambrosia"]), (.gust, ["böe", "böen", "windböe", "windböen", "sturmböen"]),
        (.wind, ["wind", "winde", "windes", "windig", "windstill", "windrichtung", "windstärke", "windgeschwindigkeit", "windet", "sturm", "stürmisch", "stürmt", "föhn", "bise", "beaufort"]), (.uv, ["uv", "sonnencreme", "sonnenbrand", "sonnenschutz", "sonnenhut"]),
        (.thunder, ["gewitter", "gewittert", "blitz", "blitze", "blitzt", "donner", "donnert", "gewittrig"]), (.snow, ["schnee", "schneit", "schneien", "schneefall", "neuschnee", "schneeflocken", "schneefallgrenze", "schneehöhe"]), (.zero, ["nullgradgrenze"]),
        (.rain, ["regen", "regnet", "regnen", "regnets", "regnerisch", "niederschlag", "niederschläge", "niederschlagsmenge", "regenmenge", "regenwahrscheinlichkeit", "schauer", "regenschauer", "schirm", "regenschirm", "nieselt", "nieseln"]),
        (.moon, ["mond", "vollmond", "neumond", "mondphase", "halbmond"]), (.sun, ["sonnenaufgang", "sonnenuntergang", "sonnenschein", "sonnenstunden", "sonnenstand", "sonnig", "sonne", "tageslänge"]),
        (.feels, ["gefühlt", "gefühlte", "gefühlten", "windchill"]), (.dew, ["taupunkt"]), (.damp, ["luftfeuchtigkeit", "feuchtigkeit", "luftfeuchte", "feuchte", "schwül"]), (.press, ["luftdruck", "barometer", "hektopascal"]),
        (.cloud, ["wolken", "wolke", "wolkig", "bewölkt", "bewölkung", "wolkenlos", "wolkendecke"]), (.sight, ["sichtweite", "sicht", "fernsicht", "nebel", "neblig"]), (.air, ["luftqualität", "feinstaub", "ozon", "luftbelastung", "luftverschmutzung", "stickoxid", "stickstoffdioxid"]),
        (.station, ["wetterstation", "messstation"]), (.temp, ["temperatur", "temperaturen", "höchsttemperatur", "tiefsttemperatur", "frost"]), (.all, ["wetter", "wetterbericht", "wettervorhersage", "wetterprognose"])]
    /// Only about the weather if the sentence is about here and now: "Wie heiss ist es", but not "Wie heiss wird der Ofen".
    private static let soft: [(Topic, Set<String>)] = [(.temp, ["warm", "wärmer", "kalt", "kälter", "heiss", "grad", "kühl"]), (.sun, ["hell", "dunkel"]), (.rain, ["nass", "trocken"])]
    /// Inside the weather a few more words are clear.
    private static let inside: [(Topic, Set<String>)] = [(.station, ["station", "stationen", "gemessen", "messwert", "messwerte", "messung", "quelle"]), (.spot, ["ort", "standort", "wo"]), (.damp, ["feucht"]), (.press, ["druck"]), (.cloud, ["himmel", "heiter"]), (.air, ["luft"]), (.days, ["tage", "tagen", "woche", "wochenende", "vorhersage", "prognose", "aussichten"])]
    private static let other = ["erinner", "wecke", "timer", "anruf", "aufgabe", "notiz", "notier", "einkauf", "aktion", "kostet", "kosten", "preis", "spiel", "öffne", "hörbuch", "podcast", "radio", "nachricht", "kalender", "termin", "musik", "geräusch", "rauschen", "schreib", "zeichne", "rechne", "stopp", "verbindung", "bahnhof", "haltestelle", "abfahrt", "anläss", "veranstaltung", "ausflug", "ausflüge", "sehensw", "planet", "weltkugel", "code"]
    private static let others: Set<String> = ["weck", "stell", "stelle", "ruf", "rufe", "zug", "tram", "bus", "board", "mati", "lies", "merken", "liste", "mars", "venus", "merkur", "jupiter", "saturn", "uranus", "neptun", "pluto", "ofen", "backofen", "wasser", "kocht"]
    private static let regions: [(String, String)] = [("Tessin", "Lugano"), ("Wallis", "Sitten"), ("Graubünden", "Chur"), ("Engadin", "St. Moritz"), ("Oberland", "Interlaken"), ("Emmental", "Burgdorf"), ("Jura", "Delsberg"), ("Mittelland", "Olten"), ("Toggenburg", "Wattwil"), ("Waadt", "Lausanne"), ("Aargau", "Aarau"), ("Thurgau", "Frauenfeld"), ("Bodensee", "Kreuzlingen"), ("Zürichsee", "Rapperswil"), ("Vierwaldstättersee", "Luzern"), ("Genfersee", "Lausanne"), ("Thunersee", "Thun"), ("Schweiz", "Bern")]
    private static func region(_ l: String, _ s: Set<String>) -> (name: String, town: String)? { ["in den bergen", "in den alpen", "in die berge", "auf den bergen"].contains(where: l.contains) ? ("Gebirge", "Davos") : regions.first { l.contains("in der schweiz") || $0.0 != "Schweiz" ? s.contains($0.0.lowercased()) : false }.map { ($0.0, $0.1) } }
    private static let think: Set<String> = ["warum", "wieso", "weshalb", "bedeutet", "heisst", "erklär", "erkläre", "entsteht", "wandern", "baden", "lohnt", "föhn", "bise", "schneefallgrenze", "schneehöhe", "besser", "schlimmer", "wärmer", "kälter", "als", "windigsten", "wärmsten", "kältesten"]
    /// Whether another program is meant: reminders, alarms, trains and the like, even if the weather occurs in it.
    static func elsewhere(_ t: String) -> Bool { let own = [place(t), beside(t), keep(t)?.name, bare(t)].compactMap { $0 }.filter { n in Sky.towns.contains { $0.name == n } }.flatMap(Words.list), w = Words.list(t).filter { !own.contains($0) }; return Body.wish(t) != nil || w.contains { x in others.contains(x) || other.contains { x.hasPrefix($0) } } || t.lowercased().contains("wir brauchen") || t.lowercased().contains("wie komme ich") }

    /// `within`: said while the weather is open.
    static func read(_ t: String, within: Bool = true, now: Date = Date()) -> WeatherAsk {
        let l = t.lowercased().replacingOccurrences(of: "ß", with: "ss"), w = Words.list(l), at = place(t) ?? beside(t), s = Set(w).subtracting(Words.list(at ?? "")); func has(_ x: String...) -> Bool { x.contains(where: s.contains) }
        var a = WeatherAsk(); a.when = when(l, w, now); a.region = region(l, Set(w)); a.place = a.region == nil ? at : nil
        a.topic = names.first { !$0.1.isDisjoint(with: s) }?.0
        // sun and moon are also heavenly bodies: «Was ist der Mond» is no question about the weather
        if s.contains("sonne") || s.contains("mond"), a.topic == .sun || a.topic == .moon, !(within && w.count <= 2), !has("scheint", "scheinen", "geht", "auf", "unter", "wann", "heute", "morgen", "noch", "hat", "kommt", "zunehmend", "abnehmend") || has("gross", "weit", "alt", "entfernt", "schwer", "heiss", "mensch", "menschen", "wer") { a.topic = nil }
        if a.topic == nil || a.topic == .all, let x = soft.first(where: { !$0.1.isDisjoint(with: s) }), (within && w.count <= 2) || has("es", "draussen", "heute", "morgen", "übermorgen", "jetzt", "hier", "wirds", "ists") || (w.first == "wie" && w.count <= 2) { a.topic = x.0 }
        if within, a.topic == nil || a.topic == .all, let x = inside.first(where: { !$0.1.isDisjoint(with: s) }), x.0 != .spot || has("welchen", "welcher", "welches", "gilt", "das") && w.count <= 7 { a.topic = x.0 }
        if within, a.topic == nil, has("richtung") { a.topic = .wind }
        if l.contains("luftqualität") || (has("luft") && has("gut", "schlecht", "sauber", "qualität")) { a.topic = .air }
        if has("fühlt", "gefühlt"), a.topic == .temp || a.topic == nil || a.topic == .feels { a.topic = .feels }
        if has("wochenende"), a.topic == .all || a.topic == .days { a.topic = .days }
        if has("jacke", "anziehen"), has("soll", "sollen", "brauche", "brauchen", "was") { a.topic = a.topic ?? .all; a.hard = true }
        if !s.isDisjoint(with: think) || l.contains("was ist ein") { a.hard = true }
        return a
    }
    /// Outside the weather: whether this sentence is a question about it. «Wetter» alone simply opens it.
    static func takes(_ t: String) -> Bool { let l = t.lowercased(); guard !elsewhere(t), !["was ist ein", "was sind", "was bedeutet", "was heisst", "wer ", "erzähl"].contains(where: { l.hasPrefix($0) }) else { return false }; let a = read(t, within: false); return a.topic != nil && !(a.topic == .all && a.when == .open && a.place == nil && a.region == nil && !a.hard) }

    private static let week = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"]
    static func when(_ l: String, _ w: [String], _ now: Date) -> When {
        let c = Calendar.current, hour = c.component(.hour, from: now), s = Set(w); if s.contains("gestern") || s.contains("vorgestern") { return .gone }
        if l.contains("in "), !s.contains("nächsten"), let x = Words.duration(l) { return .soon(x) }
        if s.contains("wochenende") { let t = (c.component(.weekday, from: now) + 5) % 7; return .day(t == 6 ? 0 : 5 - t) }
        if let i = w.firstIndex(where: { $0 == "tagen" }), i > 1, w[i - 2] == "in", let n = Words.number(w[i - 1]) { return .day(Int(n)) }
        var d = 0, named = false, name = "Heute", early = false
        if s.contains("übermorgen") { d = 2; named = true; name = "Übermorgen" }
        else if let i = week.firstIndex(where: { n in w.contains { $0.hasPrefix(n) } }) { d = (i - (c.component(.weekday, from: now) + 5) % 7 + 7) % 7; named = true; name = d == 0 ? "Heute" : week[i].prefix(1).uppercased() + week[i].dropFirst() }
        else if let i = w.firstIndex(of: "morgen") { early = i > 0 && ["heute", "am", "jeden", "guten"].contains(w[i - 1]) ; if !early { d = 1; named = true; name = "Morgen" } } else if s.contains("heute") { named = true }
        func part(_ a: Int, _ b: Int, _ n: String) -> When { let i = d == 0 && !named && b <= hour ? 1 : d; return .part(i, a, b, i == 1 && d == 0 ? "Morgen \(n)" : "\(name) \(n)") }
        let night = Words.list(l).contains { $0 == "nacht" || $0.hasSuffix("nacht") }
        if l.contains("uhr") || l.contains("um "), let (h, m) = Words.time(l) { let x = m >= 30 ? h + 1 : h; return part(x, x + 1, "um \(x % 24) Uhr") }
        if night { return part(22, 30, "Nacht") }; if w.contains(where: { $0.hasPrefix("abend") || $0.hasSuffix("abend") }) { return part(18, 23, "Abend") }
        if w.contains(where: { $0.hasSuffix("nachmittag") || $0 == "nachmittags" }) { return part(12, 18, "Nachmittag") }; if s.contains("vormittag") || s.contains("vormittags") { return part(8, 12, "Vormittag") }; if s.contains("mittag") || s.contains("mittags") { return part(11, 14, "Mittag") }
        if early || s.contains("morgens") || s.contains("früh") { return part(6, 10, "früh") }
        return named ? .day(d) : .open
    }

    private static let never: Set<String> = Set(week + ["einer", "einem", "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "stunde", "stunden", "minuten", "minute", "nacht", "nächsten", "nächster", "kommenden", "tagen", "tage", "woche", "wochen", "wochenende", "nähe", "gegend", "region", "mir", "meiner", "uns", "hier", "wo", "westen", "osten", "norden", "süden", "südwesten", "südosten", "nordwesten", "nordosten", "höhe", "morgen", "übermorgen", "heute", "jetzt", "abend", "morgens", "abends", "mittag", "nachmittag", "vormittag", "früh", "luft", "sonne", "schatten", "erde", "welt", "moment", "zukunft", "kinder", "ort", "orte", "welchen", "welcher", "welchem", "welche", "welches", "grad", "prozent", "kilometer", "stundenkilometer", "station", "dir", "ferien", "schweiz", "juni", "juli", "januar", "februar", "märz", "april", "mai", "august", "september", "oktober", "november", "dezember", "sommer", "winter", "herbst", "frühling", "wie", "was", "ist", "wird", "es", "tag", "boden", "himmel", "freien", "garten", "keller", "wald", "see", "meer", "strand", "berg", "zimmer", "haus", "laufe", "kanton", "rest", "ende", "anfang", "bergen", "alpen"])
    private static var known: Set<String> { names.reduce(into: []) { $0.formUnion($1.1) } }
    /// The place in "Wetter in Basel": names are written with a capital; the next ordinary word ends them.
    static func place(_ t: String) -> String? {
        let w = t.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,?!«»\"")) == "St" ? "St." : $0.trimmingCharacters(in: CharacterSet(charactersIn: ",?!«»\"")).replacingOccurrences(of: "\\.$", with: "", options: .regularExpression) }, caps = w.dropFirst().contains { $0.first?.isUppercase == true }, known = known
        func name(_ x: String) -> Bool { let l = x.lowercased(); return x.first?.isLetter == true && (!caps || x.first!.isUppercase) && !never.contains(l) && !known.contains(l) }
        for (i, p) in w.enumerated() where ["in", "im", "am", "für", "von", "bei", "auf"].contains(p.lowercased()) {
            var k = i + 1; while k < w.count, ["der", "dem", "den", "die", "das"].contains(w[k].lowercased()) { k += 1 }; guard k < w.count, name(w[k]) else { continue }
            var out = [w[k] == "St" ? "St." : w[k]]; k += 1; guard caps else { return out[0].count > 2 ? out[0].prefix(1).uppercased() + out[0].dropFirst() : nil }
            while k < w.count { if name(w[k]) { out.append(w[k]); k += 1 } else if ["am", "an", "ob", "im", "bei", "sur", "la", "le", "les", "de", "du", "di", "der"].contains(w[k].lowercased()), let n = (k + 1..<w.count).first(where: { !["der", "la", "le"].contains(w[$0]) }), name(w[n]) { out += w[k...n]; k = n + 1 } else { break } }
            return out.joined(separator: " ")
        }
        return nil
    }
    /// The place in "Wetter Bern" and "Regen Basel morgen": everything else in the sentence is about the weather or the time.
    private static func beside(_ t: String) -> String? {
        let more: Set<String> = ["index", "richtung", "stärke", "druck", "menge", "höhe", "qualität", "karte", "radar", "app", "bericht", "birke", "gräser", "erle", "hasel", "beifuss", "hagel", "graupel", "bitte"], w = t.split(whereSeparator: { $0.isWhitespace || $0 == "-" && !t.contains("-d") && !t.contains("-l") }).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".,?!«»\"")) }.filter { !$0.isEmpty }
        func plain(_ x: String) -> Bool { let l = x.lowercased(); return known.contains(l) || never.contains(l) && l != "bergen" || more.contains(l) || week.contains(l) }
        let n = w.filter { !plain($0) }, start: Set<String> = ["hat", "haben", "wann", "gibt", "gibts", "kommt", "kommen", "scheint", "zeig", "zeige", "sag", "sage", "woher", "wird", "sind", "bleibt", "sieht", "kann", "soll", "muss", "brauche", "brauchen", "ich", "der", "die", "das", "mein", "wer", "warum"]; guard !start.contains(w.first?.lowercased() ?? ""), (2...6).contains(w.count), !n.isEmpty, n.count < w.count, n.allSatisfy({ $0.first!.isUppercase }), w.contains(where: { known.contains($0.lowercased()) }) else { return nil }; return n.map { $0 == "St" ? "St." : $0 }.joined(separator: " ")
    }
    /// A name said alone, "und in Bern", "Bern bitte": nil if it is no name. Whether a place is called so, only the register of places knows.
    static func bare(_ t: String) -> String? {
        let fill: Set<String> = ["und", "bitte", "zeig", "zeige", "mir", "wechsle", "gehe", "geh", "zu", "nach", "in", "ort", "neuer", "neuen", "den", "noch", "auch", "jetzt", "dann", "ok"], talk: Set<String> = ["danke", "merci", "hallo", "hoi", "salü", "ja", "nein", "doch", "gut", "guten", "super", "toll", "stopp", "stop", "halt", "ruhe", "weiter", "zurück", "vor", "hilfe", "zitro", "tschüss", "ciao", "genau", "nochmals", "nochmal", "start", "menü", "fertig", "heute", "morgen", "tag", "abend", "wie", "was", "wer", "wann", "wo", "warum", "ich", "du", "das", "ist", "es", "alles", "nichts", "erzähl", "witz", "zeit", "uhr", "datum"]
        let w = t.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",?!«»\"")).replacingOccurrences(of: "(?<!^St)\\.$", with: "", options: .regularExpression) }.filter { !fill.contains($0.lowercased()) }
        guard (1...4).contains(w.count), w.allSatisfy({ !talk.contains($0.lowercased()) && !never.contains($0.lowercased()) && !known.contains($0.lowercased()) && $0.first?.isLetter == true }), w.joined().count > 1 else { return nil }; return w.joined(separator: " ").prefix(1).uppercased() + w.joined(separator: " ").dropFirst()
    }
    /// "Füge Bern hinzu", "Speichere Chur", "Lösche Bern": the name, and whether it goes.
    static func keep(_ t: String) -> (name: String, off: Bool)? {
        let l = t.lowercased(), off = ["lösch", "entfern"].contains { l.contains($0) }, on = l.contains("hinzu") || l.contains("speicher") || l.contains("neuer ort") || l.contains("neuen ort"); guard off || on else { return nil }
        let drop: Set<String> = ["füge", "füg", "fügen", "hinzu", "hinzufügen", "speichere", "speicher", "speichern", "lösche", "lösch", "löschen", "entferne", "entfernen", "neuer", "neuen", "ort", "orte", "den", "die", "das", "bitte", "als", "und", "zu", "aus", "der", "liste", "wieder", "meinen", "orten", "wetter", "für", "von", "kannst", "du"]
        let n = t.split(whereSeparator: \.isWhitespace).map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ",?!«»\"")).replacingOccurrences(of: "(?<!^St)\\.$", with: "", options: .regularExpression) }.filter { !drop.contains($0.lowercased()) }.joined(separator: " "); return n.isEmpty ? nil : (n, off)
    }
}

/// The answers that need no AI, as sentences: the first two are enough for the short version, the rest says where it comes from.
enum WeatherTalk {
    typealias D = Weather.Data
    private static func g(_ v: Double?) -> String { let i = Sky.whole(v); return i < 0 ? "minus \(-i)" : "\(i)" }
    private static func mm(_ v: Double) -> String { Sky.one(v) + " Millimeter" }
    private static func by(_ s: Weather.Seen?, _ d: D) -> String { s.map { "Gemessen um \(d.say($0.at.timeIntervalSince1970)) in \($0.name)." } ?? "Berechnet, nicht gemessen." }
    private static func day(_ t: Double, _ d: D, _ now: Date) -> Int { d.ahead(now).lastIndex { $0.t <= t } ?? 0 }
    /// "ab 18 Uhr", "ab morgen 6 Uhr", "ab Samstag 6 Uhr".
    private static func since(_ t: Double, _ d: D, _ now: Date, _ word: String = "ab") -> String { let i = day(t, d, now); return "\(word) \(i == 0 ? "" : i == 1 ? "morgen " : d.dayName(i, now) + " ")\(d.hour(t)) Uhr" }
    static func snowy(_ h: Weather.Hour) -> Bool { (h.sn ?? 0) > 0 && (h.sn ?? 0) / 0.7 >= (h.mm ?? 0) * 0.5 }
    private static func falls(_ h: Weather.Hour) -> Bool { (h.mm ?? 0) >= 0.1 && (h.pr ?? 100) >= 40 }
    /// What comes within 24 hours: short for the picture, and as a sentence.
    static func rain(_ d: D, _ now: Date) -> (line: String, say: String) {
        let h = d.next(24, now); guard !h.isEmpty else { return ("Keine Vorhersage", "Dafür fehlt die Vorhersage.") }
        if d.wet(now) {
            let what = snowy(h[0]) ? "schneit" : "regnet"
            if let e = h.dropFirst().first(where: { !falls($0) }) { return ("Es \(what), \(since(e.t, d, now, "bis"))", "Es \(what) gerade, voraussichtlich bis \(since(e.t, d, now, "").trimmingCharacters(in: .whitespaces)).") }; return ("Es \(what)", "Es \(what) gerade, und so bleibt es vorerst.")
        }
        if let f = h.first(where: falls) { let what = snowy(f) ? "Schnee" : "Regen", p = f.pr.map { ", mit \(Sky.whole($0)) Prozent Wahrscheinlichkeit" } ?? ""; if f.t <= now.timeIntervalSince1970 { return d.code >= 51 ? ("Jetzt oder gleich \(what)", "Jetzt oder gleich gibt es \(what)\(p).") : ("Gleich \(what)", "Gleich kommt \(what)\(p).") }; return ("\(what) \(since(f.t, d, now))", "\(since(f.t, d, now, "Ab etwa")) kommt \(what)\(p).") }
        let m = h.compactMap(\.pr).max() ?? 0; return m >= 30 ? ("Wohl trocken", "Es bleibt wohl trocken. Die Wahrscheinlichkeit für Regen ist höchstens \(Sky.whole(m)) Prozent.") : ("Kein Regen in Sicht", "In den nächsten 24 Stunden ist kein Regen in Sicht.")
    }
    private static func dayLine(_ i: Int, _ d: D, _ now: Date) -> String { let x = d.ahead(now)[i]; return "\(d.dayName(i, now)) \(g(x.lo)) bis \(g(x.hi)) Grad, \(Weather.word(x.w ?? 0))." }
    /// `town`: nil here, otherwise it is said along.
    static func reply(_ topic: WeatherAsk.Topic, _ when: WeatherAsk.When, _ d: D, town: String? = nil, now: Date = Date()) -> [String] {
        let wo = town.map { " in \($0)" } ?? "", days = d.ahead(now), l = d.live(now), none = ["Dafür fehlen gerade die Daten."]; guard d.cur != nil, !days.isEmpty else { return [d.at == .distantPast ? "Das Wetter ist noch nicht da." : "Die Vorhersage ist zu alt."] }
        var i = 0, hours: [Weather.Hour]?, name = "Heute"
        switch when {
        case .day(let n): i = n; name = d.dayName(n, now)
        case .part(let n, let a, let b, let t): i = n; name = t; hours = d.part(n, a, b, now); if hours!.isEmpty { return ["So weit reicht die Vorhersage nicht."] }
        case .soon(let s): let t = now.timeIntervalSince1970 + s; i = day(t, d, now); hours = (d.hrs ?? []).filter { $0.t <= t && $0.t + 3600 > t }; if hours!.isEmpty { return ["So weit reicht die Vorhersage nicht."] }; name = "\(i > 0 ? d.dayName(i, now) + " um" : "Um") \(d.hour(t)) Uhr"
        case .gone: return ["Vergangenes Wetter kenne ich nicht."]
        default: break }
        guard i < days.count else { return ["So weit reicht die Vorhersage nicht."] }; let x = days[i], later = i > 0 || hours != nil
        switch topic {
        case .wind, .gust:
            if let h = hours { guard let m = h.max(by: { ($0.ws ?? 0) < ($1.ws ?? 0) }), let w = m.ws, let a = m.wd else { return none }; return ["\(name)\(wo) Wind aus \(Sky.from(a)), \(Sky.force(w)), bis \(Sky.whole(w)) Kilometer pro Stunde."] + (h.compactMap(\.wg).max().map { ["Böen bis \(Sky.whole($0))."] } ?? []) }
            if i > 0 { guard let w = x.ws, let a = x.wd else { return none }; return ["\(name)\(wo) Wind vor allem aus \(Sky.from(a)), \(Sky.force(w)), bis \(Sky.whole(w)) Kilometer pro Stunde."] + (x.wg.map { ["Böen bis \(Sky.whole($0))."] } ?? []) }
            guard let w = l.ws, let a = l.wd else { return none }; let gust = l.wg.map { "Böen bis \(Sky.whole($0)) Kilometer pro Stunde." }
            let main = Sky.beaufort(w) == 0 ? "Es ist windstill\(wo)." : "Der Wind\(wo) kommt aus \(Sky.from(a)), \(Sky.force(w)), mit \(Sky.whole(w)) Kilometern pro Stunde."
            return (topic == .gust ? [gust, main] : [main, gust]).compactMap { $0 } + [by(l.windBy, d)]
        case .rain:
            if let h = hours { let m = h.compactMap(\.mm).reduce(0, +), p = h.compactMap(\.pr).max() ?? 0; return [m >= 0.1 ? "\(name)\(wo) \(h.contains(where: snowy) ? "Schnee" : "Regen"), \(mm(m)), mit \(Sky.whole(p)) Prozent Wahrscheinlichkeit." : p >= 40 ? "\(name)\(wo) vielleicht etwas Regen: \(Sky.whole(p)) Prozent." : "\(name) bleibt es\(wo) voraussichtlich trocken."] }
            if i > 0 { let m = x.mm ?? 0, p = x.pr ?? 0; guard m >= 0.2 || p >= 40 else { return ["\(name) bleibt es\(wo) voraussichtlich trocken."] }; let top = d.part(i, 0, 24, now).max { ($0.mm ?? 0) < ($1.mm ?? 0) }
                return ["\(name)\(wo) \((x.sn ?? 0) > 0 ? "Schnee oder Regen" : "Regen"), \(mm(m)), mit \(Sky.whole(p)) Prozent Wahrscheinlichkeit."] + (top.flatMap { ($0.mm ?? 0) > 0 ? ["Am meisten um \(d.hour($0.t)) Uhr."] : nil } ?? []) }
            let r = rain(d, now), rest = d.part(0, 0, 24, now).filter { $0.t + 3600 > now.timeIntervalSince1970 }.compactMap(\.mm).reduce(0, +); return [(wo.isEmpty ? "" : "\(town!): ") + r.say] + (rest >= 0.1 ? ["Heute noch \(mm(rest))."] : [])
        case .snow:
            let all = (d.hrs ?? []).filter { $0.t + 3600 > now.timeIntervalSince1970 && (!later || day($0.t, d, now) == i) }; guard let f = all.first(where: { ($0.sn ?? 0) > 0 }) else { return [later ? "\(name)\(wo) kein Schnee in Sicht." : "In den nächsten Tagen ist\(wo) kein Schnee in Sicht."] }
            let k = day(f.t, d, now), cm = all.filter { day($0.t, d, now) == k }.compactMap(\.sn).reduce(0, +); return ["\(since(f.t, d, now, "Ab etwa")) kommt\(wo) Schnee, \(cm < 1 ? "weniger als 1" : Sky.one(cm.rounded())) Zentimeter."]
        case .thunder:
            let all = (d.hrs ?? []).filter { $0.t + 3600 > now.timeIntervalSince1970 && (!later || day($0.t, d, now) == i) }; return [all.first { ($0.w ?? 0) >= 95 }.map { "\(since($0.t, d, now, "Ab etwa")) sind\(wo) Gewitter möglich." } ?? (later ? "\(name)\(wo) kein Gewitter in Sicht." : "In den nächsten Tagen ist\(wo) kein Gewitter in Sicht.")]
        case .uv:
            if let h = hours { guard let v = h.compactMap(\.uv).max() else { return none }; return ["\(name)\(wo) ist der UV-Index \(Sky.whole(v)), \(Sky.uv(v)). \(Sky.shade(v))."] }
            guard let m = x.uv else { return none }; let top = d.part(i, 0, 24, now).max { ($0.uv ?? 0) < ($1.uv ?? 0) }, peak = top.map { " gegen \(d.hour($0.t)) Uhr" } ?? ""
            if i > 0 { return ["\(name) steigt der UV-Index\(wo) auf \(Sky.whole(m)), \(Sky.uv(m)),\(peak).", "\(Sky.shade(m))."] }; guard let v = d.cur?.uv else { return none }; let over = (top?.t ?? 0) + 3600 < now.timeIntervalSince1970
            return ["Der UV-Index\(wo) ist \(Sky.whole(v)), \(Sky.uv(v)). \(Sky.shade(v)).", "Der höchste Wert heute \(over ? "war" : "ist") \(Sky.whole(m))\(peak)."]
        case .sun:
            guard let a = x.up, let b = x.down else { return none }; let t = now.timeIntervalSince1970, sun = x.sun.map { "\(i == 0 ? "Heute" : name) etwa \(Sky.one(($0 / 3600).rounded())) \(Sky.whole($0 / 3600) == 1 ? "Stunde" : "Stunden") Sonnenschein." }
            let main = i > 0 ? "\(name) geht die Sonne\(wo) um \(d.say(a)) auf und um \(d.say(b)) unter." : t < a ? "Die Sonne geht\(wo) um \(d.say(a)) auf und um \(d.say(b)) unter." : t < b ? "Die Sonne geht\(wo) um \(d.say(b)) unter. Aufgegangen ist sie um \(d.say(a))." : "Die Sonne ist\(wo) um \(d.say(b)) untergegangen." + (days.count > 1 ? days[1].up.map { " Morgen geht sie um \(d.say($0)) auf." } ?? "" : "")
            return [main] + (sun.map { [$0] } ?? [])
        case .moon: return ["Der Mond: \(Sky.moonWord(Sky.moon(now))), zu \(Sky.whole((1 - cos(Sky.moon(now) * .pi / 180)) * 50)) Prozent beleuchtet.", "Der nächste Vollmond ist am \(fullMoon(now))."]
        case .temp:
            if let h = hours { let c = h.compactMap(\.c); guard let lo = c.min(), let hi = c.max() else { return none }; return ["\(name)\(wo) \(Sky.whole(lo) == Sky.whole(hi) ? "etwa \(g(lo))" : "\(g(lo)) bis \(g(hi))") Grad, \(Weather.word(h[h.count / 2].w ?? 0))."] }
            if i > 0 { return ["\(name)\(wo) \(g(x.lo)) bis \(g(x.hi)) Grad, \(Weather.word(x.w ?? 0))."] }
            let s = d.near(now); return ["Es sind\(wo) \(g(d.cur?.c)) Grad\(d.cur?.feels.map { ", gefühlt \(g($0))" } ?? "").", "Heute \(g(x.lo)) bis \(g(x.hi)) Grad."] + (s.flatMap { s in s.c.map { "Gemessen sind \(Sky.one($0).replacingOccurrences(of: "−", with: "minus ")) Grad in \(s.name), auf \(Int(s.high)) Metern." } }.map { [$0] } ?? [])
        case .cloud, .sight:
            if let h = hours, let c = h.compactMap(\.cl).max() { return ["\(name)\(wo) \(Sky.clouds(c))."] + (h.compactMap(\.vi).min().map { ["Sicht \(far($0))."] } ?? []) }
            if i > 0 { let h = d.part(i, 7, 20, now), c = h.compactMap(\.cl); guard !c.isEmpty else { return none }; let m = c.reduce(0, +) / Double(c.count); return ["\(name) am Tag\(wo) \(Sky.clouds(m))."] + (h.compactMap(\.vi).min().map { ["Die Sicht ist mindestens \(far($0))."] } ?? []) }
            guard let c = d.cur?.cl else { return none }; let sky = "Der Himmel\(wo) ist \(Sky.clouds(c)): \(Sky.whole(c)) Prozent Wolken.", view = d.cur?.vi.map { "Die Sicht ist \(Sky.sight($0) == "Nebel" ? "schlecht, es hat Nebel" : Sky.sight($0)): \(far($0))." }; return (topic == .sight ? [view, sky] : [sky, view]).compactMap { $0 }
        case .feels, .damp, .dew, .press, .zero, .air, .pollen:
            let sorry = later ? ["Das weiss ich nur für jetzt."] : []
            switch topic {
            case .feels: guard let f = d.cur?.feels else { return none }; return sorry + ["Es fühlt sich\(wo) an wie \(g(f)) Grad.", "Die Luft hat \(g(d.cur?.c)) Grad."]
            case .dew: guard let v = l.dew else { return none }; return sorry + ["Der Taupunkt\(wo) liegt bei \(g(v)) Grad.", by(l.humBy, d)]
            case .damp: guard let v = l.hum else { return none }; return sorry + ["Die Luftfeuchtigkeit\(wo) ist \(Sky.whole(v)) Prozent\(v < 40 ? ", die Luft ist trocken" : v > 80 ? ", die Luft ist sehr feucht" : "").", by(l.humBy, d)]
            case .press: guard let v = l.hp else { return none }; let t = d.trend(now); return sorry + ["Der Luftdruck\(wo) ist \(Sky.whole(v)) Hektopascal\(t.map { $0 <= -1 ? " und fällt" : $0 >= 1 ? " und steigt" : " und bleibt etwa gleich" } ?? "").", by(l.hpBy, d)]
            case .zero: guard let v = d.cur?.zero else { return none }; return sorry + ["Die Nullgradgrenze\(wo) liegt auf etwa \(Int((v / 100).rounded()) * 100) Metern."]
            case .air: guard let a = d.air, let q = a.aqi else { return ["Luftdaten fehlen gerade."] }; return sorry + ["Die Luft\(wo) ist \(Sky.bands[Sky.band(q)]): Index \(Sky.whole(q)).", pollen(a), "Europäischer Luftindex, berechnet."]
            default: guard let a = d.air else { return ["Pollendaten fehlen gerade."] }; return sorry + [pollen(a), "Berechnet, nicht gemessen."] }
        case .station, .spot:
            let first = topic == .spot ? ["Das Wetter gilt für \(d.town)."] : []
            guard let s = d.near(now) else { return first + ["Von einer Messstation in der Nähe habe ich keinen Wert.", "Alle Zahlen sind berechnet, von Open-Meteo."] }
            return first + ["Die Messstation ist \(s.name), \(s.km < 1 ? "weniger als einen" : "\(Sky.whole(s.km))") Kilometer entfernt, auf \(Int(s.high)) Metern.", "Gemessen um \(d.say(s.at.timeIntervalSince1970)): \(g(s.c)) Grad\(s.hum.map { ", \(Sky.whole($0)) Prozent Feuchte" } ?? "")\(s.ws.flatMap { w in s.wd.map { ", Wind aus \(Sky.from($0)) mit \(Sky.whole(w)) Kilometern pro Stunde" } } ?? ""). Die Vorhersage rechnet Open-Meteo."]
        case .days:
            if case .day(let n) = when { return (n..<min(days.count, n + 2)).map { dayLine($0, d, now) } }; return (min(1, days.count - 1)..<min(days.count, 5)).map { dayLine($0, d, now) }
        case .all:
            if later { return reply(.temp, when, d, town: town, now: now).prefix(1) + reply(.rain, when, d, town: nil, now: now) }
            return ["In \(d.town) sind es \(g(d.cur?.c)) Grad, \(Weather.word(d.code)), heute \(g(x.lo)) bis \(g(x.hi)).", rain(d, now).say] + (days.count > 1 ? [dayLine(1, d, now)] : [])
        }
    }
    static func far(_ m: Double) -> String { m < 1000 ? "\(Int((m / 50).rounded()) * 50) Meter" : "\(Sky.whole(m / 1000)) Kilometer" }
    static func pollen(_ a: Weather.Air) -> String { guard let l = Sky.flying(a) else { return "Für Pollen gibt es hier keine Angaben." }; return l.isEmpty ? "Zurzeit fliegen keine Pollen von Erle, Birke, Gräsern, Beifuss oder Ambrosia." : "Pollen: " + l.prefix(3).map { "\($0.name) \(Sky.loads[$0.load])" }.joined(separator: ", ") + "." }
    static func fullMoon(_ now: Date) -> String { var t = now, a = Sky.moon(t); for _ in 0..<800 { let n = t.addingTimeInterval(3600), b = Sky.moon(n); if a < 180, b >= 180 { break }; t = n; a = b }; let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = "d. MMMM"; return f.string(from: t) }

    /// Everything for the AI, the most important first: a follow-up question only keeps the first 1500 characters.
    static func knows(_ d: D, here: Bool, now: Date = Date()) -> String {
        guard let c = d.cur else { return "" }; let days = d.ahead(now), f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.timeZone = d.cal.timeZone; f.dateFormat = "EEEE, d. MMMM yyyy"; func v(_ x: Double?, _ u: String) -> String { x.map { "\(Sky.one($0)) \(u)" } ?? "unbekannt" }
        var t = "Wetter für \(d.town)\(here ? " (hier)" : "")\(d.high.map { ", \(Int($0)) m ü. M." } ?? ""), heute ist \(f.string(from: now)), jetzt \(d.clock(now.timeIntervalSince1970)) Uhr Ortszeit.\n"
        t += "Berechnet (Open-Meteo, Stand \(d.clock(c.t))): \(Weather.word(d.code)), \(v(c.c, "°C")), gefühlt \(v(c.feels, "°C")), Feuchte \(v(c.hum, "%")), Taupunkt \(v(c.dew, "°C")), Wolken \(v(c.cl, "%")), Sicht \(c.vi.map { far($0) } ?? "unbekannt"), Wind aus \(c.wd.map { Sky.from($0) } ?? "unbekannt") \(v(c.ws, "km/h")), Böen \(v(c.wg, "km/h")), Luftdruck auf Meereshöhe \(v(c.hp, "hPa"))\(d.trend(now).map { " (in 3 h \(Sky.one($0)))" } ?? ""), UV-Index \(v(c.uv, "")), Nullgradgrenze \(v(c.zero, "m")).\n"
        if let s = d.near(now) { t += "Gemessen an der Station \(s.name) von MeteoSchweiz, \(Sky.one(s.km)) km entfernt, \(Int(s.high)) m ü. M., um \(d.clock(s.at.timeIntervalSince1970)): \(v(s.c, "°C")), Feuchte \(v(s.hum, "%")), Taupunkt \(v(s.dew, "°C")), Wind aus \(s.wd.map { Sky.from($0) } ?? "unbekannt") \(v(s.ws, "km/h")), Böen \(v(s.wg, "km/h")), Regen in der letzten Stunde \(v(s.hour, "mm")), Luftdruck \(v(s.hp, "hPa")).\(s.fits ? " Für Wind, Feuchte und Druck von jetzt zählt diese Messung." : "")\n" } else { t += "Keine Messstation in der Nähe, alle Werte sind berechnet.\n" }
        if let x = days.first { t += "Sonnenaufgang \(x.up.map(d.clock) ?? "unbekannt"), Sonnenuntergang \(x.down.map(d.clock) ?? "unbekannt"). Mond: \(Sky.moonWord(Sky.moon(now))). " }
        if let a = d.air { t += "Luft (CAMS): europäischer Luftindex \(v(a.aqi, "")), Feinstaub PM2,5 \(v(a.pm25, "µg/m³")), Ozon \(v(a.o3, "µg/m³")), Stickstoffdioxid \(v(a.no2, "µg/m³")). \(pollen(a))" }
        t += "\nTage (tiefste/höchste Temperatur, Regen, Wind, UV):\n" + days.indices.map { i in let x = days[i]; return "\(d.dayName(i, now)): \(Weather.word(x.w ?? 0)), \(Sky.whole(x.lo))/\(Sky.whole(x.hi)) °C, \(Sky.one(x.mm ?? 0)) mm (\(Sky.whole(x.pr)) %)\((x.sn ?? 0) > 0 ? ", Schnee \(Sky.one(x.sn!)) cm" : ""), Wind \(x.wd.map { Sky.from($0, short: true) } ?? "") bis \(Sky.whole(x.ws)) km/h, Böen \(Sky.whole(x.wg)), UV \(Sky.whole(x.uv)), Sonne \(Sky.whole((x.sun ?? 0) / 3600)) h" }.joined(separator: "\n")
        let h = d.next(24, now); t += "\nStunden (Temperatur, Regen, Wahrscheinlichkeit, Wind, Wolken), je zwei zusammen:\n" + stride(from: 0, to: h.count, by: 2).map { k in let p = h[k..<min(k + 2, h.count)], x = h[k]; return "\(d.hour(x.t)) Uhr: \(Sky.whole(x.c)) °C, \(Sky.one(p.compactMap(\.mm).reduce(0, +))) mm, \(Sky.whole(p.compactMap(\.pr).max())) %, \(x.wd.map { Sky.from($0, short: true) } ?? "") \(Sky.whole(x.ws)) km/h, \(Sky.whole(x.cl)) %" }.joined(separator: "\n")
        return t
    }
}

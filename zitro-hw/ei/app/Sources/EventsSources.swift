import Foundation
import CoreLocation

/// Where events come from. Only sources that publish for reuse, or plain facts (title, day, place, link) where a site says nothing against it;
/// agendas whose terms keep their content to themselves (Aarau, Zürich, guidle, kulturzüri) are left out on purpose. Each can go by removing its line.
@MainActor struct EventSource {
    /// `fine`: what the last page of an event says about the licence.
    let id: String, name: String, fine: String
    /// Where its events are; nil: in the whole country.
    var middle: CLLocationCoordinate2D? = nil, wide = 20.0
    let load: @MainActor (Net, Ask) async throws -> [Happening]
    struct Ask { let from: Date, to: Date, here: CLLocation, km: Double }
    func covers(_ a: Ask) -> Bool { middle.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: a.here) / 1000 < a.km + wide } ?? true }

    static let all: [EventSource] = [
        EventSource(id: "petzi", name: "PETZI", fine: "petzi.ch, Verband der Musikclubs") { n, a in
            var l: [Happening] = []
            for p in 1...3 { let t = String(decoding: try await n.get("https://www.petzi.ch/de/search/?from_date=\(day(a.from))&to_date=\(day(a.to))&page=\(p)", asText: 9000), as: UTF8.self), tiles = petziTiles(t); l += petzi(t, from: a.from); if p == 1, tiles == 0 { throw EggError.empty }; if tiles < 54 { break } }
            return l },
        EventSource(id: "dietikon", name: "Kultur Dietikon", fine: "kulturdietikon.ch im OLE-Netzwerk, Schnittstelle CC BY-SA 4.0", middle: .init(latitude: 47.405, longitude: 8.404), wide: 5) { n, _ in
            try ole(await n.get("https://kulturdietikon.ch/feed/ole", asText: 15_000), "dietikon", home: ("8953", "Dietikon")) },
        EventSource(id: "kbern", name: "Konzerte Bern", fine: "konzerte-bern.ch im OLE-Netzwerk, Schnittstelle CC BY-SA 4.0", middle: .init(latitude: 46.948, longitude: 7.447), wide: 30) { n, _ in
            try ole(await n.get("https://adm.konzerte-bern.ch/api_export.xml", asText: 10_000), "kbern", topics: [.music]) },
        EventSource(id: "bewegungsmelder", name: "Bewegungsmelder", fine: "bewegungsmelder.ch im OLE-Netzwerk, Schnittstelle CC BY-SA 4.0", middle: .init(latitude: 46.948, longitude: 7.447), wide: 30) { n, _ in
            try ole(await n.get("https://bewegungsmelder.ch/oleexport/", asText: 15_000), "bewegungsmelder") },
        EventSource(id: "birdseye", name: "the bird's eye", fine: "birdseye.ch im OLE-Netzwerk, Schnittstelle CC BY-SA 4.0", middle: .init(latitude: 47.555, longitude: 7.589), wide: 3) { n, _ in
            try ole(await n.get("https://www.birdseye.ch/HintoEventlist.php", asText: 9000), "birdseye", topics: [.music]) },
        EventSource(id: "jakob", name: "Kanton Basel-Stadt", fine: "data.bs.ch, Kantonspolizei Basel-Stadt, CC BY 4.0", middle: .init(latitude: 47.541, longitude: 7.620), wide: 3) { n, a in
            jakob(try await n.json(ods("https://data.bs.ch/api/explore/v2.1/catalog/datasets/100419/records", "datum>='\(day(a.from))' and datum<='\(day(a.to))'", 50))) },
        // the only part of the country with events in this collection is around Geneva and Lausanne
        EventSource(id: "agenda", name: "OpenAgenda", fine: "OpenAgenda über Opendatasoft, Licence Ouverte 1.0", middle: .init(latitude: 46.35, longitude: 6.40), wide: 45) { n, a in
            // for the whole country the circle lies where the events are, not where the egg is
            let far = a.km > 100, la = far ? 46.35 : a.here.coordinate.latitude, lo = far ? 6.40 : a.here.coordinate.longitude; return agenda(try await n.json(ods("https://public.opendatasoft.com/api/explore/v2.1/catalog/datasets/evenements-publics-openagenda/records",
                "within_distance(location_coordinates, geom'POINT(\(round2(lo)) \(round2(la)))', \(far ? 60 : Int(a.km))km) and lastdate_end>='\(day(a.from))' and firstdate_begin<='\(day(a.to))' and location_countrycode='CH'", 60), asText: 20_000), from: a.from, to: a.to) },
    ]
    /// Everything from every organiser, but only with a key that each person has to order for free (§ 18 of their terms: no key for third parties).
    static let frog = EventSource(id: "frog", name: "Eventfrog", fine: "eventfrog.ch, eigener Schlüssel") { n, a in
        guard let k = Secret.get("eventfrogKey") else { throw EggError.noKey }
        func ask(_ path: String) async throws -> [String: Any] {
            guard let u = URL(string: "https://api.eventfrog.net/public/v1/" + path) else { throw EggError.empty }
            try await n.connect("api.eventfrog.net"); var r = URLRequest(url: u, timeoutInterval: 20); r.setValue("Bearer " + k, forHTTPHeaderField: "Authorization"); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent")
            guard let (d, resp) = try? await URLSession.shared.data(for: r) else { throw EggError.offline }; let c = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard c == 200 else { throw c == 401 || c == 403 ? EggError.badKey : c == 429 ? EggError.quota : EggError.server(c) }
            try await n.pay(min(d.count, 40_000)); return (try JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        }
        var l: [[String: Any]] = [], page = 1
        while page <= 3 { let j = try await ask("events?lat=\(round2(a.here.coordinate.latitude))&lng=\(round2(a.here.coordinate.longitude))&r=\(Int(min(200, a.km)))&from=\(day(a.from))&to=\(day(a.to))&country=CH&perPage=100&page=\(page)"), e = j["events"] as? [[String: Any]] ?? []; l += e; if e.count < 100 { break }; page += 1 }
        let ids = Array(Set(l.flatMap { ($0["locationIds"] as? [Any] ?? []).map { "\($0)" } })).sorted(); var places: [[String: Any]] = []
        for i in stride(from: 0, to: ids.count, by: 100) { places += (try await ask("locations?perPage=100&" + ids[i..<min(ids.count, i + 100)].map { "id=\($0)" }.joined(separator: "&"))["locations"] as? [[String: Any]]) ?? [] }
        let kinds = (try await ask("rubrics?perPage=500")["rubrics"] as? [[String: Any]]) ?? []
        return frogs(l, places: places, rubrics: kinds)
    }
    static func named(_ id: String) -> EventSource? { (all + [frog]).first { $0.id == id } }

    // ---- helpers
    private static let zone = TimeZone(identifier: "Europe/Zurich")!
    private static let swiss: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = zone; return c }()
    static func day(_ d: Date) -> String { let p = swiss.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    static func round2(_ x: Double) -> String { String(format: "%.2f", x) }
    private static func ods(_ u: String, _ w: String, _ n: Int) -> String { var c = URLComponents(string: u)!; c.queryItems = [.init(name: "where", value: w), .init(name: "limit", value: "\(n)")]; return c.string ?? "" }
    /// The clock on the wall is meant: some of these feeds send summer time all year, so the offset behind the time is ignored. Midnight stands for «no time given».
    static func stamp(_ s: String?) -> (Date, Bool)? {
        guard let s, let m = s.firstMatch(of: /(\d{4})-?(\d\d)-?(\d\d)(?:[T ](\d\d):?(\d\d))?/) else { return nil }
        let h = m.4.flatMap { Int($0) }, n = m.5.flatMap { Int($0) }, utc = s.hasSuffix("Z"); var c = swiss; if utc { c.timeZone = .gmt }
        return c.date(from: DateComponents(year: Int(m.1), month: Int(m.2), day: Int(m.3), hour: h ?? 0, minute: n ?? 0)).map { ($0, h != nil && (h != 0 || n != 0)) }
    }
    /// Only addresses a browser can open; «www.…» is one too.
    static func web(_ s: String?) -> String? {
        guard var t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }; if t.hasPrefix("www.") { t = "https://" + t }
        guard let u = URL(string: t), ["http", "https"].contains(u.scheme?.lowercased() ?? ""), u.host()?.contains(".") == true else { return nil }; return t
    }
    /// The address of a shop: encrypted or not at all. An old http address is raised to https; whoever cannot do that sells nothing here.
    static func safe(_ s: String?) -> String? { web(s).flatMap { u in u.lowercased().hasPrefix("https://") ? u : "https://" + u.dropFirst("http://".count) } }
    static func clean(_ s: String) -> String { Importer.plain(s).replacingOccurrences(of: "ß", with: "ss").trimmingCharacters(in: .whitespacesAndNewlines) }
    /// What the text says about the price, never more: an amount only counts next to a word for it.
    static func price(_ t: String) -> (String?, Bool?) {
        let amount = #"(CHF|Fr\.?|SFr\.?) ?\d+([.,]\d\d|[.,][–-]+)?( ?(bis|und|[-–/]) ?(CHF |Fr\. ?)?\d+([.,]\d\d|[.,][–-]+)?)?"#
        // not prices: what a minute on the phone costs, and «Fr. 10.30-12.30», when the box office is open on Friday
        let t = t.replacingOccurrences(of: #"(CHF|Fr\.?) ?\d+([.,]\d\d)? ?(/|pro) ?Min|Fr\.? ?\d{1,2}[.:]\d\d ?(Uhr)? ?[-–] ?\d{1,2}[.:]\d\d"#, with: "", options: [.regularExpression, .caseInsensitive])
        func find(_ p: String) -> String? { t.range(of: p, options: [.regularExpression, .caseInsensitive]).map { String(t[$0]) } }
        if let near = find(#"(eintritt|preis|tickets?|abendkasse|vorverkauf|kosten|kollekte|tarif)[^\n]{0,40}?"# + amount), let r = near.range(of: amount, options: [.regularExpression, .caseInsensitive]) { return (String(near[r]), nil) }
        if let f = find(#"(eintritt:? (ist )?(frei|gratis|kostenlos)|freier eintritt|entrée libre|kostenlos(er|e)? (eintritt|teilnahme|anlass))[^\n]{0,8}"#), f.range(of: #"(für|mit|bis|ab|mitglied) ?"#, options: [.regularExpression, .caseInsensitive]) == nil { return ("gratis", true) }
        if find(#"\bkollekte\b"#) != nil { return ("Kollekte", true) }
        return (nil, nil)
    }
    private static let shops = #"https?://[^\s"<>]*(ticketpark|eventfrog|ticketcorner|ticketino|starticket|seetickets|petzi|ticketmaster|eventim)\.[a-z]+[^\s"<>]*"#

    // ---- PETZI: a page with tiles, and a small calendar file for each event
    static func petziTiles(_ t: String) -> Int { t.components(separatedBy: "class=\"tile__title\"").count - 1 }
    /// Title, day, place, link, and whether tickets are sold there: facts, no texts and no pictures.
    static func petzi(_ t: String, from: Date) -> [Happening] {
        t.matches(of: /(?s)<a href="(\/de\/events\/(\d+)[^"]*)"[^>]*?title="Mehr Infos( und Tickets)? [^"]*"[^>]*>.*?datetime="([\d-]+)">\s*([^<]*)<\/time>\s*<h2 class="tile__title">(.*?)<\/h2>\s*<div class="tile__place">(.*?)<\/div>/).compactMap { m in
            // «07.10-02.06.2027» is a series whose days are not named here: better none than every day
            guard let (d, _) = stamp(String(m.4)), d >= swiss.startOfDay(for: from) else { return nil }
            let title = clean(String(m.6)), place = clean(String(m.7)), link = "https://www.petzi.ch" + m.1, l = title.lowercased()
            // a club: music, unless the title says something else; names of bands would fool the other topics
            var k = EventKind.of(title).filter { [.party, .stage, .sport].contains($0) }; if k.isEmpty || l.contains("live") || l.contains("konzert") { k.insert(.music, at: 0) }
            var h = Happening(id: "petzi-\(m.2)", title: title, start: d, timed: false, place: place, zip: clubs[place] ?? "", topics: k, link: link, buy: m.3 != nil ? link + "tickets/" : nil, source: "petzi"); h.settle(); return h
        }
    }
    /// Time and address from the calendar file (350 bytes), read only for what is shown.
    static func petziMore(_ ics: String, _ e: Happening) -> Happening {
        let t = ics.replacingOccurrences(of: "\r\n ", with: "").replacingOccurrences(of: "\n ", with: ""); var h = e
        func line(_ k: String) -> String? { t.split(whereSeparator: \.isNewline).first { $0.hasPrefix(k + ";") || $0.hasPrefix(k + ":") }.map { $0.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).dropFirst().joined() } }
        guard let (s, timed) = stamp(line("DTSTART")), abs(s.timeIntervalSince(e.start)) < 2 * 86400 || timed else { return e }
        h.start = s; h.timed = timed; if let (x, _) = stamp(line("DTEND")), x > s, x.timeIntervalSince(s) < 16 * 3600 { h.end = x }
        if let l = line("LOCATION")?.replacingOccurrences(of: "\\,", with: ","), let m = l.firstMatch(of: /\b(\d{4}) ([^,]+)$/) { h.zip = String(m.1); h.lat = nil; h.lon = nil; h.town = m.2.trimmingCharacters(in: .whitespaces); h.settle() }
        return h
    }
    static func petziPrice(_ page: String) -> String? { page.firstMatch(of: /Ab (CHF \d+)(?:[,.](\d\d))?/).map { "ab \($0.1)" + ($0.2 == nil || $0.2 == "00" ? "" : ".\($0.2!)") } }
    /// The clubs of the association; their lists name only the club. Others are learned from the calendar file.
    private static let clubs: [String: String] = ["AJZ / CAJ": "2502", "Amalgame": "1400", "Association Artsonic": "3960", "Bad Bonn": "3186", "Bee-flat im PROGR": "3000", "Bikini Test": "2300", "Bogen F": "8005", "Böröm pöm pöm": "5036", "Case à Chocs": "2000", "Caves du Manoir": "1860", "Chat Noir": "1227", "Clubnacht BS": "4057", "Dachstock": "3001", "Docks": "1004", "Ebullition": "1630", "Eisenwerk": "8500", "Filmfestival Schaffhausen FFSH": "8201", "Flösserplatz": "5000", "Fri-Son": "1700", "GANNET": "4057", "Gaskessel": "3007", "Gaswerk": "8406", "Grabenhalle": "9004", "Helsinki": "8005", "Horstklub": "8280", "ISC": "3012", "Jazzwerkstatt": "3011", "Jugendkulturhaus Piccadilly": "5200", "KAFF": "8500", "KUFA": "3250", "KUPPEL": "4051", "Kalvingrad Usine": "1204", "Kammgarn": "8200", "KartellCulturel": "2502", "KiFF": "5000", "Kraftfeld": "8400", "Kulturfabrik Kofmehl": "4503", "Kulturhaus Royal": "5400", "L'Animalerie": "1204", "La Brèche": "1003", "Le Groove": "1205", "Le Port Franc": "1950", "Le Romandie": "1003", "Le Soleil Centre Culturel": "2350", "MIAM": "1700", "Meck": "5070", "NED Music Club": "1820", "Neubad - Verein Netzwerk Neubad": "6003", "Nouveau Monde": "1700", "OXIL": "4800", "OldCapitol": "4900", "PTR Usine": "1211", "Palace": "9004", "Pont Rouge": "1870", "Riddes · arts & culture": "1908", "Rocking Chair": "1800", "SAS": "2800", "SONIC MATTER": "8005", "Schüxenhaus Ins": "3232", "Sedel": "6020", "Spinnerei": "3004", "TapTab Musikraum": "8200", "Undertown": "1217", "Verein Treppenhaus": "9400", "Werkk Kulturlokal Baden": "5400"]

    // ---- Open Linked Event Data: an exchange format that organisers fill for others to use
    static func ole(_ d: Data, _ source: String, topics: [EventKind] = [], home: (String, String)? = nil) throws -> [Happening] {
        let x = EventTree.read(d), ev = x.all("event"); guard !ev.isEmpty || x.first("events") != nil else { throw EggError.empty }
        return ev.flatMap { e -> [Happening] in
            let title = clean(e.say("name")); guard !title.isEmpty else { return [] }
            let lead = clean(e.say("lead")), raw = e.say("description"), body = clean(raw), cat = e.all("category").map { clean($0.text) }.joined(separator: " "), target = e.all("targetgroup").map(\.text).joined(separator: " ")
            let loc = e.kids.first { $0.name == "location" }, page = web(e.kids.first { $0.name == "url" }?.text)
            var k = topics; for t in EventKind.of(cat + " " + title) + (EventKind.of(target + " " + title + " " + lead).contains(.kids) ? [.kids] : []) where !k.contains(t) { k.append(t) }
            return e.all("show").compactMap { s in
                guard let (from, timed) = stamp(s.say("date_start")) else { return nil }; // the label of the Bern feed names both, also where nothing stands behind it
                let info = clean(s.say("info")).replacingOccurrences(of: "Eintritt / Kollekte:", with: "Eintritt:")
                var h = Happening(id: "\(source)-\(e.at["source_id"] ?? title)-\(Int(from.timeIntervalSince1970))", title: title, start: from, timed: timed, place: clean(loc?.say("name") ?? ""), zip: clean(loc?.say("code") ?? ""), town: clean(loc?.say("locality") ?? ""), topics: k, text: [lead, body].filter { !$0.isEmpty }.joined(separator: "\n"), link: web(s.say("url")) ?? page ?? "", source: source)
                // 23:59 stands for «until late»
                if let (to, t) = stamp(s.say("date_end")), to > from, swiss.dateComponents([.hour, .minute], from: to) != DateComponents(hour: 23, minute: 59) { h.end = t || !timed ? to : nil }
                // «Casino Bern - Grosser Saal (Casinoplatz 1 3011 Bern)»: the address is on its own line already
                h.place = h.place.replacingOccurrences(of: #" ?\([^)]*\d{4}[^)]*\)?$"#, with: "", options: .regularExpression)
                (h.price, h.free) = price(info + "\n" + lead + "\n" + body); if h.price == nil, e.say("costs") == "0" { h.price = "gratis"; h.free = true }
                let shop = [s.say("ticket_url"), e.kids.first { $0.name == "ticket_url" }?.text ?? ""].compactMap { safe($0) }.first ?? info.firstMatch(of: /Vorverkauf: ?((?:https?:\/\/|www\.)\S+)/).flatMap { safe(String($0.1)) } ?? raw.range(of: shops, options: .regularExpression).flatMap { safe(String(raw[$0])) }
                if let shop, shop != safe(h.link) { h.buy = shop }; if h.link.isEmpty, let b = h.buy { h.link = b }
                if h.zip.isEmpty, let home { if let m = body.firstMatch(of: /\b(\d{4}) [A-ZÄÖÜ][a-zäöü]+/), EventTowns.at(String(m.1)) != nil, !["19", "20"].contains(m.1.prefix(2)) { h.zip = String(m.1) } else { h.zip = home.0; h.town = home.1 } }
                h.settle(); return h
            }
        }
    }
    // ---- open data as JSON
    static func jakob(_ j: [String: Any]) -> [Happening] {
        (j["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let n = r["name"] as? String, let d = r["datum"] as? String, let (s, timed) = stamp("\(d)T\(r["beginn"] as? String ?? "00:00")") else { return nil }
            var k = EventKind.of(n + " " + (r["bemerkung"] as? String ?? "")); if k.isEmpty, n.contains(" - ") || n.contains(" – ") { k = [.sport] }
            var h = Happening(id: "jakob-\(r["id"] ?? n)", title: clean(n), start: s, timed: timed, place: r["standort"] as? String ?? "St. Jakob", town: "Basel", lat: 47.541, lon: 7.620, topics: k, text: clean(r["bemerkung"] as? String ?? ""), link: web(r["link"] as? String) ?? "", source: "jakob")
            if let (e, _) = stamp("\(d)T\(r["ende"] as? String ?? "00:00")"), e > s { h.end = e }; return h
        }
    }
    static func agenda(_ j: [String: Any], from: Date, to: Date) -> [Happening] {
        (j["results"] as? [[String: Any]] ?? []).compactMap { r in
            @MainActor func t(_ k: String) -> String { clean(r[k] as? String ?? "") }
            guard !t("title_fr").isEmpty, let td = (r["timings"] as? String)?.data(using: .utf8), let l = try? JSONSerialization.jsonObject(with: td) as? [[String: Any]] else { return nil }
            // only real dates of a series; the next one that is still ahead
            guard let n = l.compactMap({ a in stamp(a["begin"] as? String).map { ($0, stamp(a["end"] as? String)?.0) } }).filter({ $0.0.0 >= from && $0.0.0 < to }).min(by: { $0.0.0 < $1.0.0 }) else { return nil }
            let p = r["location_coordinates"] as? [String: Any], what = t("title_fr") + " " + ((r["keywords_fr"] as? [String])?.joined(separator: " ") ?? "") + " " + t("description_fr")
            var h = Happening(id: "agenda-\(r["uid"] ?? "")-\(Int(n.0.0.timeIntervalSince1970))", title: t("title_fr"), start: n.0.0, timed: n.0.1, place: t("location_name"), zip: t("location_postalcode"), town: t("location_city").replacingOccurrences(of: " [A-Z]{2}$", with: "", options: .regularExpression), lat: p?["lat"] as? Double, lon: p?["lon"] as? Double, topics: EventKind.of(what), text: [t("description_fr"), t("longdescription_fr")].filter { !$0.isEmpty }.joined(separator: "\n"), link: web(r["canonicalurl"] as? String) ?? "", source: "agenda")
            if let e = n.1, e > h.start, e.timeIntervalSince(h.start) < 86400 { h.end = e }
            let c = t("conditions_fr"); if c.range(of: "gratuit|entrée libre|prix libre", options: [.regularExpression, .caseInsensitive]) != nil { h.price = "gratis"; h.free = true } else if !c.isEmpty { h.price = price("Tarif " + c).0 }
            h.settle(); return h
        }
    }
    /// The fields of their public description of the interface; not tried with a real key.
    static func frogs(_ l: [[String: Any]], places: [[String: Any]], rubrics: [[String: Any]]) -> [Happening] {
        func say(_ v: Any?) -> String { if let s = v as? String { return s }; let d = v as? [String: Any] ?? [:]; return (d["de"] ?? d["en"] ?? d["fr"] ?? d.values.first) as? String ?? "" }
        func key(_ v: Any?) -> String { v.map { "\($0)" } ?? "" }
        let at = Dictionary(places.map { (key($0["id"]), $0) }, uniquingKeysWith: { a, _ in a }), kind = Dictionary(rubrics.map { (key($0["id"]), $0) }, uniquingKeysWith: { a, _ in a })
        return l.compactMap { r in
            guard r["cancelled"] as? Bool != true, r["published"] as? Bool != false, r["visible"] as? Bool != false, let (s, timed) = stamp(r["begin"] as? String), !say(r["title"]).isEmpty else { return nil }
            let p = (r["locationIds"] as? [Any])?.first.flatMap { at[key($0)] }, c = kind[key(r["rubricId"])], up = c.flatMap { kind[key($0["parentId"])] }, title = clean(say(r["title"])), short = clean(say(r["shortDescription"]))
            var h = Happening(id: "frog-\(key(r["id"]))", title: title, start: s, timed: timed, place: clean(say(p?["title"]).isEmpty ? r["locationAlias"] as? String ?? "" : say(p?["title"])), zip: key(p?["zip"]), town: p?["city"] as? String ?? "", lat: p?["lat"] as? Double, lon: p?["lng"] as? Double, topics: EventKind.of([say(c?["title"]), say(up?["title"]), title].joined(separator: " ")), text: [short, clean(say(r["descriptionAsHTML"]))].filter { !$0.isEmpty }.joined(separator: "\n"), link: web(r["url"] as? String) ?? "", source: "frog")
            if let (e, _) = stamp(r["end"] as? String), e > s { h.end = e }
            if let c = r["lowestTicketPrice"] as? Double { h.price = c > 0 ? "ab CHF " + (c == c.rounded() ? "\(Int(c))" : String(format: "%.2f", c)) : nil }
            h.full = r["soldOut"] as? Bool; if r["agendaEntryOnly"] as? Bool != true { h.buy = safe(r["presaleLink"] as? String) ?? safe(h.link) }; h.settle(); return h
        }
    }
}

/// A small XML tree, enough for a feed.
final class EventTree: NSObject, XMLParserDelegate {
    final class Node { let name: String, at: [String: String]; var text = "", kids: [Node] = []; init(_ n: String, _ a: [String: String]) { name = n; at = a }
        func all(_ n: String) -> [Node] { kids.flatMap { ($0.name == n ? [$0] : []) + $0.all(n) } }
        func first(_ n: String) -> Node? { all(n).first }
        /// The text of a child, in German if there are several languages.
        func say(_ n: String) -> String { let l = kids.filter { $0.name == n }; return (l.first { $0.at["lang"] == "de" } ?? l.first)?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? "" } }
    private var open = [Node("", [:])]
    /// What was read before a mistake in the file is kept.
    static func read(_ d: Data) -> Node { let t = EventTree(), p = XMLParser(data: d); p.shouldResolveExternalEntities = false; p.delegate = t; p.parse(); return t.open[0] }
    func parser(_ p: XMLParser, didStartElement n: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { let x = Node(n, a); open.last!.kids.append(x); open.append(x) }
    func parser(_ p: XMLParser, didEndElement n: String, namespaceURI: String?, qualifiedName: String?) { if open.count > 1 { open.removeLast() } }
    func parser(_ p: XMLParser, foundCharacters s: String) { open.last!.text += s }
    func parser(_ p: XMLParser, foundCDATA d: Data) { open.last!.text += String(decoding: d, as: UTF8.self) }
}

/// All sources together, kept on the device for six hours so that nobody's server is asked twice for the same.
@MainActor final class EventFeed {
    struct Part: Codable { var at: Date, key: String, list: [Happening], bad: String? }
    private(set) var parts: [String: Part] = Vault.get("events.json", [:])
    private(set) var busy = false
    static let fresh = 6.0 * 3600
    var sources: [EventSource] { EventSource.all + (Secret.get("eventfrogKey") == nil ? [] : [EventSource.frog]) }
    /// Sources that did not answer, by name.
    private(set) var silent: [String] = []
    private(set) var offline = false

    func load(_ n: Net, here: CLLocation, km: Double, to: Date, force: Bool = false, step: @escaping () -> Void) async {
        while busy { if Task.isCancelled { return }; try? await Task.sleep(for: .milliseconds(50)) }     // a new question takes over from the one before
        if Task.isCancelled { return }; busy = true; defer { busy = false; step() }
        let now = Date(), a = EventSource.Ask(from: now, to: max(to, now.addingTimeInterval(14 * 86400)), here: here, km: km); var bad: [String] = []; offline = false
        for s in sources where s.covers(a) {
            let local = ["agenda", "frog"].contains(s.id), key = EventSource.day(a.to) + (local ? " \(EventSource.round2(here.coordinate.latitude))-\(EventSource.round2(here.coordinate.longitude))-\(Int(km))" : "")
            if !force, let p = parts[s.id], p.bad == nil, p.key.prefix(10) >= key.prefix(10), p.key.dropFirst(10) == key.dropFirst(10), now.timeIntervalSince(p.at) < Self.fresh { continue }
            do {
                var l = try await s.load(n, a).filter { !$0.over(now) && $0.start < a.to && $0.start >= Calendar.current.startOfDay(for: now) }
                // what was already looked up for an event stays
                let old = Dictionary((parts[s.id]?.list ?? []).map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
                if s.id == "petzi" { l = l.map { e in old[e.id].flatMap { $0.timed && Calendar.current.isDate($0.start, inSameDayAs: e.start) ? $0 : nil } ?? e } }
                parts[s.id] = Part(at: now, key: key, list: l, bad: nil); Vault.set("events.json", parts)
            } catch {
                if Task.isCancelled { return }
                if case EggError.offline = error { offline = true }; bad.append(s.name + (({ if case EggError.badKey = error { true } else { false } })() ? " (Schlüssel ungültig)" : ""))
            }
            silent = bad; step()
        }
        silent = bad
    }
    /// Everything ahead, each event once.
    func all(_ now: Date = Date()) -> [Happening] {
        var seen = Set<String>(); let c = Calendar.current
        // the source with more in it first, so that the better of two entries stays
        return parts.values.flatMap(\.list).filter { !$0.over(now) }.sorted { ($0.text.count, $0.id) > ($1.text.count, $1.id) }.filter { seen.insert($0.name + "\(c.ordinality(of: .day, in: .era, for: $0.start) ?? 0)").inserted }.sorted { $0.start < $1.start }
    }
    var at: Date? { parts.values.map(\.at).max() }
    func put(_ e: Happening) { guard let i = parts[e.source]?.list.firstIndex(where: { $0.id == e.id }) else { return }; parts[e.source]!.list[i] = e; Vault.set("events.json", parts) }
    /// For examples and tests.
    func fill(_ l: [Happening]) { parts = Dictionary(grouping: l, by: \.source).mapValues { Part(at: Date(), key: "", list: $0, bad: nil) } }
}

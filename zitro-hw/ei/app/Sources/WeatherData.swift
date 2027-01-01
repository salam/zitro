import Foundation

/// What the weather program knows. Nothing in this file draws, speaks or asks the network, so that all of it can be tested.
extension Weather {
    /// A place to show the weather for. `region`: canton, or region and country.
    struct Spot: Codable, Equatable { var name: String, region: String, lat: Double, lon: Double; var key: String { String(format: "%.2f,%.2f", lat, lon) } }
    /// One hour from `t` on. Rain, its chance, snow, gusts and UV are those of the hour that begins at `t`; the rest is the value at `t`.
    struct Hour: Codable { var t: Double, c, mm, pr, sn, cl, vi, ws, wd, wg, uv, hp: Double?; var w: Int? }
    struct Day: Codable { var t: Double, lo, hi, mm, pr, sn, uv, ws, wd, wg, sun: Double?; var up: Double?, down: Double?, w: Int? }
    /// What the model says for now.
    struct Now: Codable { var t: Double, c, feels, hum, dew, mm, cl, vi, ws, wd, wg, uv, hp, zero: Double? }
    /// `pollen`: mean of the day per kind, in grains per m³; a kind without data is missing, which is not the same as 0.
    struct Air: Codable { var at: Date, aqi, pm10, pm25, no2, o3: Double?; var pollen: [String: Double] }
    /// The last measurement of a real station. `hour`: rain of the last hour.
    struct Seen: Codable { var id: String, name: String, km: Double, high: Double, at: Date, fits: Bool; var c, hum, dew, hp, ws, wd, wg, mm, hour: Double? }
    /// The first fields are as old as the program: everything after them is optional, or stored weather could no longer be read.
    struct Data: Codable {
        var town = "Zürich", now = 6, code = 2, hours: [String] = ["12", "15", "18", "21"], temps = [7, 8, 5, 3], days: [[Int]] = [], at = Date.distantPast; var rain: [Int]?
        var lat: Double?, lon: Double?, high: Double?, zone: String?, cur: Now?, hrs: [Hour]?, week: [Day]?, air: Air?, seen: Seen?

        /// The calendar of the place: Tokyo's sunrise is told in Tokyo's time.
        var cal: Calendar { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "de_CH"); if let z = zone.flatMap({ TimeZone(identifier: $0) }) { c.timeZone = z }; return c }
        func clock(_ t: Double) -> String { let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t)); return String(format: "%02d:%02d", c.hour!, c.minute!) }
        func hour(_ t: Double) -> Int { cal.component(.hour, from: Date(timeIntervalSince1970: t)) }
        /// "16 Uhr", "16 Uhr 45", for speaking.
        func say(_ t: Double) -> String { let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: t)); return "\(c.hour!) Uhr\(c.minute! == 0 ? "" : " \(c.minute!)")" }
        /// Today and the days after it, also when the forecast was loaded yesterday.
        func ahead(_ now: Date = Date()) -> [Day] { (week ?? []).filter { $0.t + 86400 > now.timeIntervalSince1970 } }
        func dayName(_ i: Int, _ now: Date = Date(), short: Bool = false) -> String {
            if i == 0 { return "Heute" }; if i == 1 { return "Morgen" }; let l = ahead(now); guard i < l.count else { return "" }
            let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.timeZone = cal.timeZone; f.dateFormat = short ? "EE" : "EEEE"; return f.string(from: Date(timeIntervalSince1970: l[i].t + 43200)).replacingOccurrences(of: ".", with: "")
        }
        /// The hours that are not over yet.
        func next(_ n: Int, _ now: Date = Date()) -> [Hour] { Array((hrs ?? []).filter { $0.t + 3600 > now.timeIntervalSince1970 }.prefix(n)) }
        /// The hours of a day from `a` to before `b`; above 24 they reach into the next day.
        func part(_ i: Int, _ a: Int, _ b: Int, _ now: Date = Date()) -> [Hour] { let l = ahead(now); guard i < l.count else { return [] }; let t = l[i].t; return (hrs ?? []).filter { $0.t >= t + Double(a) * 3600 - 1 && $0.t < t + Double(b) * 3600 - 1 } }

        /// Wind, humidity and pressure of now. A fresh measurement close by counts before the model; the page, the voice and the AI all take it from here.
        func live(_ now: Date = Date()) -> Live {
            var l = Live(ws: cur?.ws, wd: cur?.wd, wg: cur?.wg, hum: cur?.hum, dew: cur?.dew, hp: cur?.hp); guard let s = near(now), s.fits else { return l }
            if let w = s.ws, let d = s.wd { l.ws = w; l.wd = d; l.wg = s.wg ?? l.wg; l.windBy = s }; if let h = s.hum { l.hum = h; l.dew = s.dew ?? l.dew; l.humBy = s }; if let p = s.hp { l.hp = p; l.hpBy = s }; return l
        }
        /// The station, as long as its measurement is not older than an hour.
        func near(_ now: Date = Date()) -> Seen? { seen.flatMap { now.timeIntervalSince($0.at) < 3600 ? $0 : nil } }
        func wet(_ now: Date = Date()) -> Bool { if let s = near(now), s.fits, let m = s.mm { return m > 0 }; return (cur?.mm ?? 0) > 0 }
        /// How the pressure changes within three hours, in hPa. From the model: the station only gives a single value.
        func trend(_ now: Date = Date()) -> Double? { guard let l = hrs, let i = l.lastIndex(where: { $0.t <= now.timeIntervalSince1970 }), i >= 3, let a = l[i].hp, let b = l[i - 3].hp else { return nil }; return a - b }
    }
    struct Live { var ws, wd, wg, hum, dew, hp: Double?; var windBy: Seen?, humBy: Seen?, hpBy: Seen? }
}

/// Reading the sources, and words for the numbers.
enum Sky {
    static func num(_ x: Any?) -> Double? { (x as? NSNumber)?.doubleValue }
    static func whole(_ v: Double?) -> Int { Int((v ?? 0).rounded()) }
    static func deg(_ v: Double?) -> String { v.map { "\(whole($0))°".replacingOccurrences(of: "-", with: "−") } ?? "?" }
    /// One digit after the comma, none when it is 0.
    static func one(_ v: Double) -> String { let s = String(format: "%.1f", v); return (s.hasSuffix(".0") ? String(s.dropLast(2)) : s).replacingOccurrences(of: ".", with: ",").replacingOccurrences(of: "-", with: "−") }

    // ---- Open-Meteo
    static func forecastURL(_ la: Double, _ lo: Double) -> String {
        "https://api.open-meteo.com/v1/forecast?latitude=\(la)&longitude=\(lo)&timeformat=unixtime&timezone=auto&forecast_days=7"
            + "&current=temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,precipitation,weather_code,cloud_cover,pressure_msl,visibility,wind_speed_10m,wind_direction_10m,wind_gusts_10m,uv_index,freezing_level_height"
            + "&hourly=temperature_2m,precipitation,precipitation_probability,snowfall,weather_code,cloud_cover,visibility,wind_speed_10m,wind_direction_10m,wind_gusts_10m,uv_index,pressure_msl"
            + "&daily=weather_code,temperature_2m_min,temperature_2m_max,precipitation_sum,precipitation_probability_max,snowfall_sum,uv_index_max,sunrise,sunset,sunshine_duration,wind_speed_10m_max,wind_gusts_10m_max,wind_direction_10m_dominant"
    }
    static func airURL(_ la: Double, _ lo: Double) -> String { "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(la)&longitude=\(lo)&timeformat=unixtime&timezone=auto&forecast_days=1&current=european_aqi,pm10,pm2_5,nitrogen_dioxide,ozone&hourly=" + kinds.map { $0.id + "_pollen" }.joined(separator: ",") }
    static func forecast(_ j: [String: Any], at: Date = Date()) -> Weather.Data? {
        guard let c = j["current"] as? [String: Any], let t = num(c["time"]), let temp = num(c["temperature_2m"]), let h = j["hourly"] as? [String: Any], let ht = h["time"] as? [Any], let y = j["daily"] as? [String: Any], let yt = y["time"] as? [Any] else { return nil }
        func g(_ o: [String: Any], _ k: String, _ i: Int) -> Double? { guard let l = o[k] as? [Any], i < l.count else { return nil }; return num(l[i]) }
        var d = Weather.Data(); d.at = at; d.zone = j["timezone"] as? String; d.high = num(j["elevation"]); d.now = whole(temp); d.code = whole(num(c["weather_code"]))
        d.cur = .init(t: t, c: temp, feels: num(c["apparent_temperature"]), hum: num(c["relative_humidity_2m"]), dew: num(c["dew_point_2m"]), mm: num(c["precipitation"]), cl: num(c["cloud_cover"]), vi: num(c["visibility"]), ws: num(c["wind_speed_10m"]), wd: num(c["wind_direction_10m"]), wg: num(c["wind_gusts_10m"]), uv: num(c["uv_index"]), hp: num(c["pressure_msl"]), zero: num(c["freezing_level_height"]))
        // rain, chance, snow, gusts and UV are given for the hour that ends at the time: they move to the hour that begins there
        d.hrs = ht.indices.map { i in .init(t: num(ht[i]) ?? 0, c: g(h, "temperature_2m", i), mm: g(h, "precipitation", i + 1), pr: g(h, "precipitation_probability", i + 1), sn: g(h, "snowfall", i + 1), cl: g(h, "cloud_cover", i), vi: g(h, "visibility", i), ws: g(h, "wind_speed_10m", i), wd: g(h, "wind_direction_10m", i), wg: g(h, "wind_gusts_10m", i + 1), uv: g(h, "uv_index", i + 1), hp: g(h, "pressure_msl", i), w: g(h, "weather_code", i).map { Int($0) }) }
        d.week = yt.indices.map { i in .init(t: num(yt[i]) ?? 0, lo: g(y, "temperature_2m_min", i), hi: g(y, "temperature_2m_max", i), mm: g(y, "precipitation_sum", i), pr: g(y, "precipitation_probability_max", i), sn: g(y, "snowfall_sum", i), uv: g(y, "uv_index_max", i), ws: g(y, "wind_speed_10m_max", i), wd: g(y, "wind_direction_10m_dominant", i), wg: g(y, "wind_gusts_10m_max", i), sun: g(y, "sunshine_duration", i), up: g(y, "sunrise", i), down: g(y, "sunset", i), w: g(y, "weather_code", i).map { Int($0) }) }
        d.days = d.week!.map { [whole($0.lo), whole($0.hi), $0.w ?? 0] }
        let n = d.next(16, at); d.hours = []; d.temps = []; d.rain = []
        for k in 1...4 where k * 3 < n.count { let x = n[k * 3]; d.hours.append(String(format: "%02d", d.hour(x.t))); d.temps.append(whole(x.c)); d.rain!.append(whole(n[(k * 3 - 3)..<(k * 3)].compactMap(\.pr).max())) }
        return d
    }
    static func air(_ j: [String: Any], at: Date = Date()) -> Weather.Air? {
        guard let c = j["current"] as? [String: Any] else { return nil }; var p: [String: Double] = [:]
        for k in kinds { let l = ((j["hourly"] as? [String: Any])?[k.id + "_pollen"] as? [Any] ?? []).compactMap(num); if !l.isEmpty { p[k.id] = l.reduce(0, +) / Double(l.count) } }
        let a = Weather.Air(at: at, aqi: num(c["european_aqi"]), pm10: num(c["pm10"]), pm25: num(c["pm2_5"]), no2: num(c["nitrogen_dioxide"]), o3: num(c["ozone"]), pollen: p); return a.aqi == nil && p.isEmpty ? nil : a
    }
    /// The same name can mean several places. One that is much bigger than the others, or the only one in Switzerland, is taken without asking.
    /// `strict`: a single word was said that may be no place at all, so the name has to be the same.
    static func hits(_ j: [String: Any], _ said: String, strict: Bool = true) -> [Weather.Spot] {
        struct H { var s: Weather.Spot, pop: Double, ch: Bool }; let q = plain(said)
        let all = ((j["results"] as? [[String: Any]]) ?? []).compactMap { r -> H? in
            guard let n = r["name"] as? String, let a = num(r["latitude"]), let o = num(r["longitude"]), !((r["feature_code"] as? String ?? "").hasPrefix("AIR")) else { return nil }
            let ch = r["country_code"] as? String == "CH", part = (r["admin1"] as? String ?? "").replacingOccurrences(of: "Kanton ", with: ""), land = r["country"] as? String ?? ""
            return H(s: .init(name: n, region: ch ? part : [part, land].filter { !$0.isEmpty }.joined(separator: ", "), lat: (a * 100).rounded() / 100, lon: (o * 100).rounded() / 100), pop: num(r["population"]) ?? 0, ch: ch)
        }
        var l = all.filter { plain($0.s.name) == q || plain($0.s.name) + " " + plain($0.s.region) == q || ($0.ch && plain($0.s.name, canton: false) == q) }
        for h in all where h.pop > 100_000 && plain(h.s.name).hasPrefix(q + " ") { l.append(h) }                         // Freiburg im Breisgau, Frankfurt am Main
        if l.isEmpty, !strict, let f = all.first, f.ch || f.pop > 100_000 { l = [f] }                                     // Genève is found as Genf
        if l.contains(where: \.ch) { l = l.filter { $0.ch || $0.pop > 100_000 } }
        var out: [H] = []; for h in l where !out.contains(where: { abs($0.s.lat - h.s.lat) + abs($0.s.lon - h.s.lon) < 0.05 }) { out.append(h) }
        func weight(_ h: H) -> Double { h.ch ? h.pop * 40 : h.pop }; out.sort { weight($0) > weight($1) }; guard let f = out.first else { return [] }
        // a hamlet has no inhabitants in the register: it only counts if nothing bigger has the name. Abroad only the big one is meant: London is not in Ontario.
        if f.pop >= 1000 { let others = out.dropFirst().filter { $0.pop > 0 && weight($0) * ($0.ch ? 40 : 10) >= weight(f) }; if others.isEmpty { return [f.s] }; return Array(([f] + others).prefix(8)).map(\.s) }
        return out.prefix(8).map(\.s)
    }
    /// Lower case without accents; `canton`: whether the canton behind a Swiss name is left away ("Buchs AG").
    static func plain(_ t: String, canton: Bool = true) -> String {
        var s = t.replacingOccurrences(of: "Sankt ", with: "St. "); if canton { s = s.replacingOccurrences(of: " [A-Z]{2}$", with: "", options: .regularExpression) }
        return s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "de_CH")).trimmingCharacters(in: CharacterSet(charactersIn: " .,?!"))
    }

    // ---- stations of MeteoSwiss
    struct Station { let id: String, name: String, lat: Double, lon: Double, high: Double }
    static func km(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { let r = Double.pi / 180, x = (d - b) * r * cos((a + c) / 2 * r), y = (c - a) * r; return 6371 * (x * x + y * y).squareRoot() }
    /// The best ones first: 500 m of height count like 10 km, or the valley would get the values of the summit.
    static func near(_ la: Double, _ lo: Double, _ high: Double?) -> [(s: Station, km: Double)] {
        stations.map { ($0, km(la, lo, $0.lat, $0.lon)) }.filter { $0.1 <= 30 }.sorted { a, b in let f = { (x: (Station, Double)) in x.1 + abs(x.0.high - (high ?? x.0.high)) / 50 }; return f(a) < f(b) }
    }
    static func stationURL(_ s: Station) -> String { let i = s.id.lowercased(); return "https://data.geo.admin.ch/ch.meteoschweiz.ogd-smn/\(i)/ogd-smn_\(i)_t_now.csv" }
    /// The newest row of today's ten-minute values (times in UTC) that has a temperature; nil if it is older than an hour.
    static func measured(_ csv: String, _ s: Station, km: Double, high: Double?, now: Date = Date()) -> Weather.Seen? {
        let rows = csv.split(whereSeparator: \.isNewline).map { $0.split(separator: ";", omittingEmptySubsequences: false).map(String.init) }; guard let head = rows.first else { return nil }
        func v(_ r: [String], _ k: String) -> Double? { guard let i = head.firstIndex(of: k), i < r.count else { return nil }; return Double(r[i].trimmingCharacters(in: .whitespaces)) }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "dd.MM.yyyy HH:mm"
        guard let i = rows.indices.dropFirst().last(where: { v(rows[$0], "tre200s0") != nil }), let t = head.firstIndex(of: "reference_timestamp"), let at = f.date(from: rows[i][t]), now.timeIntervalSince(at) < 3600 else { return nil }
        let r = rows[i], six = i >= 6 ? rows[(i - 5)...i].compactMap { v($0, "rre150z0") } : []
        return .init(id: s.id, name: s.name, km: km, high: s.high, at: at, fits: km <= 12 && abs(s.high - (high ?? s.high)) <= 250, c: v(r, "tre200s0"), hum: v(r, "ure200s0"), dew: v(r, "tde200s0"), hp: v(r, "pp0qffs0"), ws: v(r, "fu3010z0"), wd: v(r, "dkl010z0"), wg: v(r, "fu3010z1"), mm: v(r, "rre150z0"), hour: six.count == 6 ? six.reduce(0, +) : nil)
    }

    // ---- words
    private static let winds = [("N", "Norden"), ("NO", "Nordosten"), ("O", "Osten"), ("SO", "Südosten"), ("S", "Süden"), ("SW", "Südwesten"), ("W", "Westen"), ("NW", "Nordwesten")]
    static func from(_ a: Double, short: Bool = false) -> String { let x = winds[Int((a / 45).rounded()) % 8]; return short ? x.0 : x.1 }
    static func beaufort(_ kmh: Double) -> Int { [1, 6, 12, 20, 29, 39, 50, 62, 75, 89, 103, 118].filter { kmh >= $0 }.count }
    static func force(_ kmh: Double) -> String { switch beaufort(kmh) { case 0: "windstill"; case 1...3: "schwach"; case 4: "mässig"; case 5: "frisch"; case 6, 7: "stark"; case 8: "stürmisch"; default: "Sturm" } }
    static func uv(_ v: Double) -> String { switch whole(v) { case ...2: "niedrig"; case 3...5: "mittel"; case 6, 7: "hoch"; case 8...10: "sehr hoch"; default: "extrem" } }
    static func shade(_ v: Double) -> String { switch whole(v) { case ...2: "Kein Schutz nötig"; case 3...7: "Hut, Sonnencreme, Schatten"; default: "Mittags nicht in die Sonne" } }
    static func sight(_ m: Double) -> String { m < 1000 ? "Nebel" : m < 4000 ? "schlecht" : m < 10000 ? "mittel" : m < 20000 ? "gut" : "sehr gut" }
    static func clouds(_ v: Double) -> String { v < 13 ? "wolkenlos" : v < 38 ? "leicht bewölkt" : v < 63 ? "halb bewölkt" : v < 88 ? "stark bewölkt" : "bedeckt" }
    /// The bands of the European air quality index.
    static let bands = ["gut", "ordentlich", "mässig", "schlecht", "sehr schlecht", "extrem schlecht"]
    static func band(_ aqi: Double) -> Int { min(5, max(0, Int((aqi / 20).rounded(.up)) - 1)) }
    /// Kinds of pollen with the classes of MeteoSwiss for the mean of a day: from which value on it is mässig, stark, sehr stark. It has none for olives.
    static let kinds: [(id: String, name: String, steps: [Double])] = [("alder", "Erle", [11, 70, 250]), ("birch", "Birke", [11, 70, 300]), ("grass", "Gräser", [20, 50, 150]), ("mugwort", "Beifuss", [6, 15, 50]), ("ragweed", "Ambrosia", [6, 11, 40])]
    static let loads = ["schwach", "mässig", "stark", "sehr stark"]
    static func load(_ k: String, _ v: Double) -> Int? { v < 0.5 ? nil : kinds.first { $0.id == k }!.steps.filter { v >= $0 }.count }
    /// Kinds in the air today, the strongest first; nil: no data.
    static func flying(_ a: Weather.Air) -> [(name: String, load: Int)]? { a.pollen.isEmpty ? nil : kinds.compactMap { k in a.pollen[k.id].flatMap { load(k.id, $0) }.map { (k.name, $0) } }.sorted { $0.1 > $1.1 } }

    /// Angle between moon and sun as seen from the earth (0 new, 180 full), after Meeus with the largest terms; good to about half a degree.
    static func moon(_ t: Date) -> Double {
        let T = (t.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545) / 36525, r = Double.pi / 180
        let D = 297.8502 + 445267.1115 * T, M = 357.5291 + 35999.0503 * T, m = 134.9634 + 477198.8676 * T, F = 93.2721 + 483202.0175 * T
        let a = D + 6.289 * sin(m * r) + 1.274 * sin((2 * D - m) * r) + 0.658 * sin(2 * D * r) + 0.214 * sin(2 * m * r) - 0.186 * sin(M * r) - 0.114 * sin(2 * F * r) - 1.915 * sin(M * r) - 0.020 * sin(2 * M * r)
        let x = a.truncatingRemainder(dividingBy: 360); return x < 0 ? x + 360 : x
    }
    static func moonWord(_ a: Double) -> String { switch a { case ..<7, 353...: "Neumond"; case 173...187: "Vollmond"; case ..<180: "zunehmend"; default: "abnehmend" } }

    /// Automatic stations of MeteoSwiss that measure temperature, humidity and wind (ogd-smn_meta_stations.csv, January 2027): id, name, latitude, longitude, height.
    /// Kept here because the list changes a few times a year and is 150 KB, as much as ten forecasts.
    static let stations: [Station] = """
    ABO;Adelboden;46.492;7.561;1321|AIG;Aigle;46.327;6.924;381|ALT;Altdorf;46.887;8.622;438|AND;Andeer;46.610;9.432;987|ANT;Andermatt;46.631;8.581;1435|ARH;Altenrhein;47.484;9.567;398|ARO;Arosa;46.793;9.679;1878|ATT;Les Attelas;46.099;7.269;2734|BAS;Basel / Binningen;47.541;7.584;316|BEH;Passo del Bernina;46.409;10.020;2260|BER;Bern / Zollikofen;46.991;7.464;553|BEZ;Beznau;47.557;8.233;326|BIA;Biasca;46.336;8.978;278|BIE;Bière;46.525;6.342;684|BIN;Binn;46.368;8.192;1479|BIV;Bivio;46.462;9.669;1856|BIZ;Bischofszell / Sitterdorf;47.509;9.267;507|BLA;Blatten, Lötschental;46.422;7.826;1548|BOL;Boltigen;46.624;7.384;820|BOU;Bouveret;46.393;6.857;374|BRL;La Brévine;46.984;6.610;1050|BUF;Buffalora;46.648;10.267;1971|BUS;Buchs / Aarau;47.384;8.080;387|CDF;La Chaux-de-Fonds;47.083;6.792;1017|CDM;Col des Mosses;46.392;7.098;1412|CEV;Cevio;46.320;8.603;417|CGI;Nyon / Changins;46.401;6.228;458|CHA;Chasseral;47.132;7.054;1594|CHB;Les Charbonnières;46.670;6.312;1045|CHD;Château-d'Oex;46.480;7.140;1028|CHM;Chaumont;47.049;6.979;1136|CHU;Chur;46.871;9.531;556|CHZ;Cham;47.188;8.465;443|CIM;Cimetta;46.200;8.792;1661|CMA;Crap Masegn;46.842;9.180;2468|COM;Acquarossa / Comprovasco;46.460;8.935;575|COV;Piz Corvatsch;46.418;9.821;3294|COY;Courtelary;47.181;7.091;695|CRM;Cressier;47.048;7.059;430|DAV;Davos;46.813;9.844;1594|DEM;Delémont;47.352;7.350;439|DIA;Les Diablerets;46.327;7.204;2964|DIS;Disentis;46.707;8.853;1197|DOL;La Dôle;46.425;6.099;1670|EBK;Ebnat-Kappel;47.273;9.108;623|EGH;Eggishorn;46.427;8.093;2892|EGO;Egolzwil;47.179;8.005;522|EIN;Einsiedeln;47.133;8.757;911|ELM;Elm;46.924;9.175;958|ENG;Engelberg;46.822;8.411;1036|EVI;Evionnaz;46.183;7.027;482|EVO;Evolène / Villa;46.112;7.509;1825|FAH;Fahy;47.424;6.941;596|FLU;Flühli, LU;46.889;8.020;940|FRE;Bullet / La Frétaz;46.841;6.576;1205|FRU;Frutigen;46.599;7.658;756|GEN;Monte Generoso;45.928;9.018;1600|GES;Gersau;46.996;8.523;521|GIH;Giswil;46.849;8.190;471|GLA;Glarus;47.035;9.067;517|GOE;Gösgen;47.363;7.974;380|GOR;Gornergrat;45.984;7.786;3129|GOS;Göschenen;46.693;8.595;950|GRA;Fribourg / Grangeneuve;46.771;7.114;651|GRE;Grenchen;47.179;7.415;428|GRH;Grimsel Hospiz;46.572;8.333;1980|GRO;Grono;46.255;9.164;324|GSB;Col du Grand St-Bernard;45.869;7.171;2472|GUE;Gütsch, Andermatt;46.652;8.616;2286|GUT;Güttingen;47.602;9.279;440|GVE;Genève / Cointrin;46.248;6.128;411|HAI;Salen-Reutenen;47.651;9.024;719|HLL;Hallau;47.697;8.470;419|HOE;Hörnli;47.371;8.942;1133|INT;Interlaken;46.672;7.870;578|JUN;Jungfraujoch;46.548;7.985;3571|KLO;Zürich / Kloten;47.480;8.536;426|KOP;Koppigen;47.119;7.606;485|LAE;Lägern;47.482;8.397;845|LAG;Langnau i.E.;46.940;7.806;744|LAT;Bergün / Latsch;46.627;9.754;1408|LEI;Leibstadt;47.597;8.188;341|LUG;Lugano;46.004;8.960;273|LUZ;Luzern;47.036;8.301;454|MAG;Magadino / Cadenazzo;46.160;8.934;203|MAH;Mathod;46.737;6.568;435|MAR;Les Marécottes;46.119;7.017;990|MAS;Marsens;46.656;7.070;715|MER;Meiringen;46.732;8.169;589|MLS;Le Moléson;46.546;7.018;1974|MOA;Mosen;47.244;8.233;453|MOB;Montagnier, Bagnes;46.071;7.225;839|MOE;Möhlin;47.572;7.878;343|MTE;Mottec;46.148;7.624;1580|MTR;Matro;46.410;8.925;2171|MUB;Mühleberg;46.973;7.278;480|MVE;Montana;46.299;7.461;1423|NAP;Napf;47.005;7.940;1404|NAS;Naluns / Schlivera;46.817;10.261;2380|NEU;Neuchâtel;47.000;6.953;485|OBR;Oberriet / Kriessern;47.377;9.613;409|ORO;Oron;46.572;6.858;828|OTL;Locarno / Monti;46.172;8.787;367|PAY;Payerne;46.812;6.942;490|PFA;Pfäffikon, ZH;47.377;8.755;537|PIL;Pilatus;46.979;8.252;2105|PIO;Piotta;46.515;8.688;990|PLF;Plaffeien;46.748;7.266;1042|PMA;Piz Martegnas;46.577;9.530;2668|PUY;Pully;46.512;6.668;456|RAG;Bad Ragaz;47.017;9.503;497|REH;Zürich / Affoltern;47.428;8.518;444|ROB;Poschiavo / Robbia;46.347;10.063;1078|ROE;Robièi;46.443;8.513;1898|RUE;Rünenberg;47.435;7.879;611|SAE;Säntis;47.249;9.343;2501|SAG;Sattel, SZ;47.081;8.637;790|SAM;Samedan;46.526;9.879;1709|SBE;S. Bernardino;46.464;9.185;1639|SBO;Stabio;45.843;8.932;351|SCU;Scuol;46.793;10.283;1304|SHA;Schaffhausen;47.690;8.620;438|SIA;Segl-Maria;46.432;9.762;1804|SIM;Simplon-Dorf;46.197;8.056;1465|SIO;Sion;46.219;7.330;482|SMA;Zürich / Fluntern;47.381;8.567;604|SMM;Sta. Maria, Val Müstair;46.602;10.426;1386|SPF;Schüpfheim;46.947;8.012;744|SRS;Schiers;46.976;9.668;626|STG;St. Gallen;47.425;9.399;776|TAE;Aadorf / Tänikon;47.480;8.905;539|THU;Thun;46.750;7.585;570|TIT;Titlis;46.771;8.426;3045|ULR;Ulrichen;46.505;8.308;1346|VAB;Valbella;46.755;9.554;1568|VAD;Vaduz;47.127;9.518;457|VEV;Vevey / Corseaux;46.471;6.815;405|VIO;Vicosoprano;46.353;9.628;1089|VIS;Visp;46.303;7.843;639|VIT;Villars-Tiercelin;46.622;6.710;859|VLS;Vals;46.628;9.189;1242|WAE;Wädenswil;47.221;8.678;485|WFJ;Weissfluhjoch;46.833;9.806;2691|WYN;Wynau;47.255;7.787;422|ZER;Zermatt;46.029;7.752;1638
    """.split(separator: "|").map { let p = $0.split(separator: ";").map(String.init); return Station(id: p[0], name: p[1], lat: Double(p[2])!, lon: Double(p[3])!, high: Double(p[4].trimmingCharacters(in: .whitespacesAndNewlines))!) }
    /// For choosing a place without speaking: the capitals of the cantons and other well-known towns.
    static let towns: [Weather.Spot] = """
    Aarau;Aargau;47.39;8.04|Altdorf;Uri;46.88;8.64|Appenzell;Appenzell Innerrhoden;47.33;9.41|Baden;Aargau;47.47;8.31|Basel;Basel-Stadt;47.56;7.57|Bellinzona;Tessin;46.19;9.02|Bern;Bern;46.95;7.45|Biel;Bern;47.14;7.25|Chur;Graubünden;46.85;9.53|Davos;Graubünden;46.80;9.84|Delsberg;Jura;47.36;7.34|Frauenfeld;Thurgau;47.56;8.90|Freiburg;Freiburg;46.80;7.15|Genf;Genf;46.20;6.15|Glarus;Glarus;47.04;9.07|Herisau;Appenzell Ausserrhoden;47.39;9.28|Interlaken;Bern;46.68;7.87|La Chaux-de-Fonds;Neuenburg;47.10;6.83|Lausanne;Waadt;46.52;6.63|Liestal;Basel-Landschaft;47.48;7.73|Locarno;Tessin;46.17;8.80|Lugano;Tessin;46.01;8.96|Luzern;Luzern;47.05;8.31|Montreux;Waadt;46.43;6.91|Neuenburg;Neuenburg;46.99;6.93|Olten;Solothurn;47.35;7.90|Rapperswil;St. Gallen;47.23;8.82|Sarnen;Obwalden;46.90;8.25|Schaffhausen;Schaffhausen;47.70;8.63|Schwyz;Schwyz;47.02;8.65|Sitten;Wallis;46.23;7.36|Solothurn;Solothurn;47.21;7.54|St. Gallen;St. Gallen;47.42;9.37|St. Moritz;Graubünden;46.50;9.84|Stans;Nidwalden;46.96;8.37|Thun;Bern;46.75;7.62|Uster;Zürich;47.35;8.72|Winterthur;Zürich;47.51;8.72|Zermatt;Wallis;46.02;7.75|Zug;Zug;47.17;8.52|Zürich;Zürich;47.37;8.55
    """.split(separator: "|").map { let p = $0.split(separator: ";").map(String.init); return .init(name: p[0], region: p[1], lat: Double(p[2])!, lon: Double(p[3].trimmingCharacters(in: .whitespacesAndNewlines))!) }
    /// Names that also mean a bigger town abroad: here one has to be asked for.
    static let twins: Set<String> = ["baden", "freiburg"]
}

import UIKit
import CoreLocation
import MapKit

/// A taxi company or a taxi rank, as somebody entered it in OpenStreetMap. Without a number it can only be walked to.
struct Cab: Codable, Equatable {
    var name: String; var phone: String?; var shown: String?; var hours: String?; var lat: Double, lon: Double
    /// Only for people with a disability: never offered as the next best taxi.
    var care: Bool?
    var place: CLLocation { CLLocation(latitude: lat, longitude: lon) }
}

/// Reads the register. Everybody can write there, so names are only text and numbers have to prove that they are numbers.
enum Cabs {
    static let reach = 20, walk = 4                 // km: who can be called, what one can walk to
    /// The first one knows the whole world, the second only Switzerland.
    static let servers = ["https://overpass-api.de/api/interpreter?data=", "https://overpass.osm.ch/api/interpreter?data="]
    /// The place is rounded to about a kilometre: the server need not know more.
    static func round(_ x: Double) -> Double { (x * 100).rounded() / 100 }
    static func query(_ lat: Double, _ lon: Double) -> String {
        let at = String(format: "%.2f,%.2f", locale: Locale(identifier: "en_US_POSIX"), lat, lon), kind = "nwr[~\"^(amenity|office)$\"~\"^taxi$\"]"
        return "[out:json][timeout:15];(\(kind)[~\"^(contact:)?(phone|mobile)$\"~\".\"](around:\(reach * 1000),\(at));\(kind)(around:\(walk * 1000),\(at)););out center 250;"
    }
    /// What may be dialled: ordinary numbers of Switzerland and its neighbours, listed one by one. Everything else is refused, known or not: anybody can write a number that costs
    /// a fortune into the register. Switzerland: landline, 051/058, mobile, 0800 and the local-rate 0840/0842/0844/0848 that taxi companies like; no 0900, 0901, 0906, no short numbers.
    private static let plain = [/\+41(?:2[12467]|3[1-4]|4[134]|5[12568]|6[12]|7[15-9]|81|91)[0-9]{7}/, /\+41(?:800|84[0248])[0-9]{6}/, /\+423(?:[237][0-9]{6}|6[0-9]{8}|800[0-9]{4})/,
        /\+49(?:1[567][0-9]|[2-6][0-9]{2}|7(?:0[2-9]|[1-9][0-9])|8(?:0[02-9]|[1-9][0-9])|9(?:0[6-9]|[1-9][0-9]))[0-9]{3,8}/, /\+43(?:1|[2-4][0-9]|5[2-6]|6[0-9]|7[2-7]|800)[0-9]{4,10}/, /\+33(?:[1-79][0-9]{8}|80[0-5][0-9]{6})/, /\+39(?:0[0-9]{6,10}|3[0-9]{8,9}|800[0-9]{6})/]
    private static func may(_ t: String) -> Bool { t.utf8.count <= 16 && t.utf8.allSatisfy { $0 == 43 || $0 >= 48 && $0 <= 57 } && plain.contains { t.wholeMatch(of: $0) != nil } }
    /// The first number of the entry that may be dialled, and how to write it; without one, the first as it stands there, only to be read.
    static func number(_ raw: String) -> (dial: String?, shown: String)? {
        var other: String?
        for p in raw.split(whereSeparator: { ";,".contains($0) }).prefix(6) {
            let part = p.replacingOccurrences(of: "(0)", with: ""), t = String(part.filter { !" \u{a0}\u{202f}\t-–/.()".contains($0) }), bare = part.split(whereSeparator: { !$0.isASCII || !($0.isNumber || $0 == "+") }).joined(separator: " ")
            guard may(t) else { if other == nil, !bare.isEmpty { other = String(bare.prefix(20)) }; continue }; guard t.hasPrefix("+41") else { return (t, bare) }
            let d = Array(t.dropFirst(3)).map(String.init); func g(_ a: Int, _ b: Int) -> String { d[a..<b].joined() }; return (t, d[0] == "8" && d[1] != "1" ? "0\(g(0, 3)) \(g(3, 6)) \(g(6, 9))" : "0\(g(0, 2)) \(g(2, 5)) \(g(5, 7)) \(g(7, 9))")
        }
        return other.map { (nil, $0) }
    }
    /// What the phone app gets. The same check again: an entry may come from the memory of an older version.
    static func link(_ dial: String?) -> URL? { dial.flatMap { may($0) ? URL(string: "tel:\($0)") : nil } }
    static func tidy(_ t: String?, _ most: Int = 60) -> String { String((t ?? "").unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) && !CharacterSet.newlines.contains($0) }.map(Character.init).prefix(most)).trimmingCharacters(in: .whitespaces) }
    /// Only the common case is put into words; the rest is shown as it was entered, with German days.
    static func hours(_ t: String?) -> String? {
        let s = tidy(t, 40); if s.isEmpty { return nil }; if s == "24/7" { return "Tag und Nacht" }
        return [("Tu", "Di"), ("We", "Mi"), ("Th", "Do"), ("Su", "So"), ("PH", "Feiertage"), ("off", "zu")].reduce(s) { $0.replacingOccurrences(of: "\\b\($1.0)\\b", with: $1.1, options: .regularExpression) }
    }
    static func parse(_ j: [String: Any]) throws -> [Cab] {
        // a server that gave up half way answers with 200 and a remark: that is not «no taxis»
        guard let l = j["elements"] as? [[String: Any]], j["remark"] == nil else { throw EggError.server(504) }
        return l.prefix(250).compactMap { e in
            let c = e["center"] as? [String: Any] ?? e, t = (e["tags"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
            guard let a = c["lat"] as? Double, let o = c["lon"] as? Double, abs(a) <= 90, abs(o) <= 180, t["amenity"] == "taxi" || t["office"] == "taxi" else { return nil }
            let l = ["phone", "contact:phone", "mobile", "contact:mobile"].compactMap { t[$0] }.compactMap { number($0) }, n = l.first { $0.dial != nil } ?? l.first
            let name = [t["name"], t["operator"]].map { tidy($0) }.first { !$0.isEmpty } ?? (n == nil ? "Taxistand" : "Taxi")
            // TIXI drives people who cannot use public transport without help (tixi.ch)
            return Cab(name: name, phone: n?.dial, shown: n?.shown, hours: hours(t["opening_hours"]), lat: a, lon: o, care: name.lowercased().hasPrefix("tixi") ? true : nil)
        }
    }
    /// From near to far, every number once: one company often has its number at twenty ranks.
    static func sort(_ l: [Cab], from p: CLLocation) -> (call: [Cab], odd: [Cab], stands: [Cab]) {
        var seen = Set<String>(); let s = l.map { ($0, $0.place.distance(from: p)) }.sorted { $0.1 < $1.1 }.map(\.0)
        let call = s.filter { c in link(c.phone) != nil && seen.insert(c.phone!).inserted }; return (Array((call.filter { $0.care != true } + call.filter { $0.care == true }).prefix(12)), Array(s.filter { $0.shown != nil && link($0.phone) == nil }.prefix(4)), Array(s.filter { $0.shown == nil && link($0.phone) == nil }.prefix(12)))
    }
}

/// Taxis around: the nearest one with a number, all others, and the map. The wearer calls, nobody else does; there is no order over the network.
final class Taxi: App {
    enum Page { case call, list, map }
    struct Kept: Codable { var lat: Double, lon: Double, at: Date, list: [Cab] }
    /// Tests answer and listen here; without them nothing leaves the app while testing.
    static var wire: ((String) async throws -> [String: Any])?, dialer: ((URL) -> Void)?
    /// `odd`: with a number that is shown but never dialled.
    private(set) var call: [Cab] = [], odd: [Cab] = [], stands: [Cab] = []
    var page = Page.call, sheet = 0, pick: Cab?, spot: Weather.Spot?, street = "", town = "", me: CLLocation?, rough = 0.0, seen = Date(), at: Date?, busy = false, trouble = "", demo = false
    private var turn = 0, started = false; private(set) lazy var zoom = Zoom(egg)
    private var all: [Cab] { call + odd + stands }
    private func can(_ c: Cab) -> Bool { demo ? c.phone != nil : Cabs.link(c.phone) != nil }
    private var shown: Cab? { pick ?? call.first { $0.care != true } }
    override var fps: Double { page == .map && zoom.moving ? 30 : busy || zoom.loading ? 6 : 2 }

    // ---- what was said
    private static let word = /\b(taxis?|taxist(and|ände|änden|ands)|taxizentralen?|taxinummern?|taxiruf|taxifahrt)\b/
    /// Sentences that want a taxi, but not those that only mention one: a task, a price, a question for the AI.
    static func takes(_ t: String) -> Bool {
        let l = t.lowercased(), w = Words.list(l); guard w.count <= 9, l.firstMatch(of: word) != nil, let f = w.first else { return false }
        if ["aufgabe", "erinner", "kostet", "preis", "notiz", "termin", "einkauf", "auf die liste", "code"].contains(where: { l.contains($0) }) { return false }
        return !["warum", "wieso", "was", "wer", "seit", "wann", "wie", "welche", "erzähl", "erklär", "übersetze"].contains(f)
    }
    /// «Taxi in Bern» names a place; «in 10 Minuten» and «in der Nähe» do not, and «nach Bern» is only where the ride goes.
    static func town(_ t: String) -> String? {
        guard let m = t.firstMatch(of: /\b(?:in|bei)\s+(\p{Lu}[\p{L}.'\-]*(?:\s+(?:\p{Lu}|an der|am|im|bei)[\p{L}.'\-]*)*)/) else { return nil }; let n = String(m.1).trimmingCharacters(in: CharacterSet(charactersIn: " .,?!"))
        return ["nähe", "umgebung", "gegend", "minuten", "minute", "stunde", "stunden", "eile", "mir", "uns"].contains(n.lowercased().components(separatedBy: " ")[0]) ? nil : n
    }
    override func heard(_ t: String) {
        let l = t.lowercased(), w = Words.list(l)
        if let n = Self.town(t), Self.takes(t) || w.count <= 3 { started = true; look(n); return }
        if l.contains("stand") || l.contains("stände") || l.contains("karte") { started ? () : begin(); page = .map; aim(stands.first); return }
        if w.contains("liste") || w.contains("andere") { page = .list; sheet = 0; return }
        if w.contains("hier"), w.count <= 3 { spot = nil; load(); return }
        if !started || Self.takes(t) { if spot != nil { spot = nil; started = false }; page = .call; pick = nil; begin(); return }
        if w.count <= 3, l.contains("anruf") || l.contains("ruf") || w == ["ja"] { page = .call; egg.note("Drück den Knopf vorne"); return }          // a word that was misheard must not ring anywhere
        egg.command(t)
    }
    private func look(_ n: String) {
        guard !demo else { egg.note("Das ist ein Beispiel"); return }
        let q = Sky.plain(n); if let p = Sky.towns.first(where: { Sky.plain($0.name) == q }) { go(p); return }; guard !Egg.testing else { egg.note("\(n) nicht gefunden"); return }
        turn += 1; let my = turn; clear(); busy = true; run { [self] in
            do { let l = Sky.hits(try await egg.net.json("https://geocoding-api.open-meteo.com/v1/search?count=10&language=de&name=\(n.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 800), n, strict: false); guard my == turn else { return }; busy = false; if let p = l.first { go(p) } else { trouble = "\(Cabs.tidy(n, 30)) kenne ich nicht." } }
            catch { if my == turn { busy = false; trouble = said(error) } } }
    }
    private func go(_ p: Weather.Spot) { spot = p; page = .call; load() }

    // ---- loading
    override func open() { if !started { begin() } }
    private func begin() { guard !started, !demo else { return }; started = true; load() }
    private func clear() { call = []; odd = []; stands = []; pick = nil; at = nil; trouble = ""; sheet = 0; street = ""; town = "" }
    private func said(_ e: Error) -> String { if case EggError.offline = e { return egg.net.mode == .off ? "Kein Netz." : "Keine Verbindung zum Verzeichnis." }; return "Das Verzeichnis antwortet gerade nicht." }
    private func load(fresh: Bool = false) {
        if demo || Egg.testing && Self.wire == nil { return }; turn += 1; let my = turn; clear(); busy = true
        run { [self] in
            guard my == turn else { return }; defer { if my == turn { busy = false; egg.dirty = true } }; let here: CLLocation
            if let s = spot { here = CLLocation(latitude: s.lat, longitude: s.lon); rough = 0 } else {
                // without a place the egg would say Zürich: a taxi from there helps nobody
                let l = await egg.place.here(); if my != turn { return }; if !Egg.testing { guard !egg.place.denied else { trouble = "Das iPhone gibt den Ort nicht frei. Sag zum Beispiel «Taxi in Bern»."; return }; guard egg.place.last != nil else { trouble = "Ich weiss nicht, wo du bist. Sag zum Beispiel «Taxi in Bern»."; return } }
                here = l; rough = max(0, l.horizontalAccuracy); seen = l.timestamp
            }
            me = here; if spot == nil { address(here, my) }; let a = Cabs.round(here.coordinate.latitude), o = Cabs.round(here.coordinate.longitude); var kept: [Kept] = Vault.get("taxis.json", []); let old = kept.first { $0.lat == a && $0.lon == o }
            if !fresh, let k = old, -k.at.timeIntervalSinceNow < 86400 { show(k.list, k.at); return }
            do { let l = try await ask(a, o); guard my == turn else { return }; kept = Array(([Kept(lat: a, lon: o, at: Date(), list: l)] + kept.filter { $0.lat != a || $0.lon != o }).prefix(8)); Vault.set("taxis.json", kept); show(l, Date()) }
            catch { guard my == turn else { return }; if let k = old { show(k.list, k.at) } else { trouble = said(error) } }
        }
    }
    private func ask(_ a: Double, _ o: Double) async throws -> [Cab] {
        let q = Cabs.query(a, o).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""; func get(_ s: String) async throws -> [Cab] { try Cabs.parse(Self.wire != nil ? await Self.wire!(s + q) : await egg.net.json(s + q, asText: 2500)) }
        do { return try await get(Cabs.servers[0]) } catch is CancellationError { throw CancellationError() } catch {
            // the Swiss server knows nothing beyond the border, so its «nothing» proves nothing
            guard egg.net.mode != .off, Plan.covers(.init(latitude: a, longitude: o)) else { throw error }; let l = try await get(Cabs.servers[1]); guard !l.isEmpty else { throw error }; return l }
    }
    func show(_ l: [Cab], _ d: Date) { guard let me else { return }; (call, odd, stands) = Cabs.sort(l, from: me); at = d; if page == .map { aim(pick ?? stands.first) }; egg.dirty = true }
    /// The address to read out. From the towers it may be a few streets off, and a driver must not be sent to a wrong door.
    private func address(_ l: CLLocation, _ my: Int) {
        guard !Egg.testing else { return }; Task { let m = (try? await MKReverseGeocodingRequest(location: CLLocation(latitude: l.coordinate.latitude, longitude: l.coordinate.longitude))?.mapItems)?.first
            guard my == turn else { return }; town = m?.addressRepresentations?.cityName ?? ""; street = Where.street(m?.address?.shortAddress, town); egg.dirty = true }
    }
    private var whole: String { [street, town].filter { !$0.isEmpty }.joined(separator: ", ") }
    private var sure: Bool { rough <= 50 }
    /// Without a new fix the last one counts, and that may be yesterday's: then the address says how old it is, or the driver is sent to where the wearer was. Empty: it is from now.
    static func old(_ d: Date, _ now: Date = Date()) -> String { let m = Int(now.timeIntervalSince(d) / 60); return m < 5 ? "" : m < 60 ? "vor \(m) min" : m < 48 * 60 ? "vor \(m / 60) h" : "vor \(m / 1440) Tagen" }
    private func far(_ c: Cab) -> String { guard let me else { return "" }; return Where.far(c.place.distance(from: me)) }
    /// A rank around the corner beats a company at the other end of the town.
    private func nearer(_ c: Cab) -> Cab? { guard pick == nil, can(c), let me, let f = stands.first else { return nil }; let d = f.place.distance(from: me); return d < 1000 && d < c.place.distance(from: me) / 2 ? f : nil }
    private func off(_ c: Cab) -> String { far(c) + (spot == nil ? " entfernt" : " vom Zentrum") }

    // ---- calling
    /// Only from a finger on the glass or the front button; iOS asks once more before it dials.
    private func dial(_ c: Cab) {
        guard !(egg.guardian.on && egg.guardian.calls) else { egg.note("Anrufe sind gesperrt"); return }; guard !demo else { egg.note("Das ist ein Beispiel"); return }; guard let u = Cabs.link(c.phone) else { egg.note(c.shown == nil ? "Keine Nummer" : "Diese Nummer wähle ich nicht"); return }
        if let d = Self.dialer { d(u); return }; guard !Egg.testing else { return }
        UIApplication.shared.open(u) { [egg] ok in Task { @MainActor in if !ok { egg.note("Hier geht kein Anruf") } } }
    }
    override func press() {
        if busy { return }; if page == .call, let c = shown, c.shown != nil { dial(c); return }; if page == .map { if let c = pick { page = .call; pick = c }; return }; if page == .list { page = .call; pick = nil; return }
        if let f = stands.first { page = .map; aim(f) } else if !all.isEmpty { page = .list; sheet = 0 } else { load(fresh: true) }
    }
    override func next() {
        switch page { case .call: guard !all.isEmpty else { return }; page = .list; sheet = 0; case .list: if (sheet + 1) * 4 < all.count { sheet += 1 } else { page = .map; aim(pick ?? stands.first ?? call.first) }; case .map: page = .call; pick = nil }
    }
    override func back() -> Bool { switch page { case .map: page = .list; sheet = 0; return true; case .list: if sheet > 0 { sheet -= 1 } else { page = .call; pick = nil }; return true; case .call: if pick != nil { pick = nil; page = .list; return true }; return false } }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { next() } else if page != .call { _ = back() } }
    override func more(_ i: Int?) -> More {
        let c = i.flatMap { $0 < all.count ? all[$0] : nil } ?? shown; var a: [Act] = []
        if let c, can(c) { a.append(Act("📞", "Anrufen") { [self] in dial(c) }) }; if let c { a.append(Act("🗺️", "Auf der Karte") { [self] in page = .map; aim(c) }) }
        a.append(Act("🔄", "Neu suchen") { [self] in load(fresh: true) }); if spot != nil { a.append(Act("📍", "Bei mir") { [self] in spot = nil; page = .call; load() }) }
        return More(title: c?.name ?? "Taxi", acts: a, text: gist)
    }
    override var gist: String? {
        if busy { return "Ich suche Taxis." }; if !trouble.isEmpty { return trouble }; let here = spot != nil || whole.isEmpty ? "" : !Self.old(seen).isEmpty ? " Ich weiss nicht, wo du jetzt bist. Zuletzt, \(Self.old(seen)), warst du etwa hier: \(whole)." : sure ? " Du bist hier: \(whole)." : " Du bist ungefähr hier: \(whole). Schau auf ein Strassenschild, bevor du die Adresse sagst."
        if let c = shown, page != .list { return "\(c.name), \(off(c)).\(c.care == true ? " Nur für Menschen mit Behinderung." : "")\(c.hours.map { " \($0)." } ?? "")\(c.shown.map { " Telefon \($0). \(can(c) ? "Einmal drücken ruft an." : "Diese Nummer wähle ich nicht.")" } ?? "")\(nearer(c).map { " Näher ist ein Taxistand, \(off($0))." } ?? "")\(here)" }
        if let f = stands.first, call.isEmpty { return "Kein Taxi mit Telefonnummer gefunden. Der nächste Taxistand: \(f.name), \(off(f)).\(here)" }
        return all.isEmpty ? "Kein Taxi eingetragen." : "\(call.count) zum Anrufen, \(stands.count) Taxistände in der Nähe. " + all.prefix(3).map { "\($0.name), \(far($0))" }.joined(separator: ". ") + "."
    }
    override var knows: String? { all.isEmpty ? nil : "Taxis aus OpenStreetMap:\n" + all.map { "\($0.name), \(off($0)), \($0.shown ?? "Taxistand ohne Nummer")\($0.care == true ? ", nur für Menschen mit Behinderung" : "")" }.joined(separator: "\n") }

    // ---- pictures
    override func draw(_ s: Canvas) {
        if page == .map, me != nil { chart(s); return }
        if busy || at == nil { s.emo(233, 130, "🚕", 86); s.para(busy ? "Taxis suchen …" : trouble.isEmpty ? "Noch nichts gesucht. Knopf drücken." : trouble, 32, C.white, 500, y: 226); s.tabs(next: false); return }
        if all.isEmpty { s.emo(233, 116, "🚕", 78); s.para("Im Umkreis von \(Cabs.reach) km ist kein Taxi eingetragen.", 32, C.white, 500, y: 206); if let p = spot { s.text(233, 336, "um \(p.name)", 24, C.sub, 400, fit: 340) }; credit(s, 376); s.tabs(next: false); return }
        page == .list ? list(s) : card(s); s.tabs()
    }
    private func credit(_ s: Canvas, _ y: CGFloat) { let was = s.quiet; s.quiet = true; s.text(233, y, demo ? "Beispiel" : "© OpenStreetMap" + (at.map { -$0.timeIntervalSinceNow > 86400 * 2 ? ", \(dayText($0))" : "" } ?? ""), 22, demo ? C.acc : C.sub, 400, fit: page == .map ? 196 : 290); s.quiet = was }
    private func card(_ s: Canvas) {
        guard let c = shown else {
            s.emo(233, 82, "🚕", 62); s.para("Kein Taxi mit Telefonnummer gefunden.", 30, C.white, 500, y: 158)
            if let f = stands.first { s.text(233, 262, "Nächster Taxistand", 24, C.sub, 400); s.text(233, 300, f.name, 34, C.acc, 600, fit: 390); s.text(233, 336, off(f), 26, C.white, 400, fit: 370); s.hit(CGRect(x: 40, y: 236, width: 386, height: 110)) { [self] in page = .map; aim(f) } } else if let f = call.first ?? odd.first { s.text(233, 262, f.name, 32, C.acc, 600, fit: 390); s.text(233, 296, can(f) ? "nur bei Behinderung" : "Nummer könnte teuer sein", 26, C.sub, 400); s.hit(CGRect(x: 40, y: 220, width: 386, height: 100)) { [self] in pick = f } }
            credit(s, 392); return
        }
        s.emo(233, 74, "🚕", 58); let long = Canvas.width(c.name, 34) > 360 * 1.3
        if long { s.para(c.name, 28, C.white, 600, y: 134, lh: 33, until: 170) } else { s.text(233, 146, c.name, 36, C.white, 600, fit: 360) }
        s.text(233, long ? 198 : 184, [far(c) + (spot.map { " vom Zentrum \($0.name)" } ?? ""), c.care == true ? "nur bei Behinderung" : c.hours.map { $0.count > 22 ? "feste Zeiten" : $0 } ?? "", nearer(c).map { c.hours == nil ? "näher: Taxistand \(far($0))" : "Stand \(far($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", "), 25, C.sub, 400, fit: 410)
        if c.shown != nil, !can(c) { s.text(233, 240, c.shown!, 38, C.sub, 600, fit: 400); s.text(233, 278, "Wähle ich nicht:", 24, C.white, 500); s.text(233, 308, "Nummer könnte teuer sein", 24, C.white, 500) }
        else if let n = c.shown { s.text(233, 250, n, 50, C.acc, 600, fit: 420); s.pill(233, 292, 190, 52, "Anrufen", C.green, 28) { [self] in dial(c) } } else { s.text(233, 246, "keine Nummer", 32, C.sub, 500); s.pill(233, 292, 190, 52, "Karte", C.dark, 28) { [self] in page = .map; aim(c) } }
        if spot == nil, !whole.isEmpty, egg.worn || Canvas.width(whole, 27, 500) > 440 { let w: CGFloat = egg.worn ? 60 : 0; s.text(233, 350 - w / 7, street.isEmpty ? "Du bist etwa in" : (sure && Self.old(seen).isEmpty ? "" : "nahe ") + street, 27, C.white, 500, fit: 380 - w); s.text(233, 380 - w / 7, town + (!Self.old(seen).isEmpty ? " (\(Self.old(seen)))" : sure ? "" : " (± \(Where.far(rough)))"), 25, C.sub, 400, fit: 340 - w * 1.5) }          // around the neck the side buttons lie down here
        else if spot == nil, !whole.isEmpty { s.text(233, 350, !Self.old(seen).isEmpty ? "Zuletzt, \(Self.old(seen)), etwa hier:" : sure ? "Du bist hier:" : "Du bist etwa hier (± \(Where.far(rough))):", 22, C.sub, 400, fit: 360); s.text(233, 380, whole, 27, C.white, 500, fit: 340) }
        credit(s, 410)
    }
    private func list(_ s: Canvas) {
        let first = sheet * 4; s.text(233, 74, spot.map { "Um \($0.name)" } ?? "In der Nähe", 26, C.sub, 400, fit: 250)
        for (k, c) in all.dropFirst(first).prefix(4).enumerated() {
            let y = 132 + CGFloat(k) * 68, x: CGFloat = k == 0 ? 96 : k == 3 ? 78 : 50; s.emo(x + 22, y + 2, can(c) ? "📞" : "🚕", 38)
            s.text(x + 54, y - 1, c.name, 29, C.white, 500, .left, fit: 466 - 2 * x - 54); s.text(x + 54, y + 27, far(c) + (c.care == true ? ", bei Behinderung" : c.shown.map { ", \($0)" } ?? ", Taxistand"), 23, can(c) ? C.acc : C.sub, 400, .left, fit: 362 - x)
            s.hit(CGRect(x: 30, y: y - 32, width: 406, height: 68), id: first + k) { [self] in if c.shown == nil { page = .map; aim(c) } else { pick = c; page = .call } }
        }
        credit(s, 412)
    }

    // ---- the map: the same one as in «Ort»
    private var from = CGPoint.zero, last = CGPoint.zero, slid = false, apart = 1.0
    private func aim(_ c: Cab?) {
        guard let me else { return }; pick = c; let p = me.coordinate; guard let c else { zoom.goHome(Zoom.Cam(lat: p.latitude, lon: p.longitude, z: Zoom.level(4)), fly: false); return }
        let m = max(0.9, c.place.distance(from: me) / 175); zoom.goHome(Zoom.Cam(lat: (p.latitude + c.lat) / 2 + 40 * m / Gaze.earth * 180 / .pi * (egg.worn ? 1 : -1), lon: (p.longitude + c.lon) / 2, z: Zoom.level(m)), fly: false)
    }
    override func tick() { if page == .map { let m = zoom.moving; zoom.step(); if m { egg.dirty = true } } }
    private func chart(_ s: Canvas) {
        let top: CGFloat = egg.worn ? 60 : 318; zoom.draw(s, taken: [CGRect(x: 75, y: top, width: 316, height: 84)]); let g = zoom.gaze
        if let me, let o = g.screen(me.coordinate.latitude, me.coordinate.longitude), spot == nil { let r = rough / g.metres; if r > 15, r < 900 { s.dot(o, r, C.btn.withAlphaComponent(0.20)); s.arc(r, 0, 360, C.btn, 3, centre: o) }; s.dot(o, 13, C.white); s.dot(o, 9, C.btn) }
        for (i, c) in all.enumerated().reversed() where c != pick { mark(s, g, c, i, false) }; if let c = pick, let i = all.firstIndex(of: c) { mark(s, g, c, i, true) }
        s.rect(75, top, 391, top + 84, UIColor(white: 0, alpha: 0.8), 24); if let c = pick { s.text(233, top + 34, c.name, 29, C.white, 600, fit: 290); s.text(233, top + 68, off(c) + (can(c) ? ", Nummer" : ""), 25, C.acc, 600, fit: 280) } else { s.text(233, top + 52, all.isEmpty ? trouble.isEmpty ? "Taxis suchen …" : "Nichts gefunden" : "Tippe auf ein Taxi", 27, C.white, 600, fit: 290) }
        let y: CGFloat = egg.worn ? 428 : 62; s.rect(133, y - 24, 333, y + 8, UIColor(white: 0, alpha: 0.7), 16); credit(s, y); s.tabs()
    }
    private func mark(_ s: Canvas, _ g: Gaze, _ c: Cab, _ i: Int, _ on: Bool) { guard let p = g.screen(c.lat, c.lon), hypot(p.x - 233, p.y - 233) < 250 else { return }; s.dot(p, on ? 25 : 17, C.ink); s.dot(p, on ? 22 : 14, can(c) ? C.green : C.acc); let q = s.quiet; s.quiet = true; s.emo(p.x, p.y, can(c) ? "📞" : "🚕", on ? 30 : 19); s.quiet = q }
    /// One finger moves the map, a short one picks the taxi under it; the field below opens its page.
    override func drag(_ d: Drag) -> Bool {
        guard page == .map else { return false }
        switch d {
        case .began(let p): from = p; last = p; slid = false
        case .moved(let p): if hypot(p.x - from.x, p.y - from.y) > 12, !slid { slid = true; last = p }; if slid { zoom.touch(true); zoom.pan(p.x - last.x, p.y - last.y); last = p }
        case .ended(let p): zoom.touch(false); if slid { return true }; let g = zoom.gaze, top: CGFloat = egg.worn ? 60 : 318
            if p.y > top, p.y < top + 84, p.x > 75, p.x < 391 { if pick != nil { page = .call }; return true }
            let near = all.compactMap { c in g.screen(c.lat, c.lon).map { (c, hypot($0.x - p.x, $0.y - p.y)) } }.min { $0.1 < $1.1 }; if let (c, r) = near, r < 40 { pick = c; egg.motor.buzz([0.03]) }
        }
        return true
    }
    override func drop() { zoom.touch(false) }
    override func pinch(_ d: Pinch) -> Bool {
        guard page == .map else { return false }
        switch d { case .began(let m, let w): last = m; apart = max(20, w); zoom.touch(true); case .moved(let m, let w): zoom.touch(true); zoom.zoom(-1.6 * log2(max(20, w) / apart), at: last, to: m); zoom.cam.z = min(11, zoom.cam.z); last = m; apart = max(20, w); case .ended: zoom.touch(false) }
        return true
    }

    /// A filled example for the study list and the picture tests. The number cannot exist.
    static func sample(_ e: Egg) -> Taxi {
        let t = Taxi(e); t.demo = true; t.started = true; t.me = Place.zurich; t.street = "Musterstrasse 12"; t.town = "Musterdorf"; t.rough = 30
        t.at = Date(); t.call = [Cab(name: "Taxi Muster", phone: "+41000000000", shown: "000 000 00 00", hours: "Tag und Nacht", lat: 47.385, lon: 8.545)]
        t.stands = [Cab(name: "Taxistand Bahnhof", lat: 47.3785, lon: 8.5400), Cab(name: "Taxistand Dorfplatz", lat: 47.3745, lon: 8.5440)]; return t
    }
}

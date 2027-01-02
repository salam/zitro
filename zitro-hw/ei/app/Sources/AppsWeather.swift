import UIKit
import MapKit

/// The weather of this place or another one: eleven pages, a list of places, and answers by voice. The numbers and sentences are made in WeatherData and WeatherWords.
final class Weather: App {
    override var shares: Bool { true }
    enum Page: Int, CaseIterable { case now, days, rain, wind, uv, sun, cloud, damp, air, station, places }
    var d: Data?, page = Page.now
    /// Which day the pages of `daily` show; above 0 only these can be leafed through.
    var day = 0
    private static let daily: [Page] = [.days, .rain, .wind, .uv, .sun, .cloud]
    /// The place that is shown; nil: here.
    private(set) var place: Spot?
    /// Saved places, and the one that was chosen in the list last: the weather opens with it again. A place only asked about is not kept.
    private(set) var spots: [Spot] = Store.get("weatherPlaces", []) { didSet { Store.set("weatherPlaces", spots) } }
    private var chosen: Spot? { get { Store.get("weatherAt", nil as Spot?) } set { Store.set("weatherAt", newValue) } }
    /// Several places with the name that was said; `add`: the chosen one is kept.
    private(set) var choice: [Spot] = []; private var add = false, towns = false, row = 0
    private var first = true, name: String?, said: String?, turn = 0, busy = false, trouble = "", stationOut = false, airOut = false
    /// A question that waits for the data of its place.
    private(set) var wait: (ask: WeatherAsk, text: String)?
    private var last: WeatherAsk.Topic?

    /// `p`: a place; `said`: a question that opens the weather.
    init(_ e: Egg, in p: String? = nil, said t: String? = nil) { name = p; said = t; super.init(e) }
    /// Whether a sentence said anywhere on the egg is a question about the weather.
    static func takes(_ t: String) -> Bool { WeatherAsk.takes(t) }
    override func open() {
        if first { first = false; place = chosen; d = d ?? Self.kept(place); if let t = said { heard(t); return }; if let n = name { find(n, strict: false, keep: false, ask: nil); return } }
        if stale { load() }
    }
    override func close() { wait = nil }

    // ---- loading
    private static func key(_ p: Spot?) -> String { p?.key ?? "here" }
    private static func kept(_ p: Spot?) -> Data? { Vault.get("weather.json", [String: Data]())[key(p)] ?? (p == nil ? Store.get("weather", nil as Data?) : nil) }
    private static func keep(_ n: Data, _ p: Spot?) { var a = Vault.get("weather.json", [String: Data]()); a[key(p)] = n; while a.count > 8, let o = a.filter({ $0.key != "here" }).min(by: { $0.value.at < $1.value.at }) { a[o.key] = nil }; Vault.set("weather.json", a) }
    /// Older than a quarter of an hour, stored by an older version, or the egg has moved 5 km since.
    private var stale: Bool {
        guard let d, d.cur != nil, -d.at.timeIntervalSinceNow < 900 else { return true }
        if place == nil, let l = egg.place.last, let a = d.lat, let o = d.lon { return Sky.km(a, o, l.coordinate.latitude, l.coordinate.longitude) > 5 }; return false
    }
    private func load() {
        guard !Egg.testing else { return }; turn += 1; let my = turn, want = place, old = d; busy = true; trouble = ""
        Task {
            do {
                var l = CLLocation(); if let want { l = CLLocation(latitude: want.lat, longitude: want.lon) } else { l = await egg.place.here() }
                let la = (l.coordinate.latitude * 100).rounded() / 100, lo = (l.coordinate.longitude * 100).rounded() / 100
                guard var n = Sky.forecast(try await egg.net.json(Sky.forecastURL(la, lo))) else { throw EggError.empty }; n.lat = la; n.lon = lo
                if let want { n.town = want.name } else { n.town = await Weather.town(l) }; guard my == turn else { return }
                let same = old?.lat.map { Sky.km($0, old?.lon ?? 0, la, lo) < 3 } ?? false; if same { n.seen = old?.seen; n.air = old?.air }; got(n, step: 1)
                // the station and the air come on their own: if one is silent, the forecast is there all the same
                if n.near() == nil || -n.seen!.at.timeIntervalSinceNow > 1200 {
                    stationOut = false; for s in Sky.near(la, lo, n.high).prefix(3) {
                        do { let c = try await egg.net.get(Sky.stationURL(s.s)); guard my == turn else { return }; stationOut = false; if let x = Sky.measured(String(decoding: c, as: UTF8.self), s.s, km: s.km, high: n.high) { n.seen = x; break } } catch { stationOut = true } }
                }
                guard my == turn else { return }; got(n, step: 2)
                if n.air == nil || -n.air!.at.timeIntervalSinceNow > 3600 { do { let a = Sky.air(try await egg.net.json(Sky.airURL(la, lo))); guard my == turn else { return }; airOut = a == nil; n.air = a } catch { airOut = true; if let a = n.air, -a.at.timeIntervalSinceNow > 6 * 3600 { n.air = nil } } }
                guard my == turn else { return }; busy = false; got(n, step: 3)
            } catch {
                guard my == turn else { return }; busy = false; trouble = error.localizedDescription; egg.dirty = true
                if d?.cur != nil { egg.note(trouble); if let w = wait { wait = nil; answer(w.ask, w.text) } } else { wait = nil }
            }
        }
    }
    /// New data for the place that is shown. `step`: 1 forecast, 2 also the station, 3 also the air; a question waits for what it needs.
    func got(_ n: Data, step: Int) {
        d = n; Self.keep(n, place); egg.dirty = true; guard let w = wait else { return }; let need: Int
        switch w.ask.topic { case .air, .pollen: need = 3; case .wind, .gust, .damp, .dew, .press, .station, .spot, .temp: need = 2; default: need = w.ask.hard ? 3 : 1 }; if step >= need { wait = nil; answer(w.ask, w.text) }
    }
    static func town(_ l: CLLocation) async -> String { (try? await MKReverseGeocodingRequest(location: l)?.mapItems.first?.addressRepresentations?.cityName) ?? "Hier" }
    nonisolated static func icon(_ c: Int) -> String { switch c { case 0: "☀️"; case 1: "🌤️"; case 2: "⛅"; case 3: "☁️"; case 45, 48: "🌫️"; case 51...57: "🌦️"; case 61...67, 80...82: "🌧️"; case 71...77, 85, 86: "🌨️"; default: "⛈️" } }
    nonisolated static func word(_ c: Int) -> String { switch c { case 0: "klar"; case 1, 2: "teils sonnig"; case 3: "bewölkt"; case 45, 48: "Nebel"; case 51...57: "Niesel"; case 61...67, 80...82: "Regen"; case 71...77, 85, 86: "Schnee"; default: "Gewitter" } }

    // ---- places
    private func go(_ p: Spot?, chosen c: Bool = false) { if c { chosen = p }; place = p; d = Self.kept(p); day = 0; choice = []; towns = false; turn += 1; busy = false; trouble = ""; stationOut = false; airOut = false; if stale { load() }; egg.dirty = true }
    /// `keep`: the place goes into the list; otherwise it is only looked at.
    private func take(_ p: Spot, keep: Bool, _ ask: (WeatherAsk, String)?) {
        if keep { if !spots.contains(where: { $0.key == p.key }) { spots = Array((spots + [p]).suffix(20)) }; go(p, chosen: true); page = .places; row = (spots.count) / 4; egg.motor.buzz([0.05]); egg.note("\(p.name) ist dabei"); return }
        go(p); wait = nil; if let ask { put(ask.0, ask.1) } else { page = .now }
    }
    /// Looks a name up: first among the saved and the well-known ones, then in the register. `strict`: it may also have been something else, then the whole egg gets it.
    private func find(_ n: String, strict: Bool, keep: Bool, ask: (WeatherAsk, String)?, text: String = "") {
        let q = Sky.plain(n); if let p = (spots + (Sky.twins.contains(q) ? [] : Sky.towns)).first(where: { Sky.plain($0.name) == q }) { take(p, keep: keep, ask); return }
        guard !Egg.testing else { egg.note("Nicht gefunden"); return }; if d == nil { trouble = "" }; busy = true; let my = turn
        run { [self] in
            func look(_ x: String) async throws -> [Spot] { Sky.hits(try await egg.net.json("https://geocoding-api.open-meteo.com/v1/search?count=10&language=de&name=\(x.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 800), n, strict: strict) }
            var l: [Spot]; do { l = try await look(n); if l.isEmpty, let c = n.lastIndex(of: " ") { l = try await look(String(n[..<c])) } } catch { if my == turn { busy = false; if d == nil { trouble = error.localizedDescription } }; throw error }; guard my == turn else { return }; busy = false                  // «Buchs Aargau»
            found(l, n, strict: strict, keep: keep, ask: ask, text: text)
        }
    }
    func found(_ l: [Spot], _ n: String, strict: Bool, keep: Bool, ask: (WeatherAsk, String)?, text: String) {
        if l.count == 1 { take(l[0], keep: keep, ask) } else if l.isEmpty { if strict, !text.isEmpty { egg.command(text) } else { egg.note("\(n) nicht gefunden"); if stale { load() } } }
        else { choice = l; add = keep; asked = ask; row = 0; egg.dirty = true; egg.sound.say("Welches \(n)? " + l.prefix(3).map(\.region).joined(separator: ", ")) }
    }
    private var asked: (WeatherAsk, String)?
    private func pick(_ p: Spot) { let a = asked; asked = nil; take(p, keep: add, a) }
    private func drop(_ p: Spot) { spots.removeAll { $0.key == p.key }; row = 0; if chosen?.key == p.key { chosen = nil }; if place?.key == p.key { go(nil) }; page = .places; egg.note("\(p.name) ist weg") }

    // ---- questions
    override var hints: [String] { ["Windrichtung", "Böen", "Luftfeuchtigkeit", "UV-Index", "Wetterstation", "Niederschlag"] + spots.map(\.name) + choice.map(\.region) }
    override func heard(_ t: String) {
        let w = Words.list(t), l = Sky.plain(t); egg.dirty = true
        if !choice.isEmpty { if let p = choice.first(where: { l.contains(Sky.plain($0.region)) || l == Sky.plain($0.name, canton: false) }) { pick(p); return }; if let i = ["erst", "zweit", "dritt", "viert"].firstIndex(where: { k in w.contains { $0.hasPrefix(k) } }), i < choice.count { pick(choice[i]); return }; choice = []; asked = nil }
        if WeatherAsk.elsewhere(t) { egg.command(t); return }
        if let k = WeatherAsk.keep(t) { if k.off { if let p = spots.first(where: { Sky.plain($0.name) == Sky.plain(k.name) }) { drop(p) } else { egg.note("\(k.name) ist nicht dabei") } } else { find(k.name, strict: false, keep: true, ask: nil) }; return }
        var a = WeatherAsk.read(t)
        if a.topic == nil, w.count <= 5, a.when != .open || (a.place != nil && w.count <= 4) { a.topic = last ?? .all }           // «Und morgen?», «Und in Bern?»
        if let r = a.region, a.topic != nil || w.count <= 3 { egg.sound.say("\(r.name == "Gebirge" ? "Das Gebirge" : r.name) ist zu gross für eine Antwort. Sag mir einen Ort, zum Beispiel \(r.town)."); egg.note("Welcher Ort? z. B. \(r.town)"); if stale { load() }; return }
        if a.topic != nil { if let n = a.place { page = page == .places ? .now : page; find(n, strict: false, keep: false, ask: (a, t)); return }; if place != nil, w.contains("hier") { go(nil) }; put(a, t); return }
        if w.contains("orte") || (w.contains("ort") && w.count <= 4) { page = .places; day = 0; row = 0; return }
        if w.contains("hier"), w.count <= 3 { go(nil, chosen: page == .places); if page != .places { put(WeatherAsk(topic: .all), t) }; return }
        if let n = WeatherAsk.bare(t), Sky.towns.contains(where: { $0.name == n }) || !Catalog.all.contains(where: { e in e.words.contains { w.contains($0) } }) { find(n, strict: true, keep: page == .places, ask: (WeatherAsk(topic: .all), t), text: t); return }
        egg.command(t)
    }
    /// Answers now, or as soon as the data is there.
    private func put(_ a: WeatherAsk, _ t: String) {
        show(a); if d?.cur != nil, !stale || Egg.testing { answer(a, t) } else { wait = (a, t); if !busy { load() } }
    }
    private func show(_ a: WeatherAsk) {
        let later = a.when != .open && a.day > 0
        switch a.topic { case .wind, .gust: page = .wind; case .rain, .snow, .thunder: page = .rain; case .uv: page = .uv; case .sun, .moon: page = .sun; case .feels, .damp, .dew, .press, .zero: page = .damp; case .cloud, .sight: page = .cloud
        case .air, .pollen: page = .air; case .station, .spot: page = .station; case .days: page = .days; default: page = later ? .days : .now }
        day = later && page != .days && Self.daily.contains(page) ? min(a.day, max(0, (d?.ahead().count ?? 7) - 1)) : 0
    }
    private func answer(_ a: WeatherAsk, _ t: String) {
        guard let d else { return }; if a.hard, egg.hasAI { egg.open(Answer(egg, t, about: Egg.foreign(knows)), id: "ask"); return }; show(a); last = a.topic
        let s = (age.map { [$0] } ?? []) + WeatherTalk.reply(a.topic ?? .all, a.when, d, town: place == nil ? nil : d.town); egg.sound.say(s.joined(separator: " ")); egg.remember(t, s.joined(separator: " "), keep: t, open: true)
    }
    /// Said before the values if they are older than an hour.
    private var age: String? { guard let d, -d.at.timeIntervalSinceNow > 3600 else { return nil }; return "Der letzte Stand ist von \(d.say(d.at.timeIntervalSince1970))\(Calendar.current.isDateInToday(d.at) ? "" : ", \(dayText(d.at, short: false))")." }
    /// What the page says, in sentences.
    private var told: [String] {
        if page == .places { return [spots.isEmpty ? "Noch keine weiteren Orte." : "Deine Orte: " + spots.map(\.name).joined(separator: ", ") + "."] }; guard let d else { return [trouble.isEmpty ? "Das Wetter kommt gleich." : "Kein Wetter. \(trouble)."] }
        if d.cur == nil { return ["In \(d.town) sind es \(d.now) Grad, \(Weather.word(d.code))."] }
        let topic: WeatherAsk.Topic = switch page { case .now, .places: .all; case .days: .days; case .rain: .rain; case .wind: .wind; case .uv: .uv; case .sun: .sun; case .cloud: .cloud; case .damp: .damp; case .air: .air; case .station: .station }
        var s = WeatherTalk.reply(topic, day > 0 ? .day(day) : .open, d, town: place == nil || page == .now ? nil : d.town); let more: [WeatherAsk.Topic] = page == .damp ? [.feels, .press, .zero] : page == .sun && day == 0 ? [.moon] : []
        for m in more { s.insert(WeatherTalk.reply(m, .open, d)[0], at: m == .moon ? s.count : max(1, s.count - 1)) }; return (age.map { [$0] } ?? []) + s
    }
    override var gist: String? { told.prefix(age == nil ? 2 : 3).joined(separator: " ") }
    override var knows: String? { d.map { WeatherTalk.knows($0, here: place == nil) + (age.map { "\n" + $0 } ?? "") } }

    // ---- buttons and finger
    override func press() { egg.sound.speaking ? egg.sound.stopTalk() : { _ = egg.sound.say(told.joined(separator: " ")) }() }
    private var rows: Int { !choice.isEmpty ? choice.count : towns ? Sky.towns.count : spots.count + 2 }
    private var pages: [Page] { day > 0 ? Self.daily : Page.allCases }
    private func turnTo(_ n: Int) {
        if !choice.isEmpty || towns || page == .places, n > 0 ? (row + 1) * 4 < rows : row > 0 { row += n; return }; if !choice.isEmpty || towns { row = n > 0 ? 0 : (rows - 1) / 4; return }
        let l = pages, i = l.firstIndex(of: page) ?? 0; page = l[(i + n + l.count) % l.count]; if page == .days { day = 0 }; row = 0
    }
    override func next() { turnTo(1) }
    override func swipe(_ dx: Int, _ dy: Int) { turnTo(dx + dy < 0 ? 1 : -1) }
    override func back() -> Bool {
        if !choice.isEmpty { choice = []; asked = nil; if d == nil { go(place) }; return true }; if towns { towns = false; row = 0; return true }
        if day > 0 { day = 0; page = .days; return true }; if page != .now { page = .now; return true }; return false
    }
    override func more(_ i: Int?) -> More {
        if page == .places || !choice.isEmpty {
            guard choice.isEmpty, !towns, let i, i >= 1, i <= spots.count else { return More(title: "Orte", acts: choice.isEmpty ? [Act("➕", "Neuer Ort") { [self] in page = .places; towns = true; row = 0 }, Act("📍", "Hier") { [self] in go(nil, chosen: true); page = .now }] : [], common: false) }; let p = spots[i - 1]
            return More(title: p.name, acts: [Act("🗑️", "Löschen") { [self] in drop(p) }, Act("👁️", "Zeigen") { [self] in go(p, chosen: true); page = .now }, Act("⬆️", "Nach oben") { [self] in spots.remove(at: i - 1); spots.insert(p, at: 0); row = 0 }], common: false)
        }
        let new = place.map { p in !spots.contains { $0.key == p.key } } ?? false
        return More(title: d?.town ?? "Wetter", acts: [Act("🔄", "Neu laden") { [self] in load() }, Act("🗺️", "Orte") { [self] in page = .places; day = 0; row = 0 }] + (new ? [Act("➕", "Ort behalten") { [self] in if let p = place { take(p, keep: true, nil); page = .now } }] : place != nil ? [Act("📍", "Hier") { [self] in go(nil, chosen: true) }] : []), text: told.joined(separator: " "))
    }

    // ---- pictures
    private func p(_ o: CGPoint, _ r: CGFloat, _ a: Double) -> CGPoint { let t = CGFloat(a - 90) * .pi / 180; return CGPoint(x: o.x + r * cos(t), y: o.y + r * sin(t)) }
    private func title(_ s: Canvas, _ t: String, y: CGFloat = 70, fit: CGFloat = 196) { s.text(233, y, ([t] + (day > 0 ? [d?.dayName(day, short: place != nil) ?? ""] : []) + (place == nil ? [] : [d?.town ?? place!.name])).joined(separator: " · "), 26, C.sub, 500, fit: fit) }
    /// A small label with its value below.
    private func field(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ label: String, _ value: String, _ px: CGFloat = 36, _ c: UIColor = C.white, fit: CGFloat = 112) { s.text(x, y, label, 22, C.sub, 400, fit: fit); s.text(x, y + px + 2, value, px, c, 600, fit: fit) }
    /// The pages along the free part of the rim, between the marks of the upper buttons.
    private func dots(_ s: Canvas) { let l = pages, mid: CGFloat = egg.worn ? 180 : 0, was = s.quiet; s.quiet = true; for (i, x) in l.enumerated() { let a = mid + (CGFloat(i) - CGFloat(l.count - 1) / 2) * 4.6 * (egg.worn ? -1 : 1); s.dot(at(221, a), x == page ? 6 : 4, x == page ? C.white : C.grey) }; s.quiet = was }
    private func arrow(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, from a: Double, _ c: UIColor) { let o = CGPoint(x: x, y: y), b = a + 180; s.line([p(o, r, a), p(o, r * 0.3, b)], c, r * 0.3); s.poly([p(o, r, b), p(o, r * 0.75, b + 105), p(o, r * 0.75, b - 105)], c) }
    override func draw(_ s: Canvas) {
        defer { s.tabs() }; if !choice.isEmpty || page == .places { list(s); if choice.isEmpty, !towns { dots(s) }; return }
        guard let d else { s.text(233, 226, trouble.isEmpty ? "Wetter kommt …" : "Kein Wetter", 34, trouble.isEmpty ? C.sub : C.white, 500, fit: 400); if !trouble.isEmpty { s.text(233, 268, trouble, 26, C.sub, 400, fit: 400); s.pill(233, 330, 220, 54, "Nochmals", C.dark) { [self] in load() } }; return }
        dots(s); let n = Date(); guard d.cur != nil || page == .now, page == .now || day < d.ahead(n).count else { title(s, "Wetter"); s.text(233, 226, busy ? "Wetter kommt …" : "Keine Vorhersage", 34, C.sub, 400, fit: 400); if !busy { s.text(233, 268, trouble.isEmpty ? "Die letzte ist zu alt" : trouble, 26, C.sub, 400, fit: 400) }; return }
        switch page { case .now: overview(s, d, n); case .days: week(s, d, n); case .rain: rain(s, d, n); case .wind: wind(s, d, n); case .uv: uv(s, d, n); case .sun: sun(s, d, n); case .cloud: cloud(s, d, n); case .damp: damp(s, d, n); case .air: air(s, d, n); case .station: station(s, d, n); case .places: break }
        if -d.at.timeIntervalSinceNow > 3600 { s.text(233, 423, "Stand \(Calendar.current.isDateInToday(d.at) ? "" : String(dayText(d.at).prefix(2)) + " ")\(d.clock(d.at.timeIntervalSince1970))", 23, C.acc, 500, fit: 170) }
    }
    private func overview(_ s: Canvas, _ d: Data, _ n: Date) {
        s.text(233, 88, d.town, 28, place == nil ? C.sub : C.acc, place == nil ? 400 : 500, fit: 204); s.hit(CGRect(x: 110, y: 50, width: 246, height: 56)) { [self] in page = .places; row = 0 }
        s.emo(160, 170, Weather.icon(d.code), 104); s.text(318, 210, "\(d.now)°".replacingOccurrences(of: "-", with: "−"), 96, fit: 190)
        let x = d.ahead(n).first; if let c = d.cur, let x { s.text(233, 260, "gefühlt \(Sky.deg(c.feels)), heute \(Sky.deg(x.lo)) bis \(Sky.deg(x.hi))", 24, C.sub, 400, fit: 400) }; let y: CGFloat = d.cur == nil ? 294 : 304
        for (i, h) in d.hours.enumerated() where i < d.temps.count { let x = 233 + (CGFloat(i) - 1.5) * 78; s.text(x, y, h, 24, C.sub, 400); s.text(x, y + 40, "\(d.temps[i])°".replacingOccurrences(of: "-", with: "−"), 34, C.white, 500); if let r = d.rain, i < r.count, r[i] >= 20 { s.text(x, y + 70, "\(r[i]) %", 22, C.blue, 500) } }
        s.hit(CGRect(x: 70, y: y - 24, width: 326, height: 100)) { [self] in if d.cur != nil { page = .rain } }
    }
    private func week(_ s: Canvas, _ d: Data, _ n: Date) {
        title(s, "Tage"); let l = Array(d.ahead(n).prefix(5)), lo = l.compactMap(\.lo).min() ?? 0, hi = max(lo + 1, l.compactMap(\.hi).max() ?? 1)
        for (i, x) in l.enumerated() {
            let y = 134 + CGFloat(i) * 55; s.text(74, y + 10, i == 0 ? "Heute" : d.dayName(i, n, short: true), 28, C.white, 500, .left, fit: 82); s.emo(190, y, Weather.icon(x.w ?? 0), 38)
            s.text(246, y + 9, (x.pr ?? 0) >= 20 ? "\(Sky.whole(x.pr)) %" : "", 23, C.blue, 500, .mid, fit: 66); s.text(324, y + 10, Sky.deg(x.lo), 28, C.sub, 400, .right); s.text(388, y + 10, Sky.deg(x.hi), 28, C.white, 600, .right)
            let a = 282 + 106 * CGFloat(((x.lo ?? lo) - lo) / (hi - lo)), b = 282 + 106 * CGFloat(((x.hi ?? hi) - lo) / (hi - lo)); s.rect(282, y + 19, 388, y + 24, C.dark, 3); s.rect(a, y + 19, max(a + 5, b), y + 24, C.acc, 3)
            s.hit(CGRect(x: 44, y: y - 27, width: 370, height: 55)) { [self] in day = i; page = .rain }
        }
    }
    private func rain(_ s: Canvas, _ d: Data, _ n: Date) {
        let raw = day > 0 ? d.part(day, 0, 24, n) : d.next(12, n), step = day > 0 ? 2 : 1, x = d.ahead(n)[day], snow = raw.contains(where: WeatherTalk.snowy)
        let bars = stride(from: 0, to: raw.count, by: step).map { i in let g = raw[i..<min(raw.count, i + step)]; return (t: raw[i].t, mm: g.compactMap(\.mm).reduce(0, +), pr: g.compactMap(\.pr).max()) }, top = max(2.0, bars.map(\.mm).max() ?? 0)
        title(s, snow ? "Schnee" : "Regen"); s.text(233, 116, day == 0 ? WeatherTalk.rain(d, n).line : (x.mm ?? 0) >= 0.1 ? "\(Sky.one(x.mm!)) mm am Tag" : "Wohl trocken", 30, C.white, 600, fit: 264); if !bars.contains(where: { $0.mm > 0 }) { s.emo(233, 206, "🌂", 84) }
        let x0: CGFloat = 70, w: CGFloat = 27.2, base: CGFloat = 296, most = bars.indices.max { bars[$0].mm < bars[$1].mm }
        for (i, b) in bars.enumerated() {
            let a = x0 + CGFloat(i) * w, h = b.mm > 0 ? max(5, 128 * CGFloat(b.mm / top)) : 0; s.rect(a + 2, base - 1, a + w - 2, base + 2, C.grey); if h > 0 { s.rect(a + 2, base - h, a + w - 2, base, C.blue, 4) }
            if i == most, b.mm > 0 { s.text(min(366, max(116, a + w / 2)), base - h - 9, "\(Sky.one(b.mm)) mm", 23, C.white, 500) }
            if i % 3 == 0 { s.text(a + w / 2 + (i == 0 && day == 0 ? 6 : 0), base + 30, i == 0 && day == 0 ? "jetzt" : "\(d.hour(b.t))", 23, C.sub, 400); if let p = bars[i..<min(bars.count, i + 3)].compactMap(\.pr).max() { s.text(a + w * 1.5, base + 64, "\(Sky.whole(p)) %", 24, p >= 40 ? C.blue : C.sub, 500, fit: 78) } }
        }
        let rest = d.part(0, 0, 24, n).filter { $0.t + 3600 > n.timeIntervalSince1970 }.compactMap(\.mm).reduce(0, +), flakes = x.sn ?? 0
        s.text(233, 394, flakes >= 0.5 && day > 0 ? "davon \(Sky.one(flakes.rounded())) cm Schnee" : day == 0 ? "heute noch \(Sky.one(rest)) mm" : "Wahrscheinlichkeit \(Sky.whole(x.pr)) %", 24, C.sub, 400, fit: 290)
    }
    private func wind(_ s: Canvas, _ d: Data, _ n: Date) {
        let l = d.live(n), x = d.ahead(n)[day]; title(s, "Wind"); guard let v = day > 0 ? x.ws : l.ws, let a = day > 0 ? x.wd : l.wd else { s.text(233, 240, "Keine Winddaten", 32, C.sub, 400); return }
        let o = CGPoint(x: 233, y: 204), calm = Sky.beaufort(v) == 0
        s.dot(o, 90, C.tab); s.dot(o, 86, rgb(14, 17, 24)); for k in 0..<24 { let t = Double(k) * 15; s.line([p(o, 84, t), p(o, k % 6 == 0 ? 72 : 78, t)], k % 6 == 0 ? C.white : C.grey, k % 6 == 0 ? 3 : 2) }
        for (k, c) in ["N", "O", "S", "W"].enumerated() { let q = p(o, 60, Double(k) * 90); s.text(q.x, q.y + 8, c, 22, C.sub, 600) }
        if !calm { s.poly([p(o, 84, a), p(o, 116, a - 9), p(o, 108, a), p(o, 116, a + 9)], C.acc); s.line([p(o, 92, a + 180), p(o, 106, a + 180)], C.acc, 5) }       // it comes from there and leaves over there
        s.text(233, 216, "\(Sky.whole(v))", 48, fit: 76); s.text(233, 240, "km/h", 22, C.sub, 400); field(s, 72, 190, "Böen", (day > 0 ? x.wg : l.wg).map { "\(Sky.whole($0))" } ?? "?"); field(s, 394, 190, "Stärke", "\(Sky.beaufort(v))")
        s.text(233, 344, calm ? "windstill" : "\(Sky.force(v)) aus \(Sky.from(a))", 30, C.white, 600, fit: 390)
        let h = day > 0 ? [8, 12, 16, 20].compactMap { d.part(day, $0, $0 + 1, n).first } : [3, 6, 9, 12].compactMap { k in let m = d.next(13, n); return k < m.count ? m[k] : nil }
        for (i, y) in h.enumerated() { let c = 233 + (CGFloat(i) - 1.5) * 78; s.text(c, 374, "\(d.hour(y.t)) h", 22, C.sub, 400); if let w = y.ws, let b = y.wd { arrow(s, c - 20, 394, 12, from: b, C.acc); s.text(c + 14, 403, "\(Sky.whole(w))", 26, C.white, 500) } }
    }
    /// A dial from the lower left over the top to the lower right, in coloured pieces; `at` from 0 to 1.
    private func dial(_ s: Canvas, _ c: [UIColor], at v: Double, ghost: Double? = nil) {
        let w = 240 / CGFloat(c.count), a = CGFloat(min(1, max(0, v))) * 240 - 120, b = Int(min(0.999, max(0, v)) * Double(c.count))
        for (i, x) in c.enumerated() { s.arc(194, -120 + CGFloat(i) * w + 0.8, -120 + CGFloat(i + 1) * w - 0.8, i == b ? x : mix(C.black, x, 0.55), 22) }
        if let g = ghost { let t = CGFloat(min(1, max(0, g))) * 240 - 120; s.arc(200, t - 1.2, t + 1.2, C.white, 34) }; s.dot(at(183, a), 17, C.black); s.dot(at(183, a), 13, C.white)
    }
    private static let risk = [rgb(76, 175, 80), rgb(76, 175, 80), rgb(76, 175, 80), rgb(245, 205, 40), rgb(245, 205, 40), rgb(245, 205, 40), rgb(245, 140, 40), rgb(245, 140, 40), rgb(225, 60, 55), rgb(225, 60, 55), rgb(225, 60, 55), rgb(160, 90, 210)]
    private func uv(_ s: Canvas, _ d: Data, _ n: Date) {
        let x = d.ahead(n)[day], v = day > 0 ? x.uv : d.cur?.uv, top = d.part(day, 0, 24, n).max { ($0.uv ?? 0) < ($1.uv ?? 0) }; title(s, "UV-Index", y: 108, fit: 176); guard let v else { s.text(233, 240, "Keine UV-Daten", 32, C.sub, 400); return }
        dial(s, Self.risk, at: (v.rounded() + 0.5) / 12, ghost: day == 0 ? x.uv.map { ($0.rounded() + 0.5) / 12 } : nil); s.text(233, 220, "\(Sky.whole(v))", 110); s.text(233, 264, Sky.uv(v), 36, mix(Self.risk[min(11, Sky.whole(v))], C.white, 0.25), 600)
        s.text(233, 308, Sky.shade(v), 25, C.white, 500, fit: 290); if let m = x.uv, let t = top { s.text(233, 346, day > 0 ? "am höchsten um \(d.hour(t.t)) Uhr" : "heute höchstens \(Sky.whole(m))", 24, C.sub, 400); if day == 0, m >= 0.5 { s.text(233, 376, "um \(d.hour(t.t)) Uhr", 24, C.sub, 400) } }
    }
    private func sun(_ s: Canvas, _ d: Data, _ n: Date) {
        title(s, "Sonne"); let x = d.ahead(n)[day]; guard let a = x.up, let b = x.down, b > a else { s.text(233, 240, "Keine Sonnendaten", 32, C.sub, 400); return }
        let t = n.timeIntervalSince1970, y0: CGFloat = 250, r: CGFloat = 138; func q(_ k: Double) -> CGPoint { let t = CGFloat(k) * .pi; return CGPoint(x: 233 - r * cos(t), y: y0 - r * sin(t)) }                 // 0 rises, 1 sets; beyond that it is below the horizon
        s.line((0...40).map { q(Double($0) / 40) }, C.tab, 7, round: true); let k = (t - a) / (b - a), up = day == 0 && k >= 0 && k <= 1
        if day == 0 { if k > 0 { s.line((0...40).map { q(min(1, k) * Double($0) / 40) }, C.acc, 7, round: true) }; if up { s.dot(q(k), 26, mix(C.black, C.acc, 0.35)); s.dot(q(k), 18, C.acc) } } else { s.line((0...40).map { q(Double($0) / 40) }, C.acc, 7, round: true) }
        s.rect(66, y0 - 1, 400, y0 + 2, C.grey); let left = Int((b - t) / 60), long = Int((b - a) / 60), till = Int((a - t) / 60); func time(_ m: Int) -> String { m >= 60 ? "\(m / 60) h \(m % 60) min" : "\(m) min" }
        if up { s.text(233, 186, "noch hell", 24, C.sub, 400); s.text(233, 226, time(left), 36) } else { s.text(233, 186, day == 0 && k < 0 ? "hell in" : "Tageslänge", 24, C.sub, 400); s.text(233, 226, time(day == 0 && k < 0 ? till : long), 36) }
        field(s, 112, 284, "Aufgang", d.clock(a), 34); field(s, 354, 284, "Untergang", d.clock(b), 34); let m = Sky.moon(Date(timeIntervalSince1970: day > 0 ? x.t + 43200 : t)); moon(s, CGPoint(x: 233, y: 298), 25, m); s.text(233, 350, Sky.moonWord(m), 23, C.sub, 400, fit: 150)
        if let h = x.sun { s.text(233, 392, "\(Sky.one((h / 3600).rounded())) h Sonnenschein", 26, C.acc, 500, fit: 300) }
    }
    /// The moon as it stands in the north: waxing its right side is lit.
    private func moon(_ s: Canvas, _ o: CGPoint, _ r: CGFloat, _ a: Double) {
        s.dot(o, r, rgb(52, 56, 66)); let k = CGFloat(cos(a * .pi / 180)), side: CGFloat = a < 180 ? 1 : -1, n = 24
        let rim = (0...n).map { i in let t = CGFloat(i) / CGFloat(n) * .pi; return CGPoint(x: o.x + side * r * sin(t), y: o.y - r * cos(t)) }, edge = (0...n).reversed().map { i in let t = CGFloat(i) / CGFloat(n) * .pi; return CGPoint(x: o.x + side * k * r * sin(t), y: o.y - r * cos(t)) }; s.poly(rim + edge, rgb(240, 236, 220))
    }
    private func cloud(_ s: Canvas, _ d: Data, _ n: Date) {
        title(s, "Wolken"); let h = day > 0 ? d.part(day, 0, 24, n).enumerated().filter { $0.offset % 2 == 0 }.map(\.element) : d.next(12, n), noon = d.part(day, 12, 13, n).first; guard let c = day > 0 ? noon?.cl : d.cur?.cl else { s.text(233, 240, "Keine Wolkendaten", 32, C.sub, 400); return }
        let o = CGPoint(x: 142, y: 176), grey = rgb(176, 182, 194); func sky(_ t: Double) -> UIColor { d.week!.contains { t >= ($0.up ?? 0) && t < ($0.down ?? 0) } ? rgb(70, 150, 235) : rgb(38, 56, 120) }; s.dot(o, 64, sky(day > 0 ? noon!.t : n.timeIntervalSince1970)); s.arc(64, 0, 360 * CGFloat(c / 100), grey, 64, centre: o); s.text(142, 274, "\(Sky.whole(c)) %", 36); s.text(142, 302, Sky.clouds(c), 23, C.sub, 400, fit: 180)
        if let v = day > 0 ? noon?.vi : d.cur?.vi { s.text(320, 150, "Sicht", 24, C.sub, 400); let far = v >= 1000; s.text(320, 206, far ? "\(Sky.whole(v / 1000))" : "\(Int((v / 50).rounded()) * 50)", 62, fit: 130); s.text(320, 238, far ? "km" : "m", 26, C.sub, 400); s.text(320, 302, Sky.sight(v), 23, C.sub, 400, fit: 150) } else { field(s, 320, 176, "Sicht", "?") }
        let w = 312 / CGFloat(max(1, h.count)); for (i, x) in h.enumerated() { let a = 77 + CGFloat(i) * w; s.rect(a + 1, 330, a + w - 1, 356, mix(sky(x.t), sky(x.t) == sky(0) ? mix(C.black, grey, 0.6) : grey, CGFloat((x.cl ?? 0) / 100)), 4); if i % 3 == 0 { s.text(a + w / 2, 382, i == 0 && day == 0 ? "jetzt" : "\(d.hour(x.t))", 23, C.sub, 400) } }
    }
    private func damp(_ s: Canvas, _ d: Data, _ n: Date) {
        let l = d.live(n), t = d.trend(n); title(s, "Luftdruck", y: 108, fit: 176)
        if let v = l.hp { let c = (0..<12).map { mix(rgb(90, 120, 200), rgb(245, 200, 70), CGFloat($0) / 11) }; dial(s, c, at: (v - 970) / 80); s.text(233, 178, "\(Sky.whole(v))", 68); s.text(233, 210, "hPa" + (t.map { $0 <= -1 ? ", fällt" : $0 >= 1 ? ", steigt" : ", bleibt" } ?? ""), 25, C.sub, 400, fit: 230) } else { s.text(233, 178, "Keine Daten", 30, C.sub, 400) }
        field(s, 148, 262, "Feuchte", l.hum.map { "\(Sky.whole($0)) %" } ?? "?", 36, fit: 130); field(s, 318, 262, "Gefühlt", Sky.deg(d.cur?.feels), 36, fit: 130); field(s, 162, 332, "Taupunkt", Sky.deg(l.dew), 32, fit: 118); field(s, 304, 332, "0°-Grenze", d.cur?.zero.map { "\(Int(($0 / 100).rounded()) * 100) m" } ?? "?", 32, fit: 126)
    }
    private func air(_ s: Canvas, _ d: Data, _ n: Date) {
        title(s, "Luft", y: 108, fit: 176); guard let a = d.air, let q = a.aqi else { s.text(233, 226, busy ? "Luftdaten kommen …" : airOut ? "Luftdienst schweigt" : "Keine Luftdaten", 32, C.sub, 400, fit: 330); return }
        let c = [rgb(70, 190, 150), rgb(120, 200, 90), rgb(245, 205, 40), rgb(235, 100, 60), rgb(190, 50, 80), rgb(130, 50, 140)], b = Sky.band(q); dial(s, c, at: q / 120); s.text(233, 184, Sky.bands[b], 46, mix(c[b], C.white, 0.25), 600, fit: 280); s.text(233, 218, "Luftindex \(Sky.whole(q))", 25, C.sub, 400)
        for (i, x) in [("Feinstaub", a.pm25), ("Ozon", a.o3), ("NO₂", a.no2)].enumerated() { field(s, 233 + CGFloat(i - 1) * 112, 254, x.0, x.1.map { "\(Sky.whole($0))" } ?? "?", 30, fit: 104) }
        if let l = Sky.flying(a) { if l.isEmpty { s.text(233, 340, "Keine Pollen in der Luft", 26, C.white, 500, fit: 300) } else { s.text(233, 326, "Pollen", 23, C.sub, 400); s.text(233, 356, "\(l[0].name) \(Sky.loads[l[0].load])", 28, [C.green, C.acc, C.red, C.red][l[0].load], 600, fit: 280); if l.count > 1 { s.text(233, 386, l.dropFirst().prefix(2).map { "\($0.name) \(Sky.loads[$0.load])" }.joined(separator: ", "), 22, C.sub, 400, fit: 280) } } } else { s.text(233, 340, "Pollen: keine Angaben", 25, C.sub, 400, fit: 300) }
    }
    private func station(_ s: Canvas, _ d: Data, _ n: Date) {
        title(s, "Station"); guard let x = d.near(n) else { s.text(233, 176, busy ? "Station wird gesucht …" : stationOut ? "Station antwortet nicht" : "Keine in der Nähe", 32, C.white, 600, fit: 380); s.para("Alle Werte sind berechnet, nicht gemessen.", 27, C.sub, y: 226, lh: 36); credit(s, nil); return }
        s.text(233, 112, x.name, 34, C.white, 600, fit: 262); s.text(233, 144, "\(Sky.one(x.km < 10 ? (x.km * 10).rounded() / 10 : x.km.rounded())) km weg, auf \(Int(x.high)) m", 24, C.sub, 400, fit: 390)
        field(s, 138, 186, "Temperatur", x.c.map { Sky.one($0) + "°" } ?? "?", 42, fit: 150); field(s, 328, 186, "Feuchte", x.hum.map { "\(Sky.whole($0)) %" } ?? "?", 42, fit: 150)
        s.text(138, 268, "Wind km/h", 22, C.sub, 400); if let w = x.ws { if let a = x.wd { arrow(s, 98, 296, 18, from: a, C.acc) }; s.text(150, 310, "\(Sky.whole(w))", 42, fit: 80) } else { s.text(138, 310, "?", 42) }; field(s, 328, 268, "Regen in 1 h", x.hour.map { Sky.one($0) + " mm" } ?? "?", 38, fit: 150); credit(s, "gemessen um \(d.clock(x.at.timeIntervalSince1970)), MeteoSchweiz")
    }
    /// The licences (CC BY 4.0) ask for the names of the sources.
    private func credit(_ s: Canvas, _ station: String?) { if let station { s.text(233, 348, station, 23, C.white, 400, fit: 360) }; s.text(233, 378, "Vorhersage: Open-Meteo", 22, C.sub, 400, fit: 330); s.text(233, 404, "Luft: Copernicus CAMS", 22, C.sub, 400, fit: 280) }

    private func list(_ s: Canvas) {
        struct R { var name: String, sub: String, right = "", on = false, emoji = "", id: Int?, act: () -> Void }
        func say(_ p: Spot, _ i: Int?) -> R { let k = Self.kept(p); return R(name: p.name, sub: p.region, right: k.map { -$0.at.timeIntervalSinceNow < 3600 ? "\($0.now)°".replacingOccurrences(of: "-", with: "−") : "" } ?? "", on: place?.key == p.key, id: i) { [self] in go(p, chosen: true); page = .now } }
        var l: [R]; let head: String
        if !choice.isEmpty { head = "Welcher Ort?"; l = choice.map { p in R(name: p.name, sub: p.region, id: nil) { [self] in pick(p) } } }
        else if towns { head = "Neuer Ort"; l = Sky.towns.map { p in R(name: p.name, sub: p.region, on: spots.contains { $0.key == p.key }, id: nil) { [self] in take(p, keep: true, nil) } } }
        else { head = "Orte"; let h = Self.kept(nil); l = [R(name: "Hier", sub: h?.town ?? "wo das Ei ist", right: h.map { -$0.at.timeIntervalSinceNow < 3600 ? "\($0.now)°".replacingOccurrences(of: "-", with: "−") : "" } ?? "", on: place == nil, emoji: "📍", id: 0) { [self] in go(nil, chosen: true); page = .now }] + spots.enumerated().map { say($1, $0 + 1) } + [R(name: "Neuer Ort", sub: "«Füge Bern hinzu»", emoji: "➕", id: nil) { [self] in towns = true; row = 0 }] }
        row = min(row, max(0, (l.count - 1) / 4)); s.text(233, 74, head, 26, C.sub, 500)
        for (k, x) in l.dropFirst(row * 4).prefix(4).enumerated() {
            let y = 138 + CGFloat(k) * 69, in0: CGFloat = [90, 48, 46, 70][k]; if x.on { s.rect(in0 - 8, y - 32, 474 - in0, y + 32, C.dark, 28) }; let tx = x.emoji.isEmpty ? in0 + 12 : in0 + 54; if !x.emoji.isEmpty { s.emo(in0 + 28, y, x.emoji, 34) }
            let wide = 466 - in0 - 14 - tx - (x.right.isEmpty ? 0 : 64); s.text(tx, y - 1, x.name, 30, C.white, 600, .left, fit: wide); s.text(tx, y + 24, x.sub, 22, C.sub, 400, .left, fit: wide); if !x.right.isEmpty { s.text(466 - in0 - 14, y + 11, x.right, 30, C.white, 500, .right) }
            s.hit(CGRect(x: 36, y: y - 34, width: 394, height: 68), id: x.id, x.act)
        }
        if l.count > 4 { s.text(233, 410, "\(row + 1) von \((l.count + 3) / 4)", 22, C.sub, 400) }
    }

    /// A filled example for the study list and the picture tests: an invented April day, without any request.
    static func sample(_ e: Egg) -> Weather {
        let w = Weather(e), now = Date(), c = Calendar.current, t0 = c.startOfDay(for: now).timeIntervalSince1970; var d = Data(); d.at = now; d.zone = c.timeZone.identifier; d.high = 412; d.code = 2; d.now = 14
        func bell(_ h: Double, _ m: Double, _ w: Double) -> Double { exp(-pow((h - m) / w, 2)) }
        d.hrs = (0..<168).map { i in let h = Double(i % 24), k = i / 24, wet = bell(Double(i), 41, 3) + bell(Double(i), 90, 5); return Hour(t: t0 + Double(i) * 3600, c: 7 + Double(k % 3) + 9 * bell(h, 15, 5), mm: wet < 0.1 ? 0 : (wet * 24).rounded() / 10, pr: min(95, 5 + 90 * wet), sn: 0, cl: min(100, 30 + 70 * wet), vi: 32000 - 20000 * wet, ws: 9 + 9 * bell(h, 15, 4), wd: 225 + Double(k) * 12, wg: 18 + 20 * bell(h, 15, 4), uv: 5.2 * bell(h, 13, 2.6), hp: 1016 - Double(i) * 0.15, w: wet > 0.3 ? 61 : 2) }
        d.week = (0..<7).map { k in let x = d.hrs![(k * 24)..<(k * 24 + 24)]; return Day(t: t0 + Double(k) * 86400, lo: x.compactMap(\.c).min(), hi: x.compactMap(\.c).max(), mm: x.compactMap(\.mm).reduce(0, +), pr: x.compactMap(\.pr).max(), sn: 0, uv: 5.2, ws: 18, wd: 225 + Double(k) * 12, wg: 38, sun: k % 3 == 1 ? 7200 : 30600, up: t0 + Double(k) * 86400 + 23400, down: t0 + Double(k) * 86400 + 72600, w: x.contains { $0.w == 61 } ? 61 : 2) }; d.days = d.week!.map { [Sky.whole($0.lo), Sky.whole($0.hi), $0.w!] }
        d.cur = Now(t: now.timeIntervalSince1970, c: 14.2, feels: 12.6, hum: 58, dew: 6.1, mm: 0, cl: 40, vi: 24000, ws: 14, wd: 232, wg: 31, uv: 4.3, hp: 1014.6, zero: 2400); let n = d.next(16, now); d.hours = []; d.temps = []; d.rain = []; for k in 1...4 { d.hours.append(String(format: "%02d", d.hour(n[k * 3].t))); d.temps.append(Sky.whole(n[k * 3].c)); d.rain!.append(Sky.whole(n[(k * 3 - 3)..<(k * 3)].compactMap(\.pr).max())) }
        d.seen = Seen(id: "SMA", name: "Zürich / Fluntern", km: 1.7, high: 556, at: now.addingTimeInterval(-420), fits: true, c: 13.4, hum: 55, dew: 4.6, hp: 1014.9, ws: 15.5, wd: 218, wg: 29, mm: 0, hour: 0); d.air = Air(at: now, aqi: 34, pm10: 14, pm25: 8, no2: 17, o3: 82, pollen: ["alder": 3, "birch": 96, "grass": 22, "mugwort": 0, "ragweed": 0])
        w.first = false; w.d = d; return w
    }

    /// The place in "Wetter in Basel", or nil.
    static func place(_ t: String) -> String? { WeatherAsk.place(t) }
}

import UIKit
import EventKit
import CoreImage.CIFilterBuiltins
import CryptoKit
import MapKit

@MainActor enum Catalog {
    static let all: [Entry] = [
        Entry(id: "calls", name: "Anrufe", emoji: "📞", group: "Alltag", words: ["anrufe", "telefon", "anruf"]) { Contacts($0) },
        Entry(id: "weather", name: "Wetter", emoji: "🌤️", group: "Alltag", words: ["wetter", "regnet", "temperatur"]) { Weather($0) },
        Entry(id: "calendar", name: "Kalender", emoji: "📅", group: "Alltag", words: ["kalender", "termine", "termin"]) { Agenda($0) },
        Entry(id: "tasks", name: "Aufgaben", emoji: "✅", group: "Alltag", words: ["aufgaben", "todo"]) { Tasks($0) },
        Entry(id: "timer", name: "Timer", emoji: "⏱️", group: "Alltag", words: ["timer"]) { TimerApp($0) },
        Entry(id: "alarm", name: "Wecker", emoji: "⏰", group: "Alltag", words: ["wecker"]) { AlarmApp($0) },
        Entry(id: "reminder", name: "Erinnern", emoji: "🔔", group: "Alltag", words: ["erinnerungen", "erinnerung"]) { Reminder($0) },
        Entry(id: "food", name: "Einkauf", emoji: "🛒", group: "Alltag", words: ["einkauf", "einkaufsliste", "foodally", "food ally"]) { FoodList($0) },
        Entry(id: "tenor", name: "Tenor", emoji: "📰", group: "Lesen", words: ["nachrichten", "news", "tenor"]) { TenorWheel($0) },
        Entry(id: "web", name: "Web", emoji: "🌐", group: "Lesen", words: ["web", "internet", "browser"]) { WebStart($0) },
        Entry(id: "book", name: "Buch", emoji: "📚", group: "Lesen", words: ["buch", "lesen"]) { Reader($0) },
        Entry(id: "audiobook", name: "Hörbuch", emoji: "📖", group: "Hören", words: ["hörbuch"]) { AudioBook($0) },
        Entry(id: "podcast", name: "Podcast", emoji: "🎙️", group: "Hören", words: ["podcast"]) { Podcast($0) },
        Entry(id: "radio", name: "Radio", emoji: "📻", group: "Hören", words: ["radio"]) { Radio($0) },
        Entry(id: "music", name: "Musik", emoji: "🎵", group: "Hören", words: ["musik", "spotify"]) { Remote($0) },
        Entry(id: "volume", name: "Lauter", emoji: "🔊", group: "Hören", words: ["lautstärke", "lauter", "leiser"]) { Volume($0) },
        Entry(id: "noise", name: "Rauschen", emoji: "🌧️", group: "Hören", words: ["rauschen", "regen geräusch", "einschlafen"]) { Noise($0) },
        Entry(id: "memo", name: "Memo", emoji: "🎤", group: "Notizen", words: ["memo", "aufnahme", "sprachnotiz"]) { Memo($0) },
        Entry(id: "sketch", name: "Skizze", emoji: "✏️", group: "Notizen", words: ["skizze", "zeichnen", "notizen"]) { Sketch($0) },
        Entry(id: "mati", name: "MATI", emoji: "🧩", group: "Notizen", words: ["mati", "marti", "board"]) { MatiBoard($0) },
        Entry(id: "calc", name: "Rechner", emoji: "🧮", group: "Werkzeug", words: ["rechner", "taschenrechner"]) { Calc($0) },
        Entry(id: "metronome", name: "Metronom", emoji: "🥁", group: "Werkzeug", words: ["metronom"]) { Metronome($0) },
        Entry(id: "tuner", name: "Stimmen", emoji: "🎸", group: "Werkzeug", words: ["stimmgerät", "gitarre"]) { Tuner($0) },
        Entry(id: "auth", name: "Codes", emoji: "🔑", group: "Werkzeug", words: ["codes", "code", "authenticator", "authy", "2fa", "zwei faktor"]) { Auth($0) },
        Entry(id: "ticket", name: "Tickets", emoji: "🎟️", group: "Unterwegs", words: ["tickets", "ticket", "billett"]) { Ticket($0) },
        Entry(id: "departures", name: "Abfahrt", emoji: "🚉", group: "Unterwegs", words: ["abfahrten", "abfahrt", "zug", "tram", "bus", "bahnhof"]) { Departures($0) },
        Entry(id: "directions", name: "Weg", emoji: "🧭", group: "Unterwegs", words: ["weg", "wegweiser", "navigation"]) { Directions($0) },
        Entry(id: "where", name: "Ort", emoji: "📍", group: "Unterwegs", words: ["standort", "ortung", "position"]) { Where($0) },
        Entry(id: "ride", name: "Taxi", emoji: "🚕", group: "Unterwegs", words: ["taxi", "uber"]) { Ride($0) },
        Entry(id: "hotspot", name: "Hotspot", emoji: "📶", group: "Unterwegs", words: ["hotspot"]) { Hotspot($0) },
        Entry(id: "bank", name: "Banky", emoji: "🦉", group: "Mehr", words: ["banky", "geld", "ausgaben"]) { BankMonth($0) },
        Entry(id: "shop", name: "Verkäuferlis", emoji: "🧁", group: "Mehr", words: ["verkäuferlis"]) { ShopGame($0) },
        Entry(id: "chess", name: "Schach", emoji: "♟️", group: "Mehr", words: ["schach"]) { Chess($0) },
    ]
    /// Nothing behind these but a drawing: the study list still shows them, the menu does not.
    static let studyOnly: Set<String> = ["ride", "hotspot"]
    static func allowed(_ e: Entry, _ g: Guardian) -> Bool { !g.on || !((e.id == "bank" && g.money) || (e.id == "auth" && g.money) || (e.id == "calls" && g.calls)) }
}

extension Egg {
    /// Routes what was said: first the phrases that need no AI, then the programs by name, then a question.
    private func may(_ id: String) -> Bool { let ok = Catalog.all.first { $0.id == id }.map { Catalog.allowed($0, guardian) } ?? true; if !ok { note("Gesperrt") }; return ok }
    func command(_ text: String) {
        let t = text.lowercased(), w = Words.list(t); func has(_ s: String...) -> Bool { s.contains { t.contains($0) } }
        if let p = Shop.wish(text) { let a = ShopGame(self); open(a, id: "shop"); a.choose(p.place, p.sells); return }
        if has("wo bin ich", "wo sind wir", "wo bist du") { open("where"); return }
        if let g = Body.wish(text) { let a = Where(self); open(a, id: "where"); a.zoom.fly(g); return }
        if has("erinner"), Words.when(text) != nil { let a = Reminder(self); open(a, id: "reminder"); a.heard(text); return }
        if has("weck"), Words.time(t) != nil { let a = AlarmApp(self); open(a, id: "alarm"); a.heard(text); return }
        if has("timer", "stell"), Words.duration(t) != nil { let a = TimerApp(self); open(a, id: "timer"); a.heard(text); return }
        if let s = Words.sum(text) { open(CalcVoice(self, s), id: "calc"); return }
        if world(text, t) { return }
        if has("was kostet", "preis von", "preis für"), let q = t.firstMatch(of: /(?:was kostet|preis von|preis für) (?:die |der |das |ein |eine |einen )?(.+)/).map({ String($0.1).trimmingCharacters(in: .punctuationCharacters) }) { let p = Food.match(q).first ?? Product(name: q.prefix(1).uppercased() + q.dropFirst(), emoji: Food.emoji(q), unit: "", cat: 7, code: "", base: 0); open(FoodPrice(self, p), id: "food"); return }
        if has("aktion") { let q = w.filter { !["aktion", "aktionen", "zeig", "mir", "gibt", "es", "bei", "für", "auf", "der", "die", "welche"].contains($0) }.joined(separator: " "); open(FoodPromos(self, q), id: "food"); return }
        if has("wir brauchen", "einkaufsliste", "auf die liste") { let a = FoodList(self); open(a, id: "food"); a.heard(text); return }
        if t.hasPrefix("aufgabe ") || has("neue aufgabe") { let a = Tasks(self); open(a, id: "tasks"); a.heard(text); return }
        if has("code", "authy", "2fa") { let l = Codes.said(text); if !l.isEmpty { guard may("auth") else { return }; let a = Auth(self); open(a, id: "auth"); a.show(l); return } }
        if t.hasPrefix("ruf") || has("anrufen") { guard may("calls") else { return }; let a = Contacts(self); open(a, id: "calls"); a.heard(text); return }
        if has("nachrichten", "news", "tenor"), TenorWheel.aloud(t + " ") { let a = TenorWheel(self); open(a, id: "tenor"); if let k = TenorFeed.editions.firstIndex(where: { $0.words.contains { t.contains($0) } }) { TenorFeed.which = k }; a.listen(); return }
        if w.count <= 5, let e = Catalog.all.first(where: { $0.words.contains { k in w.contains(k) || (k.contains(" ") && t.contains(k)) } }) { open(e.id); return }
        if has("wie ist das wetter", "wie wird das wetter", "regnet es", "wie warm", "wie kalt") { open("weather"); return }
        let a = Answer(self, text); open(a, id: "ask")
    }
    /// Phrases that a public source answers better than an AI.
    private func world(_ text: String, _ t: String) -> Bool {
        if t.contains("wetter") || t.contains("regnet es"), let p = Weather.place(text) { open(Weather(self, in: p), id: "weather"); return true }
        if let m = Money.said(text) { open(Money(self, m.0, m.1, m.2), id: "calc"); return true }
        if t.contains("schulferien") || t.contains("feiertag") || t.firstMatch(of: /wann (?:sind|beginnen) .*ferien/) != nil { let h = Holidays(self); h.school = !t.contains("feiertag"); h.pick(text); open(h, id: "calendar"); return true }
        if let m = text.firstMatch(of: /(?i)(?:wie komme ich|verbindung|zug|fahrt|bus|weg)\b(?:.*?\bvon\s+(.+?))?\s+(?:nach|bis|zum|zur)\s+(.+)/) { let d = Directions(self); open(d, id: "directions"); d.heard("\(m.1.map { "von \($0) " } ?? "")nach \(m.2)"); return true }
        return false
    }
}

// ---------------------------------------------------------------- home, menu, answers
final class Home: App {
    override var fps: Double { 1 }
    var next1: String?
    override func open() { let e = Agenda.next(); next1 = e.map { "\(clockText($0.0)) \($0.1)" } }
    override func draw(_ s: Canvas) {
        let n = Date(); s.text(233, 112, dayText2(n), 28, C.acc, 500, fit: 264)
        s.text(233, 240, clockText(n), 118)
        let d = egg.clock.list.filter { $0.on }.min { $0.date < $1.date }
        if let d, d.date.timeIntervalSinceNow < 86400 { s.text(233, 296, d.kind == .timer ? "Timer \(span(d.date.timeIntervalSinceNow))" : "\(clockText(d.date)) \(d.title)", 28, C.sub, 400, fit: 380) } else if let next1 { s.text(233, 296, next1, 28, C.sub, 400, fit: 380) }
        s.talk(egg.worn ? 346 : 356, up: egg.worn)
        egg.status(s)
        s.tabs(back: .none)
    }
    private func dayText2(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = "EEEE, d. MMMM"; return f.string(from: d) }
    override func next() { egg.menu() }
    override func back() -> Bool { true }
    /// Holding left on the start picture goes back to where one was.
    override var nameBack: String { egg.lastID == nil ? "" : "Zuletzt" }
    override func holdBack() { if let i = egg.lastID { egg.open(i) } }
    override func press() { egg.note("Halten und sprechen") }
    override func more(_ i: Int?) -> More { let n = Date(); return More(title: "Zitro", acts: [Act("🌙", "Sperren") { [egg] in egg.sleep() }, Act("⏱️", "5 Minuten") { [egg] in TimerApp(egg).start(300, "Timer"); egg.note("Timer läuft") }, Act("🌤️", "Wetter") { [egg] in egg.open("weather") }], text: "Es ist \(clockText(n).replacingOccurrences(of: ":", with: " Uhr ")), \(dayText2(n)). \(next1 ?? "")") }
}

final class Launcher: App {
    var page = 0
    private var list: [Entry] {
        let ok = Catalog.all.filter { Catalog.allowed($0, egg.guardian) && !(Egg.testing ? [] : Catalog.studyOnly).contains($0.id) && !hidden.contains($0.id) }, mine = front.compactMap { f in ok.first { $0.id == f } }
        let fav = mine + ok.filter { (egg.often[$0.id] ?? 0) > 0 && !front.contains($0.id) }.sorted { egg.often[$0.id]! > egg.often[$1.id]! }.prefix(max(0, 8 - mine.count)); firstIsOften = fav.count >= 8 || !mine.isEmpty
        return firstIsOften ? fav.prefix(8) + ok : ok
    }
    private var firstIsOften = false
    /// Chosen by a long touch on a field: always on the first page, or not in the menu at all (voice still opens it).
    private var front: [String] { get { Store.get("front", []) } set { Store.set("front", newValue); page = 0 } }
    private var hidden: [String] { get { Store.get("hidden", []) } set { Store.set("hidden", newValue); page = 0 } }
    override var nameNext: String { "Start" }
    override func more(_ i: Int?) -> More {
        let l = list, back = hidden.isEmpty ? [] : [Act("👁️", "Alle zeigen") { [self] in hidden = [] }]; guard let i, i < l.count else { return More(title: "Menü", acts: back, common: false) }; let e = l[i], on = front.contains(e.id)
        return More(title: e.name, acts: [Act("▶️", "Öffnen") { [egg] in egg.open(e.id) }, Act("⭐", on ? "Nicht vorn" : "Nach vorn") { [self] in front = on ? front.filter { $0 != e.id } : Array((front + [e.id]).suffix(8)) }, Act("🙈", "Ausblenden") { [self] in hidden += [e.id] }] + back, common: false) }
    private var pages: Int { (list.count + 7) / 8 }
    override func draw(_ s: Canvas) {
        let all = list, l = Array(all.dropFirst(page * 8).prefix(8)), w = 45.0; page = min(page, max(0, pages - 1))
        for i in 0..<8 {
            let a = Double(i) * w; guard i < l.count else { s.sector(92, 232, a - w / 2, a + w / 2, rgb(20, 21, 24)); continue }
            let e = l[i]; s.sector(92, 232, a - w / 2, a + w / 2, C.dark, id: page * 8 + i) { [egg] in egg.open(e.id) }
            let p = at(168, a); s.emo(p.x, p.y - 12, e.emoji, 50); s.text(p.x, p.y + 38, e.name, 21, C.white, 500, fit: 104)
        }
        s.text(233, 228, firstIsOften && page == 0 ? "Oft" : l.first?.group ?? "", 32, C.white, 600, fit: 160)
        for i in 0..<pages { s.dot(233 + (CGFloat(i) - CGFloat(pages - 1) / 2) * 18, 258, 5, i == page ? C.white : C.grey) }
        s.hit(233, 233, 88) { [self] in next() }
    }
    override func next() { page = (page + 1) % pages }
    override func back() -> Bool { if page > 0 { page -= 1; return true }; return false }
    override func holdNext() { egg.home() }
    override func swipe(_ dx: Int, _ dy: Int) { page = (page + (dx + dy < 0 ? 1 : pages - 1)) % pages }
}

final class Answer: App {
    var q: String, a = "", about = "", page = 0, pic: UIImage?, pics: [UIImage] = []; private var pages = 1
    init(_ e: Egg, _ q: String, about: String = "", answer: String = "") { self.q = q; self.about = about; a = answer; super.init(e) }
    override var fps: Double { a.isEmpty ? 12 : 4 }
    override func open() { if a.isEmpty { load() } }
    private func load() { let q = q, before = egg.before(egg.spoke ?? Date()); run { [self] in a = ""; page = 0; let t = try await egg.ask(q, about: about, pics: pics, before: before); if egg.hasAI { egg.remember(about.isEmpty ? q : "\(about.prefix(1500))\n\nFrage: \(q)", t) }; guard q == self.q else { return }; a = t; egg.motor.buzz([0.06]); egg.tell(t) } }
    override func draw(_ s: Canvas) {
        let top: CGFloat = pic == nil ? 104 : 184
        if let pic { s.dot(233, 89, 55, C.paper); s.cg.saveGState(); s.cg.addEllipse(in: CGRect(x: 178, y: 34, width: 110, height: 110)); s.cg.clip(); s.image(pic, CGRect(x: 178, y: 34, width: 110, height: 110)); s.cg.restoreGState() }
        s.text(233, top, "«\(q)»", 25, C.sub, 400, fit: 300)
        if a.isEmpty { for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 30, 250, 7 + 4 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }
        else {
            let all = Canvas.wrap(a, 32, y: top + 54, margin: 36, lh: 42, column: 330), fit = Int((390 - top - 54) / 42) + 1; pages = max(1, (all.count + fit - 1) / fit); page = min(page, pages - 1)
            for (i, l) in all.dropFirst(page * fit).prefix(fit).enumerated() { s.text(233, top + 54 + CGFloat(i) * 42, l.0, 32, C.white, 400) }
        }
        s.tabs(next: pages > 1)
    }
    override func next() { page = (page + 1) % max(1, pages) }
    override func swipe(_ dx: Int, _ dy: Int) { page = min(pages - 1, max(0, page - (dy == 0 ? dx : dy))) }
    override func press() { egg.sound.speaking ? egg.sound.stopTalk() : egg.tell(a) }
    override func heard(_ t: String) { if about.isEmpty { egg.command(t) } else { q = t; load() } }
    override func close() { egg.sound.stopTalk() }
}

// ---------------------------------------------------------------- weather, calendar, tasks
final class Weather: App {
    struct Data: Codable { var town = "Zürich", now = 6, code = 2, hours: [String] = ["12", "15", "18", "21"], temps = [7, 8, 5, 3], days: [[Int]] = [], at = Date.distantPast; var rain: [Int]? }
    var d: Data?, detail = false
    /// A place that was said; nil: here.
    private var place: String?
    init(_ e: Egg, in p: String? = nil) { place = p; super.init(e) }
    override func open() { if place == nil { d = d ?? Store.get("weather", nil as Data?) }; if Egg.testing { return }; if d == nil || -d!.at.timeIntervalSinceNow > 900 { load() } }
    private func load() {
        run { [self] in
            var l = CLLocation(), town: String?; let want = place
            if let want { let j = try await egg.net.json("https://geocoding-api.open-meteo.com/v1/search?count=1&language=de&name=\(want.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 200); guard let r = (j["results"] as? [[String: Any]])?.first, let a = r["latitude"] as? Double, let o = r["longitude"] as? Double else { place = nil; if d == nil { load() }; throw EggError.empty }; l = CLLocation(latitude: a, longitude: o); town = r["name"] as? String } else { l = await egg.place.here() }
            let la = (l.coordinate.latitude * 100).rounded() / 100, lo = (l.coordinate.longitude * 100).rounded() / 100
            let j = try await egg.net.json("https://api.open-meteo.com/v1/forecast?latitude=\(la)&longitude=\(lo)&current=temperature_2m,weather_code&hourly=temperature_2m,precipitation_probability&daily=weather_code,temperature_2m_min,temperature_2m_max&timezone=auto&forecast_days=5")
            var n = Data(); let c = j["current"] as? [String: Any], h = (j["hourly"] as? [String: Any])?["temperature_2m"] as? [Double] ?? [], y = j["daily"] as? [String: Any]
            n.now = Int((c?["temperature_2m"] as? Double ?? 0).rounded()); n.code = c?["weather_code"] as? Int ?? 0; let hr = Int((c?["time"] as? String ?? "").dropFirst(11).prefix(2)) ?? Calendar.current.component(.hour, from: Date()), wet = (j["hourly"] as? [String: Any])?["precipitation_probability"] as? [Int] ?? []; n.rain = (1...4).map { hr + $0 * 3 }.map { i in i < wet.count ? wet[max(0, i - 2)...i].max() ?? 0 : 0 }
            n.hours = []; n.temps = []; for k in 1...4 { let i = hr + k * 3; if i < h.count { n.hours.append(String(format: "%02d", i % 24)); n.temps.append(Int(h[i].rounded())) } }
            let lo5 = y?["temperature_2m_min"] as? [Double] ?? [], hi5 = y?["temperature_2m_max"] as? [Double] ?? [], c5 = y?["weather_code"] as? [Int] ?? []
            n.days = zip(zip(lo5, hi5), c5).map { [Int($0.0.rounded()), Int($0.1.rounded()), $1] }; n.at = Date()
            if let town { n.town = town } else { n.town = await Weather.town(l) }; guard want == place else { return }; d = n; if want == nil { Store.set("weather", n) }
        }
    }
    static func town(_ l: CLLocation) async -> String { (try? await MKReverseGeocodingRequest(location: l)?.mapItems.first?.addressRepresentations?.cityName) ?? "Hier" }
    static func icon(_ c: Int) -> String { switch c { case 0: "☀️"; case 1: "🌤️"; case 2: "⛅"; case 3: "☁️"; case 45, 48: "🌫️"; case 51...57: "🌦️"; case 61...67, 80...82: "🌧️"; case 71...77, 85, 86: "🌨️"; default: "⛈️" } }
    static func word(_ c: Int) -> String { switch c { case 0: "klar"; case 1, 2: "teils sonnig"; case 3: "bewölkt"; case 45, 48: "Nebel"; case 51...57: "Niesel"; case 61...67, 80...82: "Regen"; case 71...77, 85, 86: "Schnee"; default: "Gewitter" } }
    override func draw(_ s: Canvas) {
        guard let d else { s.text(233, 240, "Wetter kommt …", 32, C.sub, 400); s.tabs(); return }
        s.text(233, 88, d.town, 28, C.sub, 400)
        if detail {
            for (i, x) in d.days.prefix(4).enumerated() { let y = 150 + CGFloat(i) * 64, day = Calendar.current.date(byAdding: .day, value: i, to: d.at)!; s.text(72, y + 11, i == 0 ? "Heute" : String(dayText(day).prefix(i == 1 ? 6 : 2)), 32, C.white, 500, .left, fit: 110); s.emo(226, y, Weather.icon(x[2]), 44); s.text(320, y + 11, "\(x[0])°", 32, C.sub, 400, .right); s.text(400, y + 11, "\(x[1])°", 32, C.white, 600, .right) }
        } else {
            s.emo(160, 176, Weather.icon(d.code), 110); s.text(318, 222, "\(d.now)°", 100)
            for (i, h) in d.hours.enumerated() { let x = 233 + (CGFloat(i) - 1.5) * 78; s.text(x, 294, h, 24, C.sub, 400); s.text(x, 334, "\(d.temps[i])°", 34, C.white, 500); if let r = d.rain, i < r.count, r[i] >= 20 { s.text(x, 364, "\(r[i]) %", 21, C.blue, 500) } }
            if -d.at.timeIntervalSinceNow > 3600 { s.text(233, 396, "Stand \(clockText(d.at))", 22, C.acc, 400) }
        }
        s.tabs()
    }
    override func next() { detail.toggle() }
    override func swipe(_ dx: Int, _ dy: Int) { detail.toggle() }
    override func more(_ i: Int?) -> More { More(title: d?.town ?? "Wetter", acts: [Act("🔄", "Neu laden") { [self] in load() }, Act("📅", detail ? "Heute" : "Nächste Tage") { [self] in detail.toggle() }] + (place == nil ? [] : [Act("📍", "Hier") { [self] in place = nil; load() }]), text: d.map(speech)) }
    private func speech(_ d: Data) -> String {
        var t = "In \(d.town) sind es \(d.now) Grad, \(Weather.word(d.code))."; if let r = d.rain, let i = r.firstIndex(where: { $0 >= 40 }), i < d.hours.count { t += " Bis \(Int(d.hours[i]) ?? 0) Uhr kommt mit \(r[i]) Prozent Regen oder Schnee." } else if d.rain != nil { t += " Es bleibt voraussichtlich trocken." }
        if d.days.count > 1 { t += " Morgen \(d.days[1][0]) bis \(d.days[1][1]) Grad, \(Weather.word(d.days[1][2]))." }; return t }
    override func press() { if let d { egg.sound.say(speech(d)) } }
    /// The place in "Wetter in Basel", or nil.
    static func place(_ t: String) -> String? { t.firstMatch(of: /(?i)\b(?:in|für|von)\s+(?:der\s+|dem\s+)?([\p{L}][\p{L}\-. ]+)/).map { String($0.1).replacingOccurrences(of: "(?i) (heute|morgen|aus|jetzt|gerade).*$", with: "", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " .?!")) } }
    override func heard(_ t: String) { let l = t.lowercased(); if l.contains("morgen") || l.contains("tage") || l.contains("woche") { detail = true }; if let p = Self.place(t) { place = p; load() } else if Words.list(t).count <= 2, !["heute", "morgen", "woche", "hier", "wetter"].contains(where: { l.contains($0) }) { place = t; load() } else if l.contains("hier") { place = nil; load() } else if !detail { egg.command(t) } }
}

final class Agenda: App {
    static let db = EKEventStore(); var rows: [(Date, String, Bool)] = [], page = 0, demo = false, problem = ""
    static func next() -> (Date, String)? {
        guard !Egg.testing, EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return nil }
        let e = db.events(matching: db.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(86400), calendars: nil)).filter { !$0.isAllDay && $0.startDate > Date() }.min { $0.startDate < $1.startDate }; return e.map { ($0.startDate, $0.title ?? "Termin") }
    }
    override func open() {
        if demo || Egg.testing { return }
        Task {
            guard (try? await Agenda.db.requestFullAccessToEvents()) == true else { problem = "Kalender nicht erlaubt"; return }
            let p = Agenda.db.predicateForEvents(withStart: Date(), end: Date().addingTimeInterval(7 * 86400), calendars: nil)
            rows = Agenda.db.events(matching: p).sorted { $0.startDate < $1.startDate }.prefix(30).map { ($0.startDate, $0.title ?? "Termin", $0.isAllDay) }; egg.dirty = true
        }
    }
    override func draw(_ s: Canvas) {
        let r = rows.dropFirst(page * 3).prefix(3)
        s.text(233, 84, r.first.map { dayText($0.0) } ?? "Nächste 7 Tage", 28, C.acc, 500)
        if r.isEmpty { s.text(233, 240, problem.isEmpty ? "Keine Termine" : problem, 34, C.white, 500, fit: 390) }
        for (i, e) in r.enumerated() {
            let y = 165 + CGFloat(i) * 78, same = Calendar.current.isDate(e.0, inSameDayAs: r.first!.0)
            s.mark(CGRect(x: 40, y: y - 44, width: 386, height: 76), page * 3 + i); s.text(62, y, e.2 ? "ganz" : same ? clockText(e.0) : String(dayText(e.0).prefix(2)), 30, C.sub, 400, .left); s.text(152, y, e.1, 34, C.white, 500, .left, fit: 262); if i < 2 { s.rect(62, y + 26, 404, y + 27.5, C.dark) }
        }
        s.tabs()
    }
    override func more(_ i: Int?) -> More {
        let free = [Act("🎉", "Feiertage") { [egg] in egg.open(Holidays(egg)) }, Act("🏖️", "Schulferien") { [egg] in let h = Holidays(egg); h.school = true; egg.open(h) }]
        guard let i, i < rows.count else { return More(title: "Kalender", acts: free) }; let e = rows[i]
        func bell(_ mins: Double, _ n: String) -> Act { Act("🔔", n) { [egg] in let d = e.0.addingTimeInterval(-mins * 60); guard d > Date() else { egg.note("Zu spät dafür"); return }; egg.clock.allow(); egg.clock.list.append(Due(kind: .reminder, title: e.1, date: d)); egg.note("Erinnert um \(clockText(d))") } }
        return More(title: e.1, acts: e.2 ? [] : [bell(30, "30 min vorher"), bell(120, "2 h vorher")], text: "\(dayText(e.0, short: false)), \(e.2 ? "" : clockText(e.0) + ", ")\(e.1)") }
    override func next() { if (page + 1) * 3 < rows.count { page += 1 } else { page = 0; if !demo, !Egg.testing { egg.open(Holidays(egg)) } } }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { if (page + 1) * 3 < rows.count { page += 1 } } else { page = max(0, page - 1) } }
    override func press() { egg.sound.say(rows.isEmpty ? "Keine Termine." : rows.dropFirst(page * 3).prefix(3).map { "\(clockText($0.0)) \($0.1)" }.joined(separator: ". ")) }
}

struct Item: Codable, Equatable { var t: String, done = false }
final class Tasks: App {
    var list: [Item] = Store.get("tasks", []), page = 0, demo = false
    private func save() { if !demo { Store.set("tasks", list) } }
    override func draw(_ s: Canvas) {
        s.text(233, 78, "Aufgaben", 26, C.sub, 400); let first = list.firstIndex { !$0.done }
        if list.isEmpty { s.para("Halte den Knopf und sag, was zu tun ist.", 32, C.white, y: 210) }
        for (k, i) in (page * 3..<min(list.count, page * 3 + 3)).enumerated() {
            let y = 170 + CGFloat(k) * 80, x = list[i]; if i == first { s.rect(40, y - 36, 426, y + 36, C.dark, 36) }
            s.tick(82, y, 22, x.done); s.text(120, y + 11, x.t, 33, x.done ? C.sub : C.white, x.done ? 400 : 500, .left, fit: 286)
            s.hit(CGRect(x: 40, y: y - 38, width: 386, height: 76), id: i) { [self] in list[i].done.toggle(); save(); egg.motor.buzz([0.05]) }
        }
        s.tabs()
    }
    override func more(_ i: Int?) -> More {
        guard let i, i < list.count else { return More(title: "Aufgaben", text: list.filter { !$0.done }.map(\.t).joined(separator: ". ")) }; let x = list[i]
        return More(title: x.t, acts: [Act("🗑️", "Löschen") { [self] in list.remove(at: i); page = 0; save() }, Act("⬆️", "Nach oben") { [self] in list.insert(list.remove(at: i), at: 0); page = 0; save() }, Act("🔔", "Morgen um 8") { [egg] in let c = Calendar.current, d = c.date(bySettingHour: 8, minute: 0, second: 0, of: c.date(byAdding: .day, value: 1, to: Date())!)!; egg.clock.allow(); egg.clock.list.append(Due(kind: .reminder, title: x.t, date: d)); egg.note("Erinnert morgen um 8") }], text: x.t) }
    override func next() { page = (page + 1) * 3 < list.count ? page + 1 : 0 }
    override func press() { if list.contains(where: \.done) { list.removeAll(where: \.done); page = 0; save(); egg.note("Erledigte entfernt") } }
    override func heard(_ t: String) {
        var x = t; for p in ["neue aufgabe ", "aufgabe "] where x.lowercased().hasPrefix(p) { x = String(x.dropFirst(p.count)) }
        list.insert(Item(t: x.prefix(1).uppercased() + x.dropFirst()), at: 0); page = 0; save(); egg.motor.buzz([0.05])
    }
}

// ---------------------------------------------------------------- timer, alarm, reminder
final class TimerApp: App {
    var mins = 5, which = 0, demo: Due?
    override var fps: Double { 4 }
    override var awake: Bool { !running.isEmpty }
    private var running: [Due] { demo.map { [$0] } ?? egg.clock.list.filter { $0.kind == .timer }.sorted { $0.date < $1.date } }
    func start(_ secs: Double, _ title: String) { egg.clock.allow(); egg.clock.list.append(Due(kind: .timer, title: title, date: Date().addingTimeInterval(secs), length: secs)); egg.motor.buzz([0.05]); which = 0 }
    override func draw(_ s: Canvas) {
        let r = running
        if r.isEmpty || which >= r.count {
            s.arc(223, 0, 360, C.dark, 26); s.arc(223, 0, CGFloat(mins) * 6, C.acc, 26); s.text(233, 124, "Timer", 28, C.sub, 400); s.text(233, 268, "\(mins)", 130); s.text(233, 310, mins == 1 ? "Minute" : "Minuten", 28, C.sub, 400); s.text(233, 366, "Knopf: Start", 28, C.acc, 500); s.tabs(next: false, back: .none); return
        }
        let d = r[which], left = d.date.timeIntervalSinceNow; s.ring(left / max(1, d.length)); s.text(233, 250, span(left), left >= 3600 ? 82 : 104); s.text(233, 306, d.title, 32, C.sub, 400, fit: 330)
        if r.count > 1 { s.text(233, 350, "\(which + 1) von \(r.count)", 24, C.sub, 400) }
        s.pill(233, 392, 150, 44, "Löschen", C.dark, 24) { [self] in egg.clock.list.removeAll { $0.id == d.id }; which = 0 }; s.tabs(a: false)
    }
    /// The ring is a dial: one minute per 6 degrees.
    override func drag(_ d: Drag) -> Bool {
        guard which >= running.count else { return false }; let p: CGPoint
        switch d { case .began(let q): guard hypot(q.x - 233, q.y - 233) > 165 else { return false }; p = q; case .moved(let q), .ended(let q): p = q }
        var a = atan2(p.x - 233, 233 - p.y) * 180 / .pi; if a < 0 { a += 360 }; let m = max(1, min(60, Int((a / 6).rounded()))); if m != mins, !(mins > 50 && m < 10), !(mins < 10 && m > 50) { mins = m; if m % 5 == 0 { egg.motor.buzz([0.03]) } }; return true
    }
    override func more(_ i: Int?) -> More {
        let r = running; guard which < r.count, demo == nil else { return More(title: "Timer", acts: [3, 5, 10, 15, 25, 45].map { m in Act("⏱️", "\(m) min") { [self] in start(Double(m) * 60, "Timer") } }, common: false) }; let id = r[which].id
        func add(_ m: Double) -> Act { Act(m > 0 ? "➕" : "➖", "\(Int(abs(m))) min") { [egg] in if let k = egg.clock.list.firstIndex(where: { $0.id == id }) { egg.clock.list[k].date = max(Date().addingTimeInterval(1), egg.clock.list[k].date.addingTimeInterval(m * 60)); egg.clock.list[k].length = max(60, egg.clock.list[k].length + m * 60) } } }
        return More(title: r[which].title, acts: [add(1), add(5), add(-1), Act("🗑️", "Löschen") { [self] in egg.clock.list.removeAll { $0.id == id }; which = 0 }], common: false) }
    override func next() { which = (which + 1) % (running.count + 1) }
    override func press() { if which >= running.count { start(Double(mins) * 60, "Timer") } }
    override func heard(_ t: String) {
        guard let s = Words.duration(t) else { egg.command(t); return }
        let drop: Set<String> = ["timer", "stelle", "stell", "einen", "auf", "für", "die", "den", "der", "das", "minuten", "minute", "stunden", "stunde", "sekunden", "halbe", "eine", "bitte", "starte", "setze", "von", "und", "anderthalb"]
        let n = Words.list(t).filter { !drop.contains($0) && Words.number($0) == nil }.joined(separator: " "); start(s, n.isEmpty ? "Timer" : n.prefix(1).uppercased() + n.dropFirst())
    }
}

final class AlarmApp: App {
    var i = 0, demo: Due?, edit = false
    private var all: [Due] { demo.map { [$0] } ?? egg.clock.list.filter { $0.kind == .alarm } }
    private func change(_ f: (inout Due) -> Void) { if demo != nil { f(&demo!); return }; let a = all; guard i < a.count, let k = egg.clock.list.firstIndex(where: { $0.id == a[i].id }) else { return }; f(&egg.clock.list[k]); let c = Calendar.current.dateComponents([.hour, .minute], from: egg.clock.list[k].date); egg.clock.list[k].date = Clock.next(c.hour!, c.minute!, days: egg.clock.list[k].days) }
    func add(_ h: Int, _ m: Int, _ days: [Int]) { egg.clock.allow(); egg.clock.list.append(Due(kind: .alarm, title: "Wecker", date: Clock.next(h, m, days: days), days: days)); i = all.count - 1; edit = false }
    override func draw(_ s: Canvas) {
        let a = all; if i >= a.count {
            s.text(233, 124, a.isEmpty ? "Kein Wecker" : "Neuer Wecker", 30, C.sub, 400); s.para("«Weck mich um 6:45»", 40, C.white, 600, y: 220, lh: 50); s.pill(233, 336, 170, 54, "07:00", C.dark) { [self] in add(7, 0, []) }; s.tabs(next: !a.isEmpty); return }
        let d = a[i]; s.text(233, 120, a.count > 1 ? "Wecker \(i + 1) von \(a.count)" : "Wecker", 26, C.sub, 400); s.text(233, 262, clockText(d.date), 112, d.on ? C.white : C.grey)
        if edit { for (x, t, m) in [(96.0, "−", -5), (370.0, "+", 5)] { s.text(x, 350, t, 64, C.white, 400); s.hit(x, 330, 50) { [self] in change { $0.date += Double(m * 60) } } }; s.text(233, 346, "5 Minuten", 26, C.sub, 400) }
        else {
            for (k, t) in "MDMDFSS".enumerated() { let x = 233 + CGFloat(k - 3) * 44, on = d.days.contains(k + 1); s.dot(x, 320, 18, on ? C.acc : C.dark); s.text(x, 329, String(t), 24, on ? C.ink : C.sub, 600)
                s.hit(CGRect(x: x - 22, y: 290, width: 44, height: 60)) { [self] in change { if on { $0.days.removeAll { $0 == k + 1 } } else { $0.days.append(k + 1) } } } }
            s.text(233, 382, d.on ? "an" : "aus", 26, d.on ? C.acc : C.sub, 500)
        }
        s.hit(CGRect(x: 80, y: 160, width: 306, height: 110)) { [self] in edit.toggle() }; s.tabs()
    }
    override func more(_ k: Int?) -> More {
        let a = all; guard i < a.count, demo == nil else { return More(title: "Wecker", acts: [6, 7, 8, 9].map { h in Act("⏰", "\(h) Uhr") { [self] in add(h, 0, []) } }, common: false) }; let d = a[i]
        return More(title: clockText(d.date), acts: [Act(d.on ? "🔕" : "🔔", d.on ? "Aus" : "An") { [self] in change { $0.on.toggle() } }, Act("💼", "Mo bis Fr") { [self] in change { $0.days = [1, 2, 3, 4, 5]; $0.on = true } }, Act("1️⃣", "Einmal") { [self] in change { $0.days = []; $0.on = true } }, Act("🗑️", "Löschen") { [self] in egg.clock.list.removeAll { $0.id == d.id }; i = 0 }], common: false) }
    override func next() { i = (i + 1) % (all.count + 1); edit = false }
    override func press() { if i < all.count { change { $0.on.toggle() } } }
    override func back() -> Bool { if edit { edit = false; return true }; return false }
    override func heard(_ t: String) {
        let l = t.lowercased(); if l.contains("lösch") { let a = all; if i < a.count { egg.clock.list.removeAll { $0.id == a[i].id }; i = 0; egg.note("Gelöscht") }; return }
        guard let (h, m) = Words.time(t) else { egg.command(t); return }; let names = ["montag", "dienstag", "mittwoch", "donnerstag", "freitag", "samstag", "sonntag"]
        add(h, m, l.contains("werktag") ? [1, 2, 3, 4, 5] : l.contains("wochenende") ? [6, 7] : l.contains("täglich") || l.contains("jeden tag") ? Array(1...7) : names.indices.filter { l.contains(names[$0]) }.map { $0 + 1 })
    }
}

final class Reminder: App {
    var draft: Due?, i = 0
    private var all: [Due] { egg.clock.list.filter { $0.kind == .reminder }.sorted { $0.date < $1.date } }
    override func draw(_ s: Canvas) {
        s.emo(233, 112, "⏰", 66)
        guard let d = draft ?? (i < all.count ? all[i] : nil) else { s.para("«Erinnere mich morgen um 7 an die Sporttasche»", 32, C.white, 500, y: 210); s.tabs(next: false); return }
        s.text(233, 212, d.title, 58, fit: 390); s.text(233, 268, "\(dayText(d.date)), \(clockText(d.date))", 36, C.acc, 500, fit: 390)
        if draft != nil { s.text(233, 326, "Stimmt das?", 28, C.sub, 400); s.pill(233, 368, 110, 50, "Ja", C.green) { [self] in keep() } } else { s.pill(233, 340, 160, 50, "Löschen", C.dark, 26) { [self] in egg.clock.list.removeAll { $0.id == d.id }; i = 0 } }
        s.tabs(next: draft == nil && all.count > 1, back: draft == nil ? .back : .cancel)
    }
    override func more(_ k: Int?) -> More {
        guard draft == nil, i < all.count else { let d = draft; return More(title: "Erinnern", acts: d == nil ? [Act("🔔", "In 1 Stunde") { [self] in heard("in 1 Stunde") }, Act("🌅", "Morgen um 7") { [self] in heard("morgen um 7 Uhr") }] : [Act("✅", "Stimmt") { [self] in keep() }, Act("⏭️", "1 Tag später") { [self] in draft?.date += 86400 }, Act("✖️", "Verwerfen") { [self] in draft = nil }], common: d != nil) }; let d = all[i]
        func later(_ s: Double, _ n: String) -> Act { Act("⏭️", n) { [egg] in if let k = egg.clock.list.firstIndex(where: { $0.id == d.id }) { egg.clock.list[k].date += s } } }
        return More(title: d.title, acts: [later(3600, "1 h später"), later(86400, "1 Tag später"), Act("🗑️", "Löschen") { [self] in egg.clock.list.removeAll { $0.id == d.id }; i = 0 }], text: "\(d.title), \(dayText(d.date, short: false)), \(clockText(d.date))") }
    private func keep() { if let d = draft { egg.clock.allow(); egg.clock.list.append(d); draft = nil; i = all.firstIndex { $0.id == d.id } ?? 0; egg.motor.buzz([0.05]) } }
    override func press() { keep() }
    override func back() -> Bool { if draft != nil { draft = nil; return true }; return false }
    override func next() { if !all.isEmpty { i = (i + 1) % all.count } }
    override func heard(_ t: String) { guard let (d, x) = Words.when(t) else { egg.note("Wann?"); return }; draft = Due(kind: .reminder, title: x.isEmpty ? "Erinnerung" : x.prefix(1).uppercased() + x.dropFirst(), date: d) }
}

// ---------------------------------------------------------------- on the way
final class Departures: App {
    struct Row { let line: String, to: String, at: Date, train: Bool }
    var stop = "", rows: [Row] = [], page = 0, demo = false, busy = false; private var near: [String] = [], loaded = Date.distantPast
    override func open() { if !demo, !Egg.testing { if !stop.isEmpty { load(); return }; let s = Store.get("stop", ""); find(s.isEmpty ? nil : s) } }
    override func tick() { if !demo, !busy, !stop.isEmpty, -loaded.timeIntervalSinceNow > 60, !Egg.testing { load() } }
    private func find(_ name: String?) {
        busy = true; run { [self] in defer { busy = false }
            let q: String; if let name { q = "query=\(name.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")" } else { let l = await egg.place.here(); q = "x=\((l.coordinate.latitude * 1000).rounded() / 1000)&y=\((l.coordinate.longitude * 1000).rounded() / 1000)" }
            let j = try await egg.net.json("https://transport.opendata.ch/v1/locations?type=station&\(q)", asText: 600)
            let l = (j["stations"] as? [[String: Any]] ?? []).filter { $0["id"] is String }.compactMap { $0["name"] as? String }; guard let n = l.first else { throw EggError.empty }; near = name == nil ? l : []; stop = n; try await fetch() }
    }
    private func load() { busy = true; loaded = Date(); run { [self] in defer { busy = false }; try await fetch() } }
    private func fetch() async throws {
        let j = try await egg.net.json("https://transport.opendata.ch/v1/stationboard?limit=12&station=\(stop.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")", asText: 1500)     // a server keeps only line, place and time
        rows = (j["stationboard"] as? [[String: Any]] ?? []).compactMap { b in
            guard let s = b["stop"] as? [String: Any], let t = s["departureTimestamp"] as? Double else { return nil }; let c = b["category"] as? String ?? "", n = b["number"] as? String ?? "", tram = ["T", "B", "BUS", "BAT", "NFB"].contains(c)
            var to = b["to"] as? String ?? ""; if let k = to.range(of: ", ") { to = String(to[k.upperBound...]) }
            return Row(line: tram ? n : c == "S" || c == "SN" ? c + n : "\(c) \(n)", to: to, at: Date(timeIntervalSince1970: t + (s["delay"] as? Double ?? 0) * 60), train: !tram) }.filter { $0.at > Date().addingTimeInterval(-30) }
        page = 0; loaded = Date()
    }
    override func draw(_ s: Canvas) {
        s.text(233, 104, stop.isEmpty ? "Haltestelle suchen …" : stop.components(separatedBy: ", ").last!, 28, C.sub, 400, fit: 280)
        for (i, r) in rows.dropFirst(page * 3).prefix(3).enumerated() { let y = 188 + CGFloat(i) * 78, m = Int(r.at.timeIntervalSinceNow / 60)
            s.mark(CGRect(x: 30, y: y - 50, width: 406, height: 78), page * 3 + i); s.rect(52, y - 34, 134, y + 12, r.train ? C.red : C.btn, 8); s.text(93, y, r.line, 28, C.white, 600, fit: 76); s.text(150, y, r.to, 34, C.white, 400, .left, fit: 190); s.text(414, y, m > 59 ? clockText(r.at) : "\(max(0, m))'", m > 59 ? 28 : 38, C.acc, 600, .right) }
        s.tabs()
    }
    override func next() { page = (page + 1) * 3 < rows.count ? page + 1 : 0 }
    override func swipe(_ dx: Int, _ dy: Int) { if dx + dy < 0 { next() } else { page = max(0, page - 1) } }
    override func more(_ i: Int?) -> More {
        let saved = Store.get("stop", ""), here = Act("📍", "Hier in der Nähe") { [self] in Store.set("stop", ""); find(nil) }, keep = Act("⭐", saved == stop ? "Nicht mehr" : "Immer zeigen") { [self] in Store.set("stop", saved == stop ? "" : stop); egg.note(saved == stop ? "Wieder nach Ort" : "Gemerkt") }
        // the towers are often off by more than the next stop: the others around are one step away
        let other = near.firstIndex(of: stop).map { k in near[(k + 1) % near.count] }.flatMap { n in n == stop ? nil : Act("⏭️", "Nächste") { [self] in stop = n; rows = []; load(); egg.note(n) } }
        guard let i, i < rows.count else { return More(title: stop.isEmpty ? "Abfahrt" : stop, acts: stop.isEmpty ? [here] : [keep, here] + (other.map { [$0] } ?? [])) }; let r = rows[i]
        return More(title: "\(r.line) \(r.to)", acts: [Act("🔔", "5 min vorher") { [egg] in let d = r.at.addingTimeInterval(-300); guard d > Date() else { egg.note("Fährt gleich"); return }; egg.clock.allow(); egg.clock.list.append(Due(kind: .reminder, title: "\(r.line) nach \(r.to)", date: d)); egg.note("Erinnert um \(clockText(d))") }, keep, here], text: "\(r.line) nach \(r.to), \(clockText(r.at)) ab \(stop)") }
    override func press() { if !stop.isEmpty, !demo { load() } else if !demo { find(nil) } }
    override func heard(_ t: String) { find(t.replacingOccurrences(of: "(?i)abfahrten |abfahrt |haltestelle |von |ab ", with: "", options: .regularExpression)) }
}

final class Directions: App {
    var steps: [(String, CLLocation)] = [], k = 0, goal = "", demo = false
    override var fps: Double { 10 }
    override var awake: Bool { !steps.isEmpty }
    override func open() { if egg.place.gps, !demo { egg.place.start(precise: true) } }
    override func close() { egg.place.stop() }
    /// Without GPS the egg cannot point the way, but it can look up trains and buses.
    struct Trip { let from: String, to: String, start: Date, end: Date, change: Int, lines: String }
    var trips: [Trip] = [], page = 0, busy = false
    static func trips(_ j: [String: Any]) -> [Trip] { (j["connections"] as? [[String: Any]] ?? []).compactMap { c in
        guard let f = c["from"] as? [String: Any], let t = c["to"] as? [String: Any], let a = f["departureTimestamp"] as? Double, let b = t["arrivalTimestamp"] as? Double else { return nil }; let n = { (s: [String: Any]) in (s["station"] as? [String: Any])?["name"] as? String ?? "" }
        return Trip(from: n(f), to: n(t), start: Date(timeIntervalSince1970: a), end: Date(timeIntervalSince1970: b), change: c["transfers"] as? Int ?? 0, lines: (c["products"] as? [String] ?? []).joined(separator: ", ")) } }
    private func connect(_ from: String?, _ to: String) {
        busy = true; run { [self] in defer { busy = false }; let e = { (s: String) in s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }; var a = from
            if a == nil { let l = await egg.place.here(), j = try await egg.net.json("https://transport.opendata.ch/v1/locations?type=station&x=\((l.coordinate.latitude * 1000).rounded() / 1000)&y=\((l.coordinate.longitude * 1000).rounded() / 1000)", asText: 400); a = (j["stations"] as? [[String: Any]])?.first { $0["id"] is String }?["name"] as? String }
            guard let a else { throw EggError.empty }; let l = Self.trips(try await egg.net.json("https://transport.opendata.ch/v1/connections?limit=6&from=\(e(a))&to=\(e(to))", asText: 900)); guard !l.isEmpty else { throw EggError.empty }; trips = l; page = 0; egg.motor.buzz([0.05]) }
    }
    private func list(_ s: Canvas) {
        s.text(233, 88, trips[0].to, 28, C.acc, 600, fit: 280); s.text(233, 118, "ab \(trips[0].from)", 22, C.sub, 400, fit: 320)
        for (i, t) in trips.dropFirst(page * 3).prefix(3).enumerated() { let y = 178 + CGFloat(i) * 76; s.mark(CGRect(x: 30, y: y - 44, width: 406, height: 74), page * 3 + i); s.text(56, y, "\(clockText(t.start)) – \(clockText(t.end))", 34, C.white, 600, .left); s.text(56, y + 28, t.lines, 21, C.sub, 400, .left, fit: 220); s.text(410, y, "\(Int(t.end.timeIntervalSince(t.start) / 60)) min", 27, C.acc, 600, .right); s.text(410, y + 28, t.change == 0 ? "direkt" : "\(t.change)× umsteigen", 20, C.sub, 400, .right); if i < 2 { s.rect(56, y + 42, 410, y + 43.5, C.dark) } }
        s.tabs(next: trips.count > 3) }
    override func next() { page = (page + 1) * 3 < trips.count ? page + 1 : 0 }
    override func press() { if let t = trips.dropFirst(page * 3).first { egg.sound.say("Um \(clockText(t.start)) ab \(t.from), an um \(clockText(t.end)), \(t.change == 0 ? "direkt" : "\(t.change) mal umsteigen").") } }
    override func more(_ i: Int?) -> More { guard let i, i < trips.count else { return More(title: "Weg") }; let t = trips[i]; return More(title: "\(clockText(t.start)) nach \(t.to)", acts: [Act("🔔", "10 min vorher") { [egg] in let d = t.start.addingTimeInterval(-600); guard d > Date() else { egg.note("Fährt gleich"); return }; egg.clock.allow(); egg.clock.list.append(Due(kind: .reminder, title: "Abfahrt nach \(t.to)", date: d)); egg.note("Erinnert um \(clockText(d))") }, Act("🔁", "Rückweg") { [self] in connect(t.to, t.from) }], text: "Ab \(t.from) \(clockText(t.start)), an \(t.to) \(clockText(t.end))") }
    override func draw(_ s: Canvas) {
        if !demo, !egg.place.gps { if !trips.isEmpty { list(s); return }; s.emo(233, 112, "🚆", 70); if busy { s.text(233, 230, "Verbindung suchen …", 32, C.sub, 400) } else { s.para("Halten und sagen: «nach Bern» oder «von Olten nach Chur»", 32, C.white, 500, y: 200); s.text(233, 344, "Start: Haltestelle in der Nähe,", 22, C.sub, 400); s.text(233, 372, "geschätzt aus Funkzellen", 22, C.sub, 400) }; s.tabs(next: false); return }
        if !demo, steps.isEmpty { s.emo(233, 130, "🧭", 70); s.para("Halte den Knopf und sag, wohin du willst.", 34, C.white, 500, y: 220); s.tabs(next: false); return }
        var ang: CGFloat = 0, dist = 120.0, text = "geradeaus"
        if !demo, let me = egg.place.last { let g = steps[k]; dist = me.distance(from: g.1); text = g.0; if dist < 15, k + 1 < steps.count { k += 1; egg.motor.buzz([0.2, 0.2]) }
            let a = me.coordinate, b = g.1.coordinate, dl = (b.longitude - a.longitude) * .pi / 180, p1 = a.latitude * .pi / 180, p2 = b.latitude * .pi / 180; ang = atan2(sin(dl) * cos(p2), cos(p1) * sin(p2) - sin(p1) * cos(p2) * cos(dl)) - (egg.place.heading ?? 0) * .pi / 180 }
        s.cg.saveGState(); s.cg.translateBy(x: 233, y: 179); s.cg.rotate(by: ang); s.cg.translateBy(x: -233, y: -179)
        s.poly([(233, 96), (166, 176), (212, 176), (212, 262), (254, 262), (254, 176), (300, 176)].map { CGPoint(x: $0.0, y: $0.1) }, C.acc); s.cg.restoreGState()
        s.text(233, 326, dist >= 1000 ? String(format: "%0.1f km", dist / 1000) : "\(Int(dist / 10) * 10) m", 62); s.text(233, 368, text, 28, C.sub, 400, fit: 330); s.tabs(next: false)
    }
    override func heard(_ t: String) {
        guard egg.place.gps else { let m = t.firstMatch(of: /(?i)^(?:.*?\bvon\s+(.+?)\s+)?(?:.*?\b)?(?:nach|bis|zum|zur)\s+(.+)$/); if let m { connect(m.1.map(String.init), String(m.2)) } else if Words.list(t).count <= 3 { connect(nil, t) } else { egg.command(t) }; return }
        run { [self] in
            try await egg.net.server(up: 300, down: 4000, think: 0.4); let q = t.replacingOccurrences(of: "(?i)^(weg )?(zum|zur|nach|zu) ", with: "", options: .regularExpression), r = MKLocalSearch.Request(); r.naturalLanguageQuery = q; if let l = egg.place.last { r.region = MKCoordinateRegion(center: l.coordinate, latitudinalMeters: 20000, longitudinalMeters: 20000) }
            guard let to = try await MKLocalSearch(request: r).start().mapItems.first else { throw EggError.empty }; let d = MKDirections.Request(); d.source = .forCurrentLocation(); d.destination = to; d.transportType = .walking
            guard let route = try await MKDirections(request: d).calculate().routes.first else { throw EggError.empty }
            steps = route.steps.filter { $0.distance > 0 }.map { let c = $0.polyline.points()[$0.polyline.pointCount - 1].coordinate; return ($0.instructions.isEmpty ? "geradeaus" : $0.instructions, CLLocation(latitude: c.latitude, longitude: c.longitude)) }; k = 0; goal = to.name ?? q; egg.note(goal) }
    }
}

final class Ride: App {
    var began: Date?; override var awake: Bool { began != nil }
    override func draw(_ s: Canvas) {
        guard let began else { s.emo(233, 130, "🚕", 90); s.text(233, 236, "Taxi hierher?", 44); s.text(233, 284, "Demo, es kommt keines", 26, C.acc, 500); s.pill(233, 344, 200, 56, "Bestellen", C.btn) { [self] in press() }; s.tabs(next: false); return }
        let left = max(0, 240 + began.timeIntervalSinceNow); s.ring(1 - left / 600); s.emo(233, 104, "🚕", 76); s.text(233, 214, left < 1 ? "Da!" : "\(Int((left / 60).rounded(.up))) min", 76); s.text(233, 264, "Weisser Kombi", 32, C.white, 500)
        s.rect(140, 288, 326, 334, C.white, 8); s.text(233, 323, "ZH 000 000", 30, C.ink, 600); s.text(233, 376, "Demo", 24, C.acc, 500); s.tabs(next: false, back: .cancel)
    }
    override func press() { if began == nil { began = Date(); egg.motor.buzz() } }
    override func back() -> Bool { if began != nil { began = nil; return true }; return false }
}

final class Hotspot: App {
    var on = false
    override func draw(_ s: Canvas) {
        let c = on ? C.acc : C.grey; for r in [30, 58, 86] as [CGFloat] { s.arc(r + 5, -45, 45, c, 11, centre: CGPoint(x: 233, y: 150)) }; s.dot(233, 150, 9, c)
        s.text(233, 222, "Zitro-Hotspot", 38); s.text(233, 262, on ? "1 Gerät verbunden" : "aus", 27, C.sub, 400); s.text(233, 326, "\(Int(egg.net.rate / 1000)) KB/s", 44, egg.net.rate < 200_000 ? C.red : C.green); s.text(233, 358, egg.net.rate < 200_000 ? "sehr langsam" : "brauchbar", 24, C.sub, 400)
        s.text(233, 398, "Demo", 22, C.acc, 500); s.tabs(next: false, back: on ? .cancel : .back)
    }
    override func press() { on.toggle() }
}

// ---------------------------------------------------------------- codes and tickets
struct Pass: Codable, Identifiable { var id = UUID(); var title: String, note: String, code: String; var kind: String?; var raw: Data? }
final class Ticket: App {
    var list: [Pass] = Store.get("passes", []), i = 0; private var cache: (UUID, [[Bool]])?
    override var awake: Bool { true }
/// The dark fields of the code, without the white edge.
    static func matrix(_ p: Pass) -> [[Bool]] {
        let d = p.raw ?? Data(p.code.utf8), out: CIImage?
        switch p.kind {
        case "aztec": let f = CIFilter.aztecCodeGenerator(); f.message = d; out = f.outputImage
        case "pdf417": let f = CIFilter.pdf417BarcodeGenerator(); f.message = d; out = f.outputImage
        case "code128": let f = CIFilter.code128BarcodeGenerator(); f.message = d; f.barcodeHeight = 30; out = f.outputImage
        default: let f = CIFilter.qrCodeGenerator(); f.message = d; f.correctionLevel = "M"; out = f.outputImage }
        guard let o = out, let c = CIContext().createCGImage(o, from: o.extent) else { return [] }
        let w = c.width, h = c.height; var b = [UInt8](repeating: 255, count: w * h); guard let g = CGContext(data: &b, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return [] }
        g.draw(c, in: CGRect(x: 0, y: 0, width: w, height: h)); let m = (0..<h).map { y in (0..<w).map { b[y * w + $0] < 128 } }, ys = m.indices.filter { m[$0].contains(true) }, xs = (0..<w).filter { x in m.contains { $0[x] } }
        guard let y0 = ys.first, let y1 = ys.last, let x0 = xs.first, let x1 = xs.last else { return [] }; return m[y0...y1].map { Array($0[x0...x1]) }
    }
    static func picture(_ p: Pass) -> CGImage? { let c = Canvas(); c.frame { s in s.rect(0, 0, 466, 466, C.white); paint(s, matrix(p)) }; return c.image() }
    static func paint(_ s: Canvas, _ m: [[Bool]]) {
        guard let w = m.first?.count else { return }; let h = m.count, q = floor(max(1, min(262 / CGFloat(h), 420 / hypot(CGFloat(w), CGFloat(h))))), x0 = (233 - CGFloat(w) * q / 2).rounded(), y0 = (233 - CGFloat(h) * q / 2).rounded()
        for (y, r) in m.enumerated() { for (x, v) in r.enumerated() where v { s.rect(x0 + CGFloat(x) * q, y0 + CGFloat(y) * q, x0 + CGFloat(x + 1) * q, y0 + CGFloat(y + 1) * q, C.black) } }
    }
    override func draw(_ s: Canvas) {
        if list.isEmpty, !Egg.testing, egg.openIsReal { s.emo(233, 130, "🎟️", 80); s.para("Noch kein Ticket. Zahnrad, Daten holen: Wallet-Datei, PDF oder Bild mit Code.", 30, C.white, y: 220); s.tabs(next: false); return }
        let p = i < list.count ? list[i] : Pass(title: "Hallenbad", note: "Demo, kein gültiges Ticket", code: "https://zitro.spot"); if cache?.0 != p.id && (cache == nil || !list.isEmpty) { cache = (p.id, Self.matrix(p)) }
        s.rect(0, 0, 466, 466, C.white); Self.paint(s, cache!.1)
        s.text(233, 72, p.title, 28, C.black, 600, fit: 260); s.text(233, 418, p.note, 24, rgb(70, 70, 70), 400, fit: 240)
    }
    override func next() { if !list.isEmpty { i = (i + 1) % list.count } }
    override func more(_ k: Int?) -> More { guard i < list.count else { return More(title: "Tickets", acts: [Act("🚆", "Abfahrten") { [egg] in egg.open("departures") }, Act("🏠", "Start") { [egg] in egg.home() }], common: false) }; let p = list[i]; return More(title: p.title, acts: list.count > 1 ? [Act("⬆️", "Zuerst") { [self] in list.insert(list.remove(at: i), at: 0); i = 0; Store.set("passes", list) }] : [], text: "\(p.title). \(p.note)", secret: true) }
}

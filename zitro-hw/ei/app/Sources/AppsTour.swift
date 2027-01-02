import UIKit
import MapKit

/// Sights along the way by car: the five best that are reached soon, all of them on a map, and a page for each. Wikipedia and Wikivoyage say what there is (Sources/TourData.swift).
final class Tour: App {
    override var shares: Bool { true }
    /// Only sentences that ask for sights; `heard` must understand every one of them, or the question would come back here for ever.
    static func takes(_ t: String) -> Bool {
        let w = Words.list(t), s = Set(w), l = w.joined(separator: " "); guard !w.isEmpty, w.count <= 14 else { return false }
        if !s.isDisjoint(with: ["nach", "wetter", "zug", "bus", "tram", "verbindung", "komme", "erinnere", "erinner", "timer", "wecker", "kostet", "konzert", "konzerte", "veranstaltung", "veranstaltungen", "anlass", "anlässe", "buch", "hörbuch", "hörspiel", "radio", "podcast", "musik", "spielen", "aufgabe", "einkaufsliste", "board", "öffnet", "schreib", "kaufen", "ausstellung", "ausstellungen", "vernissage", "festival", "fest", "markt", "flohmarkt", "theater", "kino", "film", "abend", "wochenende", "läuft", "los", "programm", "ticket", "tickets", "mail", "mails"]) { return false }
        if ["wo bin ich", "wo sind wir"].contains(where: l.contains) || l.hasPrefix("ruf") { return false }
        if w.contains(where: { $0.hasPrefix("sehenswürdigkeit") || $0.hasPrefix("ausflugsziel") || $0.hasPrefix("reiseführer") || $0 == "sightseeing" || $0 == "sehenswertes" }) { return true }
        if l.firstMatch(of: /\bwas (?:gibt es|gibts|kann man|können wir|kann ich)\b.*\b(?:sehen|anschauen|ansehen|entdecken|besichtigen)\b/) != nil { return true }
        if l.firstMatch(of: /^(?:zeig mir |such |such mir |gibt es )?(?:etwas|was) für (?:die |meine |unsere )?(?:kinder|familie)\b/) != nil { return true }
        let asks = !s.isDisjoint(with: ["zeig", "zeige", "such", "suche", "finde", "find", "gibt", "gibts", "welche", "welches"]), near = !s.isDisjoint(with: ["nähe", "hier", "umgebung", "gegend", "unterwegs"]); guard asks else { return false }
        return w.contains(where: clear.contains) || near && wish(w) != nil
    }
    /// Words that mean a sight by themselves. «See», «Park» or «Restaurant» only count with «in der Nähe».
    private static let clear: Set<String> = ["burg", "burgen", "schloss", "schlösser", "ruine", "ruinen", "museum", "museen", "kirchen", "kloster", "klöster", "aussichtspunkt", "aussichtspunkte", "aussichtsturm", "wasserfall", "wasserfälle", "tierpark", "tierparks", "zoo", "denkmäler"]
    static func wish(_ w: [String]) -> Set<String>? { let l = Set(TourRank.wishes.filter { !$0.words.isDisjoint(with: w) }.map(\.id)); return l.isEmpty ? nil : l }

    /// A filled example for the study list and the picture tests, without any request.
    static func sample(_ e: Egg) -> Tour {
        let t = Tour(e); guard Egg.testing else { return t }; t.demo = true; t.me = CLLocation(latitude: 47.39, longitude: 8.04); t.rough = true; t.asked = true
        t.five = [Sight(id: "Q1", name: "Schlössli Aarau", lat: 47.3934, lon: 8.0457, links: 6, kind: "burg", voy: true, town: "Aarau"), Sight(id: "Q2", name: "Ruine Schenkenberg", lat: 47.4416, lon: 8.1005, links: 6, kind: "ruine", voy: true), Sight(id: "Q3", name: "Schloss Lenzburg", lat: 47.3876, lon: 8.1855, links: 16, kind: "burg", voy: true, town: "Lenzburg", hours: "April bis Oktober, Di – So 10.00 – 17.00 Uhr"), Sight(id: "Q5", name: "Kloster Königsfelden", lat: 47.4786, lon: 8.2203, links: 13, kind: "kloster", town: "Windisch"), Sight(id: "Q4", name: "Hallwilersee", lat: 47.29, lon: 8.216, links: 27, kind: "see")]
        t.ways = ["Q1": Way(mins: 4, km: 1.2, guess: false), "Q2": Way(mins: 17, km: 11, gap: 420, guess: false), "Q3": Way(mins: 19, km: 13, guess: false), "Q4": Way(mins: 26, km: 21, guess: false), "Q5": Way(mins: 24, km: 19, guess: false)]
        t.stories["Q3"] = Story(text: "Das Schloss Lenzburg befindet sich oberhalb der Altstadt von Lenzburg im Kanton Aargau. Es zählt zu den ältesten und bedeutendsten Höhenburgen der Schweiz.", asked: true); return t
    }

    private(set) var five: [Sight] = [], ways: [String: Way] = [:], stories: [String: Story] = [:], area: Area?
    var page = 0                                    // 0 the list, 1 the map, then one for each sight
    /// What lies over the pages: the question what one likes, or the whole text of a sight.
    enum Sheet { case none, ask, read, source }
    var sheet = Sheet.none
    private(set) var me: CLLocation?, busy = "", wrong = "", rough = true, plan: Plan?; var demo = false
    private var asked: Bool { get { demo || Store.get("tourAsked", false) } set { if !demo { Store.set("tourAsked", newValue) } } }
    var wish: Set<String> = Store.get("tourWish", []) { didSet { if !demo { Store.set("tourWish", wish) } } }
    private(set) var far = false, kept = false, from = 0, text = 0, texts = 1
    private var chosen: CLLocation?, chosenAt = Date.distantPast, touched = Date.distantPast, polled = Date.distantPast, polling = false, started = false, work: Task<Void, Never>?, again = false, planFor = "", planning = false, planTried = Date.distantPast
    private let roads = TourWays()
    var keep: [Sight] { get { Store.get("tourKeep", []) } set { Store.set("tourKeep", newValue) } }

    init(_ e: Egg, asked a: Bool = false) { super.init(e); if a { asked = true } }
    override var fps: Double { !busy.isEmpty || planning ? 6 : egg.sound.speaking ? 4 : 2 }
    override var awake: Bool { calls || page > 0 && egg.sound.speaking }
    override var hints: [String] { five.map(\.name) + ["Burgen", "Museen", "Kirchen", "fahr mich hin", "erzähl mir mehr", "Ansagen ein"] }
    private var shown: [Sight] { kept ? Array(keep.dropFirst(from).prefix(5)) : five }
    /// The sight whose page is open.
    var open1: Sight? { page > 1 && page - 2 < shown.count ? shown[page - 2] : nil }

    // ---- where the car is
    override func open() { guard !demo else { return }; if !asked, !Egg.testing { sheet = .ask }; if area == nil { area = Self.areas().first }; track(true) }
    override func close() { track(false); egg.sound.stopTalk() }
    override func lock() { track(false) }
    private func track(_ on: Bool) {
        guard on != started, !Egg.testing, !demo else { return }; started = on; UIApplication.shared.isIdleTimerDisabled = on && calls
        if on { polled = .distantPast; if egg.place.gps { egg.place.start(precise: true) } } else { egg.place.stop() }
    }
    override func tick() {
        guard !Egg.testing, !demo else { return }; if !given { locate() }
        if page == 1, sheet == .none { chart() }; if let s = open1 { tell(s) }
    }
    /// The tests drive by themselves.
    var given = false
    /// The list was made while Apple gave no driving times.
    var patchy = false
    private func locate() {
        track(true); if egg.place.gps { rough = false; if let l = egg.place.last, -l.timestamp.timeIntervalSinceNow < 30, l.timestamp != me?.timestamp { moved(to: l) } else if me == nil, egg.place.denied { wrong = "Das iPhone gibt den Ort nicht frei." } }
        else if !polling, -polled.timeIntervalSinceNow > 180 {                  // without GPS the towers are asked every three minutes, and they tell no direction
            polling = true; polled = Date(); rough = true; Task { [weak self] in guard let self else { return }; let l = await egg.place.here(fresh: true); polling = false; guard started else { return }; if egg.place.denied { wrong = "Das iPhone gibt den Ort nicht frei." } else if egg.place.fix == nil { wrong = "Kein Netz, kein Ort." } else { moved(to: CLLocation(coordinate: l.coordinate, altitude: 0, horizontalAccuracy: l.horizontalAccuracy, verticalAccuracy: -1, timestamp: Date())) }; egg.dirty = true }
        }
    }
    /// Courses of the last minutes with their places: a side of the road is only named on a straight stretch.
    private var trail: [(CLLocation, Double)] = []
    /// Where the car is heading; nil while it stands or nobody knows.
    private(set) var course: Double?
    /// A new position. The list is chosen anew after 2.5 km, without GPS only when the move is greater than the uncertainty, and never while somebody reads it.
    func moved(to l: CLLocation, now: Date = Date()) {
        me = l; wrong = ""
        if l.speed > 4, l.course >= 0 { course = l.course; trail.append((l, l.course)); trail.removeAll { now.timeIntervalSince($0.0.timestamp) > 90 } } else if let t = trail.last?.0.timestamp, now.timeIntervalSince(t) > 90 { course = nil; trail = [] }
        if calls, let t = call(now) { say(t) }
        guard !kept, wants(l, now) else { return }; refresh()
    }
    private func wants(_ l: CLLocation, _ now: Date) -> Bool {
        guard let c = chosen else { return true }; let reading = page > 1 || sheet != .none || egg.sound.speaking || egg.listening || now.timeIntervalSince(touched) < 8
        if patchy, !reading, busy.isEmpty, now.timeIntervalSince(chosenAt) > 120 { return true }                                       // Apple had no time for us: once more
        return !reading && busy.isEmpty && now.timeIntervalSince(chosenAt) > 60 && l.distance(from: c) > max(2500, rough ? max(3000, l.horizontalAccuracy) : 0)
    }

    // ---- choosing
    private static func areas() -> [Area] { Vault.get("tour.json", []) }
    private static func store(_ a: Area) { Vault.set("tour.json", Array(([a] + areas().filter { $0.wide != a.wide || $0.place.distance(from: a.place) > 8000 }).prefix(6))) }
    /// What is known around the place is good for 10 km and a month; then the sources are asked again.
    func refresh(force: Bool = false) {
        guard !demo, let p = me else { polled = .distantPast; return }; if Egg.testing { patchy = false; choose(p) { TourRank.guess(p.distance(from: $0.place)) }; return }
        if !busy.isEmpty { again = true; return }; let wide = far; busy = "Sehenswertes suchen …"; wrong = ""
        work = Task { [self] in defer { busy = ""; egg.dirty = true; if again { again = false; refresh() } }
            func good(_ a: Area?) -> Bool { a.map { $0.wide == wide && $0.place.distance(from: p) < (wide ? 20_000 : 10_000) && -$0.at.timeIntervalSinceNow < ($0.part == true ? 900 : 30 * 86400) } ?? false }
            if force || !good(area) {
                if !force, let a = Self.areas().first(where: { good($0) }) { area = a }
                else { do { let a = try await TourData.load(p, wide: wide, egg); area = a; Self.store(a) } catch is CancellationError { return } catch {
                    // an old list still tells more than none, as long as it is about this region
                    if area.map({ $0.place.distance(from: p) < 30_000 }) != true { wrong = error.localizedDescription; five = []; chosen = p; chosenAt = Date(); return } } }
            }
            // the road is only asked for the dozen that could make it
            busy = "Fahrzeiten …"; let first = candidates(p); if first.isEmpty { patchy = false; choose(p) { _ in nil }; return }; let new = first.filter { stories[$0.id] == nil }; async let words = TourData.stories(new, egg); try? await egg.net.server(up: 500, down: 700, think: 0.2); let w = await roads.ways(p, first); patchy = roads.patchy
            if let m = try? await words { for (k, v) in m { stories[k] = v } }; if Task.isCancelled { return }; choose(p) { w[$0.id] }
        }
    }
    private func candidates(_ p: CLLocation) -> [Sight] {
        TourRank.best((area?.list ?? []).compactMap { s in let w = TourRank.guess(p.distance(from: s.place)); guard TourRank.fits(s, wish), far ? w.mins > 25 : w.mins < 50 else { return nil }; return (s, TourRank.score(s, w, from: p, course: course, wish: wish, far: far) + bonus(s)) }, 12, wish: wish, cost: 0.3)
    }
    /// Who is on the list stays there unless the newcomer is clearly better.
    private func bonus(_ s: Sight) -> Double { five.contains { $0.id == s.id } ? 0.35 : 0 }
    private func choose(_ p: CLLocation, _ way: (Sight) -> Way?) {
        var w: [String: Way] = [:]; let l = candidates(p).compactMap { s -> (Sight, Double)? in guard let x = way(s), x.gap < 6000 || s.kind == "see" else { return nil }; var y = x; if s.kind == "see" { y.gap = 0 }; w[s.id] = y; return (s, TourRank.score(s, y, from: p, course: course, wish: wish, far: far) + bonus(s)) }
        let was = page > 1 ? open1?.id : nil
        // two sights with one and the same article, a gorge and its bridge: the better one stands for both
        var texts = Set<String>(); let single = l.sorted { ($0.1, $0.0.id) > ($1.1, $1.0.id) }.filter { x in let t = stories[x.0.id]?.text ?? ""; return t.isEmpty || texts.insert(t).inserted }
        five = TourRank.best(single, 5, wish: wish).sorted { w[$0.id]!.mins < w[$1.id]!.mins }; ways = w; chosen = p; chosenAt = Date()
        if let was { page = five.firstIndex { $0.id == was }.map { $0 + 2 } ?? 0 }; egg.dirty = true
    }
    /// The interests changed: a new list at once.
    private func pick(_ w: Set<String>) { wish = w; asked = true; kept = false; page = 0; if demo { return }; if five.isEmpty || me != nil { five = []; refresh() } }

    // ---- words and pictures
    private func tell(_ s: Sight) {
        if stories[s.id]?.asked == true { return }; stories[s.id, default: Story()].asked = true; guard !Egg.testing, !demo else { return }
        Task { [weak self] in guard let self else { return }; defer { egg.dirty = true }; var y = stories[s.id] ?? Story()
            if y.text.isEmpty { do { if let n = s.art == nil ? try await TourData.abroad(s, egg) : try await TourData.stories([s], egg)[s.id] { y = n; y.asked = true } } catch { stories[s.id]?.asked = false; try? await Task.sleep(for: .seconds(5)); return }; stories[s.id] = y }
            if let f = y.file, y.pic == nil, let (i, c) = try? await TourData.picture(f, egg) { stories[s.id]?.pic = i; stories[s.id]?.credit = c; if stories.values.filter({ $0.pic != nil }).count > 12, let k = stories.first(where: { k, v in v.pic != nil && !shown.contains { $0.id == k } })?.key { stories[k] = nil } } }
    }
    /// What there is to read, from Wikipedia or the travel guide.
    private func words(_ s: Sight) -> String { let t = stories[s.id]?.text ?? ""; return t.isEmpty ? s.about ?? "" : t }

    /// Where these words come from. A sight without a German article has only the line of Wikidata.
    private func origin(_ s: Sight) -> String? { words(s).isEmpty || demo ? nil : stories[s.id]?.text.isEmpty != false ? "Wikivoyage, CC BY-SA 4.0" : s.art == nil && stories[s.id]?.tongue == "de" ? "Wikidata, CC0" : "Wikipedia, CC BY-SA 4.0" }

    // ---- where to
    private func way(_ s: Sight) -> Way? { if !kept, let w = ways[s.id] { return w }; return me.map { TourRank.guess($0.distance(from: s.place)) } }
    private static func km(_ v: Double) -> String { Where.far(v * 1000) }
    private func line(_ s: Sight) -> String { way(s).map { ($0.guess ? "≈ " : "") + "\(Int($0.mins.rounded())) min · \(Self.km($0.km))" } ?? "" }
    private func aloud(_ s: Sight) -> String { way(s).map { ($0.guess ? "ungefähr " : "") + "\(Int($0.mins.rounded())) Minuten mit dem Auto" } ?? "" }
    private(set) var drove = ""
    /// Apple's maps lead there: the egg itself has no navigation for cars.
    private func drive(_ s: Sight) {
        drove = s.id; egg.sound.stopTalk(); guard !Egg.testing else { return }; let m = MKMapItem(location: s.place, address: nil); m.name = s.name; m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
    private func remember(_ s: Sight) { if keep.contains(where: { $0.id == s.id }) { keep.removeAll { $0.id == s.id }; egg.note("Vergessen"); if kept { page = 0 } } else { keep = Array(([s] + keep).prefix(40)); egg.note("Gemerkt") }; egg.motor.buzz([0.04]) }
    private func read(_ s: Sight) {
        if egg.sound.speaking { egg.sound.stopTalk(); return }; let t = words(s), y = stories[s.id]; if y?.tongue ?? "de" != "de", !t.isEmpty { egg.sound.say(t, lang: y!.tongue); return }
        egg.sound.say((t.isEmpty ? named(s) + " " : "\(s.name). \(t) ") + aloud(s) + "." + (way(s).map { $0.gap > 500 } == true ? " Die Strasse endet vorher." : ""))
    }

    // ---- announcements on the way, off until wanted
    var calls: Bool { get { Store.get("tourCalls", false) } set { Store.set("tourCalls", newValue); if !Egg.testing { UIApplication.shared.isIdleTimerDisabled = newValue && started }; if !newValue { egg.sound.stopTalk() }; egg.note(newValue ? "Ansagen ein" : "Ansagen aus"); egg.dirty = true } }
    private var told: Set<String> = [], lastCall = Date.distantPast
    private func say(_ t: String) { egg.motor.buzz([0.05]); egg.sound.say(t); if egg.silent { egg.note(t) } }
    /// One good sight ahead, each only once and at least four minutes apart. «Rechts» only on a straight stretch: on a winding road the course of now says nothing about the side then.
    func call(_ now: Date) -> String? {
        guard let p = me, now.timeIntervalSince(lastCall) > 240, !egg.sound.speaking, !egg.listening, let l = area?.list else { return nil }
        guard let c = course, p.speed > 4 else {
            // no GPS: only that it is around here, when the list brought it up
            guard rough, let s = five.first(where: { !told.contains($0.id) && notable($0) }), chosen != nil else { return nil }; told.insert(s.id); lastCall = now; return "Ungefähr in dieser Gegend: " + named(s)
        }
        let straight = trail.count > 2 && trail.allSatisfy { abs(TourRank.turn(c, $0.1)) < 12 } && trail.first!.0.distance(from: p) > 600
        let ahead = l.compactMap { s -> (Sight, Double, Double)? in
            guard !told.contains(s.id), notable(s), TourRank.fits(s, wish) else { return nil }; let d = p.distance(from: s.place), a = TourRank.turn(c, TourRank.bearing(p, s.place)), along = d * cos(a * .pi / 180), side = d * sin(a * .pi / 180); let m = along / p.speed / 60
            return abs(side) < 2500 && m > 0.8 && m < (straight ? 5 : 3) ? (s, m, side) : nil }                 // on a bend wait a little: the side may become clear
        guard let (s, m, side) = ahead.max(by: { $0.0.links + ($0.0.voy ? 20 : 0) < $1.0.links + ($1.0.voy ? 20 : 0) }) else { return nil }; told.insert(s.id); lastCall = now
        let n = Int(m.rounded()), when = n <= 1 ? "In einer Minute" : "In \(n) Minuten"; return "\(when) \(straight && abs(side) > 150 ? side > 0 ? "rechts" : "links" : "in der Nähe"): " + named(s)
    }
    /// «Habsburg» needs no «Burg oder Schloss» after it.
    private func named(_ s: Sight) -> String { let n = s.name.lowercased(); return s.name + (TourRank.wishes.contains { $0.words.contains { $0.count > 3 && n.contains($0) } } || n.contains(s.type.name.lowercased()) || s.kind == "ort" ? "." : ", \(s.type.name).") }
    private func notable(_ s: Sight) -> Bool { (s.links >= 8 || s.voy && s.links >= 3) && !["berg", "see", "kraftwerk", "lokal"].contains(s.kind) }

    // ---- pages
    override func draw(_ s: Canvas) {
        if sheet == .ask { question(s); return }
        if let x = open1 { sheet == .read ? reading(s, x) : sheet == .source ? source(s, x) : card(s, x); return }
        page == 1 ? map(s) : list(s)
    }
    private func list(_ s: Canvas) {
        let l = shown; if l.isEmpty { nothing(s); return }
        s.text(233, egg.worn ? 66 : 54, kept ? "Gemerkt" : calls ? "Ansagen ein" : rough ? "ungefähr hier" : far ? "weiter weg" : "In der Nähe", 23, kept || calls ? C.acc : C.sub, 500, fit: 200); if calls { s.hit(CGRect(x: 133, y: 20, width: 200, height: 46)) { [self] in calls = false } }
        for (i, x) in l.enumerated() {
            let y = 112 + CGFloat(i) * 60 + (l.count < 5 ? CGFloat(5 - l.count) * 20 : 0), half = Self.room(y), left = 233 - half; s.emo(left + 24, y, x.type.emoji, 46)
            s.text(left + 58, y + 1, x.name, 31, C.white, 600, .left, fit: 2 * half - 60); s.text(left + 58, y + 26, line(x), 24, C.acc, 500, .left, fit: 2 * half - 60); s.hit(CGRect(x: left - 6, y: y - 32, width: 2 * half + 12, height: 60), id: i) { [self] in touched = Date(); page = i + 2 }
        }
        chip(s, l.count); s.tabs()
    }
    /// Half the width a row may use: inside the circle and, in the upper part, inside the marks of the buttons.
    private static func room(_ y: CGFloat) -> CGFloat { let d = max(abs(y - 22 - 233), abs(y + 27 - 233)), r: CGFloat = y < 150 ? 200 : 222; return min(188, sqrt(max(0, r * r - d * d))) }
    private func chip(_ s: Canvas, _ n: Int) {
        let t = wish.isEmpty ? "Alles" : TourRank.wishes.filter { wish.contains($0.id) }.map(\.name).joined(separator: ", "), w = min(210, Canvas.width(t, 25, 600) + 56)
        if kept { s.pill(233, 404, 150, 38, "Zurück", C.dark, 24) { [self] in kept = false }; return }
        s.rect(233 - w / 2, 385, 233 + w / 2, 423, C.btn, 19); let q = s.quiet; s.quiet = true; s.text(233 - 12, 413, t, 25, C.white, 600, fit: w - 50); s.quiet = q; s.tri(233 + w / 2 - 20, 404, 6, "down", C.white); s.hit(CGRect(x: 233 - w / 2 - 8, y: 378, width: w + 16, height: 50)) { [self] in sheet = .ask }
    }
    private func nothing(_ s: Canvas) {
        if kept { s.emo(233, 150, "⭐", 70); s.para("Noch nichts gemerkt", 32, C.white, 500, y: 250); chip(s, 0); s.tabs(next: false); return }
        s.emo(233, 130, "🏰", 76)
        if !wrong.isEmpty { s.para(wrong, 32, C.white, 500, y: 226); s.text(233, 330, "Knopf: nochmals", 26, C.sub, 400); s.tabs(next: false); return }
        if !busy.isEmpty || me == nil { s.text(233, 236, busy.isEmpty ? "Ort bestimmen …" : busy, 32, C.sub, 400, fit: 380); s.tabs(next: false); return }
        if patchy { s.para("Apple gibt gerade keine Fahrzeiten. Warte eine Minute.", 30, C.white, 500, y: 226); s.text(233, 330, "Knopf: nochmals", 26, C.sub, 400); s.tabs(next: false); return }
        s.para(wish.isEmpty ? "Hier kennen Wikipedia und Wikivoyage nichts, das mit dem Auto gut erreichbar ist." : "Davon gibt es hier nichts, das gut erreichbar ist.", 29, C.white, 500, y: 214, lh: 38, until: 340); chip(s, 0); s.tabs(next: false)
    }
    /// «Was interessiert dich?»: big buttons, several at once.
    private func question(_ s: Canvas) {
        s.text(233, 72, "Was magst du?", 27, C.white, 600, fit: 185)
        for (i, w) in TourRank.wishes.enumerated() { let x = 133 + CGFloat(i % 3) * 100, y = 137 + CGFloat(i / 3) * 84, on = draft.contains(w.id); s.rect(x - 47, y - 39, x + 47, y + 39, on ? C.btn : C.dark, 24); s.emo(x, y - 13, w.emoji, 38); s.text(x, y + 29, w.name, 22, C.white, 600, fit: 90); s.hit(CGRect(x: x - 50, y: y - 42, width: 100, height: 84), id: 100 + i) { [self] in draft.formSymmetricDifference([w.id]) } }
        s.pill(233, 383, 190, 46, draft.isEmpty ? "Alles zeigen" : "Zeigen", C.acc, 27, ink: C.ink) { [self] in done() }; s.tabs(next: false)
    }
    private var choice: Set<String>?
    private var draft: Set<String> { get { choice ?? wish } set { choice = newValue } }
    private func done() { let w = draft; choice = nil; sheet = .none; pick(w) }

    // ---- the map
    /// The middle of all and the scale at which all fit; one pixel in metres.
    private var frame: (CLLocationCoordinate2D, Double)? {
        let l = shown.map(\.place.coordinate) + (me.map { [$0.coordinate] } ?? []); guard let a = l.map(\.latitude).min(), let b = l.map(\.latitude).max(), let c = l.map(\.longitude).min(), let d = l.map(\.longitude).max() else { return nil }
        let m = CLLocationCoordinate2D(latitude: (a + b) / 2, longitude: (c + d) / 2), r = l.map { hypot(Self.offset(m, $0).0, Self.offset(m, $0).1) }.max()!; return (m, min(Plan.widest, max(4, r / 158)))
    }
    private static func offset(_ m: CLLocationCoordinate2D, _ p: CLLocationCoordinate2D) -> (Double, Double) { ((p.longitude - m.longitude) * 111_320 * cos(m.latitude * .pi / 180), (p.latitude - m.latitude) * 110_574) }
    /// A new map only for other sights, or when the own place has left the old one.
    private func chart() {
        guard let (m, k) = frame, !planning, -planTried.timeIntervalSinceNow > 12 || planFor != shown.map(\.id).joined() else { return }; let key = shown.map(\.id).joined()
        if let p = plan, planFor == key, me.map({ let o = Self.offset(.init(latitude: p.lat, longitude: p.lon), $0.coordinate); return hypot(o.0, o.1) < p.metres * 205 }) ?? true { return }
        planning = true; planTried = Date(); planFor = key; plan = nil; Task { [weak self] in let p = try? await Plan.make(m, metres: k); guard let self else { return }; defer { planning = false; egg.dirty = true }; guard let p else { return }
            do { try await egg.net.connect("zitro"); try await egg.net.pay(p.image.jpegData(compressionQuality: 0.7)?.count ?? 0) } catch { return }; if planFor == key { plan = p } }
    }
    /// Only for the tests.
    func lay(_ p: Plan) { plan = p; planFor = shown.map(\.id).joined() }
    private(set) var pins: [CGPoint] = []
    private func map(_ s: Canvas) {
        guard let (mid, scale) = frame else { nothing(s); return }; let c = plan.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) } ?? mid, k = plan?.metres ?? scale
        if let p = plan { s.image(p.image, CGRect(x: 233 - p.at.x, y: 233 - p.at.y, width: p.image.size.width, height: p.image.size.height)) } else { s.rect(0, 0, 466, 466, rgb(34, 40, 48)) }
        func pt(_ q: CLLocationCoordinate2D) -> CGPoint { let o = Self.offset(c, q), x = o.0 / k, y = o.1 / k, r = hypot(x, y), f = r > 186 ? 186 / r : 1; return CGPoint(x: 233 + x * f, y: 233 - y * f) }
        let true1 = shown.map { pt($0.place.coordinate) }, own = me.map { pt($0.coordinate) }; var l = true1
        // pins that cover each other move apart and keep a line to their place
        for _ in 0..<60 { for i in l.indices { for j in l.indices where j != i { let dx = l[i].x - l[j].x, dy = l[i].y - l[j].y, d = max(0.1, hypot(dx, dy)); if d < 48 { let a = d < 1 ? Double(i) * 1.3 : atan2(dy, dx), m = (48 - d) / 2; l[i].x += m * cos(a); l[i].y += m * sin(a) } }
            if let o = own { let dx = l[i].x - o.x, dy = l[i].y - o.y, d = hypot(dx, dy); if d < 34 { let a = d < 1 ? Double(i) * 1.3 : atan2(dy, dx); l[i].x += (34 - d) * cos(a); l[i].y += (34 - d) * sin(a) } }
            let r = hypot(l[i].x - 233, l[i].y - 233); if r > 188 { l[i].x = 233 + (l[i].x - 233) * 188 / r; l[i].y = 233 + (l[i].y - 233) * 188 / r } } }
        pins = l; for (i, p) in l.enumerated() where hypot(p.x - true1[i].x, p.y - true1[i].y) > 10 { s.line([true1[i], p], C.ink, 3); s.dot(true1[i], 5, C.ink) }
        if let o = own { if rough, let r = me.map({ max(0, $0.horizontalAccuracy) / k }), r > 15, r < 400 { s.dot(o, r, C.btn.withAlphaComponent(0.18)) }; s.dot(o, 14, C.white); s.dot(o, 10, C.btn) }
        for (i, p) in l.enumerated() { s.dot(p, 23, C.ink); s.dot(p, 21, C.acc); let q = s.quiet; s.quiet = true; s.text(p.x, p.y + 10, "\(i + 1)", 28, C.ink, 700); s.quiet = q; s.hit(p.x, p.y, 27, id: i) { [self] in touched = Date(); page = i + 2 } }
        if plan == nil { let t = planning || planTried == .distantPast ? "Karte kommt …" : "Keine Karte"; s.rect(143, 376, 323, 412, UIColor(white: 0, alpha: 0.7), 18); s.text(233, 402, t, 24, C.acc, 600) }; s.tabs()
    }

    // ---- one sight
    private func card(_ s: Canvas, _ x: Sight) {
        let y = stories[x.id], top: CGFloat = 196
        if let i = y?.pic { s.cg.saveGState(); s.cg.clip(to: CGRect(x: 0, y: 0, width: 466, height: top)); let z = max(466 / i.size.width, top / i.size.height), w = i.size.width * z, h = i.size.height * z; s.image(i, CGRect(x: 233 - w / 2, y: (top - h) * 0.4, width: w, height: h)); s.cg.restoreGState() }
        else { s.emo(233, 104, x.type.emoji, 104) }
        s.text(233, top + 42, x.name, 37, C.white, 700, fit: 420); s.text(233, top + 74, line(x).isEmpty ? x.type.name : line(x), 27, C.acc, 600, fit: 400)
        let t = words(x), w = way(x); let all = Canvas.wrap(t, 24, y: top + 106, margin: 24, lh: 30)
        if let w, w.gap > 500, x.kind != "see" { s.text(233, top + 106, "Strasse endet \(Where.far(w.gap)) davor", 24, C.white, 500, fit: 400); s.text(233, top + 136, "Antippen für den Text", 24, C.sub, 400) }
        else if t.isEmpty { s.text(233, top + 112, demo || y?.asked == true && y?.file == nil && y?.text.isEmpty != false ? x.type.name + (x.town.map { ", " + $0 } ?? "") : "Text kommt …", 25, C.sub, 400, fit: 400) }
        else { for (i, l) in all.prefix(2).enumerated() { s.text(233, l.1, i == 1 && all.count > 2 ? l.0 + " …" : l.0, 24, C.white, 400, fit: 428) } }
        s.hit(CGRect(x: 30, y: 30, width: 406, height: top + 120)) { [self] in sheet = .read; text = 0 }
        // whose words and whose picture these are: one touch away, as the licences ask
        if origin(x) != nil || y?.credit != nil { let q = CGPoint(x: 424, y: top - 26); s.dot(q, 17, UIColor(white: 0, alpha: 0.65)); s.dot(CGPoint(x: q.x, y: q.y - 7.5), 2.6, C.white); s.rect(q.x - 2.2, q.y - 2.5, q.x + 2.2, q.y + 9.5, C.white, 1.5); s.hit(q.x, q.y, 36) { [self] in touched = Date(); sheet = .source } }
        let has = keep.contains { $0.id == x.id }, b: [(String, UIColor, () -> Void)] = [(egg.sound.speaking ? "⏹️" : "🔊", C.dark, { [self] in read(x) }), ("🚗", C.btn, { [self] in drive(x) }), (has ? "🌟" : "⭐", has ? C.acc : C.dark, { [self] in remember(x) })]
        for (i, e) in b.enumerated() { let q = CGPoint(x: 233 + CGFloat(i - 1) * (egg.worn ? 80 : 100), y: i == 1 ? 384 : 374); s.dot(q, 35, e.1); s.emo(q.x, q.y, e.0, 38); s.hit(q.x, q.y, 42, e.2) }
        s.tabs()
    }
    private func sources(_ x: Sight) -> String { var l = [origin(x)].compactMap { $0 }; if x.voy, l.first?.hasPrefix("Wikivoyage") != true { l.append("Wikivoyage, CC BY-SA 4.0") }; return l.joined(separator: "; ") }
    private func source(_ s: Canvas, _ x: Sight) {
        s.text(233, 102, "Quellen", 26, C.sub, 500); var y: CGFloat = 158
        for (t, c) in [("Text", sources(x)), ("Bild", stories[x.id]?.credit.map { $0 + ", Wikimedia Commons" } ?? "")] where !c.isEmpty { s.text(233, y, t, 26, C.acc, 600); for l in Canvas.wrap(c, 28, y: 0, lh: 0, column: 350).prefix(3) { y += 37; s.text(233, y, l.0, 28, C.white, 400, fit: 380) }; y += 56 }
        s.hit(CGRect(x: 30, y: 110, width: 406, height: 270)) { [self] in sheet = .none }; s.tabs(next: false)
    }
    /// The whole text, then opening hours, price and where it all comes from.
    private func reading(_ s: Canvas, _ x: Sight) {
        let y = stories[x.id], t = words(x), wiki = y?.text.isEmpty == false; var parts: [(String, UIColor)] = []; if !t.isEmpty { parts.append((t, C.white)) }; if wiki, let a = x.about { parts.append((TourData.tidy(a, most: 300), C.white)) }
        if let h = x.hours { parts.append(("Offen laut Wikivoyage: " + h, C.acc)) }; if let p = x.price { parts.append(("Preis laut Wikivoyage: " + p, C.acc)) }; if t.isEmpty { parts.append(("Dazu gibt es keinen Text.", C.white)) }
        let from = sources(x); if !from.isEmpty || y?.credit != nil { parts.append(((from.isEmpty ? "" : "Text: \(from).") + (y?.credit.map { " Bild: \($0), Wikimedia Commons." } ?? ""), C.sub)) }
        let all = parts.flatMap { p in Canvas.wrap(p.0, 28, y: 0, lh: 0, column: 330).map { ($0.0, p.1) } }, n = 7; texts = max(1, (all.count + n - 1) / n); text = min(text, texts - 1)
        s.text(233, 102, x.name, 26, C.sub, 500, fit: 270); for (i, l) in all.dropFirst(text * n).prefix(n).enumerated() { s.text(233, 146 + CGFloat(i) * 37, l.0, 28, l.1, 400, fit: 340) }
        if texts > 1 { let q = s.quiet; s.quiet = true; s.text(233, 412, "\(text + 1)/\(texts)", 22, C.sub, 400); s.quiet = q }; s.tabs()
    }

    // ---- buttons and finger
    override func next() { touched = Date(); if sheet == .ask { return }; if sheet == .source { sheet = .none; return }; if sheet == .read { if text + 1 < texts { text += 1 } else { sheet = .none }; return }; turn(1) }
    private func turn(_ d: Int) { egg.sound.stopTalk(); let n = shown.count + 2; page = shown.isEmpty ? 0 : (page + d + n) % n }
    override func back() -> Bool {
        touched = Date(); if sheet == .ask { guard asked else { return false }; choice = nil; sheet = .none; return true }; if sheet == .read || sheet == .source { sheet = .none; return true }
        if page > 0 { egg.sound.stopTalk(); page = 0; return true }; if kept { kept = false; return true }; return false
    }
    override func press() {
        touched = Date(); if sheet == .ask { done(); return }; if let x = open1 { read(x); return }; if shown.isEmpty { if !wrong.isEmpty || me != nil { refresh(force: !wrong.isEmpty) }; return }
        if egg.sound.speaking { egg.sound.stopTalk() } else { egg.sound.say(gist ?? "") }
    }
    override func swipe(_ dx: Int, _ dy: Int) {
        touched = Date(); if sheet == .ask { return }; if sheet == .source { sheet = .none; return }; if sheet == .read { let t = text - (dy == 0 ? dx : dy); if t < 0 { sheet = .none } else { text = min(texts - 1, t) }; return }
        if dx != 0 { turn(-dx) } else if dy < 0, open1 != nil { sheet = .read; text = 0 } else if kept, page == 0 { from = max(0, min(max(0, (keep.count - 1) / 5 * 5), from - dy * 5)) }
    }
    override func more(_ i: Int?) -> More {
        touched = Date(); if let x = i.flatMap({ $0 < shown.count ? shown[$0] : nil }) ?? open1 { let has = keep.contains { $0.id == x.id }
            return More(title: x.name, acts: [Act("🚗", "Hinfahren") { [self] in drive(x) }, Act("⭐", has ? "Vergessen" : "Merken") { [self] in remember(x) }, Act("ℹ️", "Mehr lesen") { [self] in if let n = shown.firstIndex(where: { $0.id == x.id }) { page = n + 2; text = 0; sheet = .read } }], text: "\(x.name). \(words(x))") }
        return More(title: "Ausflug", acts: [Act("🔎", "Interessen") { [self] in sheet = .ask }, Act("📣", calls ? "Ansagen aus" : "Ansagen ein") { [self] in calls.toggle() }, Act("🧭", far ? "Näher" : "Weiter weg") { [self] in away(!far) }, Act("🔄", "Neu suchen") { [self] in kept = false; polled = .distantPast; refresh(force: true) }, Act("🌟", "Gemerkt") { [self] in show(kept: true) }, Act("🔊", "Vorlesen") { [self] in egg.sound.say(gist ?? "") }], common: false)
    }
    private func away(_ on: Bool) { far = on; kept = false; page = 0; five = []; refresh() }
    private func show(kept on: Bool) { kept = on; from = 0; page = 0; sheet = .none }
    override var gist: String? {
        if let x = open1 { return "\(x.name), \(aloud(x)). " + (TourData.sentences(words(x)).first ?? x.type.name + ".") }; let l = shown; if l.isEmpty { return busy.isEmpty ? wrong.isEmpty ? "Noch keine Liste." : wrong : "Ich suche noch." }
        return (kept ? "Gemerkt: " : rough ? "Ungefähr in der Nähe: " : "Mit dem Auto gleich erreicht: ") + l.map { x in x.name + (way(x).map { ", \(Int($0.mins.rounded())) Minuten" } ?? "") }.joined(separator: "; ") + "."
    }
    override var knows: String? {
        let l = shown; guard !l.isEmpty else { return nil }; let t = (open1.map { "Gerade offen: \($0.name).\n" } ?? "") + "Sehenswertes in der Nähe\(rough ? " (Ort nur ungefähr bekannt)" : ""), aus Wikipedia und Wikivoyage:\n" + l.enumerated().map { i, x in "\(i + 1). \(x.name), \(x.type.name)\(x.town.map { ", \($0)" } ?? ""), \(line(x)). \(words(x).prefix(450))" + (x.hours.map { " Offen (laut Wikivoyage): \($0)." } ?? "") + (x.price.map { " Preis: \($0)." } ?? "") }.joined(separator: "\n"); return String(t.prefix(3900))
    }

    // ---- voice
    private static let places = ["erste": 0, "ersten": 0, "zweite": 1, "zweiten": 1, "dritte": 2, "dritten": 2, "vierte": 3, "vierten": 3, "fünfte": 4, "fünften": 4]
    /// The sight that is meant: by number, by its name, or the one that is open.
    func meant(_ w: [String]) -> Int? {
        for (i, x) in w.enumerated() { if let n = Self.places[x], n < shown.count { return n }; if x == "nummer", i + 1 < w.count, let n = Words.number(w[i + 1]), n >= 1, Int(n) <= shown.count { return Int(n) - 1 } }
        let said = TourData.plainName(w.joined()); if let n = shown.firstIndex(where: { said.contains(TourData.plainName($0.name)) }) { return n }
        // «die Lenzburg» for «Schloss Lenzburg»: one word of the name that no other has
        let own = shown.map { Set(Words.list($0.name)).filter { (x: String) in x.count > 4 && !TourRank.wishes.contains { $0.words.contains(x) } } }, hit = own.indices.filter { i in !own[i].isDisjoint(with: w) }; return hit.count == 1 ? hit[0] : nil
    }
    override func heard(_ t: String) {
        touched = Date(); let w = Words.list(t), s = Set(w), l = w.joined(separator: " "), asking = ["wie", "wann", "warum", "wieso", "wer", "woher", "wem", "ist", "hat", "kann"].contains(w.first ?? ""); func has(_ x: String...) -> Bool { !s.isDisjoint(with: x) }
        if has("ansagen", "ansage", "bescheid") { calls = !has("aus", "stopp", "stop", "keine", "aufhören", "fertig", "nicht"); return }
        if w.count <= 3, has("stopp", "stop", "still", "ruhe", "leise", "halt") { if calls { calls = false } else { egg.sound.stopTalk() }; return }
        let n = meant(w), at = n ?? (page > 1 ? page - 2 : nil)
        if !asking, l.contains("fahr") && has("hin", "dahin", "dorthin", "zum", "zur", "zu") || has("hinfahren", "navigier", "navigiere", "navigation"), !shown.isEmpty { if let at { drive(shown[at]) } else { egg.sound.say("Welches? Sag zum Beispiel: das zweite.") }; return }
        if w.count <= 5, has("merken", "merk", "merke"), let at { remember(shown[at]); return }
        if !asking, l.firstMatch(of: /\b(?:erzähl|erzähle|lies|mehr)\b/) != nil, w.count <= 8, !shown.isEmpty { let i = at ?? 0; page = i + 2; sheet = .none; tell(shown[i]); egg.sound.stopTalk(); read(shown[i]); return }
        if let n, !asking, w.count <= 6 { page = n + 2; sheet = .none; return }
        if w.count <= 5, l.contains("weiter weg") || has("weiter", "entfernter") && w.count <= 2 { away(true); return }; if w.count <= 3, has("näher") { away(false); return }
        if w.count <= 4, has("karte") { page = 1; sheet = .none; return }; if w.count <= 4, has("liste", "zurück") { page = 0; sheet = .none; kept = false; return }; if w.count <= 4, has("gemerkt", "gemerkte", "gemerkten") { show(kept: true); return }; if w.count <= 3, has("interessen", "filter") { sheet = .ask; return }
        let mine = Self.takes(t); if !asking || mine, mine || w.count <= 4, let k = Self.wish(w) { sheet = .none; choice = nil; pick(w.first == "und" || has("auch", "dazu") ? wish.union(k) : k); return }
        if mine || w.count <= 3 && has("alles", "alle", "neu", "aktualisieren") { sheet = .none; choice = nil; pick([]); return }
        super.heard(t)
    }
    /// Only for the tests: a known region instead of a request.
    func know(_ a: Area) { area = a; asked = true }
}

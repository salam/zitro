import UIKit
import CoreLocation

/// What is on nearby: three questions about what one likes, then a short overview, a list in the order of how well things fit, and for each one
/// the calendar and the way to the seller's own checkout. What somebody likes, keeps or waves away stays on the device.
final class Events: App {
    override var shares: Bool { true }
    enum Stage: Equatable { case ask(Int), overview, list, detail, buy, asked, got, added(Bool) }
    static let kmChoices: [(Double, String)] = [(10, "10 km"), (25, "25 km"), (50, "50 km"), (400, "Schweiz")]
    static let pages: [[EventKind?]] = [[.music, .party, .stage, .art, .fair], [.kids, .food, .sport, .nature, nil]]      // nil: costs nothing

    private(set) var stage = Stage.overview { didSet { if stage == .overview || stage == .ask(0) { only = nil } } }
    /// A place on the map with several events: then the list holds only these.
    private var only: Set<String>?
    var taste: EventTaste = Store.get("eventTaste", EventTaste()) { didSet { if !demo { Store.set("eventTaste", taste) } } }
    private var asked: Bool = Store.get("eventAsked", false) { didSet { if !demo { Store.set("eventAsked", asked) } } }
    private(set) var kept: [Happening] = Vault.get("events-kept.json", []) { didSet { if !demo { Vault.set("events-kept.json", kept) } } }
    /// The entries this program wrote into the calendar, and under which identifier. What somebody else wrote there is not in here, and so never deleted.
    private(set) var dated: [String: String] = Store.get("eventDated", [:]) { didSet { if !demo { Store.set("eventDated", dated) } } }
    /// The checkout that was opened and not yet asked about; it survives a restart.
    private(set) var pending: Happening? = Vault.get("events-pending.json", nil as Happening?) { didSet { if !demo { Vault.set("events-pending.json", pending) } } }
    let feed = EventFeed()
    var demo = false, wish: EventWish?, place: String?                  // place: «im KiFF»
    private(set) var here = Place.zurich, town = "", rows: [Happening] = [], sel: Happening?, cursor = 0, page = 0, on = -1, justKept = false
    private var ready = false, aloud = false, shopping = false, started = false, hidden: Happening?, task: Task<Void, Never>?, more: [String: Int] = [:]
    lazy var planner: EventPlanner = demo || Egg.testing ? .pretend() : .real
    var shop: (URL, @escaping () -> Void) -> Bool = { EventCheckout.open($0, $1) }

    static func takes(_ t: String) -> Bool { EventWish.fits(t) }
    override var awake: Bool { shopping }                          // the seller's page lies over the egg; the question afterwards must still find it
    override var hints: [String] { ["Anlässe", "Konzert", "Wochenende", "Kinder", "merken", "Ticket", "in den Kalender"] + rows.prefix(8).map(\.title) }

    // ---- what the lists show
    var days: EventDays { wish?.days ?? taste.when.days(Date()) }
    var middle: CLLocation { wish?.at ?? here }
    var km: Double { wish?.town != nil ? 8 : taste.km }
    private var child: Bool { egg.guardian.on }
    /// Child protection: the page of an event often sells tickets too, so money and web both lock every page from outside.
    var canVisit: Bool { !(egg.guardian.on && (egg.guardian.money || egg.guardian.web)) }
    var region: String { wish?.town.map { "in \($0)" } ?? (taste.km >= 400 ? "in der ganzen Schweiz" : town.isEmpty ? "in deiner Nähe" : "um \(town), \(Int(taste.km)) km") }
    private var regionSaid: String { wish?.town.map { "in \($0)" } ?? (taste.km >= 400 ? "in der Schweiz" : "im Umkreis von \(Int(taste.km)) Kilometern" + (town.isEmpty ? "" : " um \(town)")) }
    func fits(_ e: Happening) -> Bool { taste.likes.contains { e.topics.contains($0) } || taste.free && e.free == true }
    /// Asked by voice, only what was asked for; otherwise everything around, the best first.
    func sort(fresh: Bool = true) {
        let d = days, m = middle, now = Date(), gone = Set(taste.gone); var n: [String: Int] = [:]
        var l = feed.all(now).filter { e in
            d.has(e) && !gone.contains(e.name) && (km >= 400 || (e.spot.map { $0.distance(from: m) / 1000 <= km } ?? false))
                && (!child || !e.topics.contains(.party) && (e.title + e.text).range(of: #"\b18\+|ab 18|ü ?18"#, options: [.regularExpression, .caseInsensitive]) == nil)
                && (wish?.topics.isEmpty != false || wish!.topics.contains { e.topics.contains($0) }) && (wish?.free != true || e.free == true) && (place == nil || e.place == place)
        }
        let score = Dictionary(l.map { ($0.id, taste.score($0, from: m, now: now)) }, uniquingKeysWith: { a, _ in a })
        l.sort { (score[$0.id]!, $1.start, $1.id) > (score[$1.id]!, $0.start, $0.id) }
        // several evenings of the same thing are one line: the first of them
        for e in l { n[e.name, default: 0] += 1 }; l = l.filter { e in !l.contains { $0.name == e.name && $0.start < e.start } }; more = n.mapValues { $0 - 1 }
        // while somebody reads the list, new things come in below
        if !fresh, stage != .overview { let old = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a }); l = l.enumerated().sorted { (old[$0.element.id] ?? 9999, $0.offset) < (old[$1.element.id] ?? 9999, $1.offset) }.map(\.element) }
        rows = l; if let s = sel, let x = l.first(where: { $0.id == s.id }) { sel = x }; cursor = min(cursor, max(0, rows.count - 1)); egg.dirty = true
    }
    private var list: [Happening] { justKept ? kept.filter { !$0.over(Date()) }.sorted { $0.start < $1.start } : only.map { a in rows.filter { a.contains($0.id) } } ?? rows }

    // ---- life
    override func open() {
        guard !started else { sort(); if !ready, asked, !demo { load() }; return }; started = true      // another program lay on top and had stopped the search
        if demo { ready = true; sort(); return }
        if let p = pending { if p.start > Date().addingTimeInterval(-86400) { sel = p; stage = .asked } else { pending = nil } }
        if let l = egg.place.last { here = l; town = EventTowns.near(l) }
        if !asked, stage != .asked { stage = .ask(0) } else { load() }; sort()
    }
    override func close() { task?.cancel(); task = nil }
    func load(force: Bool = false) {
        if demo || Egg.testing { ready = true; sort(); if aloud { speak() }; return }; task?.cancel(); ready = false
        task = Task { await fetch(force: force); if !Task.isCancelled, aloud, egg.top === self { speak() } }
    }
    func fetch(force: Bool = false) async {
        if !Egg.testing { here = await egg.place.here() }; town = EventTowns.near(here); if Task.isCancelled { return }
        await feed.load(egg.net, here: middle, km: km, to: days.to, force: force) { [weak self] in self?.sort(fresh: false) }
        if Task.isCancelled { return }; ready = true; sort(fresh: false); var bad = 0
        // clubs that are not in the table: their calendar file says where they are
        for e in feed.all().filter({ $0.lat == nil && $0.source == "petzi" && !$0.timed }).prefix(5) { if Task.isCancelled || bad > 1 { return }; if await !look(e) { bad += 1 } }; sort(fresh: false)
        for e in rows.prefix(8) where e.source == "petzi" && !e.timed { if Task.isCancelled || bad > 1 { return }; if await !look(e) { bad += 1 } }; sort(fresh: false)
    }
    /// Time and address of a club evening, from its own small file.
    @discardableResult private func look(_ e: Happening) async -> Bool {
        guard e.source == "petzi", !e.timed, !demo else { return true }
        guard let d = try? await egg.net.get(String(e.link.dropLast(e.link.hasSuffix("/") ? 1 : 0)) + ".ics") else { return false }
        let n = EventSource.petziMore(String(decoding: d, as: UTF8.self), e); feed.put(n); if sel?.id == n.id { sel = n.with(price: sel?.price) }; egg.dirty = true; return true
    }
    private func show(_ e: Happening) {
        sel = e; page = 0; stage = .detail; egg.dirty = true; if demo || Egg.testing || e.source != "petzi" { return }
        Task { await look(e); guard sel?.id == e.id, sel?.buy != nil, sel?.price == nil, let d = try? await egg.net.get(e.link, asText: 800), let p = EventSource.petziPrice(String(decoding: d, as: UTF8.self)), let s = sel, s.id == e.id else { return }; sel = s.with(price: p); feed.put(sel!); egg.dirty = true }
    }
    private func speak() { aloud = false; if let g = gist { egg.sound.say(g) } }

    // ---- words for things
    static func when(_ e: Happening, long: Bool = false) -> String { dayText(e.start, short: !long) + (e.timed ? (long ? ", " : " ") + clockText(e.start) + (long && e.end != nil ? "–" + clockText(e.end!) : "") : "") }
    func far(_ e: Happening) -> String { e.spot.map { let d = $0.distance(from: here) / 1000; return d < 1 ? "nah" : "\(Int(d.rounded())) km" } ?? "" }
    /// The club and the town, unless the name of one is in the other.
    static func spot(_ e: Happening) -> String { e.town.isEmpty || e.place.lowercased().contains(e.town.lowercased()) ? e.place : e.place.isEmpty ? e.town : "\(e.place), \(e.town)" }
    private func said(_ e: Happening) -> String { "\(e.title), \(dayText(e.start, short: false))\(e.timed ? " um \(clockText(e.start))" : ""), \(Self.spot(e))" }
    /// How many of them are about what this person likes; said openly when it is none.
    private var suits: String { guard wish == nil, !taste.likes.isEmpty || taste.free else { return "" }; let n = rows.filter(fits).count; return n == 0 ? " · keiner passt" : n == rows.count ? "" : n == 1 ? " · 1 passt" : " · \(n) passen" }
    private var wanted: String { let t = (wish?.topics ?? []).map(\.wish).joined(separator: " oder "); return [t, wish?.free == true ? "ohne Eintritt" : ""].filter { !$0.isEmpty }.joined(separator: " und ") }
    private var count: String { "\(rows.count) \(rows.count == 1 ? "Anlass" : "Anlässe")" }
    override var gist: String? {
        switch stage {
        case .ask(let i): return i < 2 ? "Was interessiert dich? \(Self.pages[i].map { $0?.name ?? "Gratis" }.joined(separator: ", ")). Tippe an, was dir gefällt." : i == 2 ? "Wann? Heute, am Wochenende, in den nächsten 7 oder 14 Tagen." : "Wie weit weg darf es sein?"
        case .overview, .list:
            if justKept { return list.isEmpty ? "Nichts gemerkt." : "Gemerkt: " + list.prefix(3).map(said).joined(separator: ". ") + "." }
            if rows.isEmpty { return nothing }
            let n = wish == nil ? rows.filter(fits).count : 0, h = rows.prefix(2).map(said)
            return "\(days.phrase) \(rows.count == 1 ? "läuft ein Anlass" : "laufen \(rows.count) Anlässe")\(wanted.isEmpty ? "" : " " + wanted) \(regionSaid)." + (n > 0 && n < rows.count ? " \(n == 1 ? "Einer passt" : "\(n) passen") zu dir." : n == 0 && !suits.isEmpty ? " Zu deinen Interessen ist nichts dabei." : "") + (h.count == 1 ? " \(h[0])." : " Zum Beispiel: \(h.joined(separator: ". Und: ")).")
        case .detail, .buy: guard let e = sel else { return nil }; return said(e) + ". " + (e.full == true ? "Ausverkauft. " : "") + (e.price.map { "Preis: \($0). " } ?? "") + e.text.replacingOccurrences(of: "\n", with: " ").prefix(220) + (e.text.count > 220 ? " …" : "")
        case .asked: return "Hast du ein Ticket für \(sel?.title ?? "den Anlass")?"
        case .got: return "Schön. Soll \(sel?.title ?? "der Anlass") in den Kalender?"
        case .added: return sel.map { "\($0.title) steht im Kalender, \(Self.when($0, long: true))." } }
    }
    private var nothing: String {
        if feed.busy || !ready { return "Ich suche noch." }; if feed.offline, feed.parts.isEmpty { return "Kein Netz. Anlässe kann ich erst mit Netz suchen." }
        if feed.parts.isEmpty, !feed.silent.isEmpty { return "Die Agenden antworten gerade nicht." }
        // whoever could not be asked may still have something
        if feed.offline { return "Kein Netz. In dem, was ich gespeichert habe, ist dazu nichts dabei." }; let gap = feed.silent.isEmpty ? "" : feed.silent.count > 1 ? " \(feed.silent.count) Quellen antworten nicht." : " \(feed.silent[0]) antwortet nicht."
        return "\(days.phrase) habe ich \(place.map { "im \($0) " } ?? "")\(regionSaid) nichts\(wanted.isEmpty ? "" : " " + wanted) gefunden." + gap
    }
    override var knows: String? {
        let l = stage == .detail || stage == .buy ? [sel].compactMap { $0 } : Array(list.prefix(12)); guard !l.isEmpty else { return nil }
        return String(("Anlässe \(region):\n" + l.map { "- \($0.title.prefix(120)), \(Self.when($0, long: true)), \(Self.spot($0).prefix(80)), \(far($0))\($0.price.map { ", \($0.prefix(40))" } ?? "")\(l.count == 1 ? "\n" + $0.text.prefix(3000) : "")" }.joined(separator: "\n")).prefix(4000))
    }

    // ---- doing something
    func keep(_ e: Happening) { let was = kept.contains { $0.id == e.id }; if was { kept.removeAll { $0.id == e.id } } else { kept.append(e) }; taste.keep(e, !was); egg.motor.buzz([0.05]); egg.note(was ? "Nicht mehr gemerkt" : "Gemerkt") }
    func dismiss(_ e: Happening) { hidden = e; taste.dismiss(e); kept.removeAll { $0.id == e.id }; stage = .list; sel = nil; sort(); egg.motor.buzz([0.05]); egg.note("Kommt nicht mehr") }
    private func unhide() { guard let h = hidden else { return }; taste.back(h); hidden = nil; sort(); egg.note("Wieder da") }
    /// Only ever after a tap on the button or when somebody says so.
    func plan(_ e: Happening) {
        sel = e; if let k = dated[e.id], planner.there(k) { stage = .added(true); egg.dirty = true; return }
        run { [self] in
            if !e.timed { await look(e) }; let x = sel?.id == e.id ? sel! : e, (k, was) = try await planner.add(x); if !was { dated[e.id] = k }; stage = .added(was); egg.motor.buzz([0.05, 0.05]); egg.dirty = true }
    }
    private func unplan() { guard let e = sel, let k = dated[e.id] else { egg.note("Den Eintrag habe nicht ich gemacht"); return }; do { try planner.remove(k); dated[e.id] = nil; stage = .detail; page = 0; egg.note("Nicht mehr im Kalender") } catch { egg.note(error.localizedDescription) } }
    /// First what it is and who sells it; the checkout only opens from that page.
    func tickets(_ e: Happening) { guard e.buy != nil else { egg.note("Kein Vorverkauf bekannt"); return }; guard e.full != true else { egg.note("Ausverkauft"); return }; sel = e; stage = .buy; egg.dirty = true }
    func checkout() { guard let e = sel, let b = e.buy else { return }; if visit(b, { [weak self] in self?.sel = e; self?.stage = .asked }) { pending = e } }
    private func website(_ e: Happening) { visit(e.link) }
    /// The one way out to a page of somebody else, for the checkout and for the website alike: locks first, and only encrypted.
    @discardableResult func visit(_ address: String, _ after: @escaping () -> Void = {}) -> Bool {
        guard canVisit else { egg.note("Gesperrt"); return false }; guard !demo else { egg.note("Nur ein Beispiel"); return false }; guard !shopping else { return false }; guard egg.net.mode != .off else { egg.note("Kein Netz"); return false }
        guard let u = EventSource.safe(address).flatMap({ URL(string: $0) }) else { egg.note("Seite lässt sich nicht öffnen"); return false }; egg.sound.stopTalk()
        shopping = shop(u) { [weak self] in guard let self else { return }; shopping = false; after(); egg.wake(); egg.dirty = true }; if !shopping { egg.note("Seite lässt sich nicht öffnen") }; return shopping
    }
    /// The way there, to a town of the official register: nothing that an organiser wrote is ever taken for a sentence somebody said.
    private func way(_ e: Happening, _ egg: Egg) { guard let p = e.spot else { egg.note("Ort unbekannt"); return }; let d = Directions(egg); egg.open(d, id: "directions"); d.heard("nach " + EventTowns.near(p)) }
    /// All of the list on the map, or one. Events at the same spot, often only the middle of a town, share a pin that says how many they are.
    func chart(_ one: Happening?) {
        let l = one.map { [$0] } ?? list, groups = Dictionary(grouping: l.filter { $0.spot != nil }) { "\(Int(($0.lat! * 5000).rounded())) \(Int(($0.lon! * 5000).rounded()))" }; guard !groups.isEmpty else { egg.note("Ort unbekannt"); return }; var seen = Set<String>(); var pins: [Pin] = []
        for e in l { guard let p = e.spot else { continue }; let k = "\(Int((e.lat! * 5000).rounded())) \(Int((e.lon! * 5000).rounded()))"; guard seen.insert(k).inserted, pins.count < 30, let g = groups[k] else { continue }
            pins.append(Pin(id: k, lat: p.coordinate.latitude, lon: p.coordinate.longitude, emoji: e.topics.first?.emoji ?? "🎪", name: g.count == 1 ? e.title : e.town.isEmpty ? EventTowns.near(p) : e.town, line: g.count == 1 ? line(e, 290) : "\(g.count) Anlässe", color: g.count == 1 ? C.key : C.btn)) }
        let rough = l.contains { $0.centre == true }, page = MapPage(egg, one?.title ?? "Anlässe \(region)", pins, me: demo || egg.place.last != nil ? here.coordinate : nil, pick: one == nil ? nil : pins.first?.id, note: demo ? "Beispiel" : rough ? one == nil ? "teils nur Ortsmitte" : "nur Ortsmitte" : "", shares: true, open: { [weak self] k in
            guard let self, let g = groups[k] else { return }; egg.fall(to: self); open(); if g.count == 1 { show(g[0]) } else { only = Set(g.map(\.id)); justKept = false; cursor = 0; stage = .list; egg.dirty = true } }); egg.open(page)
    }
    private func answer(_ yes: Bool) { pending = nil; stage = yes ? .got : .detail; page = 0; egg.dirty = true }
    private func wider() { if wish?.town != nil { wish!.town = nil; wish!.at = nil } else if let n = Self.kmChoices.map(\.0).first(where: { $0 > taste.km }) { taste.km = n } else { taste.when = .fortnight; wish?.days = nil }; load() }

    // ---- buttons
    override func next() {
        switch stage {
        case .ask(let i): on = on + 1 >= (i < 2 ? 5 : 4) ? -1 : on + 1
        case .overview: if rows.isEmpty { stage = .ask(0); on = -1 } else { justKept = false; cursor = 0; stage = .list }
        case .list: cursor = list.isEmpty ? 0 : (cursor + 1) % list.count
        case .detail: page = (page + 1) % (1 + texts.count + 1)
        default: break }
    }
    override func press() {
        switch stage {
        case .ask(let i): if on < 0 { ahead() } else { choose(i, on) }
        case .overview: if rows.isEmpty { wider() } else { next() }
        case .list: if cursor < list.count { show(list[cursor]) }
        case .detail: if let e = sel { keep(e) }
        case .buy: egg.note("Tippe auf «Zur Kasse»")          // money only moves after a tap on the glass
        case .asked: egg.note("Ja oder Nein?")
        case .got, .added: stage = .detail; page = 0 }
    }
    override func back() -> Bool {
        switch stage {
        case .ask(let i): if i > 0 { stage = .ask(i - 1); on = -1; return true }; if asked { stage = .overview; return true }; return false
        case .overview: if wish != nil || place != nil { wish = nil; place = nil; load(); return true }; return false
        case .list: stage = .overview; justKept = false
        case .detail: if page > 0 { page = 0 } else { stage = list.isEmpty ? .overview : .list; sort(fresh: false) }
        case .asked: pending = nil; stage = .detail; page = 0
        case .buy, .got, .added: stage = .detail; page = 0 }
        return true
    }
    override func swipe(_ dx: Int, _ dy: Int) {
        let fwd = dx + dy < 0
        switch stage {
        case .overview: if fwd, !rows.isEmpty { next() }
        case .list: let n = cursor / 3 + (fwd ? 1 : -1); if n >= 0, n * 3 < list.count { cursor = n * 3 } else if n < 0 { stage = .overview; justKept = false }
        case .detail: if fwd { page = min(page + 1, texts.count + 1) } else { page = max(0, page - 1) }
        case .ask(let i): if fwd { ahead() } else if i > 0 { stage = .ask(i - 1); on = -1 }
        default: break }
    }
    private func ahead() { guard case .ask(let i) = stage else { return }; on = -1; if i < 3 { stage = .ask(i + 1) } else { done() } }
    private func done() { asked = true; wish = nil; place = nil; stage = .overview; load() }
    private func choose(_ i: Int, _ k: Int) {
        egg.motor.buzz([0.03]); switch i {
        case 0, 1: if let t = Self.pages[i][k] { if taste.likes.contains(t) { taste.likes.removeAll { $0 == t } } else { taste.likes.append(t) } } else { taste.free.toggle() }
        case 2: taste.when = EventDays.Choice.allCases[k]; ahead()
        default: taste.km = Self.kmChoices[k].0; ahead() }
        egg.dirty = true
    }

    // ---- voice
    override func heard(_ t: String) {
        let l = t.lowercased(); func has(_ p: String) -> Bool { l.range(of: p, options: .regularExpression) != nil }
        // a question about the calendar, the wallet or the way is no order to write, buy or delete anything: it belongs to those programs
        if EventWish.foreign(t), has(#"^(was|welche\w*|wann|wie|wo|wer|hab|habe|haben|ist|zeig\w*|öffne)\b"#) { egg.command(t); return }
        let no = has(#"\b(nein|nicht|nichts|nö|kein|keine|keinen|nie)\b"#), out = has("rückgängig|lösch|entfern|wieder raus|aus dem kalender|austrag")          // a «no» always comes before the word it is about
        if stage == .asked { if no { answer(false); return }; if has(#"\b(ja|jep|klar|gekauft)\b"#) { answer(true); return } }
        if stage == .got { if no { stage = .detail; page = 0; return }; if !out, has(#"\bja\b|kalender|eintrag|trag"#), let e = sel { plan(e); return } }
        if case .added = stage, out || has("^nein|doch nicht") { unplan(); return }
        // «das zweite», «Nummer drei»: of the lines that are on the screen
        let open = [.detail, .buy, .got].contains(stage) ? sel : nil
        let n = ["erste", "zweite", "dritte"].firstIndex { l.contains($0) } ?? l.firstMatch(of: /nummer (\d|eins|zwei|drei)/).flatMap { ["1": 0, "2": 1, "3": 2, "eins": 0, "zwei": 1, "drei": 2][String($0.1)] }
        let shown = stage == .overview ? Array(rows.prefix(2)) : stage == .list ? Array(list[(cursor / 3 * 3)..<min(list.count, cursor / 3 * 3 + 3)]) : [], e = open ?? n.flatMap { $0 < shown.count ? shown[$0] : nil }
        if let e {
            if has("nicht interess|interessiert mich nicht|weg damit|ausblend|will ich nicht") { dismiss(e); return }
            if out, has("kalender|eintrag|austrag|rückgängig") { sel = e; unplan(); return }; if no, has("kalender|trag|ticket|kauf|buch|reserv|merk") { egg.note("Gut, ich lasse es"); return }
            if has(#"kalender|eintrag|trag .*ein\b"#) { plan(e); return }
            if has("ticket|kaufen|buchen|reservier") { tickets(e); return }; if has(#"\bmerk"#) { if !kept.contains(where: { $0.id == e.id }) { keep(e) }; return }
            if open == nil { show(e); return }; if has("vorles|lies|worum|erzähl") { speakNow(); return }
        }
        if has(#"\bkarte\b"#), Words.list(t).count <= 5, !list.isEmpty { chart(open); return }
        if has("gemerkt") { justKept = true; cursor = 0; stage = .list; return }
        if has("interessen|auswahl ändern|^ändern|andere themen") { stage = .ask(0); on = -1; return }
        if has("neu laden|aktualisier|nochmals suchen") { stage = .overview; load(force: true); return }; if has("^(alles|alle anlässe|ohne filter)") { wish = nil; place = nil; stage = .overview; load(); return }
        if has("^(wieder )?zurückholen|ausgeblendet") { unhide(); return }
        let new = EventWish(t), mine = Self.takes(t), house = EventWish.foreign(t) ? nil : feed.all().map(\.place).first { $0.count > 3 && has("\\b" + NSRegularExpression.escapedPattern(for: $0.lowercased()) + "\\b") }
        guard mine || house != nil || !new.empty && !EventWish.foreign(t) && Words.list(t).count <= 8 else { egg.command(t); return }          // here a word like «Samstag» is enough
        if has(#"^(und|oder|aber|lieber|nur|auch)\b"#), let w = wish { wish = new.after(w) } else { wish = new.empty ? nil : new }
        place = house; justKept = false; stage = .overview; cursor = 0; aloud = true; asked = true; sort(); load()
    }
    private func speakNow() { if let g = gist { egg.sound.say(g) } }
    override func more(_ i: Int?) -> More {
        if let e = i.flatMap({ $0 < list.count && (stage == .list || stage == .overview) ? list[$0] : nil }) ?? ([.detail, .buy].contains(stage) ? sel : nil) {
            let k = kept.contains { $0.id == e.id }
            return More(title: e.title, acts: [Act("📅", "In den Kalender") { [self] in plan(e) }, Act("⭐", k ? "Nicht merken" : "Merken") { [self] in keep(e) }, Act("🙈", "Weg damit") { [self] in dismiss(e) }, Act("🚆", "Weg dorthin") { [self] in way(e, egg) }] + (e.spot == nil ? [] : [Act("🗺️", "Auf der Karte") { [self] in chart(e) }]), text: said(e) + ". " + e.text)
        }
        var a = [Act("🎯", "Ändern") { [self] in stage = .ask(0); on = -1 }, Act("🔄", "Neu laden") { [self] in load(force: true) }]; if list.contains(where: { $0.spot != nil }) { a.append(Act("🗺️", "Auf der Karte") { [self] in chart(nil) }) }; if !kept.isEmpty { a.append(Act("⭐", "Gemerkte") { [self] in justKept = true; cursor = 0; stage = .list }) }; if hidden != nil { a.append(Act("👀", "Zurückholen") { [self] in unhide() }) }
        return More(title: "Anlässe", acts: a, text: gist)
    }

    // ---- pictures
    override func draw(_ s: Canvas) {
        switch stage { case .ask(let i): drawAsk(s, i); case .overview: drawOverview(s); case .list: drawList(s); case .detail: drawDetail(s); case .buy: drawBuy(s); case .asked: drawAsked(s); case .got: drawGot(s); case .added(let was): drawAdded(s, was) }
    }
    private func drawAsk(_ s: Canvas, _ i: Int) {
        let l: [(String, String, Bool)] = i < 2 ? Self.pages[i].map { t in (t?.emoji ?? "🆓", t?.name ?? "Gratis", t.map(taste.likes.contains) ?? taste.free) }
            : i == 2 ? zip(EventDays.Choice.allCases, ["☀️", "📅", "🛋️", "🗓️"]).map { ($0.rawValue, $1, $0 == taste.when) }.map { ($0.1, $0.0, $0.2) } : zip(Self.kmChoices, ["🚶", "🚲", "🚆", "🇨🇭"]).map { ($1, $0.1, $0.0 == taste.km) }
        let w = 360 / CGFloat(l.count)
        for (k, x) in l.enumerated() {
            let a = CGFloat(k) * w, p = at(168, a); if on == k { s.sector(102, 233, a - w / 2, a + w / 2, C.white) }; let g: CGFloat = on == k ? 5 : 0
            s.sector(104 + g, 232 - g, a - w / 2 + g / 3, a + w / 2 - g / 3, x.2 ? C.btn : C.dark) { [self] in on = -1; choose(i, k) }
            s.emo(p.x, p.y - 18, x.0, 54); s.text(p.x, p.y + 34, x.1, 27, C.white, 600, fit: l.count == 4 && k % 2 == 0 ? 160 : 114)
            if x.2 { s.tick(p.x + 36, p.y - 36, 11, true) }
        }
        s.dot(233, 233, 96, C.black); s.text(233, 212, ["Was magst du?", "Und sonst?", "Wann?", "Wie weit?"][i], 27, C.white, 600, fit: 176); s.pill(233, 252, 132, 50, i == 3 ? "Fertig" : "Weiter", on < 0 ? C.acc : C.key, 28, ink: on < 0 ? C.ink : C.white) { [self] in ahead() }; s.text(233, 308, "\(i + 1)/4", 22, C.sub, 400)
        s.tabs(back: .back, a: false)
    }
    private func drawOverview(_ s: Canvas) {
        s.text(233, 62, "Das läuft", 26, C.sub, 400); let when = days.phrase + (wanted.isEmpty ? "" : " " + wanted)
        guard !rows.isEmpty else {
            if feed.busy || !ready { s.emo(233, 150, "🔎", 72); s.para("Ich suche Anlässe " + region + " …", 32, y: 236); s.tabs(back: .back); return }
            s.emo(233, 116, feed.offline ? "📡" : "🤷", 58); let y = s.para(nothing, 29, y: 184, lh: 36, until: 300)
            if Secret.get("eventfrogKey") == nil, !feed.offline, !feed.parts.isEmpty, wish?.topics.contains(where: { ![.music, .party, .stage].contains($0) }) == true { s.para("Ohne eigenen Schlüssel kenne ich vor allem Konzerte.", 23, C.sub, y: max(y, 290), lh: 28, until: 330) }
            s.pill(155, 378, 148, 50, feed.parts.isEmpty ? "Nochmals" : "Weiter weg", C.btn, 24) { [self] in if feed.parts.isEmpty { load(force: true) } else { wider() } }; s.pill(311, 378, 148, 50, "Ändern", C.dark, 24) { [self] in stage = .ask(0); on = -1 }; s.tabs(back: .back); return
        }
        s.text(233, 122, count, 52, C.white, 700, fit: 330); s.text(233, 156, when, 26, C.acc, 600, fit: 350); let near = [region + suits, region.replacingOccurrences(of: #", \d+ km"#, with: "", options: .regularExpression) + suits, region]; put(s, 233, 186, problem ?? place.map { "im \($0)" } ?? near.first { Canvas.width($0, 24, 400) <= 380 } ?? region, 24, problem == nil ? C.sub : C.acc, 400, fit: 380)
        for (i, e) in rows.prefix(2).enumerated() {
            let y = 236 + CGFloat(i) * 74; s.rect(30, y - 34, 436, y + 34, C.dark, 30); s.emo(68, y, e.topics.first?.emoji ?? "🎪", 38); put(s, 100, y - 1, e.title, 27, C.white, 600, .left, fit: 310); put(s, 100, y + 25, line(e, 310), 23, C.sub, 400, .left, fit: 310)
            s.hit(CGRect(x: 30, y: y - 36, width: 406, height: 72), id: i) { [self] in show(e) }
        }
        let w: CGFloat = s.worn ? 116 : 130                    // on the neck the marks of the upper buttons lie down here
        s.pill(229 - w / 2, 378, w, 50, rows.count > 2 ? "Liste" : "Ansehen", C.btn, 26) { [self] in justKept = false; cursor = 0; stage = .list }; s.pill(237 + w / 2, 378, w, 50, "Ändern", C.dark, 26) { [self] in stage = .ask(0); on = -1 }; s.tabs(back: .back)
    }
    /// As much as fits without getting too small to read: time first, then the place, then the distance.
    private func line(_ e: Happening, _ fit: CGFloat) -> String {
        let c = Calendar.current, n = c.dateComponents([.day], from: c.startOfDay(for: Date()), to: c.startOfDay(for: e.start)).day ?? 0, f = DateFormatter(); f.locale = Locale(identifier: "de_CH"); f.dateFormat = n < 7 ? "EEEEEE" : "EEEEEE d.M."
        let w = (n < 2 ? dayText(e.start) : f.string(from: e.start)) + (e.timed ? " " + clockText(e.start) : ""), p = e.place.isEmpty ? e.town : e.place, all = [[w, p, far(e)], [w, e.town, far(e)], [w, far(e)]].map { $0.filter { !$0.isEmpty }.joined(separator: " · ") }
        return all.first { Canvas.width($0, 23, 400) <= fit } ?? all[2]
    }
    private static func cut(_ t: String, _ px: CGFloat, _ w: CGFloat, _ fit: CGFloat) -> String { guard Canvas.width(t, px, w) > fit else { return t }; var t = t; while t.count > 1, Canvas.width(t + "…", px, w) > fit { t.removeLast() }; return t.trimmingCharacters(in: .whitespaces) + "…" }
    /// A little smaller if that helps, but never below what can be read on the glass.
    private func put(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ t: String, _ px: CGFloat, _ c: UIColor, _ w: CGFloat, _ a: Canvas.Anchor = .mid, fit: CGFloat) { let p = min(px, max(23, px * fit / max(1, Canvas.width(t, px, w)) * 0.99)); s.text(x, y, Self.cut(t, p, w, fit), p, c, w, a) }
    /// What is missing from the answer, if something is.
    private var problem: String? { feed.offline ? "Kein Netz\(feed.at.map { ", Stand \(dayText($0)) \(clockText($0))" } ?? "")" : feed.silent.first.map { feed.silent.count > 1 ? "\(feed.silent.count) Quellen antworten nicht" : "\($0) antwortet nicht" } }
    private func drawList(_ s: Canvas) {
        let l = list, p = cursor / 3; s.text(233, 84, justKept ? "Gemerkt" : days.name, 28, C.sub, 500, fit: 250); if l.isEmpty { s.para("Nichts gemerkt.", 32, y: 220); s.tabs(back: .back); return }
        for (k, i) in (p * 3..<min(l.count, p * 3 + 3)).enumerated() {
            let e = l[i], y = 166 + CGFloat(k) * 80, x: CGFloat = k == 1 ? 16 : 40; if i == cursor { s.rect(x, y - 38, 466 - x, y + 38, C.dark, 37) }
            s.emo(x + 42, y, e.topics.first?.emoji ?? "🎪", 42); let star = kept.contains { $0.id == e.id }, w: CGFloat = 466 - 2 * x - 92 - (star ? 30 : 0); put(s, x + 74, y - 3, e.title, 29, C.white, 600, .left, fit: w); put(s, x + 74, y + 27, line(e, 466 - 2 * x - 92), 23, C.sub, 400, .left, fit: 466 - 2 * x - 92); if star { s.emo(446 - x - 14, y - 14, "⭐", 24) }
            s.hit(CGRect(x: x, y: y - 40, width: 466 - 2 * x, height: 80), id: i) { [self] in cursor = i; show(e) }
        }
        if l.count > 3 { s.text(233, 394, "\(p + 1)/\((l.count + 2) / 3)", 24, C.sub, 400) }; s.tabs(back: .back)
    }
    /// The description in pages, between the marks of the buttons.
    private var texts: [[(String, CGFloat)]] {
        guard let e = sel, !e.text.isEmpty else { return [] }; var out: [[(String, CGFloat)]] = [], cur: [(String, CGFloat)] = [], y: CGFloat = 110, l = ""
        func end() { guard !l.isEmpty else { return }; cur.append((l, y)); l = ""; y += 35; if y > 396 { out.append(cur); cur = []; y = 110 } }
        for p in e.text.prefix(3000).split(separator: "\n") { for w in p.split(separator: " ") { let n = l.isEmpty ? String(w) : l + " " + w; if l.isEmpty || Canvas.width(n, 27, 400) <= Canvas.chord(y, 42, 27) { l = n } else { end(); l = String(w) } }; end(); if y > 110, y < 390 { y += 10 } }
        if !cur.isEmpty { out.append(cur) }; return Array(out.prefix(6))
    }
    /// Two lines, or three smaller ones.
    @discardableResult private func title(_ s: Canvas, _ t: String, _ y: CGFloat, _ px: CGFloat = 34, _ c: UIColor = C.white, _ w: CGFloat = 700, most: Int = 3) -> CGFloat {
        var px = px, l = Canvas.wrap(t, px, w, y: y, margin: 42, lh: px * 1.15); if l.count > 2, most > 2 { px *= 0.8; l = Canvas.wrap(t, px, w, y: y - 16, margin: 42, lh: px * 1.15) }
        let shown = l.prefix(px < 30 && most > 2 ? 3 : 2); for (i, x) in shown.enumerated() { put(s, 233, x.1, i == shown.count - 1 && l.count > shown.count ? x.0 + " …" : x.0, px, c, w, fit: Canvas.chord(x.1, 40, px)) }; return shown.last?.1 ?? y
    }
    private func drawDetail(_ s: Canvas) {
        guard let e = sel else { return }; let t = texts
        if page > t.count { drawSource(s, e); return }
        if page > 0 { for l in t[page - 1] { put(s, 233, l.1, l.0, 27, C.white, 400, fit: Canvas.chord(l.1, 40, 27)) }; s.tabs(back: .back); return }
        let last = title(s, e.title, 112), y = max(last, 130) + 42; if !s.worn, last < 155 { s.emo(233, 52, e.topics.first?.emoji ?? "🎪", 44) }          // no room over three lines, and the microphone is there on the neck
        s.text(233, y, Self.when(e, long: true), 29, C.acc, 600, fit: 400); put(s, 233, y + 34, Self.spot(e), 27, C.white, 500, fit: 410)
        let n = more[e.name] ?? 0; s.text(233, y + 65, [far(e), e.full == true ? "ausverkauft" : e.price ?? "", n > 0 ? "noch \(n) weitere\(n == 1 ? "r Tag" : " Tage")" : ""].filter { !$0.isEmpty }.joined(separator: " · "), 24, e.full == true ? C.red : C.sub, 400, fit: 400)
        s.pill(233, 308, 310, 54, dated[e.id].map(planner.there) == true ? "Im Kalender" : "In den Kalender", C.btn, 29) { [self] in plan(e) }
        let q: CGFloat = s.worn ? 14 : 0                       // between the marks that lie down here on the neck
        if e.buy != nil, e.full != true { s.pill(233, 371, 144 - 2 * q, 54, "Tickets", C.acc, 27, ink: C.ink) { [self] in tickets(e) } } else if !e.link.isEmpty, canVisit { s.pill(233, 371, 144 - 2 * q, 54, "Website", C.dark, 26) { [self] in website(e) } }
        let k = kept.contains { $0.id == e.id }; s.dot(124 + q, 365, 28, k ? C.acc : C.dark); s.emo(124 + q, 365, "⭐", 34); s.hit(124 + q, 365, 34) { [self] in keep(e) }; s.dot(342 - q, 365, 28, C.dark); s.emo(342 - q, 365, "🙈", 34); s.hit(342 - q, 365, 34) { [self] in dismiss(e) }
        s.tabs(back: .back)
    }
    private func drawSource(_ s: Canvas, _ e: Happening) {
        s.text(233, 90, "Quelle", 26, C.sub, 400); let src = EventSource.named(e.source); s.text(233, 142, demo ? "Beispiel" : src?.name ?? "", 34, C.white, 600, fit: 380)
        let y = s.para(demo ? "Diese Anlässe sind erfunden." : src?.fine ?? "", 25, C.sub, y: 184, lh: 32, until: 250); s.para("Zeiten und Preise ohne Gewähr. Was gilt, steht beim Veranstalter.", 25, C.sub, y: y + 14, lh: 32, until: 320)
        if !e.link.isEmpty, canVisit { s.pill(233, 366, 260, 54, "Website", C.btn, 28) { [self] in website(e) } }; s.tabs(back: .back)
    }
    private func drawBuy(_ s: Canvas) {
        guard let e = sel else { return }; s.text(233, 66, "Tickets", 28, C.sub, 500); let y = title(s, e.title, 118, 33)
        s.text(233, y + 44, Self.when(e, long: true), 28, C.acc, 600, fit: 400); s.text(233, y + 80, e.price.map { "Preis: \($0)" } ?? "Preis siehst du an der Kasse", 27, C.white, 500, fit: 410); s.text(233, y + 113, "Verkauf: \(demo ? "Beispiel" : e.seller)", 25, C.sub, 400, fit: 410)
        if canVisit { s.pill(233, 318, 290, 58, "Zur Kasse", C.acc, 32, ink: C.ink) { [self] in checkout() }; s.para("Du bezahlst dort. Das Ei speichert keine Karte.", 23, C.sub, y: 374, lh: 28, until: 410) }
        else { s.emo(233, 308, "🔒", 48); s.para("Gesperrt. Frag deine Eltern.", 27, y: 372, until: 410) }; s.tabs(next: false, back: .back)
    }
    private func drawAsked(_ s: Canvas) {
        s.emo(233, 92, "🎟️", 70); s.text(233, 176, "Hast du ein Ticket?", 36, C.white, 700, fit: 410); if let e = sel { title(s, e.title, 218, 27, C.sub, 400, most: 2) }
        s.pill(147, 314, 156, 66, "Ja", C.btn, 34) { [self] in answer(true) }; s.pill(319, 314, 156, 66, "Nein", C.dark, 34) { [self] in answer(false) }; s.tabs(next: false, back: .cancel)
    }
    private func drawGot(_ s: Canvas) {
        s.emo(233, 84, "🎉", 62); s.text(233, 160, "Schön!", 38, C.white, 700); if let e = sel { s.text(233, 200, e.title, 27, C.sub, 400, fit: 400); s.text(233, 234, Self.when(e, long: true), 27, C.acc, 600, fit: 400); s.pill(233, 298, 330, 58, "In den Kalender", C.btn, 30) { [self] in plan(e) } }
        s.pill(233, 368, 270, 54, "Meine Tickets", C.dark, 27) { [egg] in egg.open("ticket") }; s.tabs(next: false, back: .back)
    }
    private func drawAdded(_ s: Canvas, _ was: Bool) {
        s.tick(233, 92, 34, true); s.text(233, 172, was ? "Steht schon im Kalender" : "Im Kalender", 33, C.white, 700, fit: 400)
        if let e = sel { let y = title(s, e.title, 212, 27, C.sub, 400, most: 2); s.text(233, y + 38, Self.when(e, long: true), 27, C.acc, 600, fit: 410) }
        let own = sel.map { dated[$0.id] != nil } == true; if own { s.pill(147, 334, 156, 58, "Löschen", C.dark, 27) { [self] in unplan() } }; s.pill(own ? 319 : 233, 334, 156, 58, "Gut", C.btn, 30) { [self] in stage = .detail; page = 0 }; s.tabs(next: false, back: .back)
    }

    // ---- an example for the study list and the tests: invented, and it says so on its last page
    static func sample(_ e: Egg) -> Events {
        let a = Events(e), c = Calendar.current; a.demo = true; a.pending = nil; a.kept = []; a.dated = [:]; a.taste = { var t = EventTaste(); t.likes = [.music, .kids]; t.when = .fortnight; return t }(); a.wish = nil; a.stage = .overview; a.here = CLLocation(latitude: 47.390, longitude: 8.048); a.town = "Aarau"
        func d(_ n: Int, _ h: Int, _ m: Int = 0) -> Date { c.date(bySettingHour: h, minute: m, second: 0, of: c.date(byAdding: .day, value: n, to: Date())!)! }
        func x(_ i: Int, _ t: String, _ s: Date, _ h: Double?, _ p: String, _ z: String, _ k: [EventKind], _ text: String = "", price: String? = nil, free: Bool? = nil, buy: Bool = false) -> Happening {
            var v = Happening(id: "x\(i)", title: t, start: s, end: h.map { s.addingTimeInterval($0 * 3600) }, place: p, zip: z, topics: k, text: text, price: price, free: free, link: "https://example.org/\(i)", buy: buy ? "https://example.org/\(i)/tickets" : nil, source: "beispiel"); v.settle(); return v }
        a.feed.fill([
            x(1, "Konzert der Stadtmusik", d(1, 20), 2, "Saal am Fluss", "5000", [.music], "Die Stadtmusik spielt Märsche, Filmmusik und einen Walzer. In der Pause gibt es Kuchen aus der Backstube nebenan.\nDer Saal ist mit dem Rollstuhl erreichbar. Kinder sitzen vorne auf Kissen.", price: "CHF 28", buy: true),
            x(2, "Kasperli und der verschwundene Schlüssel", d(2, 14, 30), 1, "Kellertheater", "5000", [.kids, .stage], "Eine Geschichte für Kinder ab 4 Jahren. Das Stück dauert 45 Minuten, danach darf man die Figuren anschauen.", price: "CHF 12", buy: true),
            x(3, "Flohmarkt auf dem Platz", d(2, 9), 7, "Dorfplatz", "5033", [.fair], "Über 40 Stände, bei jedem Wetter.", price: "gratis", free: true), x(4, "Jazz am Kamin", d(4, 19, 30), nil, "Beiz zum Bären", "5600", [.music], price: "Kollekte", free: true),
            x(5, "Waldspaziergang mit der Försterin", d(3, 10), 2, "Waldhütte", "5018", [.nature, .kids], "Gute Schuhe anziehen.", price: "gratis", free: true), x(6, "Bilder aus Papier", d(5, 17), 2, "Galerie im Hof", "4600", [.art], "Eröffnung der Ausstellung."), x(7, "Nachtturnier im Unihockey", d(6, 18), 5, "Turnhalle", "5034", [.sport], price: "gratis", free: true), x(8, "Tanznacht", d(7, 22), 5, "Alte Fabrik", "4800", [.party], price: "CHF 15", buy: true)])
        a.ready = true; a.sort(); return a
    }
    /// For the pictures in the tests.
    func go(_ s: Stage, _ e: Happening? = nil, page p: Int = 0) { stage = s; if let e { sel = e }; page = p; on = -1 }
}
private extension Happening { func with(price p: String?) -> Happening { var h = self; h.price = p ?? price; return h } }

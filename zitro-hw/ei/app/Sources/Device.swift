import UIKit
import CoreHaptics
import CoreLocation
import Security
import UserNotifications
import AlarmKit
import SwiftUI

/// Small JSON store that survives restarts.
enum Store {
    static var box: UserDefaults = .standard
    static func get<T: Codable>(_ k: String, _ d: T) -> T { box.data(forKey: k).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? d }
    static func set<T: Codable>(_ k: String, _ v: T) { box.set(try? JSONEncoder().encode(v), forKey: k) }
}
/// Secrets stay in the Keychain of this phone.
enum Secret {
    static func get(_ k: String) -> String? {
        var o: AnyObject?
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "zitro-ei", kSecAttrAccount: k, kSecReturnData: true]
        return SecItemCopyMatching(q as CFDictionary, &o) == errSecSuccess ? (o as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
    }
    static func set(_ k: String, _ v: String?) {
        let q: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "zitro-ei", kSecAttrAccount: k]; SecItemDelete(q as CFDictionary)
        if let v, !v.isEmpty { var a = q; a[kSecValueData] = Data(v.utf8); a[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly; SecItemAdd(a as CFDictionary, nil) }
    }
}

enum EggError: LocalizedError { case offline, server(Int), blocked, empty, quota, noKey, badKey, refused
    var errorDescription: String? { switch self { case .offline: "Kein Netz"; case .server(let c): "Dienst antwortet nicht (\(c))"; case .blocked: "Gesperrt"; case .empty: "Nichts gefunden"; case .quota: "Für heute genug gefragt"; case .noKey: "Schlüssel fehlt (Zahnrad)"; case .badKey: "Schlüssel ungültig"; case .refused: "Das Bild wurde abgelehnt" } } }

// ---------------------------------------------------------------- network
/// One link for everything, like on the egg: all transfers share it, and a voice goes first.
@MainActor final class Net {
    enum Mode: String, CaseIterable, Codable { case wifi = "WLAN", lte = "4G", weak = "4G schwach", off = "Kein Netz" }
    var mode: Mode = Store.get("net", .lte) { didSet { Store.set("net", mode); warm = [:] } }
    /// Assumption, not measured: what an ESP32-S3 gets through over HTTPS on WiFi.
    var wifiKB: Double = Store.get("wifiKB", 400) { didSet { Store.set("wifiKB", wifiKB) } }
    /// From the study: 80 KB/s is what the serial line to the modem carries.
    var rate: Double { switch mode { case .wifi: wifiKB * 1000; case .lte: 80_000; case .weak: 15_000; case .off: 0 } }
    var rtt: Double { switch mode { case .wifi: 0.03; case .lte: 0.075; case .weak: 0.35; case .off: 0 } }
    /// Extra one-way delay of a call against the measured 160 ms over WiFi (study: +40 to 100 ms on 4G).
    var callDelay: Double { switch mode { case .wifi: 0.16; case .lte: 0.24; case .weak: 0.6; case .off: 0 } }
    private(set) var total: Int = Store.get("bytes", 0)
    private(set) var busyUntil = Date.distantPast
    private var free = Date.distantPast, warm: [String: Date] = [:]
    var busy: Bool { busyUntil > Date() }
    /// Bars out of four, or pieces of the WiFi sign out of three.
    var level: Int { switch mode { case .wifi: wifiKB >= 300 ? 3 : wifiKB >= 120 ? 2 : 1; case .lte: 4; case .weak: 1; case .off: 0 } }
    /// The mode to go back to after a pause of the network.
    var last: Mode = Store.get("netLast", .lte)
    func toggle() { if mode == .off { mode = last } else { last = mode; Store.set("netLast", last); mode = .off } }

    /// Waits as long as the link needs for these bytes.
    func pay(_ bytes: Int) async throws {
        var left = bytes
        while left > 0 {
            guard rate > 0 else { throw EggError.offline }
            let n = min(left, 8192); left -= n
            free = max(free, Date()).addingTimeInterval(Double(n) / rate); busyUntil = max(busyUntil, free); total += n
            let w = free.timeIntervalSinceNow; if w > 0 { try await Task.sleep(for: .seconds(w)) }
        }
        Store.set("bytes", total)
    }
    /// A voice packet goes ahead of everything and pushes the rest back.
    func voice(_ bytes: Int) { guard rate > 0 else { return }; free = max(free, Date()).addingTimeInterval(Double(bytes) / rate); busyUntil = max(busyUntil, Date().addingTimeInterval(0.3)); total += bytes }
    /// Connecting: round trips and encryption setup; later requests to the same host only need one round trip.
    func connect(_ host: String) async throws {
        guard rate > 0 else { throw EggError.offline }
        let known = (warm[host] ?? .distantPast).timeIntervalSinceNow > -30; warm[host] = Date(); busyUntil = max(busyUntil, Date().addingTimeInterval(rtt))
        try await Task.sleep(for: .seconds(known ? rtt : rtt * 3 + 0.35))
    }
    /// An exchange with a Zitro server that does not exist yet.
    func server(up: Int, down: Int, think: Double = 0.3) async throws { try await connect("zitro"); try await pay(up); try await Task.sleep(for: .seconds(think)); try await pay(down) }
    /// Loads a real address at the egg's speed. `asText`: a server has already reduced the page, only that much is paid for.
    func get(_ url: String, most: Int = 1_500_000, asText: Int? = nil) async throws -> Data {
        guard let u = URL(string: url) else { throw EggError.empty }
        try await connect(asText == nil ? u.host ?? "" : "zitro")
        var r = URLRequest(url: u, timeoutInterval: 20); r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent")
        let (d, resp): (Data, URLResponse)
        do { (d, resp) = try await URLSession.shared.data(for: r) } catch is CancellationError { throw CancellationError() } catch { throw EggError.offline }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0; guard (200..<300).contains(code) else { throw EggError.server(code) }
        try await pay(min(asText ?? d.count, most)); return d
    }
    func json(_ url: String, asText: Int? = nil) async throws -> [String: Any] { (try JSONSerialization.jsonObject(with: await get(url, asText: asText)) as? [String: Any]) ?? [:] }
}

// ---------------------------------------------------------------- vibration
/// A coin motor: needs some 40 ms to spin up, runs out slowly, and knows only on and off.
@MainActor final class Motor {
    var on: Bool = Store.get("motor", true) { didSet { Store.set("motor", on) } }
    private var engine: CHHapticEngine?
    private(set) var until = Date.distantPast
    func buzz(_ pulses: [Double] = [0.12], gap: Double = 0.12) {
        guard on else { return }
        let len = pulses.reduce(0) { $0 + $1 + gap }; until = Date().addingTimeInterval(len)
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            if engine == nil { engine = try CHHapticEngine(); engine?.isAutoShutdownEnabled = true; engine?.resetHandler = { [weak self] in Task { @MainActor in self?.engine = nil } } }
            var t = 0.0, ev: [CHHapticEvent] = []
            for p in pulses {
                ev.append(CHHapticEvent(eventType: .hapticContinuous, parameters: [.init(parameterID: .hapticIntensity, value: 0.8), .init(parameterID: .hapticSharpness, value: 0.25),
                    .init(parameterID: .attackTime, value: 0.04), .init(parameterID: .releaseTime, value: 0.06)], relativeTime: t, duration: p)); t += p + gap
            }
            try engine?.start(); try engine?.makePlayer(with: CHHapticPattern(events: ev, parameters: [])).start(atTime: 0)
        } catch { engine = nil }
    }
}

// ---------------------------------------------------------------- position
/// The egg has no GPS: by default it only knows the rough place that a WiFi lookup gives.
@MainActor final class Place: NSObject, @preconcurrency CLLocationManagerDelegate {
    var gps: Bool = Store.get("gps", false) { didSet { Store.set("gps", gps) } }
    private let m = CLLocationManager(); private(set) var heading: Double?; weak var net: Net?
    /// Where the iPhone really is. The egg may only see it if it has GPS; otherwise it gets what the cell towers say.
    private var truth: CLLocation?
    private(set) var fix: Fix? = Vault.get("fix.json", nil as Fix?) { didSet { Vault.set("fix.json", fix) } }
    var last: CLLocation? { gps ? truth : fix?.place }
    func forget() { fix = nil }
    /// How far the cell towers are off, for the settings: no app of the egg uses it.
    var off: Double? { fix.flatMap { f in truth.map { $0.distance(from: f.place) } } }
    static let zurich = CLLocation(latitude: 47.3769, longitude: 8.5417)
    override init() { super.init(); m.delegate = self }
    func start(precise: Bool = false) {
        guard !Egg.testing else { return }
        if m.authorizationStatus == .notDetermined { m.requestWhenInUseAuthorization() }
        m.desiredAccuracy = precise && gps ? kCLLocationAccuracyBest : kCLLocationAccuracyHundredMeters; m.startUpdatingLocation(); if precise && gps { m.startUpdatingHeading() }
    }
    func stop() { m.stopUpdatingLocation(); m.stopUpdatingHeading() }
    var denied: Bool { [.denied, .restricted].contains(m.authorizationStatus) }
    func here(fresh: Bool = false) async -> CLLocation {
        if Egg.testing { return Self.zurich }; if !gps, !fresh, let f = fix, -f.at.timeIntervalSinceNow < 120 { return f.place }
        if !gps, net?.mode == .off { return fix?.place ?? Self.zurich }                    // no radio, no cells: the last place counts
        let since = Date(); start(); for _ in 0..<30 where truth == nil || truth!.timestamp < since.addingTimeInterval(-60) { if denied { break }; try? await Task.sleep(for: .milliseconds(200)) }; stop()
        guard let p = truth, !denied else { return last ?? Self.zurich }; if gps { return p }
        do {
            // abroad the register is empty: a place on a 2 km grid stands in for the cells
            var f = try await Cells.fix(p) ?? Fix(lat: (p.coordinate.latitude / 0.02).rounded() * 0.02, lon: (p.coordinate.longitude / 0.03).rounded() * 0.03, radius: 2000, at: Date(), cells: [], rough: true)
            try await net?.server(up: 250, down: 120, think: 0.15); f.at = Date(); fix = f                       // the egg sends the cells it hears and gets a place back
        } catch {}
        return last ?? Self.zurich
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations l: [CLLocation]) { truth = l.last }
    func locationManager(_ manager: CLLocationManager, didUpdateHeading h: CLHeading) { heading = h.trueHeading >= 0 ? h.trueHeading : h.magneticHeading }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if !denied, truth == nil, manager.authorizationStatus != .notDetermined { manager.startUpdatingLocation() } }
}

// ---------------------------------------------------------------- alarms, timers, reminders
struct Due: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case alarm, timer, reminder }
    var id = UUID(); var kind: Kind, title: String, date: Date; var days: [Int] = []; var on = true; var length: Double = 0      // days: 1 = Monday ... 7 = Sunday
}
@MainActor final class Clock {
    var list: [Due] = Store.get("dues", []) { didSet { Store.set("dues", list) } }
    static func next(_ h: Int, _ m: Int, days: [Int], after: Date = Date()) -> Date {
        let c = Calendar.current
        for i in 0..<9 {
            guard let d = c.date(byAdding: .day, value: i, to: after), let t = c.date(bySettingHour: h, minute: m, second: 0, of: d), t > after else { continue }
            if days.isEmpty || days.contains((c.component(.weekday, from: t) + 5) % 7 + 1) { return t }
        }
        return after.addingTimeInterval(86400)
    }
    /// The next one that has to ring now.
    func fire(_ now: Date = Date()) -> Due? {
        guard let i = list.firstIndex(where: { $0.on && $0.date <= now }) else { return nil }
        let d = list[i]
        if d.kind == .alarm, !d.days.isEmpty { let c = Calendar.current.dateComponents([.hour, .minute], from: d.date); list[i].date = Self.next(c.hour!, c.minute!, days: d.days, after: max(now, d.date)) }
        else if d.kind == .alarm { list[i].on = false } else { list.remove(at: i) }
        return d
    }
    /// While the app is closed iOS has to ring: alarms and timers through AlarmKit, otherwise as a notification.
    func handOver() async {
        guard !Egg.testing else { return }
        let c = UNUserNotificationCenter.current(); c.removeAllPendingNotificationRequests()
        let old = (try? AlarmManager.shared.alarms) ?? []; for a in old { try? AlarmManager.shared.cancel(id: a.id) }
        let strong = AlarmManager.shared.authorizationState == .authorized
        for d in list where d.on && d.date > Date() {
            let hm = Calendar.current.dateComponents([.hour, .minute], from: d.date), often = d.kind == .alarm && !d.days.isEmpty
            if strong, d.kind != .reminder {
                let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: d.title), stopButton: AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.circle"))
                let at = AlarmAttributes<None>(presentation: AlarmPresentation(alert: alert), tintColor: .yellow)
                if (try? await AlarmManager.shared.schedule(id: d.id, configuration: .alarm(schedule: Self.plan(d), attributes: at))) != nil { continue }
            }
            let n = UNMutableNotificationContent(); n.title = d.title; n.body = d.kind == .reminder ? "Erinnerung" : d.kind == .timer ? "Timer abgelaufen" : "Wecker"; n.sound = .default
            if often { for w in d.days { var t = hm; t.weekday = w % 7 + 1; try? await c.add(UNNotificationRequest(identifier: "\(d.id)-\(w)", content: n, trigger: UNCalendarNotificationTrigger(dateMatching: t, repeats: true))) } }
            else { try? await c.add(UNNotificationRequest(identifier: d.id.uuidString, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, d.date.timeIntervalSinceNow), repeats: false))) }
        }
    }
    nonisolated struct None: AlarmMetadata {}
    /// Alarms on certain days come back every week, also if the app is never opened again.
    static func plan(_ d: Due) -> Alarm.Schedule {
        guard d.kind == .alarm, !d.days.isEmpty else { return .fixed(d.date) }; let t = Calendar.current.dateComponents([.hour, .minute], from: d.date), week: [Locale.Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
        return .relative(.init(time: .init(hour: t.hour!, minute: t.minute!), repeats: .weekly(d.days.map { week[$0 - 1] })))
    }
    /// What rang while the app was closed is over and must not ring again.
    func settle(_ now: Date = Date()) { while fire(now.addingTimeInterval(-10)) != nil {} }
    func takeBack() {
        settle()
        guard !Egg.testing else { return }
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests(); for a in (try? AlarmManager.shared.alarms) ?? [] { try? AlarmManager.shared.cancel(id: a.id) }
    }
    func allow() { guard !Egg.testing else { return }; Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); _ = try? await AlarmManager.shared.requestAuthorization() } }
}

// ---------------------------------------------------------------- what was used, and was it useful
struct Use: Codable { var app: String, at: Date, seconds: Double, net: String }
struct Vote: Codable, Identifiable { var id = UUID(); var app: String, at: Date, useful: Bool, note: String }
@MainActor final class Diary {
    var uses: [Use] = Store.get("uses", []) { didSet { Store.set("uses", uses) } }
    var votes: [Vote] = Store.get("votes", []) { didSet { Store.set("votes", votes) } }
    private var open: (String, Date, String)?
    /// The network is the one at the beginning.
    func enter(_ app: String?, net: String) {
        if let (a, t, n) = open, -t.timeIntervalSinceNow >= 2 { uses.append(Use(app: a, at: t, seconds: -t.timeIntervalSinceNow, net: n)) }
        open = app.map { ($0, Date(), net) }
    }
    func export() -> URL {
        let f = ISO8601DateFormatter(), q = { (s: String) in "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let rows = ["Art;App;Zeit;Sekunden;Netz;Nützlich;Notiz"] + uses.map { "Nutzung;\(q($0.app));\(f.string(from: $0.at));\(Int($0.seconds));\(q($0.net));;" } + votes.map { "Urteil;\(q($0.app));\(f.string(from: $0.at));;;\($0.useful ? "ja" : "nein");\(q($0.note))" }
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("zitro-ei-tagebuch.csv"); try? rows.joined(separator: "\n").write(to: u, atomically: true, encoding: .utf8); return u
    }
}

// ---------------------------------------------------------------- child protection: off by default, for families
struct Guardian: Codable, Equatable {
    var on = false, from = 20, to = 7, hours = false, money = true, calls = false, news = true, web = true
    func closed(_ now: Date = Date()) -> Bool { let h = Calendar.current.component(.hour, from: now); return on && hours && (from > to ? h >= from || h < to : h >= from && h < to) }
}

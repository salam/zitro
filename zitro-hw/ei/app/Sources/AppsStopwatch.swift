import AVFoundation
import UIKit

/// The measured time: only moments and lengths, so it goes on while the screen is dark, another program is open or the app is closed.
struct Run: Codable, Equatable {
    /// Running since then; in the future: the countdown to the start. `sum`: seconds before that. `laps`: the total time at the end of each lap.
    var start: Date?; var sum = 0.0, laps: [Double] = []
    struct Row: Equatable { var n: Int?; var time: Int, total: Int, open = false }      // n nil: the rest after the last lap; open: still running
    /// Whole tenths, cut off as on a watch. A date is exact to a tenth of a microsecond, so 72.3 may come back as 72.29999999.
    static func tenths(_ s: Double) -> Int { Int((s * 10 + 0.0001).rounded(.down)) }
    var empty: Bool { start == nil && sum == 0 && laps.isEmpty }
    func counting(_ now: Date) -> Bool { start.map { $0 > now } ?? false }
    func elapsed(_ now: Date) -> Double { sum + max(0, start.map { now.timeIntervalSince($0) } ?? 0) }
    mutating func go(_ at: Date) { if start == nil { start = at } }
    /// Never before the last lap: a spoken «Stopp» is dated back to its first sound. Stopping the countdown leaves everything as it was.
    mutating func halt(_ at: Date) { guard start != nil else { return }; sum = max(elapsed(at), laps.last ?? 0); start = nil }
    mutating func lap(_ at: Date) -> Bool { guard let s = start, at > s else { return false }; let t = elapsed(at); guard Run.tenths(t) > Run.tenths(laps.last ?? 0) else { return false }; laps.append(t); return true }
    /// Lap times are differences of the totals on the screen, so the list always adds up. What is left at the stop is the last lap, unless it is shorter
    /// than half of the shortest: then somebody pressed «lap» at the finish and stopped just after.
    func rows(_ now: Date) -> [Row] {
        guard !laps.isEmpty else { return [] }; var l: [Row] = [], last = 0; for (i, t) in laps.enumerated() { let k = Run.tenths(t); l.append(Row(n: i + 1, time: k - last, total: k)); last = k }
        let end = Run.tenths(elapsed(now)), rest = end - last; if start != nil { l.append(Row(n: l.count + 1, time: max(0, rest), total: max(last, end), open: true)) } else if rest > 0 { l.append(Row(n: rest * 2 >= l.map(\.time).min()! ? l.count + 1 : nil, time: rest, total: end)) }; return l
    }
    /// The finished laps, which can be compared.
    func done(_ now: Date) -> [Row] { rows(now).filter { !$0.open && $0.n != nil } }
    /// Fastest and slowest, once there are two laps that differ.
    func best(_ now: Date) -> (fast: Row, slow: Row)? { let d = done(now); guard let a = d.min(by: { $0.time < $1.time }), let z = d.max(by: { $0.time < $1.time }), a.time < z.time else { return nil }; return (a, z) }
}
/// What is heard. `every`: seconds between the announcements, 0 for none.
struct Voice: Codable, Equatable { var every = 0, laps = true, tick = false; static let steps = [0, 10, 30, 60, 300], names = ["aus", "10 s", "30 s", "1 min", "5 min"] }

/// Times as they are shown and as one says them.
enum Said {
    static func show(_ t: Int) -> String { let s = t / 10; return (s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)) + ",\(t % 10)" }
    static func number(_ n: Int, _ one: String = "eins") -> String {
        let small = ["null", one, "zwei", "drei", "vier", "fünf", "sechs", "sieben", "acht", "neun", "zehn", "elf", "zwölf", "dreizehn", "vierzehn", "fünfzehn", "sechzehn", "siebzehn", "achtzehn", "neunzehn"]; if n < 20 { return small[max(0, n)] }; guard n < 100 else { return "\(n)" }
        let ten = ["zwanzig", "dreissig", "vierzig", "fünfzig", "sechzig", "siebzig", "achtzig", "neunzig"][n / 10 - 2]; return n % 10 == 0 ? ten : (n % 10 == 1 ? "ein" : small[n % 10]) + "und" + ten
    }
    private static func some(_ n: Int, _ unit: String) -> String { "\(number(n, "eine")) \(unit)\(n == 1 ? "" : "n")" }
    /// «eine Minute zwölf Komma drei»; `whole`: without the tenths, for the announcements.
    static func time(_ t: Int, whole: Bool = false) -> String {
        let s = t / 10, h = s / 3600, m = s / 60 % 60, r = s % 60; var l: [String] = []; if h > 0 { l.append(some(h, "Stunde")) }; if m > 0 { l.append(some(m, "Minute")) }
        let bare = m > 0; if !whole { l.append("\(number(r)) Komma \(number(t % 10))" + (bare ? "" : " Sekunden")) } else if r > 0 || l.isEmpty { l.append(bare ? number(r) : some(r, "Sekunde")) }; return l.joined(separator: " ")
    }
    /// «einer Minute und zwölf Sekunden», after «seit».
    static func since(_ t: Int) -> String {
        let s = t / 10, l = [(s / 3600, "Stunde"), (s / 60 % 60, "Minute"), (s % 60, "Sekunde")].filter { $0.0 > 0 }.map { "\(number($0.0, "einer")) \($0.1)\($0.0 == 1 ? "" : "n")" }
        return l.isEmpty ? "null Sekunden" : l.count == 1 ? l[0] : l.dropLast().joined(separator: ", ") + " und " + l.last!
    }
    static func lap(_ l: [Run.Row]) -> String {
        guard let r = l.last, let n = r.n else { return "" }; let t = "Runde \(number(n)): \(time(r.time))"; guard l.count > 1 else { return t + "." }; let d = r.time - l[l.count - 2].time
        return t + (d == 0 ? ", gleich schnell." : ", \(time(abs(d))) \(d < 0 ? "schneller" : "langsamer").")
    }
}

/// What can be said to the watch. Nothing here needs an AI.
enum Order: Equatable {
    case show, start, stop, lap, reset, again, time, laps, fast, slow, last, mean, number, count(Double), every(Int), tick(Bool)
    static func read(_ text: String, running: Bool) -> Order? {
        let l = " " + text.lowercased().replacingOccurrences(of: "[^\\p{L}0-9,]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\bstopp? uhr", with: "stoppuhr", options: .regularExpression) + " ", n = l.split(separator: " ").count
        func m(_ p: String) -> Bool { l.range(of: p, options: .regularExpression) != nil }
        if m(" (timer|wecker|weck\\w*|musik|radio|podcast|hörbuch|lied|song|video|metronom|aufnahme|termin|wetter) ") { return nil }
        if m(" runden? "), !m(" (noch|fehlen|fehlt|muss|brauche?) ") || m(" noch ?mal ") { if m(" schnellsten? ") { return .fast }; if m(" langsamsten? ") { return .slow }; if m(" (durchschnitt\\w*|schnitt|mittel) ") { return .mean }; if m(" wie ?viele? ") { return .number }; if m(" letzten? ") { return .last } }
        if m("^ (und |welche |was )?(war |ist )?die schnellste $") { return .fast }; if m("^ (und |welche |was )?(war |ist )?die langsamste $") { return .slow }
        if m(" ansagen? (aus|weg|abstellen|ausschalten) | keine ansagen? | nichts (mehr )?ansagen "), n < 7 { return .every(0) }
        if n < 10, m(" (ansagen?|sage?|melde|zeit|an) ") || n < 5, let r = l.firstMatch(of: /\b(alle|jede) (?:([a-zäöü0-9]+) )?(sekunden?|minuten?)\b/) { let w = r.2.map(String.init) ?? "eine", k = w == "halbe" ? 0.5 : Words.number(w); return k.map { .every(Int($0 * (r.3.hasPrefix("s") ? 1 : 60))) } }
        if n < 6, m(" (ticken?|ticke|tick) ") { return .tick(!m(" (aus|ohne|kein|keinen|nicht|stopp?) ")) }
        if n < 8, m(" (starte?|starten|los|losgehen|countdown|beginne?) ") || m("^ in \\S+ sekunden? $") { if let d = Words.duration(text) { return .count(d) }; if let r = l.firstMatch(of: /\bin ([a-zäöüß0-9]+)\s$/), let d = Words.number(String(r.1)) { return .count(d) }; if m(" countdown ") { return .count(3) } }
        guard n < 7 else { return m(" stoppuhr ") && n < 9 && !m(" (was|wer|wie|warum|woher|wann) ") ? .show : nil }; let time = m(" (zeit|uhr|stoppuhr) ")
        if m(" neu (starten?|beginnen)| neustart| von vorne? | starte? neu ") { return .again }
        if m(" zurück ?(setz|stell)\\w* | auf null | nullen | reset | lösche?n? ") { return .reset }
        if m(" stopp?(e|en|t)? | anhalten | halt | pause | pausieren ") || (time || n < 3) && m(" halte? .*an ") { return m(" zeit ") && !m(" stoppuhr ") && !m(" an(halten)? ") && !running ? .start : .stop }     // «Stopp die Zeit» also means: measure it
        if m(" wie lange (schon|jetzt|bin ich|läuft (die (zeit|uhr|stoppuhr)|(sie|es|das)( schon)?(?= $))) | wie ?viel zeit | welche zeit | (sage?|lies) .*zeit |^ (die )?(aktuelle )?zeit $| wie steht (es|die) |^ zeit (bitte|ansagen) $") { return .time }
        if n < 4 || time, m(" (starte?|starten|los|go|weiter|weiterlaufen|beginne?) ") { return .start }
        if n < 5, m(" (runde|rundenzeit|zwischenzeit|lap) ") { return .lap }; if n < 5, m(" (runden|rundenzeiten|zwischenzeiten) ") { return .laps }
        return m(" stoppuhr ") && !m(" (was|wer|wie|warum|woher|wann) ") ? .show : nil
    }
}

/// The watch behind the program: it also runs, counts down and speaks while something else is open.
@MainActor final class Watch {
    unowned let egg: Egg; let demo: Bool
    var run: Run { didSet { if !demo { Store.set("watch", run) } } }
    var voice: Voice { didSet { if !demo { Store.set("watchVoice", voice) }; told = 0 } }
    /// What a reset threw away, until the next start.
    private(set) var old: Run?
    /// The last time somebody did something with it: a forgotten watch may go dark.
    private(set) var acted = Date()
    /// The last start came from a countdown.
    private(set) var counted = false
    /// Stands still at this moment, for the pictures.
    var still: Date?
    var now: Date { still ?? Date() }
    init(_ e: Egg, demo: Bool = false) { egg = e; self.demo = demo; run = demo ? Run() : Store.get("watch", Run()); voice = demo ? Voice() : Store.get("watchVoice", Voice()) }
    func touch() { acted = now }
    var running: Bool { run.start != nil }
    private var quiet: Bool { egg.silent || egg.listening || egg.sound.listening || egg.thinking || egg.alert != nil || egg.guardian.closed() }
    private func pips(_ l: [(Double, Double, Double)]) { if !quiet { egg.sound.pips(l) } }

    func start(_ at: Date) { guard run.start == nil else { return }; old = nil; run.go(at); counted = false; touch(); told = 0; egg.motor.buzz([0.05]); pips([(0, 1320, 0.07)]) }
    func stop(_ at: Date) {
        guard running else { return }; touch(); egg.sound.stopTicks(); egg.sound.stopPips(); if run.counting(at) { run.start = nil; cued = nil; egg.motor.buzz([0.03]); egg.note("Kein Start"); return }
        run.halt(at); egg.motor.buzz([0.05, 0.05]); pips([(0, 990, 0.07), (0.1, 660, 0.1)]); guard voice.laps, !quiet else { return }
        let t = now, d = run.done(t); egg.sound.say("\(Said.time(Run.tenths(run.sum))). \(d.count > run.laps.count ? Said.lap(d) : "")".trimmingCharacters(in: .whitespaces), at: Date().addingTimeInterval(0.35))
    }
    func lap(_ at: Date) {
        guard run.lap(at) else { return }; touch(); egg.motor.buzz([0.03]); pips([(0, 1320, 0.05)]); if voice.laps, !quiet { egg.sound.say(Said.lap(Array(run.done(at))), at: Date().addingTimeInterval(0.2)) }
    }
    func reset() { guard !run.empty else { return }; egg.sound.stopTicks(); egg.sound.stopPips(); egg.sound.stopTalk(); let r = run, n = now; if !r.counting(n) { var o = r; o.halt(n); old = o }; run = Run(); cued = nil; touch(); egg.motor.buzz([0.03, 0.03]) }
    func bring() { if let o = old, run.empty { run = o; old = nil; touch() } }
    /// Starts after `secs`, exactly with the long tone. A little more, so the first tone of «in 3 seconds» still fits before it.
    func count(_ secs: Double) { guard !running else { return }; old = nil; counted = true; run.start = Date().addingTimeInterval(secs + 0.4); cued = nil; felt = 99; touch(); if secs >= 8, !quiet { egg.sound.say("Start in \(Said.time(Int(secs) * 10, whole: true)).") }; pulse(Date()) }

    private var cued: Date?, felt = 99, told = 0, aligned = Date.distantPast, tried = Date.distantPast, kept = Date.distantPast, loop: Task<Void, Never>?
    /// Called all the time: the tones of the countdown, the ticking, and the announcements. Everything is prepared a little before its moment and handed
    /// to the sound hardware with that moment, so how often this is called does not matter.
    func pulse(_ now: Date) {
        guard !demo, let s = run.start else { return }; let s0 = egg.sound
        if s > now {
            let left = s.timeIntervalSince(now), k = Int(left.rounded(.up)); if k != felt { if felt < 99, k < 3 || k == 3 && felt > 3 { egg.motor.buzz([0.04]) }; felt = k }
            if quiet { cued = nil } else if cued != s, left < 3.9 { cued = s; let l = [(-3.0, 880.0, 0.12), (-2, 880, 0.12), (-1, 880, 0.12), (0, 1760, 0.5)].filter { -$0.0 < left - 0.03 }; s0.pips(l, zero: s) }; listen(); return
        }
        if felt < 99 { felt = 99; cued = nil; egg.motor.buzz([0.25]); touch() }
        let t = run.elapsed(now)
        if voice.tick, !quiet, (egg.base as? Stopwatch)?.w === self { if !s0.ticking && now > tried || now > aligned { aligned = now.addingTimeInterval(60); tried = now.addingTimeInterval(1); let to = t + 0.15; s0.tick(from: now.addingTimeInterval(to.rounded(.up) - t)) } } else if s0.ticking { s0.stopTicks() }      // aligned anew every minute: the clocks of sound and phone differ a little
        if voice.every > 0 {
            let e = Double(voice.every), k = Int(((t - 0.3) / e).rounded(.up)), ahead = Double(k) * e - t        // the next one, or one that is just due
            if k > 0, ahead < 1.2, k != told, !quiet { if !s0.speaking { told = k; s0.say(Said.time(k * voice.every * 10, whole: true) + ".", at: now.addingTimeInterval(ahead)) } else if ahead < 0.1 { told = k; s0.pips([(0, 1320, 0.1)], zero: now.addingTimeInterval(ahead)) } }        // somebody is speaking: only a tone
        }
        listen()
    }
    /// With the iPhone locked nobody calls `pulse`: then the watch does it itself, as long as iOS lets the app live.
    private func listen() {
        guard !Egg.testing, running, !egg.silent, voice.every > 0 || voice.tick || cued != nil else { return }; if !quiet, Date() > kept, !AVAudioSession.sharedInstance().isOtherAudioPlaying { kept = Date().addingTimeInterval(2); egg.sound.stayReady() }; guard loop == nil else { return }
        loop = Task { [weak self] in while let self, self.running, self.voice.every > 0 || self.voice.tick || self.cued != nil { if UIApplication.shared.applicationState == .background { self.pulse(Date()) }; try? await Task.sleep(for: .milliseconds(100)) }; self?.loop = nil }
    }

    /// Everything in one sentence.
    var gist: String {
        let n = now, t = Run.tenths(run.elapsed(n)), d = run.done(n); if run.empty { return "Die Stoppuhr steht auf null." }; if run.counting(n) { return "Start in \(Said.time(Int(run.start!.timeIntervalSince(n).rounded(.up)) * 10, whole: true))." }
        let laps = d.isEmpty ? "" : d.count == 1 ? ", eine Runde in \(Said.time(d[0].time))" : ", \(Said.number(d.count)) Runden" + (run.best(n).map { ", die schnellste war Runde \(Said.number($0.fast.n!)) mit \(Said.time($0.fast.time))" } ?? ", alle gleich schnell")
        return (running ? "Die Stoppuhr läuft seit " + Said.since(t) : "Die Stoppuhr zeigt " + Said.time(t)) + laps + "."
    }
    var facts: String {
        let n = now, l = run.rows(n); return "Stoppuhr (\(run.counting(n) ? "zählt zum Start" : running ? "läuft" : "steht")), Gesamtzeit \(Said.show(Run.tenths(run.elapsed(n)))) (Minuten:Sekunden,Zehntel)." + l.map { " " + ($0.open ? "Laufende Runde \($0.n!)" : $0.n.map { "Runde \($0)" } ?? "Rest") + ": \(Said.show($0.time)), total \(Said.show($0.total))." }.joined()
    }
    /// Questions about the laps, answered without an AI: on the screen and aloud.
    func answer(_ o: Order) -> (String, String) {
        let n = now, d = run.done(n), no = d.isEmpty ? "Noch keine Runde" : "Erst eine Runde"
        func one(_ r: Run.Row, _ w: String) -> (String, String) { ("Runde \(r.n!): \(Said.show(r.time))", "Runde \(Said.number(r.n!)) war die \(w), mit \(Said.time(r.time)).") }
        switch o {
        case .fast, .slow: if let b = run.best(n) { return o == .fast ? one(b.fast, "schnellste") : one(b.slow, "langsamste") }; let t = d.count > 1 ? "Alle gleich schnell" : no; return (t, t + ".")
        case .last: return d.last.map { ("Runde \($0.n!): \(Said.show($0.time))", Said.lap(d)) } ?? (no, no + ".")
        case .mean: guard !d.isEmpty else { return (no, no + ".") }; let t = Int((Double(d.reduce(0) { $0 + $1.time }) / Double(d.count)).rounded()); return ("Im Schnitt \(Said.show(t))", "Im Schnitt \(Said.time(t)) pro Runde.")
        case .number: let t = d.isEmpty ? no : d.count == 1 ? "Eine Runde" : "\(d.count) Runden"; return (t, t + ".")
        default: let t = Run.tenths(run.elapsed(n)); return (Said.show(t), run.empty || run.counting(n) ? gist : Said.time(t) + ".")
        }
    }
}

/// A classic stopwatch: a cream dial in a steel case, a sweeping hand, a small dial for the minutes. Front button: start and stop, right: lap or back to zero.
/// What counts is the moment a button goes down, for start, lap and stop alike: that is when one decides, as with the crown of a real one, and how long
/// the finger rests on it changes nothing. A spoken command counts from its first sound, a countdown from its long tone.
final class Stopwatch: App, Lit {
    override var shares: Bool { true }
    let w: Watch; private(set) var page = 0; private var top = 0, flown: (Double, Date)?
    init(_ e: Egg, _ w: Watch? = nil) { self.w = w ?? e.watch; super.init(e) }
    /// True only for sentences that can mean nothing else: «Stopp» alone could be meant for the music.
    static func takes(_ t: String) -> Bool {
        let r = Store.get("watch", Run()), on = r.start != nil; guard let o = Order.read(t, running: on) else { return false }; let l = t.lowercased(); if l.contains("stoppuhr") || l.firstMatch(of: /\bstopp? uhr/) != nil { return true }
        switch o { case .start, .stop: return l.contains("zeit"); case .lap: return on; case .time: return on && l.contains("wie lange"); case .fast, .slow, .last, .mean, .number: return !r.laps.isEmpty && l.contains("runde"); default: return false }
    }
    /// A filled example for the study list and the picture tests, without any request.
    static func sample(_ e: Egg) -> Stopwatch { let w = Watch(e, demo: true); w.run = Run(start: Date().addingTimeInterval(-102.3), laps: [31.5, 62.4, 94.8]); return Stopwatch(e, w) }

    private var run: Run { w.run }
    private var moving: Bool { w.running || flown.map { -$0.1.timeIntervalSinceNow < 0.4 } ?? false }
    override var fps: Double { moving ? page == 0 ? 60 : 12 : 4 }           // the egg draws 30 pictures a second at most
    /// The screen stays on while it runs: a dark egg would swallow the click that should stop it. After an hour without any button it may go dark; the time goes on.
    override var awake: Bool { w.running && -w.acted.timeIntervalSinceNow < 3600 }
    override var rush: Bool { page == 0 || w.running }                      // at rest the other pages have the double click that reads aloud
    override var firm: Bool { true }
    override var gist: String? { w.gist }
    override var knows: String? { w.facts }
    override var hints: [String] { ["Start", "Stopp", "Runde", "Zurücksetzen", "Zeit", "Wie lange schon", "In 3 Sekunden starten", "Ansage jede Minute", "Welche Runde war die schnellste"] }
    override var nameBack: String { "Start" }
    var lamp: UIColor? { guard let s = run.start else { return nil }; let t = -s.timeIntervalSinceNow; return t < 0 ? t > -3.05 && -t - (-t).rounded(.down) > 0.8 ? C.acc : nil : t < 0.8 && run.sum == 0 && w.counted ? C.green : nil }

    override func open() { w.touch(); if !Egg.testing { _ = EggSpeaker.impulse(44100) } }        // the filter of the loudspeaker takes a moment the first time
    override func close() { egg.sound.stopTicks(); UIApplication.shared.isIdleTimerDisabled = false }
    override func lock() { UIApplication.shared.isIdleTimerDisabled = false }
    override func tick() { if UIApplication.shared.isIdleTimerDisabled != awake { UIApplication.shared.isIdleTimerDisabled = awake } }       // the iPhone would lock itself

    // ---- buttons and voice
    /// When the button went down. Without one, or long ago: now.
    private func moment(_ k: Int) -> Date { let n = w.now; guard let d = egg.downAt[k], n.timeIntervalSince(d) < 1.2, d <= n else { return n }; return d }
    /// The first sound of what was said; if the recording does not tell, when the microphone opened; if both are long ago (the slide was on), now.
    static func word(_ first: Date?, _ opened: Date?, _ now: Date) -> Date { [first, opened].compactMap { $0 }.first { $0 <= now && now.timeIntervalSince($0) < 8 } ?? now }
    override func press() { press(at: moment(0)) }
    func press(at d: Date) { w.running ? w.stop(d) : w.start(d); egg.dirty = true }
    override func next() {
        if w.running { w.lap(moment(1)); return }
        switch page { case 1: let n = run.rows(w.now).count; top = top + 4 < n ? top + 4 : 0; case 2: let i = Voice.steps.firstIndex(of: w.voice.every) ?? 0; w.voice.every = Voice.steps[(i + 1) % Voice.steps.count]; default: reset() }
    }
    private func reset() { let t = run.elapsed(w.now); if t > 0 { flown = (t, Date()) }; w.reset(); top = 0 }
    override func back() -> Bool { if page > 0 { go(0); return true }; return false }
    private func go(_ p: Int) { page = p; top = 0; egg.dirty = true }
    override func swipe(_ dx: Int, _ dy: Int) {
        if dx != 0 { go(max(0, min(2, page - dx))); return }
        if page == 1 { let n = run.rows(w.now).count; if dy < 0 { if top + 4 < n { top += 4 } } else { top = max(0, top - 4) } } else if page == 0, dy < 0 { go(1) }
    }
    override func heard(_ t: String) {
        let at = Self.word(egg.sound.wordAt, egg.spoke, w.now); guard let o = Order.read(t, running: w.running) else { egg.command(t); return }; w.touch()
        switch o {
        case .show: go(0)
        case .start: w.running ? egg.note("Läuft schon") : w.start(at)
        case .stop: w.running ? w.stop(at) : egg.note("Steht schon")
        case .lap: if !w.running { egg.note("Die Stoppuhr steht") } else { w.lap(at) }
        case .reset: reset()
        case .again: w.reset(); w.start(at)
        case .laps: go(1)
        case .time: let a = w.answer(o); egg.note(a.0); egg.sound.say(a.1)
        case .fast, .slow, .last, .mean, .number: let a = w.answer(o); go(1); egg.note(a.0); egg.sound.say(a.1)
        case .count(let d): countdown(d)
        case .every(let s): if Voice.steps.contains(s) { w.voice.every = s; egg.note(s == 0 ? "Keine Ansagen" : "Ansage alle \(Voice.names[Voice.steps.firstIndex(of: s)!])") } else { go(2); egg.note("Geht nur so oft") }
        case .tick(let b): w.voice.tick = b; egg.note(b ? "Tickt" : "Tickt nicht")
        }
    }
    private func countdown(_ d: Double) { if w.running { egg.note("Läuft schon") } else if d < 1 || d > 600 { egg.note("Höchstens 10 Minuten") } else { go(0); w.count(d) } }
    override func more(_ i: Int?) -> More {
        var l: [Act] = w.running ? [] : [Act("🚦", "In 3 s los") { [self] in countdown(3) }]; if page != 1 { l.append(Act("🏁", "Runden") { [self] in go(1) }) }; if page != 2 { l.append(Act("📢", "Ansagen") { [self] in go(2) }) }
        l.append(Act("🔊", "Vorlesen") { [self] in egg.sound.say(w.gist) }); if run.empty, w.old != nil { l.append(Act("↩️", "Zurückholen") { [self] in w.bring() }) } else if !w.running, !run.empty { l.append(Act("🔁", "Auf null") { [self] in reset() }) }
        return More(title: "Stoppuhr", acts: l, text: w.gist, common: false)
    }

    // ---- pictures
    private static let cream = rgb(246, 239, 222), ink = rgb(28, 27, 30), steel = rgb(28, 38, 84), faint = rgb(112, 104, 90), small = CGPoint(x: 233, y: 158)
    /// Case and dial, drawn once: 300 marks, a fifth of a second each, as on a mechanical watch that beats five times a second.
    private static let dial: UIImage = {
        let c = Canvas(); c.frame { s in
            let g = s.cg, mid = CGPoint(x: 233, y: 233), rgbs = CGColorSpaceCreateDeviceRGB()
            let light = [205, 92, 62, 128, 72, 128, 62, 92, 205] as [CGFloat]                     // polished steel: how bright every 45 degrees
            for i in 0..<720 { let x = CGFloat(i) / 90, k = Int(x), v = Int(light[k] + (light[k + 1] - light[k]) * (x - CGFloat(k))); s.arc(233, CGFloat(i) / 2, CGFloat(i) / 2 + 0.8, rgb(v, v + 2, v + 6), 36) }
            s.arc(233, 0, 360, rgb(20, 20, 22), 2); s.arc(203, 0, 360, rgb(36, 36, 40), 5); s.arc(199, 0, 360, rgb(222, 222, 226), 1.5)
            g.saveGState(); g.addEllipse(in: CGRect(x: 35, y: 35, width: 396, height: 396)); g.clip(); g.drawRadialGradient(CGGradient(colorsSpace: rgbs, colors: [rgb(252, 247, 234).cgColor, cream.cgColor, rgb(224, 212, 186).cgColor] as CFArray, locations: [0, 0.75, 1])!, startCenter: mid, startRadius: 0, endCenter: mid, endRadius: 200, options: []); g.restoreGState()
            s.quiet = true
            for i in 0..<300 { let a = CGFloat(i) * 1.2, five = i % 25 == 0, one = i % 5 == 0; s.line([at(193, a), at(five ? 171 : one ? 178 : 185, a)], ink, five ? 4.5 : one ? 2.2 : 1) }
            for k in 1...12 { let p = at(146, CGFloat(k) * 30); s.text(p.x, p.y + 13, "\(k * 5)", 37, ink, 500) }
            let o = small; s.arc(50, 0, 360, rgb(206, 194, 168), 1.5, centre: o)
            for i in 0..<30 { let t = (CGFloat(i) * 12 - 90) * .pi / 180, r: CGFloat = i % 5 == 0 ? 37 : 42; s.line([CGPoint(x: o.x + 48 * cos(t), y: o.y + 48 * sin(t)), CGPoint(x: o.x + r * cos(t), y: o.y + r * sin(t))], ink, i % 5 == 0 ? 2.5 : 1.2) }
            for (t, a) in [("30", 0.0), ("10", 120), ("20", 240)] { let r = (a - 90) * .pi / 180; s.text(o.x + 23 * cos(r), o.y + 23 * sin(r) + 8, t, 22, ink, 600) }
        }; return UIImage(cgImage: c.image()!)
    }()
    private func hand(_ s: Canvas, _ a: CGFloat, _ c: CGPoint, _ f: () -> Void) { let g = s.cg; g.saveGState(); g.translateBy(x: c.x, y: c.y); g.rotate(by: a * .pi / 180); g.setShadow(offset: CGSize(width: 2, height: 4), blur: 4, color: UIColor(white: 0, alpha: 0.35).cgColor); g.beginTransparencyLayer(auxiliaryInfo: nil); f(); g.endTransparencyLayer(); g.restoreGState() }
    /// The time to show. While the front button is down the hand already stands where the click will stop it.
    private var shown: Double {
        if let f = flown, run.empty { let p = -f.1.timeIntervalSinceNow / 0.35; if p < 1 { return (f.0.truncatingRemainder(dividingBy: 60)) * (1 - p) * (1 - p) } }
        if w.running, w.still == nil, egg.down.contains(0), !egg.listening, let d = egg.downAt[0] { return run.elapsed(d) }; return run.elapsed(w.now)
    }
    override func draw(_ s: Canvas) { switch page { case 1: drawLaps(s); case 2: drawVoice(s); default: face(s) } }
    private func face(_ s: Canvas) {
        let n = w.now, t = shown, rows = run.rows(n); s.image(Self.dial, CGRect(x: 0, y: 0, width: 466, height: 466))
        if run.counting(n), let d = run.start { s.dot(Self.small, 52, rgb(251, 246, 233)); s.dot(233, 233, 112, Self.ink); s.text(233, 282, "\(Int(d.timeIntervalSince(n).rounded(.up)))", 136, C.acc, fit: 190); s.tabs(next: false); return }
        s.text(233, 308, Said.show(Run.tenths(t)), 48, Self.ink, 600, fit: 196)
        if let r = rows.last { s.text(233, 335, (r.n.map { "Runde \($0)  " } ?? "Rest  ") + Said.show(r.time), 24, Self.faint, 600, fit: 176) } else if run.empty { s.text(233, 335, "Knopf: Start", 24, Self.faint, 600) }
        s.hit(CGRect(x: 133, y: 262, width: 200, height: 110)) { [self] in go(1) }
        hand(s, CGFloat(t / 1800 * 360), Self.small) { s.poly([CGPoint(x: -2.5, y: 9), CGPoint(x: 2.5, y: 9), CGPoint(x: 1, y: -40), CGPoint(x: -1, y: -40)], Self.steel); s.dot(0, 0, 5, Self.steel) }
        hand(s, CGFloat(t.truncatingRemainder(dividingBy: 60) * 6), CGPoint(x: 233, y: 233)) {
            s.poly([CGPoint(x: -3.2, y: 0), CGPoint(x: 3.2, y: 0), CGPoint(x: 0.9, y: -191), CGPoint(x: -0.9, y: -191)], Self.steel); s.poly([CGPoint(x: -3, y: 0), CGPoint(x: 3, y: 0), CGPoint(x: 4, y: 32), CGPoint(x: -4, y: 32)], Self.steel); s.dot(0, 36, 10, Self.steel); s.dot(0, 0, 10, Self.steel)
        }
        s.dot(233, 233, 4, rgb(214, 190, 130))
        s.tabs()
    }
    private func drawLaps(_ s: Canvas) {
        let n = w.now, l = Array(run.rows(n).reversed()), b = run.best(n); s.text(233, 72, Said.show(Run.tenths(shown)), 44, C.white, 600, fit: 200)
        if l.isEmpty { s.text(233, 210, "Noch keine Runde", 34, C.white, 500); s.text(233, 256, w.running ? "Rechter Knopf: neue Runde" : "Zuerst die Uhr starten", 27, C.sub, 400) }
        else { s.text(176, 112, "Runde", 22, C.sub, 400, .mid); s.text(345, 112, "Total", 22, C.sub, 400, .mid) }
        top = min(top, max(0, (l.count - 1) / 4 * 4))
        for (i, r) in l.dropFirst(top).prefix(4).enumerated() {
            let y = 166 + CGFloat(i) * 59, fast = b?.fast.n == r.n && r.n != nil && !r.open, slow = b?.slow.n == r.n && r.n != nil && !r.open; if fast || slow { s.rect(40, y - 39, 426, y + 15, fast ? rgb(20, 62, 36) : rgb(74, 42, 22), 28) }
            if fast { s.emo(66, y - 12, "🐇", 34) } else if slow { s.emo(66, y - 12, "🐢", 34) }
            s.text(116, y, r.n.map(String.init) ?? "Rest", r.n == nil ? 24 : 30, C.sub, 500, .mid, fit: 62); s.text(286, y, Said.show(r.time), 40, r.open ? C.acc : C.white, 600, .right, fit: 136); s.text(404, y, Said.show(r.total), 27, C.sub, 400, .right, fit: 110); if i < 3, !fast, !slow, i + top + 1 < l.count { s.rect(90, y + 17, 376, y + 18.5, C.dark) }
        }
        let k = (l.count + 3) / 4; if k > 1 { s.text(233, 388, "\(top / 4 + 1) von \(k)", 22, C.sub, 400) }; s.tabs(next: w.running || k > 1)
    }
    private func drawVoice(_ s: Canvas) {
        s.text(233, 106, "Zeit ansagen", 30, C.white, 600)
        for (i, v) in Voice.steps.enumerated() { let on = w.voice.every == v, x = 233 + CGFloat(i - 2) * 80; s.pill(x, 176, 74, 54, Voice.names[i], on ? C.acc : C.dark, 25, ink: on ? C.ink : C.white) { [self] in w.voice.every = v } }
        for (i, (t, on)) in [("Runden und Stopp ansagen", w.voice.laps), ("Jede Sekunde ticken", w.voice.tick)].enumerated() {
            let y = 244 + CGFloat(i) * 56; s.tick(70, y, 21, on); s.text(106, y + 10, t, 27, C.white, 500, .left, fit: 320); s.hit(CGRect(x: 30, y: y - 27, width: 406, height: 54)) { [self] in if i == 0 { w.voice.laps.toggle() } else { w.voice.tick.toggle() } }
        }
        if egg.silent { s.text(233, 368, "Der Ton ist aus", 27, C.acc, 500) } else if w.running { s.text(233, 368, Said.show(Run.tenths(shown)), 40, C.white, 600, fit: 200) } else { s.pill(233, 362, 224, 54, "In 3 s starten", C.btn, 27) { [self] in countdown(3) } }
        s.tabs()
    }
}

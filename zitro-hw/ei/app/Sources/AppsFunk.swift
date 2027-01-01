import AVFoundation
import UIKit

/// «Funkgerät»: a real call between two eggs in the same WiFi. Hold the front button to speak, let go to listen: the egg's microphone has a lock in hardware, and nothing takes the echo away.
final class FunkCall: App, Lit {
    let talk: FunkTalk; var demo: (time: Int, mine: Bool, heard: Bool)?; private var ring = Date.distantPast, rang = false, shown = Date()
    init(_ e: Egg, _ t: FunkTalk) { talk = t; super.init(e) }
    private var name: String { talk.peer.name }
    override var rush: Bool { true }
    override var ownMic: Bool { true }
    override var awake: Bool { talk.over == nil }
    override var fps: Double { egg.listening || talk.other == .talks ? 15 : 5 }
    var lamp: UIColor? { switch talk.state { case .over: nil; case .incoming: Int(Date().timeIntervalSince1970 * 2) % 2 == 0 ? C.green : nil; default: C.green } }

    // ---- the microphone: only in an accepted call, only while the front button is down, and not while the other one speaks
    override var deaf: Bool { !(talk.open && talk.other != .talks && egg.down.contains(0)) }
    override var wire: ((AVAudioPCMBuffer) -> Void)? { let v = talk.voice; return { v?.speak($0) } }
    override func micDown() { talk.voice?.mute(true); talk.voice?.talk(true) }
    override func micUp() { talk.voice?.talk(false); egg.sound.drop() }
    /// The iPhone shows something else on top: nobody holds the button any more.
    override func lock() { if egg.listening { talk.voice?.talk(false); egg.cutMic() } }
    override func tick() {
        if egg.slide, talk.over == nil { egg.setSlide(false); egg.note("Zum Sprechen halten") }
        if talk.state == .incoming, demo == nil, -ring.timeIntervalSinceNow > 2.5 { ring = Date(); egg.motor.buzz([0.5, 0.5]) }
        if talk.state == .incoming, demo == nil, !rang, !egg.silent { rang = true; egg.sound.alarm() } else if rang, egg.silent { rang = false; egg.sound.stopTone() }
    }

    // ---- pictures
    private var time: String { let t = demo?.time ?? Int(talk.length); return String(format: "%02d:%02d", t / 60, t % 60) }
    /// The first line is also what is said when another program lies on top.
    static func say(_ e: FunkTalk.End) -> (String, String) {
        switch e {
        case .mine: ("Aufgelegt", ""); case .theirs: ("Hat aufgelegt", ""); case .declined: ("Gerade nicht", "Der Anruf wurde abgelehnt."); case .busy: ("Besetzt", "Gerade in einem anderen Gespräch.")
        case .silent: ("Nimmt nicht ab", "Versuch es später nochmals."); case .missed: ("Anruf verpasst", ""); case .lost: ("Verbindung weg", "Seid ihr noch im selben WLAN, und ist die App auf beiden Handys offen?")
        case .away: ("Nicht erreichbar", "Auf beiden Handys muss die App offen sein, entsperrt und im selben WLAN.") }
    }
    private func wave(_ s: Canvas, _ c: UIColor = C.acc) { let l: [Float] = demo == nil ? talk.voice?.count.levels ?? [] : [0.02, 0.05, 0.08, 0.1, 0.06, 0.09, 0.04, 0.06, 0.02]; for i in 0..<9 { let v = i < l.count ? l[i] : 0, h = 12 + 64 * CGFloat(min(1, v * 7)), x = 233 + CGFloat(i - 4) * 18; s.rect(x - 5, 325 - h / 2, x + 5, 325 + h / 2, c, 5) } }
    override func draw(_ s: Canvas) {
        switch talk.state {
        case .looking, .ringing: s.emo(233, 116, "📞", 60); s.text(233, 215, name, 66, fit: 380); s.text(233, 262, talk.state == .looking ? "wird gesucht …" : "es klingelt …", 30, C.sub, 400)
            if talk.state == .looking { s.para("Nur im selben WLAN, mit offener App auf beiden Handys", 24, C.sub, y: 312, lh: 32) }; s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .incoming: s.ring(1, C.green, inset: 4, width: 14); s.text(233, 130, "Anruf", 30, C.sub, 400); s.text(233, 230, name, 72, fit: 380); s.text(233, 300, "Knopf drücken", 30, C.white, 400); s.text(233, 338, "zum Annehmen", 30, C.white, 400); s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .talk:
            let mine = demo?.mine ?? (egg.listening && egg.top === self), flows = demo != nil || Egg.testing || egg.sound.taken, heard = demo?.heard ?? (talk.other == .talks); s.ring(1, C.green, inset: 4, width: 6); s.text(233, 92, time, 28, C.sub, 400); s.text(233, 215, name, 66, fit: 380)
            let (t, c): (String, UIColor) = mine ? talk.notThere ? ("hört gerade nicht zu", C.acc) : flows ? ("hört dich", C.green) : (egg.sound.problem ?? "Moment …", C.acc) : heard ? ("spricht", C.acc) : talk.notThere ? ("hört gerade nicht zu", C.acc) : demo != nil || talk.open ? ("Halten zum Sprechen", C.white) : ("verbindet …", C.sub); s.text(233, 262, t, 30, c, 500, fit: 400)
            if egg.silent, !mine { s.text(233, 306, "Du hörst nichts: stumm", 24, C.sub, 400); s.pill(233, 350, 150, 48, "Ton an", C.btn, 26) { [egg] in egg.silent = false } }
            else if mine { if demo != nil { wave(s, C.btn) } else { egg.bars(s, 233, 325, C.btn) } } else if heard { wave(s) } else { s.text(233, 318, "Loslassen zum Hören", 24, C.sub, 400) }
            s.tabs(next: false, back: .cancel, live: mine)
        case .over(let e): let head = Self.say(e).0, more = e == .away && egg.funk.denied ? "Erlaube in den iPhone-Einstellungen bei Zitro Ei «Lokales Netzwerk»." : Self.say(e).1; s.text(233, 124, name, 34, C.sub, 500, fit: 270); s.text(233, 196, head, 44, fit: 400); if !more.isEmpty { s.para(more, 27, C.white, y: 246, lh: 36) } else if talk.began != nil || demo != nil && e != .missed { s.text(233, 250, "\(time) Minuten", 32, C.sub, 400) }; s.text(233, 386, "Knopf: fertig", 27, C.acc, 600); s.tabs(next: false, a: false) }
    }
    override var gist: String? { switch talk.state { case .looking, .ringing: "\(name) wird angerufen."; case .incoming: "\(name) ruft an. Einmal drücken nimmt ab."; case .talk: "Im Gespräch mit \(name). Halten zum Sprechen."; case .over(let e): "\(name): \(Self.say(e).0). \(Self.say(e).1)" } }

    // ---- buttons
    override func press() {
        switch talk.state {
        case .incoming: if (egg.downAt[0] ?? .distantFuture) > shown.addingTimeInterval(0.5) { egg.funk.accept(talk) }          // a press that was meant for the program before does not answer, however long it lasts
        case .over: if (egg.downAt[0] ?? .distantFuture) > (talk.ended ?? .distantPast).addingTimeInterval(0.5) { egg.leave() }    // nor does letting go of the button, or a press still meant for speaking, call again
        case .talk: egg.note(talk.other == .talks ? "\(name) spricht gerade" : talk.open ? "Halten zum Sprechen" : "Einen Moment")
        default: break }
    }
    override func back() -> Bool { if talk.over != nil { return false }; let was = talk.state; egg.funk.finish(talk, was == .incoming ? .declined : .mine, say: was == .incoming ? .decline : .bye); return was == .talk }
    override var nameNext: String { talk.state == .looking || talk.state == .ringing || talk.state == .incoming ? "" : "Menü" }
    override var nameBack: String { talk.over == nil ? "Auflegen" : "Start" }
    override func holdNext() { if talk.over != nil { super.holdNext() } else if talk.state == .talk { egg.lay(Wheel(egg, name, more(nil).acts)) } }                 // the menu would hang up
    override func more(_ i: Int?) -> More {
        switch talk.state {
        case .looking, .ringing: More(title: name, acts: [Act("📴", "Abbrechen") { [self] in end() }], common: false)
        case .incoming: More(title: name, acts: [Act("📴", "Ablehnen") { [self] in end() }, Act("📞", "Annehmen") { [self] in egg.funk.accept(talk) }, Act("🔇", "Nicht klingeln") { [egg] in egg.silent = true }], common: false)
        case .talk: More(title: name, acts: [Act("🧩", "MATI") { [egg] in egg.open(MatiBoard(egg), id: "mati") }, Act("🔊", "Lauter") { [egg] in egg.sound.volume += 0.15 }, Act("🔉", "Leiser") { [egg] in egg.sound.volume -= 0.15 }, Act("📴", "Auflegen") { [self] in end() }], common: false)
        case .over: More(title: name, acts: [Act("📞", "Nochmals") { [self] in egg.leave(); egg.open(FunkCall(egg, egg.funk.call(talk.peer)), id: "calls") }, Act("🏠", "Start") { [egg] in egg.home() }], common: false) }
    }
    private func end() { if !back() { egg.leave() } }

    /// For the study list and the pictures: no line, no sound.
    static func sample(_ e: Egg, _ s: FunkTalk.State = .talk, mine: Bool = false, heard: Bool = true, name: String = "Mama") -> FunkCall { let t = FunkTalk(FunkPeer(id: "x", name: name, first: true), outgoing: s != .incoming); t.state = s; let c = FunkCall(e, t); c.demo = (134, mine, heard); return c }
}

/// Someone who is not paired yet: what it takes, and the test call, which is called that.
final class FunkStart: App {
    let name: String; init(_ e: Egg, _ n: String) { name = n; super.init(e) }
    override func draw(_ s: Canvas) {
        s.text(233, 92, name, 42, fit: 200); s.text(233, 130, "noch nicht gekoppelt", 25, C.acc, 500); s.para("Zum Anrufen braucht ihr beide diese App, offen und im selben WLAN. Koppeln müsst ihr nur einmal.", 25, C.white, y: 178, lh: 33)
        s.pill(233, 318, 220, 54, "Koppeln", C.btn, 30) { [self] in press() }; s.pill(233, 378, 220, 44, "Testanruf: Echo", C.dark, 25) { [self] in next() }; s.tabs()
    }
    override var gist: String? { "\(name) ist noch nicht gekoppelt. Einmal drücken startet das Koppeln. Der rechte Knopf macht einen Testanruf, bei dem du nur dein Echo hörst." }
    override func press() { let e = egg, n = name; e.leave(); e.open(FunkPairing(e, n), id: "calls") }
    override func next() { let e = egg, n = name; e.leave(); e.open(Call(e, n), id: "calls") }
}

/// Pairing: both wearers open this page, compare six digits and say yes.
final class FunkPairing: App {
    let name: String; private(set) var meet: FunkMeet!; private let demo: FunkMeet.State?
    init(_ e: Egg, _ n: String, demo: FunkMeet.State? = nil) { name = n; self.demo = demo; super.init(e) }
    private var state: FunkMeet.State { demo ?? meet?.state ?? .seek }
    override var rush: Bool { true }
    override var awake: Bool { switch state { case .seek, .code, .wait: true; default: false } }
    override func open() { if demo == nil, meet == nil { meet = egg.funk.begin(name) } }
    override func close() { if let m = meet, m.state != .done { egg.funk.leave(m); m.state = .failed("Unterbrochen") } }
    override var deaf: Bool { true }
    private func digits(_ s: Canvas, _ c: String, _ y: CGFloat) { let q = s.quiet; s.quiet = true; s.text(233, y, "\(c.prefix(3)) \(c.suffix(3))", 76, C.acc, 700); s.quiet = q }
    override func draw(_ s: Canvas) {
        switch state {
        case .seek: s.text(233, 88, name, 34, C.white, 600, fit: 200)
            if egg.funk.denied { s.para("Das iPhone lässt die App nicht ins lokale Netz. Einstellungen, Zitro Ei: «Lokales Netzwerk» einschalten.", 27, C.white, y: 168, lh: 37) }
            else { let t = demo == nil ? Date().timeIntervalSince1970 : 1.3; for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 34, 140, 7 + 5 * abs(sin(t * 2.5 - Double(i) * 0.6)), C.btn) }; s.text(233, 204, "Suche das andere Ei", 32, C.white, 500); s.para("Auf dem anderen Handy: Zitro Ei, Anrufe, deinen Namen wählen, Koppeln. Beide im selben WLAN.", 25, C.sub, y: 250, lh: 34) }; s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .code(let c): s.text(233, 96, "Steht auf beiden", 29, C.white, 500); s.text(233, 132, "dieselbe Zahl?", 29, C.white, 500); digits(s, c, 224)
            s.pill(147, 302, 150, 72, "Ja", rgb(22, 130, 70), 36) { [self] in yes() }; s.pill(319, 302, 150, 72, "Nein", C.key, 36) { [self] in if let m = meet { egg.funk.no(m) } }; s.text(233, 384, "Nebeneinander halten", 23, C.sub, 400); s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .wait(let c): digits(s, c, 200); s.text(233, 268, "Warte auf das Ja", 32, C.white, 500); s.text(233, 308, "auf dem anderen Ei", 32, C.white, 500); s.tabs(next: false, menu: false, back: .cancel, a: false)
        case .done: s.emo(233, 132, "✅", 76); s.text(233, 232, name, 52, fit: 380); s.text(233, 280, "ist gekoppelt", 32, C.white, 500); s.text(233, 330, "Knopf: anrufen", 28, C.acc, 600); s.tabs(next: false, a: false)
        case .failed(let t): s.emo(233, 124, "⚠️", 66); s.para(t, 34, C.white, 500, y: 222, lh: 44); s.text(233, 352, "Knopf: nochmals", 28, C.acc, 600); s.tabs(next: false, a: false) }
    }
    override var gist: String? { switch state { case .seek: "Ich suche das andere Ei."; case .code(let c), .wait(let c): "Die Zahl ist \(c.map(String.init).joined(separator: " "))."; case .done: "\(name) ist gekoppelt."; case .failed(let t): t } }
    private func yes() { if let m = meet, -m.shown.timeIntervalSinceNow > 0.8 { egg.funk.yes(m) } }
    override func press() { switch state { case .code: egg.note("Tipp auf Ja oder Nein"); case .done: if let p = egg.funk.book.named(name) { let e = egg; e.leave(); e.open(FunkCall(e, e.funk.call(p)), id: "calls") }; case .failed: meet = egg.funk.begin(name); default: break } }
    override func more(_ i: Int?) -> More { More(common: false, secret: true) }
}

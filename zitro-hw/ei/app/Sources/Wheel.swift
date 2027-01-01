import UIKit

/// What a long touch offers. The finger may slide to a field and let go, or tap it afterwards.
final class Wheel: App {
    override var rush: Bool { true }
    let title: String, l: [Act]; private var sel = -1
    init(_ e: Egg, _ t: String, _ a: [Act]) { title = t; l = a; super.init(e) }
    override var fps: Double { 12 }
    private var w: CGFloat { 360 / CGFloat(max(1, l.count)) }
    private func field(_ p: CGPoint) -> Int? { let r = hypot(p.x - 233, p.y - 233); guard r > 92 else { return nil }; var a = atan2(p.x - 233, 233 - p.y) * 180 / .pi + w / 2; if a < 0 { a += 360 }; return Int(a / w) % l.count }
    override func draw(_ s: Canvas) {
        for (i, x) in l.enumerated() { let a = CGFloat(i) * w, p = at(164, a); s.sector(92, 232, a - w / 2, a + w / 2, i == sel ? C.btn : C.dark, gap: l.count > 1 ? 5 : 0) { [self] in go(i) }; s.emo(p.x, p.y - 14, x.emoji, 46); s.text(p.x, p.y + 34, x.name, 24, C.white, 500, fit: l.count > 4 ? 112 : 136) }
        s.para(title, 26, C.white, 600, y: title.count > 14 ? 212 : 230, margin: 150, lh: 30, until: 244); s.text(233, 276, "zurück", 21, C.sub, 400); s.hit(233, 233, 88) { [egg] in egg.lay(nil) }
    }
    private func go(_ i: Int) { egg.lay(nil); l[i].act() }
    func under(_ p: CGPoint, from o: CGPoint) { let n = hypot(p.x - o.x, p.y - o.y) > 40 ? field(p) ?? -1 : -1; if n != sel { sel = n; if n >= 0 { egg.motor.buzz([0.03]) } } }
    func letGo(_ p: CGPoint, from o: CGPoint) { if hypot(p.x - o.x, p.y - o.y) > 40, let i = field(p) { go(i) } else { sel = -1 } }
    override func next() { sel = (sel + 1) % l.count }
    override func press() { sel < 0 ? egg.lay(nil) : go(sel) }
}

/// Both upper buttons clicked together: what one needs quickly in any program.
final class Quick: App {
    override var rush: Bool { true }
    override var fps: Double { 4 }
    override func draw(_ s: Canvas) {
        let off = egg.net.mode == .off
        let l: [(String, String, UIColor, () -> Void)] = [(egg.silent ? "🔈" : "🔇", egg.silent ? "Ton an" : "Stumm", egg.silent ? C.btn : C.dark, { [egg] in egg.silent.toggle() }), ("🔊", "Lauter", C.dark, { [egg] in egg.sound.volume += 0.1; if !egg.silent { egg.sound.blip(900) } }), (off ? "📶" : "✈️", off ? "Netz an" : "Netz aus", off ? C.btn : C.dark, { [egg] in egg.net.toggle(); egg.state += 1 }),
            ("⏱️", "5 Minuten", C.dark, { [egg] in egg.lay(nil); TimerApp(egg).start(300, "Timer"); egg.note("Timer läuft") }), ("🌙", "Sperren", C.dark, { [egg] in egg.sleep() }), ("🔉", "Leiser", C.dark, { [egg] in egg.sound.volume -= 0.1; if !egg.silent { egg.sound.blip(900) } })]
        for (i, x) in l.enumerated() { let a = CGFloat(i) * 60, p = at(148, a); s.sector(88, 197, a - 30, a + 30, x.2) { x.3() }; s.emo(p.x, p.y - 13, x.0, 40); s.text(p.x, p.y + 28, x.1, 21, C.white, 500, fit: 104) }
        s.text(233, 240, clockText(Date()), 46); s.text(233, 274, egg.silent ? "stumm" : "Ton \(Int((egg.sound.volume * 100).rounded()))", 22, C.sub, 400); s.hit(233, 233, 84) { [egg] in egg.lay(nil) }; egg.status(s)
    }
    override func press() { egg.lay(nil) }
    override func next() { egg.lay(nil) }
}

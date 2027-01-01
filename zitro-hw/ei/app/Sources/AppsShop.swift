import UIKit

/// «Verkäuferlis»: English (or German, if chosen) at the counter of a café, a bakery or a shop. The child sells (listening: tap the goods or say them) or shops from a list in
/// pictures (speaking). The flow is the stick's (`shop.ino`), the rules are in `Shop.swift`, the pictures in `Resources/shop` (`tools/shop_pictures.py`).
final class ShopGame: App {
    override var rush: Bool { true }
    enum Stage { case start, play, done }
    enum Bubble { case dots, pictures, heart }
    enum Mood { case fine, puzzled, glad }
    var stage = Stage.start
    var place: Shop.Place = Store.get("shopPlace", .cafe) { didSet { Store.set("shopPlace", place) } }
    var sells: Bool = Store.get("shopSells", true) { didSet { Store.set("shopSells", sells) } }
    var german: Bool = Store.get("shopGerman", false) { didSet { Store.set("shopGerman", german) } }
    var money: Shop.Money = Store.get("shopMoney", .none) { didSet { Store.set("shopMoney", money) } }
    private var talk: Shop.Tongue { german ? .de : .en }
    /// 0: still to come, 1: right the first time, 2: served in the end.
    var stars: [Int] = [], order: [Shop.Line] = [], counter: [Shop.Line] = [], person = Shop.dressed(Shop.people[2]), bubble = Bubble.dots, mood = Mood.fine, marks: [Bool] = []
    private(set) var turn = 0, tries = 0, helps = 0, served = false, sentence = "", line = "", note = ""
    private var queue: [Shop.Person] = [], last = Shop.Heard(), adding = false, asked: Shop.Good?, came = Date.distantPast, felt = Date.distantPast, did = Date()

    /// After the goods, if money is played with: what it costs, the guest's note, and the pieces on the counter with their number.
    private(set) var paying = false, due = 0, given = 0, laid: [Int: Int] = [:], payTries = 0, payHelps = 0; private var atOnce = false
    var goal: Int { sells ? given - due : due }
    var sum: Int { laid.reduce(0) { $0 + $1.key * $1.value } }

    override var fps: Double { stage == .play && (egg.sound.speaking || -came.timeIntervalSinceNow < 0.8 || -felt.timeIntervalSinceNow < 0.8) ? 30 : 6 }
    override var awake: Bool { stage == .play && -did.timeIntervalSinceNow < 120 }
    override var tongue: String { stage == .play && !german ? "en" : "de" }
    override var hints: [String] { stage == .play ? place.goods.flatMap { [talk.word($0), talk.phrase($0, 1), talk.phrase($0, 2), talk.phrase($0, 3)] } + talk.hints : [] }
    override func close() { egg.sound.stopTalk() }
    override func lock() { egg.sound.stopTalk() }
    override func micDown() { did = Date(); note = "" }

    // ---- speaking
    /// The person on the screen says it. False when nobody can hear it: then it is shown.
    @discardableResult private func say(_ t: String, slow: Bool = false) -> Bool {
        line = t; let on = voice(t, Speaker(woman: person.kind == .man ? false : person.kind == .woman ? true : person.pitch > 1, pitch: person.pitch, rate: slow ? 0.62 : 0.88)); if !on, note.isEmpty { note = t }; return on
    }
    private func voice(_ t: String, _ who: Speaker) -> Bool { guard !egg.silent, egg.sound.volume > 0 else { egg.sound.stopTalk(); return false }; return egg.sound.say(t, lang: german ? "de" : "en", who: who) || Egg.testing }

    // ---- the round
    func begin() { turn = 0; stars = Array(repeating: 0, count: Shop.guests); queue = sells ? Shop.queue() : Array(repeating: Shop.seller(place), count: Shop.guests); stage = .play; meet() }
    private func meet() { meet(Shop.order(place, turn, money, sells: sells)) }
    func meet(_ o: [Shop.Line]) {
        did = Date(); order = o; counter = []; marks = []; tries = 0; helps = 0; served = false; note = ""; last = Shop.Heard(); adding = false; asked = nil; mood = .fine; bubble = .dots; paying = false; laid = [:]
        if sells || turn == 0 { came = Date() }; person = queue[min(turn, queue.count - 1)]; egg.state += 1
        if sells { sentence = talk.sentence(order); if !say(sentence) { bubble = .pictures; note = "" } } else { say(talk.greeting(turn)) }
    }
    func advance() { egg.sound.stopTalk(); turn += 1; if turn < Shop.guests { meet() } else { stage = .done; did = Date() } }
    /// The goods are right; with money the paying comes first, and its words instead of these.
    private func finish(_ first: Bool, _ words: String) {
        if money != .none, !paying, pay(first) { return }
        stars[turn] = first ? 1 : 2; served = true; feel(.glad); if sells || paying { bubble = .heart }; egg.motor.buzz([0.05, 0.08]); say(words)
    }
    private func pay(_ first: Bool) -> Bool {
        due = Shop.total(order, money); given = sells ? Shop.note(due, money) : 0; guard goal > 0 else { return false }; atOnce = first; paying = true; laid = [:]; payTries = 0; payHelps = 0; marks = []; note = ""; feel(.glad)
        sentence = sells ? talk.pays(due, given) : talk.costs(order, due); if !say(sentence) { note = "" }; return true                       // what it costs is on the screen anyway
    }
    /// A coin or note is laid down; with whole francs somebody counts along, from the price up to the note when giving change.
    func lay(_ v: Int) { guard paying, !served else { return }; did = Date(); note = ""; laid[v] = min(9, laid[v, default: 0] + 1); counted() }
    func pick(_ v: Int) { guard paying, !served, let n = laid[v] else { return }; did = Date(); note = ""; laid[v] = n > 1 ? n - 1 : nil; counted() }
    private func counted() { egg.motor.buzz([0.03]); if money == .francs, sum > 0 { tell(talk.count(sells ? due + sum : sum)) } }
    private func settle() {
        guard sum > 0 else { egg.note("Tipp auf das Geld"); return }; note = ""
        if sum == goal { finish(atOnce && payTries == 0 && payHelps < 2, talk.thanks(sells: sells)) } else { payTries += 1; feel(.fine); note = talk.off(sum - goal); say(note) }
    }
    private func feel(_ m: Mood) { mood = m; felt = Date() }

    override func heard(_ t: String) {
        did = Date(); guard stage == .play else { let w = Shop.said(t), x = Shop.extras(t); if w.place == nil && w.sells == nil && x.german == nil && x.money == nil { egg.command(t) } else { choose(w.place, w.sells, x) }; return }
        guard !served else { advance(); return }; note = ""; if paying { spoke(t); return }; let g = egg.sound.guesses, t = g.first == t ? talk.likeliest(g, place) : t, h = talk.hear(t)
        if sells { serve(adding && !h.lines.isEmpty ? Shop.merge(last, h) : h, said: t) } else { buy(h, said: t) }
    }
    private func spoke(_ t: String) { let l = " " + t.lowercased() + " "; func has(_ s: String...) -> Bool { s.contains { l.contains($0) } }; if has("fertig", "stimmt", "bitte", "done", "ready", "here you", "here is") { settle() } else if has("wie viel", "wieviel", "how much", "nochmal", "again") { help() } else { note = "Tipp auf das Geld" } }
    /// The child sells: what it said or put on the counter goes to the guest.
    private func serve(_ h: Shop.Heard, said t: String) {
        let (m, d) = Shop.compare(order, h, place); if m == .nothing { note = "Gehört: «\(t)»"; feel(.puzzled); say(talk.sorry); return }
        last = h; adding = Shop.onlyMissing(d); counter = h.lines.filter { $0.good.place == place && $0.n > 0 }
        if m == .exact { finish(tries == 0 && helps < 2, talk.thanks); return }
        if adding { feel(.fine); say(talk.complaint(d)); return }                                                          // not wrong, just not everything yet
        tries += 1; bubble = .pictures; if tries >= 3 { counter = order; finish(false, talk.never); return }
        feel(.puzzled); say(talk.complaint(d))
    }
    /// The child shops: what it ordered, or only a number after "How many?".
    private func buy(_ heard: Shop.Heard, said t: String) {
        var h = heard; if h.lines.isEmpty, let a = asked, case let n = talk.bare(t), n > 0 { h = last; for i in h.lines.indices where h.lines[i].good == a { h.lines[i].n = n } } else if adding, !h.lines.isEmpty { h = Shop.merge(last, h) }
        let (m, d) = Shop.compare(order, h, place); asked = nil; if m == .nothing { note = "Gehört: «\(t)»"; feel(.puzzled); say(talk.reply(m, h, place)); return }
        last = h; adding = Shop.onlyMissing(d); counter = h.lines.filter { $0.good.place == place && $0.n > 0 }; marks = order.map { Shop.count(h.lines, $0.good) == $0.n }
        if m == .exact { finish(tries == 0 && helps < 2, talk.reply(m, h, place)); return }
        if adding { feel(.fine); say(talk.reply(m, h, place, part: true)); return }
        tries += 1; if tries >= 3 { counter = order; marks = order.map { _ in true }; finish(false, talk.model(order)); return }
        asked = Shop.asked(h, place); feel(.puzzled); say(talk.reply(m, h, place))
    }
    /// «?»: once more, slowly; the second time in pictures too. For the shopper Zitro says the words of the list, then the whole order.
    func help() {
        guard stage == .play, !served else { return }; did = Date(); note = ""; if paying { hint(); return }; helps += 1
        if sells { if helps >= 2 { bubble = .pictures }; if !say(sentence, slow: true) { bubble = .pictures; note = "" }; return }
        note = helps == 1 ? order.map { talk.word($0.good) }.joined(separator: ", ") : talk.please(order); tell(note)
    }
    /// For the money: once more, slowly; then the amount; then it lies there, and one only has to hand it over.
    private func hint() { payHelps += 1; if payHelps == 1 { if !say(sentence, slow: true) { note = "" }; return }; if payHelps > 2, let l = Shop.split(goal, money.pieces(sells)) { laid = l }; note = talk.target(goal, sells); say(note) }
    /// Zitro itself, not the person in the shop.
    private func tell(_ t: String) { line = t; _ = voice(t, Speaker(woman: person.kind == .man, pitch: 1, rate: 0.7)) }
    /// A finger on the goods: the seller puts one on the counter, the shopper hears its name, because ordering is what is practised.
    func tap(_ g: Shop.Good) {
        guard stage == .play, !served, !paying else { return }; did = Date(); note = ""
        guard sells else { note = talk.phrase(g, 1); tell(note); return }
        if let i = counter.firstIndex(where: { $0.good == g }) { counter[i].n = min(9, counter[i].n + 1) } else if counter.count < 5 { counter.append(Shop.Line(g, 1)) }; touched()
    }
    func takeBack(_ g: Shop.Good) { guard sells, !served, !paying, let i = counter.firstIndex(where: { $0.good == g }) else { return }; did = Date(); counter[i].n -= 1; if counter[i].n < 1 { counter.remove(at: i) }; touched() }
    private func touched() { last = Shop.Heard(lines: counter); adding = !counter.isEmpty }

    // ---- buttons
    func choose(_ p: Shop.Place?, _ s: Bool?, _ x: (german: Bool?, money: Shop.Money?) = (nil, nil)) { egg.sound.stopTalk(); if let p { place = p }; if let s { sells = s }; if let g = x.german { german = g }; if let m = x.money { money = m }; stage = .start; egg.dirty = true }
    override func press() {
        did = Date(); switch stage { case .start, .done: begin()
        case .play: if served { advance() } else if paying { settle() } else if sells, !counter.isEmpty { note = ""; serve(Shop.Heard(lines: counter), said: "") } else { egg.note(sells ? "Antippen oder sagen" : "Halten und bestellen") } }
    }
    override func next() { switch stage { case .start: place = place.next; case .play: served ? advance() : help(); case .done: choose(place.next, nil) } }
    override func back() -> Bool { if stage == .start { return false }; choose(nil, nil); return true }
    override func swipe(_ dx: Int, _ dy: Int) { if stage == .start { place = dx + dy < 0 ? place.next : place.next.next } }
    override func more(_ i: Int?) -> More { More(title: place.name, acts: [Act(sells ? "🛒" : "🧑‍🍳", sells ? "Einkaufen" : "Verkaufen") { [self] in choose(nil, !sells) }, Act("🏪", place.next.name) { [self] in choose(place.next, nil) }] + (stage == .play && !served ? [Act("❓", "Nochmals") { [self] in help() }] : []) + [Act(german ? "🇬🇧" : "🇨🇭", german ? "Englisch" : "Deutsch") { [self] in choose(nil, nil, (!german, nil)) }, Act("💰", money.next.name) { [self] in choose(nil, nil, (nil, money.next)) }, Act("✖️", "Beenden") { [egg] in egg.home() }], common: false) }

    // ---- drawing
    private var wall: UIColor { [rgb(150, 208, 222), rgb(247, 214, 176), rgb(178, 221, 178)][place.rawValue] }
    private var wood: UIColor { [rgb(38, 92, 120), rgb(140, 82, 46), rgb(46, 110, 84)][place.rawValue] }
    private var cloth: UIColor { [rgb(233, 98, 92), rgb(214, 138, 58), rgb(66, 158, 96)][place.rawValue] }
    private static let shirts = [rgb(74, 134, 232), rgb(232, 92, 110), rgb(255, 176, 46), rgb(108, 92, 200), rgb(54, 168, 150), rgb(238, 128, 70)]
    private func since(_ d: Date) -> Double { -d.timeIntervalSinceNow }
    private func room(_ s: Canvas, counter y: CGFloat) {
        s.rect(0, 0, 466, y, wall); for i in 0..<9 where i % 2 == 0 { s.rect(CGFloat(i) * 52, 0, CGFloat(i) * 52 + 52, y, mix(wall, C.white, 0.14)) }
        for i in 0..<9 { let x = CGFloat(i) * 52 - 1, c = i % 2 == 0 ? cloth : rgb(255, 250, 242); s.rect(x, 0, x + 52, 52, c); s.dot(x + 26, 52, 26, c) }; s.rect(0, 0, 466, 12, mix(cloth, C.black, 0.25))
        s.rect(0, y, 466, 466, wood); s.rect(0, y, 466, y + 10, mix(wood, C.white, 0.45)); s.rect(0, y + 10, 466, y + 16, mix(wood, C.black, 0.3))
    }
    private func stand(_ s: Canvas, _ p: Shop.Person, _ x: CGFloat, foot y: CGFloat, _ size: CGFloat) {
        let k = CGFloat(min(1, since(came) / 0.6)), from = (1 - k) * (1 - k) * 330, f = since(felt), talk = egg.sound.speaking
        let hop = mood == .glad && f < 0.7 ? abs(sin(f * 9)) * 14 * (1 - f / 0.7) : talk ? abs(sin(Date().timeIntervalSince1970 * 9)) * 4 : k < 1 ? abs(sin(Double(k) * 12)) * 8 : 0, lean: CGFloat = mood == .puzzled ? 9 : 0
        s.cg.saveGState(); s.cg.clip(to: CGRect(x: 0, y: 0, width: 466, height: y)); s.cg.translateBy(x: x + from, y: y - CGFloat(hop))
        if p.body { s.pic("shop-" + p.pic, 0, -size * 0.56, size * 1.2) } else {
            let c = Self.shirts[p.shirt % Self.shirts.count]; s.rect(-size * 0.52, -size * 0.3, size * 0.52, size * 0.6, c, size * 0.3); s.rect(-size * 0.17, -size * 0.36, size * 0.17, -size * 0.2, mix(c, C.black, 0.18), size * 0.1)
            s.cg.translateBy(x: 0, y: -size * 0.7); s.cg.rotate(by: lean * .pi / 180); s.pic("shop-" + p.pic, 0, 0, size) }
        s.cg.restoreGState()
    }
    private func rows(_ s: Canvas, _ x0: CGFloat, _ x1: CGFloat, _ mid: CGFloat, _ step: CGFloat) {
        let n = order.count, tick = !marks.isEmpty
        for (i, l) in order.enumerated() { let y = mid + (CGFloat(i) - CGFloat(n - 1) / 2) * step, x = (x0 + x1) / 2 - (tick ? 14 : 0); s.text(x - 6, y + 12, "\(l.n)×", 34, C.ink, 700, .right); s.pic("shop-" + l.good.id, x + 24, y, step * 0.94)
            if tick { let q = CGPoint(x: x1 - 22, y: y), r: CGFloat = 8; marks[i] ? s.line([CGPoint(x: q.x - r, y: q.y), CGPoint(x: q.x - 2, y: q.y + r * 0.8), CGPoint(x: q.x + r, y: q.y - r * 0.8)], C.green, 5, round: true) : [1, -1].forEach { s.line([CGPoint(x: q.x - r, y: q.y - r * $0), CGPoint(x: q.x + r, y: q.y + r * $0)], C.red, 5, round: true) } } }
    }
    private func score(_ s: Canvas, _ y: CGFloat, _ px: CGFloat, _ gap: CGFloat) { for (i, v) in stars.enumerated() { let x = 233 + (CGFloat(i) - CGFloat(stars.count - 1) / 2) * gap; if v == 1 { s.pic("shop-heart", x, y, px) } else { s.dot(x, y, px * 0.26, v == 2 ? C.white : i == turn && stage == .play ? C.acc : UIColor(white: 1, alpha: 0.35)) } } }

    override func draw(_ s: Canvas) { switch stage { case .start: front(s); case .play: scene(s); case .done: end(s) } }
    private func front(_ s: Canvas) {
        room(s, counter: 262); stand(s, sells ? Shop.people[place.rawValue * 2] : place == .cafe ? Shop.people[11] : Shop.Person(pic: "seller-\(place == .bakery ? "cook" : "farmer")-woman", kind: .woman, body: true), 122, foot: 262, 128)
        s.rect(194, 104, 386, 234, C.white, 30); s.text(290, 150, place.name, 38, C.ink, 700, fit: 166); for (i, g) in place.goods.prefix(3).enumerated() { s.pic("shop-" + g.id, 236 + CGFloat(i) * 54, 194, 48) }
        for (i, t) in ["Verkaufen", "Einkaufen"].enumerated() { let on = sells == (i == 0); s.pill(142 + CGFloat(i) * 182, 300, 174, 50, t, on ? C.acc : mix(wood, C.black, 0.35), 28, ink: on ? C.ink : C.white) { [self] in sells = i == 0 } }
        s.pill(157, 350, 144, 38, german ? "Deutsch" : "Englisch", mix(wood, C.black, 0.6), 24) { [self] in german.toggle() }; s.pill(309, 350, 144, 38, money.name, mix(wood, C.black, 0.6), 24) { [self] in money = money.next }
        s.pill(233, 400, 180, 50, "Start", C.green, 30) { [self] in press() }; s.hit(CGRect(x: 60, y: 80, width: 346, height: 170)) { [self] in place = place.next }
        for p in Shop.Place.allCases { s.dot(272 + CGFloat(p.rawValue) * 18, 247, 5, p == place ? C.white : UIColor(white: 0, alpha: 0.3)) }; s.tabs()
    }
    /// Where the goods lie: two rows of four, or five and three between the marks of the buttons when the egg is worn.
    func spot(_ i: Int) -> (CGPoint, CGFloat) { egg.worn ? (i < 5 ? CGPoint(x: 105 + CGFloat(i) * 64, y: 322) : CGPoint(x: 169 + CGFloat(i - 5) * 64, y: 386), 29) : i < 4 ? (CGPoint(x: 101 + CGFloat(i) * 88, y: 336), 36) : (CGPoint(x: 122 + CGFloat(i - 4) * 74, y: 400), 31) }
    private func scene(_ s: Canvas) {
        let y: CGFloat = 252; room(s, counter: y); stand(s, person, 134, foot: y, 132)
        // what the guest wants, or the shopping list; with money the bill
        if paying { bill(s) } else if sells { s.poly([CGPoint(x: 236, y: 156), CGPoint(x: 236, y: 188), CGPoint(x: 204, y: 184)], C.white); s.rect(222, 98, 380, 230, C.white, 30)
            switch bubble { case .dots: for i in 0..<3 { let up = egg.sound.speaking ? CGFloat(max(0, sin(Date().timeIntervalSince1970 * 7 - Double(i)))) * 9 : 0; s.dot(267 + CGFloat(i) * 34, 164 - up, 10, C.grey) }; case .pictures: rows(s, 222, 380, 164, 41); case .heart: s.pic("shop-heart", 301, 164, 84) }
        } else { s.rect(226, 106, 382, 238, UIColor(white: 0, alpha: 0.2), 6); s.rect(222, 100, 378, 234, rgb(255, 253, 244), 6); s.rect(222, 109, 378, 112, rgb(236, 110, 110)); rows(s, 222, 378, 173, 40) }
        s.hit(CGRect(x: 60, y: 84, width: 336, height: 160)) { [self] in served ? advance() : help() }
        if paying { till(s, y); s.rect(154, egg.worn ? 50 : 18, 312, egg.worn ? 82 : 50, UIColor(white: 0, alpha: 0.45), 16); score(s, egg.worn ? 66 : 34, 26, 30); s.tabs(ask: !served); return }
        // on the counter
        let n = CGFloat(counter.count), step = min(72, 300 / max(1, n)), mid: CGFloat = 204
        for (i, l) in counter.enumerated() { let x = mid + (CGFloat(i) - (n - 1) / 2) * step; s.dot(x, y + 40, 21, UIColor(white: 0, alpha: 0.18)); s.pic("shop-" + l.good.id, x, y + 20, 56); if l.n > 1 { s.dot(x + 21, y + 38, 14, C.ink); s.text(x + 21, y + 46, "\(l.n)", 22, C.white, 700) }; s.hit(x, y + 20, 30) { [self] in served ? advance() : takeBack(l.good) } }
        if served || sells && !counter.isEmpty { hand(s, y) }
        // the goods of this place
        for (i, g) in place.goods.enumerated() { let (c, r) = spot(i), x = c.x, gy = c.y
            s.dot(x, gy, r, UIColor(white: 1, alpha: served ? 0.4 : 0.92)); s.pic("shop-" + g.id, x, gy, r * 1.5, dim: served); s.hit(x, gy, r + 3) { [self] in served ? advance() : tap(g) } }
        if !note.isEmpty { let w = min(400, Canvas.width(note, 24, 500) + 40); s.rect(233 - w / 2, y + 26, 233 + w / 2, y + 64, UIColor(white: 0.07, alpha: 0.94), 19); s.text(233, y + 53, note, 24, C.white, 500, fit: w - 28) }
        s.rect(154, egg.worn ? 50 : 18, 312, egg.worn ? 82 : 50, UIColor(white: 0, alpha: 0.45), 16); score(s, egg.worn ? 66 : 34, 26, 30); s.tabs(ask: !served)
    }
    private func hand(_ s: Canvas, _ y: CGFloat) { s.dot(400, y + 28, 32, C.white); s.dot(400, y + 28, 29, C.green); served ? s.tri(402, y + 28, 12, "right", C.white) : s.line([CGPoint(x: 387, y: y + 29), CGPoint(x: 396, y: y + 39), CGPoint(x: 414, y: y + 18)], C.white, 6, round: true); s.hit(400, y + 28, 36) { [self] in press() } }
    /// What it costs, what the guest gave, and what lies on the counter.
    private func bill(_ s: Canvas) {
        s.rect(222, 98, 380, 230, C.white, 30); if sells { s.poly([CGPoint(x: 236, y: 156), CGPoint(x: 236, y: 188), CGPoint(x: 204, y: 184)], C.white) }; if served { s.pic("shop-heart", 301, 164, 84); return }
        func row(_ y: CGFloat, _ t: String, _ c: UIColor = C.ink) { s.text(364, y + 12, t, 34, c, 700, .right, fit: 92) }; func pile(_ y: CGFloat) { for (x, v) in [(258.0, 200), (246, 200)] { s.dot(x, y, 13, rgb(120, 126, 136)); s.dot(x, y, 11.5, rgb(212, 217, 224)); _ = v } }
        if sells { s.emo(252, 124, "🧾", 34); row(124, Shop.tag(due)); s.money(given, 252, 164, 24); row(164, Shop.tag(given))
            if money == .francs { s.text(301, 216, sum > 0 ? "\(due / 100) + \(sum / 100) = \((due + sum) / 100)" : "\(due / 100) + ? = \(given / 100)", 30, rgb(30, 110, 60), 700, fit: 140) } else { pile(204); row(204, Shop.tag(sum), rgb(30, 110, 60)) }
        } else { s.emo(252, 140, "🧾", 38); row(140, Shop.tag(due)); pile(190); row(190, Shop.tag(sum), rgb(30, 110, 60)) }
    }
    /// Where the pieces lie: a few big ones in one row, otherwise like the goods.
    func slot(_ i: Int) -> (CGPoint, CGFloat) { let n = money.pieces(sells).count; guard n < 5 else { return spot(i) }; let w: CGFloat = egg.worn ? 78 : 94; return (CGPoint(x: 233 + (CGFloat(i) - CGFloat(n - 1) / 2) * w, y: egg.worn ? 342 : 356), egg.worn ? 36 : 44) }
    private func till(_ s: Canvas, _ y: CGFloat) {
        let l = laid.keys.sorted(by: >), n = CGFloat(l.count), step = min(62, 300 / max(1, n)), few = money.pieces(sells).count < 5, r = min(few ? 26 : egg.worn ? 19 : 22, step * 0.5), y1: CGFloat = few ? y + 31 : egg.worn ? y + 25 : y + 29
        for (i, v) in l.enumerated() { let x = 204 + (CGFloat(i) - (n - 1) / 2) * step; s.money(v, x, y1, v >= 1000 ? r * 0.95 : r); if laid[v]! > 1 { s.dot(x + r * 0.9, y1 + 13, 13, C.ink); s.text(x + r * 0.9, y1 + 21, "\(laid[v]!)", 22, C.white, 700) }; s.hit(x, y1, max(20, r)) { [self] in served ? advance() : pick(v) } }
        if served || sum > 0 { hand(s, y) }
        for (i, v) in money.pieces(sells).enumerated() { let (c, r) = slot(i); s.dot(c.x, c.y, r, UIColor(white: 1, alpha: served ? 0.1 : 0.22)); s.money(v, c.x, c.y, v >= 1000 ? r * 0.84 : r * 0.94, dim: served); s.hit(c.x, c.y, r + 3) { [self] in served ? advance() : lay(v) } }
        if !note.isEmpty { let w = min(336, Canvas.width(note, 24, 500) + 32); s.rect(200 - w / 2, y - 27, 200 + w / 2, y + 6, UIColor(white: 0.07, alpha: 0.94), 16); s.text(200, y - 2, note, 24, C.white, 500, fit: w - 22) }          // between the bill and the coins, so both stay in sight
    }
    private func end(_ s: Canvas) {
        room(s, counter: 300); s.rect(76, 92, 390, 268, C.white, 34); s.text(233, 158, "\(stars.filter { $0 == 1 }.count) von \(stars.count)", 58, C.ink, 700); s.text(233, 196, "auf Anhieb richtig", 26, C.grey, 500)
        for (i, v) in stars.enumerated() { let x = 233 + CGFloat(i - 2) * 50; if v == 1 { s.pic("shop-heart", x, 232, 40) } else { s.dot(x, 232, 11, rgb(205, 208, 214)) } }
        s.pill(233, 352, 220, 60, "Nochmals", C.green, 32) { [self] in begin() }; s.tabs()
    }
}

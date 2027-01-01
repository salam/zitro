import AVFoundation
import CryptoKit
import Network
import UIKit

/// The secured line of one call: short messages over TCP, each sealed and counted. What does not fit ends it.
@MainActor final class FunkLink {
    enum Word { case ring, accept(UInt16), decline, busy, bye, on, off(Int), ping(UInt8), pong(UInt8), away(Bool)
        var data: Data { switch self { case .ring: Data([1]); case .accept(let p): Data([2, UInt8(p >> 8), UInt8(p & 255)]); case .decline: Data([3]); case .busy: Data([4]); case .bye: Data([5]); case .on: Data([6]); case .off(let i): Data([7]) + withUnsafeBytes(of: UInt32(truncatingIfNeeded: i).bigEndian) { Data($0) }; case .ping(let n): Data([8, n]); case .pong(let n): Data([9, n]); case .away(let b): Data([10, b ? 1 : 0]) } }
        init?(_ d: Data) { let x = [UInt8](d)
            switch (x.first, x.count) { case (1, 1): self = .ring; case (2, 3): self = .accept(UInt16(x[1]) << 8 | UInt16(x[2])); case (3, 1): self = .decline; case (4, 1): self = .busy; case (5, 1): self = .bye; case (6, 1): self = .on; case (7, 5): self = .off(x[1...4].reduce(0) { $0 << 8 | Int($1) }); case (8, 2): self = .ping(x[1]); case (9, 2): self = .pong(x[1]); case (10, 2): self = .away(x[1] == 1); default: return nil } } }
    static let biggest = 64
    let c: NWConnection; var heard: ((Word) -> Void)?, gone: (() -> Void)?; private var out: FunkKey?, into: FunkKey?; private(set) var over = false, sound: (SymmetricKey, SymmetricKey)?
    init(_ c: NWConnection) { self.c = c }
    func start(_ ready: @escaping () -> Void) {
        var was = false; c.stateUpdateHandler = { [weak self] s in MainActor.assumeIsolated { guard let self, !self.over else { return }; switch s { case .ready: if !was { was = true; if Funk.local(self.c.currentPath?.remoteEndpoint) { ready() } else { self.fail() } }; case .waiting, .failed, .cancelled: self.fail(); default: break } } }; c.start(queue: .main)
    }
    /// Exactly so many bytes, never more.
    func read(_ n: Int, _ f: @escaping (Data) -> Void) { c.receive(minimumIncompleteLength: n, maximumLength: n) { [weak self] d, _, _, _ in MainActor.assumeIsolated { guard let self, !self.over else { return }; guard let d, d.count == n else { self.fail(); return }; f(Data(d)) } } }
    func raw(_ d: Data) { guard !over else { return }; c.send(content: d, completion: .idempotent) }
    /// The keys are there: from now on only sealed messages.
    func secure(_ n: FunkNoise, caller: Bool) { let l = n.lines(), s = n.sound(); (out, into) = caller ? (l.0, l.1) : (l.1, l.0); sound = caller ? s : (s.1, s.0); next() }
    private func next() { read(2) { [weak self] h in let n = Int(h[0]) << 8 | Int(h[1]); guard n > 16, n <= Self.biggest else { self?.fail(); return }; self?.read(n) { d in guard let self else { return }; guard let p = try? self.into?.open(d, h) else { self.fail(); return }; if let w = Word(p) { self.heard?(w) }; if !self.over { self.next() } } } }
    func send(_ w: Word) { guard !over, out != nil else { return }; let d = w.data, h = Data([0, UInt8(d.count + 16)]); if let s = try? out!.seal(d, h) { raw(h + s) } }
    private func fail() { guard !over else { return }; over = true; c.cancel(); gone?() }
    /// Says goodbye and closes once it is out.
    func close(_ w: Word? = nil) { if let w { send(w) }; guard !over else { return }; over = true; heard = nil; gone = nil; let c = c; guard c.state == .ready else { c.cancel(); return }; c.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { c.cancel() } }) }
}

/// One call, from looking for the other egg to hanging up.
@MainActor final class FunkTalk {
    enum State: Equatable { case looking, ringing, incoming, talk, over(End) }
    enum End { case mine, theirs, declined, busy, silent, away, lost, missed }
    enum Other { case quiet, talks }
    let peer: FunkPeer, outgoing: Bool, since = Date(); fileprivate(set) var caller: Bool; var state: State, link: FunkLink?, voice: FunkVoice?, began: Date?, ended: Date?, other = Other.quiet, notThere = false, heardAt = Date(), rtt: Double?, paid = 0; fileprivate var pings: [UInt8: Date] = [:], ping: UInt8 = 0, pinged = Date.distantPast, wasAway = false, tried: [String: Date] = [:]
    init(_ p: FunkPeer, outgoing: Bool) { peer = p; self.outgoing = outgoing; caller = outgoing; state = outgoing ? .looking : .incoming }
    var over: End? { if case .over(let e) = state { e } else { nil } }
    /// The way for the sound is open too.
    var open: Bool { state == .talk && voice?.count.up == true }
    var length: Double { began.map { (ended ?? Date()).timeIntervalSince($0) } ?? 0 }
}

/// Pairing, as the wearer sees it: looking, comparing the digits, waiting for the other wearer, done.
@MainActor final class FunkMeet {
    enum State: Equatable { case seek, code(String), wait(String), done, failed(String) }
    let name: String; var state = State.seek, shown = Date(), link: FunkLink?; fileprivate var side: FunkMeeting?, result: FunkMeeting.Result?, theirs: Data?, tried: [String: Date] = [:]
    init(_ n: String) { name = n }
}

/// The walkie-talkie: finds the paired eggs in the same WiFi, rings, and carries the voices. It belongs to the egg and not to a page, as a call goes on when another program lies on top.
/// There is no server. The egg only shows itself while the app is open and someone is paired or being paired; what it shows is a new random number each time.
@MainActor final class Funk {
    static let type = "_zitro-funk._tcp", port = 4
    nonisolated static func random(_ n: Int) -> Data { var g = SystemRandomNumberGenerator(); return Data((0..<n).map { _ in UInt8.random(in: 0...255, using: &g) }) }
    /// Local only: no mobile network, IPv4 alone, and the packets live for one hop, so a router does not carry them on. Besides, `local` looks at the address of the other side.
    nonisolated static func way(udp: Bool) -> NWParameters {
        let t = NWProtocolTCP.Options(); t.noDelay = true; t.connectionTimeout = 5; let p = udp ? NWParameters(dtls: nil, udp: .init()) : NWParameters(tls: nil, tcp: t); p.prohibitedInterfaceTypes = [.cellular]; p.includePeerToPeer = false; p.serviceClass = udp ? .interactiveVoice : .signaling
        if let i = p.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { i.version = .v4; i.hopLimit = 1 }; return p
    }
    /// An address as home networks give them out; everything else is not spoken to.
    nonisolated static func local(_ e: NWEndpoint?) -> Bool {
        guard case .hostPort(.ipv4(let a), _)? = e else { return false }; let b = [UInt8](a.rawValue); return b[0] == 10 || b[0] == 127 || b[0] == 172 && (16...31).contains(b[1]) || b[0] == 192 && b[1] == 168 || b[0] == 169 && b[1] == 254 || b[0] == 100 && (64...127).contains(b[1])
    }
    unowned let egg: Egg; let book: FunkBook
    /// For the tests: on without the real microphone and loudspeaker.
    var forced = false
    init(_ e: Egg, _ b: FunkBook? = nil) { egg = e; book = b ?? FunkBook() }
    private(set) var talk: FunkTalk?, meet: FunkMeet?, denied = false, strangers = 0
    private var listener: NWListener?, browser: NWBrowser?, kept = false, me = "", number = Data(), shows = "", retry = Date.distantPast, last = Date.distantPast
    struct Near { let name: String, end: NWEndpoint, number: Data, peer: String?, pairs: Bool }
    private(set) var near: [String: Near] = [:]
    private var open: [ObjectIdentifier: FunkLink] = [:], waiting: (FunkLink, FunkPeer, Date)?, parked: FunkLink?, quietFor: [String: Date] = [:], watch: NSObjectProtocol?

    // ---- on and off
    /// Child protection, the quiet hours and the switched-off network close it, also in the middle of a call.
    var barred: Bool { egg.guardian.on && egg.guardian.calls || egg.guardian.closed() || egg.net.mode == .off }
    private var wanted: Bool { (!Egg.testing || forced) && !barred && (meet != nil || !book.all.isEmpty || talk != nil) && UIApplication.shared.applicationState != .background }
    func here(_ p: FunkPeer) -> Bool { near.values.contains { $0.peer == p.id } }
    /// Called 30 times a second by the egg, also while it is dark.
    func pulse(_ now: Date = Date()) {
        guard now.timeIntervalSince(last) > 0.05 else { return }; last = now
        if watch == nil { watch = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } } }
        let busy = talk != nil || meet != nil, idle = UIApplication.shared; if busy, !idle.isIdleTimerDisabled { idle.isIdleTimerDisabled = true } else if kept, !busy { idle.isIdleTimerDisabled = false }; kept = busy             // a locked iPhone would end the call
        guard wanted else { if listener != nil || talk != nil || waiting != nil { stop() }; return }
        let must = "\(meet != nil) \(book.all.map(\.id))"; if must != shows || listener == nil && now > retry { start(must) }; if let m = meet { seek(m, now) }; if let t = talk { carry(t, now) }; if waiting != nil { present(now) }
    }
    private func start(_ must: String) {
        down(); shows = must; me = Self.random(8).map { String(format: "%02x", $0) }.joined(); number = Self.random(16); guard let l = try? NWListener(using: Self.way(udp: false)) else { retry = Date().addingTimeInterval(3); return }
        var t = NWTXTRecord(); t["n"] = number.base64EncodedString(); t["s"] = book.signs(number).base64EncodedString(); if meet != nil { t["p"] = "1" }; l.service = .init(name: me, type: Self.type, txtRecord: t); listener = l
        l.stateUpdateHandler = { [weak self, weak l] s in MainActor.assumeIsolated { guard let self, let l, l === self.listener else { return }; if case .failed = s { self.down(); self.retry = Date().addingTimeInterval(3) }; self.refused(s) } }
        l.newConnectionHandler = { [weak self] c in MainActor.assumeIsolated { guard let self, self.open.count < 6 else { c.cancel(); return }; self.guest(FunkLink(c)) } }; l.start(queue: .main)
        let b = NWBrowser(for: .bonjourWithTXTRecord(type: Self.type, domain: "local."), using: Self.way(udp: false)); browser = b
        b.stateUpdateHandler = { [weak self, weak b] s in MainActor.assumeIsolated { guard let self, let b, b === self.browser else { return }; switch s { case .waiting(let e): if case .dns(let c) = e, c == -65570 { self.denied = true }; case .ready: if self.denied { self.denied = false; self.down() }; case .failed: self.down(); self.retry = Date().addingTimeInterval(3); default: break } } }
        b.browseResultsChangedHandler = { [weak self, weak b] l, _ in MainActor.assumeIsolated { guard let self, b === self.browser else { return }; self.found(l) } }; b.start(queue: .main)
    }
    private func refused(_ s: NWListener.State) { if case .waiting(let e) = s, case .dns(let c) = e, c == -65570 { denied = true } }
    private func found(_ l: Set<NWBrowser.Result>) {
        near = [:]; for r in l.prefix(64) { guard case .service(let n, _, _, _) = r.endpoint, n != me, n.count == 16, case .bonjour(let t) = r.metadata, let d = t["n"].flatMap({ Data(base64Encoded: $0) }), d.count == 16 else { continue }; near[n] = Near(name: n, end: r.endpoint, number: d, peer: t["s"].flatMap { Data(base64Encoded: $0) }.flatMap { book.who(d, $0)?.id }, pairs: t["p"] == "1") }; egg.dirty = true
    }
    private func down() { listener?.cancel(); browser?.cancel(); listener = nil; browser = nil; near = [:]; shows = "" }
    /// The app goes away, or calls are not allowed any more.
    func stop() {
        if let w = waiting { w.0.close(.decline); waiting = nil }; if let t = talk { finish(t, .mine, say: t.state == .incoming ? .decline : .bye) }; if let m = meet { m.link?.close(); m.link = nil; if m.state != .done { m.state = .failed(barred ? "Gesperrt oder kein Netz" : "Unterbrochen") }; meet = nil }
        for l in open.values { l.close() }; open = [:]; parked?.close(); parked = nil; down()
    }

    // ---- who knocks
    private func guest(_ l: FunkLink) {
        let id = ObjectIdentifier(l); open[id] = l; l.gone = { [weak self] in self?.open[id] = nil }; DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if let l = self?.open.removeValue(forKey: id) { l.close() } }           // whoever takes longer is no egg
        l.start {}; l.read(1) { [weak self] k in
            guard let self else { return }; switch k[0] { case 1: l.read(FunkNoise.size) { m in
                for p in self.book.all { guard let psk = self.book.psk(p) else { continue }; var n = FunkNoise(psk, prologue: Self.prologue(self.number)); if let (a, _) = try? n.answer(m) {
                    l.heard = { [weak self] w in guard let self, self.open.removeValue(forKey: id) != nil else { return }; l.heard = nil; l.gone = nil; if case .ring = w { self.rung(l, p) } else { l.close() } }       // only this sealed word proves the caller: the first message alone could be a recording
                    l.raw(a); l.secure(n, caller: false); return } }
                self.strangers += 1; self.open[id] = nil; l.close() }
            case 2: guard let m = self.meet, m.state == .seek, m.link == nil else { self.open[id] = nil; l.close(); return }; self.open[id] = nil; self.join(m, l, first: false)
            default: self.open[id] = nil; l.close() } }
    }
    private static func prologue(_ number: Data) -> Data { Data("zitro-funk 1".utf8) + number }
    private func rung(_ l: FunkLink, _ p: FunkPeer) {
        if let t = talk { if t.peer == p, t.outgoing, t.state == .looking || t.state == .ringing {                     // both call each other: only the call of the one who did not begin the pairing counts
                if p.first { t.link?.close(); t.link = nil; t.caller = false; adopt(t, l); accept(t) } else { parked = l } } else { l.close(.busy); if t.peer != p { egg.note("\(p.name) ruft auch an"); egg.motor.buzz([0.1, 0.1]) } }; return }
        if meet != nil || waiting != nil { l.close(.busy); return }; if let q = quietFor[p.id], q > Date() { l.close(.decline); return }
        waiting = (l, p, Date()); l.gone = { [weak self] in self?.waiting = nil }; l.heard = { [weak self] w in switch w { case .bye: self?.waiting = nil; l.close(); case .ping(let n): l.send(.pong(n)); default: break } }
    }
    /// The page comes up as soon as the wearer is not speaking to another program.
    private func present(_ now: Date) {
        guard let (l, p, since) = waiting else { return }; if egg.slide { egg.setSlide(false) }; guard !egg.listening, !egg.thinking, egg.alert == nil else { if now.timeIntervalSince(since) > 30 { waiting = nil; l.close(.busy) }; return }
        waiting = nil; if egg.asleep { egg.wake() }; let t = FunkTalk(p, outgoing: false); talk = t; adopt(t, l); egg.open(FunkCall(egg, t), id: "calls")
    }

    // ---- a call
    func call(_ p: FunkPeer) -> FunkTalk { if let t = talk { finish(t, .mine, say: .bye) }; let t = FunkTalk(p, outgoing: true); if barred { t.state = .over(.away); t.ended = Date() } else { talk = t }; return t }
    private func adopt(_ t: FunkTalk, _ l: FunkLink) { t.link = l; t.heardAt = Date(); l.gone = { [weak self, weak t] in if let self, let t { self.finish(t, t.state == .incoming ? .missed : .lost) } }; l.heard = { [weak self, weak t] w in if let self, let t, t === self.talk { self.hear(t, w) } } }
    private func dial(_ t: FunkTalk, _ n: Near) {
        guard let psk = book.psk(t.peer) else { finish(t, .away); return }; let l = FunkLink(NWConnection(to: n.end, using: Self.way(udp: false))); t.link = l; func again() { t.link = nil; t.tried[n.name] = Date().addingTimeInterval(1.5) }; l.gone = { [weak t] in if let t, t.link === l { again() } }                // an old entry of the same egg, or a short gap in the WiFi: the search goes on
        l.start { [weak self, weak t] in var s = FunkNoise(psk, prologue: Self.prologue(n.number)); guard let h = try? s.hello() else { return }; l.raw(Data([1]) + h)
            l.read(FunkNoise.size) { m in guard let self, let t, t === self.talk, t.link === l else { return }; guard (try? s.finish(m)) != nil else { l.close(); again(); return }; l.secure(s, caller: true); self.adopt(t, l); t.state = .ringing; l.send(.ring); self.egg.dirty = true } }
    }
    func accept(_ t: FunkTalk) {
        guard t === talk, let l = t.link, t.state == .incoming || t.outgoing else { return }; egg.sound.stopTone(); let v = voice(t, l)
        v?.listen { [weak self, weak t] p in DispatchQueue.main.async { guard let self, let t, t === self.talk else { return }; if let p { l.send(.accept(p)) } else { self.finish(t, .lost, say: .bye) } } }; begin(t)
    }
    private func voice(_ t: FunkTalk, _ l: FunkLink) -> FunkVoice? {
        guard let k = l.sound else { return nil }; let v = FunkVoice(out: k.0, into: k.1, drive: egg.sound.drive) { [weak self, weak t] n in DispatchQueue.main.async { guard let self, let t, t === self.talk else { return }
            switch n { case .began: l.send(.on); case .ended(let i): l.send(.off(i)); case .up: self.egg.motor.buzz([0.1]); case .broken: DispatchQueue.main.asyncAfter(deadline: .now() + 1) { self.finish(t, .lost, say: .bye) } }; self.egg.dirty = true } }; t.voice = v; return v
    }
    private func begin(_ t: FunkTalk) { egg.sound.hush(); t.state = .talk; t.began = Date(); parked?.close(); parked = nil; egg.dirty = true; egg.state += 1 }
    private func hear(_ t: FunkTalk, _ w: FunkLink.Word) {
        t.heardAt = Date(); egg.dirty = true
        switch w {
        case .accept(let p): guard t.outgoing, t.state == .ringing, let l = t.link, case .hostPort(let h, _)? = l.c.currentPath?.remoteEndpoint, let port = NWEndpoint.Port(rawValue: p), p > 0 else { return }; voice(t, l)?.connect(h, port); begin(t)
        case .decline: if t.outgoing, t.state == .ringing { finish(t, .declined) }
        case .busy: if t.outgoing, t.state == .ringing { finish(t, .busy) }
        case .bye: finish(t, t.state == .incoming ? .missed : .theirs)
        case .on: guard t.state == .talk else { return }; t.other = .talks; if egg.listening, speaks(t), !t.caller { yield(t) }              // both at once: the one who was called gives way
        case .off(let i): if t.other == .talks { t.other = .quiet }; t.voice?.ended(i)
        case .away(let b): t.notThere = b
        case .ping(let n): t.link?.send(.pong(n))
        case .pong(let n): if let d = t.pings.removeValue(forKey: n) { t.rtt = -d.timeIntervalSinceNow }
        case .ring: break }
    }
    func speaks(_ t: FunkTalk) -> Bool { (egg.base as? FunkCall)?.talk === t }
    private func yield(_ t: FunkTalk) { t.voice?.talk(false); egg.cutMic(); egg.motor.buzz([0.1, 0.1]); egg.note("\(t.peer.name) war schneller") }
    private func carry(_ t: FunkTalk, _ now: Date) {
        if !egg.stack.contains(where: { ($0 as? FunkCall)?.talk === t }), now.timeIntervalSince(t.since) > 0.3 { finish(t, t.state == .incoming ? .declined : .mine, say: t.state == .incoming ? .decline : .bye); return }          // whoever leaves the page, by whatever way, has hung up
        switch t.state {
        case .looking: if t.link == nil, let n = near.values.filter({ $0.peer == t.peer.id && now > t.tried[$0.name] ?? .distantPast }).min(by: { t.tried[$0.name] ?? .distantPast < t.tried[$1.name] ?? .distantPast }) { dial(t, n) }; if now.timeIntervalSince(t.since) > 8 { finish(t, .away) }
        case .ringing: if now.timeIntervalSince(t.since) > 40 { finish(t, .silent, say: .bye) }
        case .incoming: if now.timeIntervalSince(t.since) > 45 { finish(t, .missed, say: .decline) }
        case .talk:
            let n = t.voice?.count; if let n { egg.net.voice(max(0, n.bytes - t.paid)); t.paid = n.bytes }; if n?.up != true, let b = t.began, now.timeIntervalSince(b) > 5 { finish(t, .lost, say: .bye); return }
            let busy = egg.silent || egg.alert != nil || egg.listening && !speaks(t); if busy != t.wasAway { t.wasAway = busy; t.link?.send(.away(busy)) }; t.voice?.mute(egg.listening || egg.silent || egg.alert != nil); if !egg.listening, !forced, let v = t.voice { let p = v.pipe; egg.sound.startVoice { p.fill($0, $1) } }
        case .over: return }
        if t.state != .looking, now.timeIntervalSince(t.pinged) > 1 { t.pinged = now; t.ping &+= 1; t.pings[t.ping] = now; if t.pings.count > 9 { t.pings = t.pings.filter { now.timeIntervalSince($0.value) < 8 } }; t.link?.send(.ping(t.ping)) }
        if t.state != .looking, now.timeIntervalSince(t.heardAt) > 5 { finish(t, t.state == .incoming ? .missed : .lost) }
    }
    /// The end, whoever wanted it. The microphone closes before anything else.
    func finish(_ t: FunkTalk, _ e: FunkTalk.End, say w: FunkLink.Word? = nil) {
        guard t.over == nil else { return }; if egg.listening, speaks(t) { egg.cutMic() }; let was = t.state; t.voice?.talk(false); t.voice?.stop(); egg.sound.stopVoice(); if was == .incoming { egg.sound.stopTone(); if e == .declined { quietFor[t.peer.id] = Date().addingTimeInterval(5) } }
        t.ended = Date(); t.state = .over(e); let l = t.link; t.link = nil; l?.close(w); parked?.close(); parked = nil; if talk === t { talk = nil }; if e != .mine, e != .declined || t.outgoing { egg.motor.buzz([0.25]) }
        if e != .mine, !speaks(t), e != .declined || t.outgoing { egg.note("\(t.peer.name): \(FunkCall.say(e).0)") }; egg.dirty = true; egg.state += 1
    }

    // ---- pairing
    func begin(_ name: String) -> FunkMeet { let m = FunkMeet(name); if barred { m.state = .failed("Gesperrt oder kein Netz") } else { meet = m }; return m }
    func leave(_ m: FunkMeet) { m.link?.close(); m.link = nil; if meet === m { meet = nil } }
    private func seek(_ m: FunkMeet, _ now: Date) {
        switch m.state { case .code, .wait: if now.timeIntervalSince(m.shown) > 90 { fail(m, "Zu lange gewartet") }; return; case .seek: break; default: return }
        guard m.link == nil, let n = near.values.filter({ $0.pairs && now > m.tried[$0.name] ?? .distantPast }).min(by: { $0.name < $1.name }), me < n.name else { return }
        m.tried[n.name] = now.addingTimeInterval(2); let l = FunkLink(NWConnection(to: n.end, using: Self.way(udp: false))); m.link = l; l.gone = { [weak m] in m?.link = nil }; l.start { [weak self, weak m] in if let self, let m, m.link === l { l.raw(Data([2])); self.join(m, l, first: true) } }
    }
    private func join(_ m: FunkMeet, _ l: FunkLink, first: Bool) {
        let s = FunkMeeting(first: first); m.link = l; m.side = s; l.gone = { [weak self, weak m] in guard let self, let m, m.link === l else { return }; m.link = nil; if m.result != nil { self.fail(m, "Das andere Ei hat aufgehört") } }
        func compare(_ theirs: Data, _ p: Data) { guard let r = try? s.result(theirs, promise: p) else { l.close(); m.link = nil; return }; m.result = r; m.shown = Date(); m.state = .code(r.code); egg.motor.buzz([0.1, 0.1]); egg.dirty = true; l.read(32) { [weak self, weak m] d in guard let self, let m, m.link === l else { return }; guard r.proves(d, !first) else { self.fail(m, "Die Zahlen passen nicht"); return }; m.theirs = d; self.settle(m) } }
        if first { l.raw(s.promise); l.read(FunkMeeting.open) { t in l.raw(s.mine); compare(t, s.promise) } } else { l.read(FunkMeeting.commit) { p in l.raw(s.mine); l.read(FunkMeeting.open) { compare($0, p) } } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak m] in if let m, m.link === l, m.result == nil { l.close(); m.link = nil } }
    }
    /// The wearer says: the same digits on both.
    func yes(_ m: FunkMeet) { guard m === meet, case .code(let c) = m.state, let r = m.result, let s = m.side else { return }; m.link?.raw(r.yes(s.first)); m.state = .wait(c); settle(m) }
    func no(_ m: FunkMeet) { fail(m, "Verschiedene Zahlen: nicht gekoppelt") }
    /// Only when both wearers have said yes.
    private func settle(_ m: FunkMeet) {
        guard case .wait = m.state, m.theirs != nil, let r = m.result, let s = m.side else { return }; let l = m.link; m.link = nil; l?.close(); m.result = nil; if meet === m { meet = nil }
        guard book.add(m.name, r.root, first: s.first) else { m.state = .failed(book.full ? "Mehr als \(FunkBook.most) gehen nicht" : "Der Schlüssel liess sich nicht ablegen"); return }; m.state = .done; egg.motor.buzz([0.12, 0.12]); egg.dirty = true
        if !Egg.testing { Task { _ = await AVAudioApplication.requestRecordPermission() } }                                       // now, and not when the first word is already being said
    }
    private func fail(_ m: FunkMeet, _ t: String) { let l = m.link; m.link = nil; l?.close(); m.result = nil; m.theirs = nil; m.state = .failed(t); if meet === m { meet = nil }; egg.motor.buzz([0.4]); egg.dirty = true }
}

import UIKit

enum CardError: LocalizedError { case out, full, bad
    var errorDescription: String? { switch self { case .out: "Keine Speicherkarte"; case .full: "Speicherkarte voll"; case .bad: "Karte liest falsch" } } }

/// The egg's microSD card: holder J7, one data line (the other three only have pull-ups). Everything on it shares that line, as in `Net`.
/// Speed: no egg exists yet. An ESP32-S3 with one data line was measured at 3.66 MB/s reading and 2.74 MB/s writing (arduino-esp32 issue 12027);
/// more than 2.5 MB/s needs the 40 MHz clock, whose line carries 5 MB/s. The same shares are taken for 20 MHz, where the firmware is to start.
@MainActor final class Card {
    enum Pace: String, CaseIterable, Codable { case safe = "20 MHz", fast = "40 MHz"; var wire: Double { self == .safe ? 2_500_000 : 5_000_000 } }
    var inside: Bool = Store.get("cardIn", true) { didSet { Store.set("cardIn", inside) } }
    var pace: Pace = Store.get("cardPace", .safe) { didSet { Store.set("cardPace", pace) } }
    var giga: Int = Store.get("cardGB", 32) { didSet { Store.set("cardGB", giga) } }
    weak var net: Net?
    var reads: Double { pace.wire * 3.66 / 5 }
    var writes: Double { pace.wire * 2.74 / 5 }
    /// Finding a place on the card: the same measurement got 0.15 MB/s in jumps of 4 KB.
    static let seek = 0.027
    private var free = Date.distantPast
    private(set) var reading = Date.distantPast, writing = Date.distantPast
    /// What the card takes from the battery (mA). Writing: 100 by the board's description; reading: an assumption.
    var draw: Double { writing > Date() ? 100 : reading > Date() ? 50 : 0 }

    func read(_ bytes: Int, _ tell: ((Double) -> Void)? = nil) async throws { try await move(bytes, write: false, tell) }
    func write(_ bytes: Int, _ tell: ((Double) -> Void)? = nil) async throws { guard !inside || Double(bytes) <= left else { throw CardError.full }; try await move(bytes, write: true, tell) }
    private func move(_ bytes: Int, write: Bool, _ tell: ((Double) -> Void)?) async throws {
        guard inside else { throw CardError.out }
        var todo = bytes; free = max(free, Date()).addingTimeInterval(Self.seek)
        while todo > 0 {
            // a card that writes and a WiFi that sends together are too much for the egg's 3.3 V supply: the card waits, also in the short gaps between two packets
            while write, let net, net.mode == .wifi, net.busyUntil.timeIntervalSinceNow > -0.1 { try await Task.sleep(for: .milliseconds(20)); guard inside else { throw CardError.out } }
            let n = min(todo, 65_536); todo -= n; free = max(free, Date()).addingTimeInterval(Double(n) / (write ? writes : reads)); if write { writing = free } else { reading = free }
            let w = free.timeIntervalSinceNow; if w > 0 { try await Task.sleep(for: .seconds(w)) }; guard inside else { throw CardError.out }; tell?(1 - Double(todo) / Double(bytes))
        }
    }
    /// Seconds for one file.
    func time(_ bytes: Double, write: Bool = false) -> Double { Self.seek + bytes / (write ? writes : reads) }

    // ---- what lies on it: books, recordings and a voice
    static var files: [URL] { Reader.books.map { Vault.url($0.file) } + Store.get("memos", [Memo.Rec]()).map { Memo.url($0.id) } + SanoFiles.all.map(\.url) }
    nonisolated static func size(_ u: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: u.path)[.size] as? Int) ?? 0 }
    var used: Double { Double(Self.files.reduce(0) { $0 + Self.size($1) }) }
    var left: Double { max(0, Double(giga) * 1e9 - used) }
    static func show(_ b: Double) -> String { let (v, u) = b >= 1e9 ? (b / 1e9, "GB") : b >= 1e6 ? (b / 1e6, "MB") : (b / 1000, "KB"); return String(format: v >= 100 || u == "KB" ? "%.0f" : "%.1f", v).replacingOccurrences(of: ".", with: ",") + " " + u }
}

/// How full the card is, how fast it is, and how long things take on it.
final class CardApp: App {
    /// A file is really written, read back and compared; only the time is the egg's.
    static let probe = 4_000_000
    /// The last one is the smallest package of TinyASR for French and German, unpacked (32 MB to download).
    static let things: [(String, String, Double)] = [("📚", "Buch", 450_000), ("📷", "Foto", 3_000_000), ("🎤", "Memo, 10 min", 19_200_000), ("🧠", "Sprachmodell", 37_000_000)]
    var second = false, part = -1.0, result: (Double, Double)?
    private var job: Task<Void, Never>?, turn = 0
    private var card: Card { egg.card }
    override var awake: Bool { part >= 0 }
    override var fps: Double { part >= 0 ? 15 : 4 }
    override var gist: String? { !card.inside ? "Keine Speicherkarte." : "\(Card.show(card.left)) frei." + (result.map { " Lesen \(speed($0.0)), Schreiben \(speed($0.1))." } ?? "") }
    private func speed(_ v: Double) -> String { String(format: "%.1f MB/s", v / 1e6).replacingOccurrences(of: ".", with: ",") }
    private func secs(_ t: Double) -> String { t < 1 ? "unter 1 s" : t < 10 ? String(format: "%.1f s", t).replacingOccurrences(of: ".", with: ",") : "\(Int(t.rounded())) s" }
    override func draw(_ s: Canvas) {
        guard card.inside else { s.emo(233, 150, "🗂️", 84); s.text(233, 246, "Keine Karte", 42); s.para("Bücher kommen aus dem Netz, Memos bleiben nur als Text.", 28, C.sub, y: 292); s.tabs(next: false, menu: false); return }
        if second {
            s.text(233, 92, "Ladezeit", 28, C.sub, 400)
            for (i, x) in Self.things.enumerated() { let y = 158 + CGFloat(i) * 62; s.emo(86, y - 11, x.0, 40); s.text(118, y, x.1, 29, C.white, 500, .left, fit: 190); s.text(402, y, secs(card.time(x.2)), 29, C.acc, 500, .right, fit: 120) }
            s.tabs(menu: false); return
        }
        if part >= 0 { s.ring(part, C.acc, inset: 4, width: 14) }
        s.emo(233, 104, "🗂️", 64); s.text(233, 196, Card.show(card.left), 56); s.text(233, 232, "frei von \(card.giga) GB", 27, C.sub, 400)
        if part >= 0 { s.text(233, 312, part < 0.5 ? "schreibt …" : "liest …", 32, C.acc, 500) }
        else if let r = result { for (i, x) in [("Lesen", r.0), ("Schreiben", r.1)].enumerated() { let y = 296 + CGFloat(i) * 44; s.text(218, y, x.0, 29, C.sub, 400, .right); s.text(238, y, speed(x.1), 31, C.white, 600, .left) } }
        else { s.text(233, 312, "Drücken misst das Tempo", 28, C.acc, 500, fit: 360) }
        s.tabs(menu: false)
    }
    override func press() { if second { second = false; return }; if part >= 0 { stop(); return }; measure() }
    override func next() { if card.inside { second.toggle() } }
    override func close() { stop() }
    private func stop() { job?.cancel(); job = nil; turn += 1; part = -1 }
    private func measure() {
        guard card.inside else { egg.note(CardError.out.localizedDescription); return }
        turn += 1; let me = turn; part = 0; result = nil
        job = Task { [weak self, card] in
            let u = FileManager.default.temporaryDirectory.appending(path: "probe-\(UUID().uuidString)"), n = Self.probe; defer { try? FileManager.default.removeItem(at: u) }
            do {
                let d = Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 8) }); var t = Date()
                try await card.write(n) { p in guard let self, self.turn == me else { return }; self.part = p / 2; self.egg.dirty = true }
                try d.write(to: u); let w = Double(n) / -t.timeIntervalSinceNow; t = Date()
                try await card.read(n) { p in guard let self, self.turn == me else { return }; self.part = 0.5 + p / 2; self.egg.dirty = true }
                let r = Double(n) / -t.timeIntervalSinceNow; guard try Data(contentsOf: u) == d else { throw CardError.bad }
                guard let self, self.turn == me else { return }; self.result = (r, w); self.part = -1
            } catch { guard let self, self.turn == me else { return }; self.part = -1; if !(error is CancellationError) { self.egg.note(error.localizedDescription) } }
            self?.egg.dirty = true
        }
    }
}

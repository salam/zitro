import UIKit
import PDFKit
import ImageIO
import AVFoundation
import EventKit

/// Files, wherever they come from: an attachment, the answer of a service, a board. A program hands over `FileItem`s and opens `FileApp`; which viewer shows them is
/// decided in `FileKind.all`, and a new format needs one more line there. The viewers are built in. Nothing is ever loaded that could run.
struct FileItem: Sendable {
    /// `size` in bytes as announced, 0 if unknown. `path`: what stands in front of the name, for those who give files no name.
    var name: String, mime: String, size: Int, charset: String? = nil
    /// Gets the bytes and reports how far it is. May be asked again.
    let load: @MainActor @Sendable (@escaping (Double) -> Void) async throws -> Data
    init(_ name: String, _ mime: String, size: Int, charset: String? = nil, load: @escaping @MainActor @Sendable (@escaping (Double) -> Void) async throws -> Data) { self.name = Mime.line(name, most: 200); self.mime = mime.lowercased().split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""; self.size = size; self.charset = charset; self.load = load }
    init(_ name: String, _ mime: String, _ d: Data, charset: String? = nil) { self.init(name, mime, size: d.count, charset: charset) { _ in d } }
    var end: String { let p = name.lowercased().split(separator: ".", omittingEmptySubsequences: false); return p.count > 1 ? String(p.last!) : "" }
    /// What it seems to be before it is loaded; afterwards the content decides.
    var kind: FileKind? { FileKind.guess(self) }
    var title: String { name.isEmpty ? kind?.name ?? "Datei" : name }
    var emoji: String { kind?.emoji ?? "📎" }
    var line: String { [kind?.name ?? "Datei", size > 0 ? Self.size(size) : ""].filter { !$0.isEmpty }.joined(separator: ", ") }
    static func size(_ n: Int) -> String { n >= 999_500 ? String(format: "%.1f MB", Double(n) / 1e6).replacing(".", with: ",").replacing(",0 MB", with: " MB") : n >= 1000 ? "\((n + 500) / 1000) KB" : "\(n) Byte" }
    static let most = 10_000_000
}

/// One format: how it is recognised, and what shows it.
struct FileKind: Sendable {
    let id: String, name: String, emoji: String, ends: [String], mimes: [String]
    /// The bytes, what the sender calls it, and the names inside if it is an archive.
    let fits: @Sendable (Data, FileItem, Set<String>) -> Bool
    let make: @MainActor @Sendable (Data, FileItem) async throws -> FileLook
    /// Seen as a picture with its own page, or read as a text.
    enum FileLook { case view(FileView), text(String, [MailLink] = [], [(String, String, @MainActor (Egg) -> Void)] = []) }
    struct Bad: LocalizedError { let t: String; init(_ t: String) { self.t = t }; var errorDescription: String? { t } }

    /// The more special ones first: a table is a text as well.
    static let all: [FileKind] = [
        FileKind(id: "pass", name: "Ticket", emoji: "🎟️", ends: ["pkpass"], mimes: ["application/vnd.apple.pkpass"], fits: { _, _, z in z.contains("pass.json") }) { d, _ in .view(try FileTicket(d)) },
        FileKind(id: "table", name: "Tabelle", emoji: "📊", ends: ["xlsx", "xlsm", "csv", "tsv", "tab", "xls"], mimes: ["application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.ms-excel.sheet.macroenabled.12", "text/csv", "text/tab-separated-values", "application/csv", "text/x-csv", "text/comma-separated-values", "application/vnd.ms-excel"],
                 fits: { d, f, z in z.contains("xl/workbook.xml") || z.isEmpty && f.kind?.id == "table" && wordy(d) }) { d, f in
            let l = await Task.detached { d.starts(with: Array("PK".utf8)) ? Xlsx.read(d) : [Csv.read(d, charset: f.charset)] }.value; guard let l, !l.isEmpty else { throw Bad("Die Tabelle lässt sich nicht lesen.") }; return .view(FileTable(l)) },
        FileKind(id: "word", name: "Word-Text", emoji: "📝", ends: ["docx", "docm"], mimes: ["application/vnd.openxmlformats-officedocument.wordprocessingml.document"], fits: { _, _, z in z.contains("word/document.xml") }) { d, _ in
            guard let t = await Task.detached(operation: { Office.word(d) }).value else { throw Bad("Der Text lässt sich nicht lesen.") }; return .text(t) },
        FileKind(id: "slides", name: "Präsentation", emoji: "📽️", ends: ["pptx", "ppsx"], mimes: ["application/vnd.openxmlformats-officedocument.presentationml.presentation"], fits: { _, _, z in z.contains("ppt/presentation.xml") }) { d, _ in
            guard let l = await Task.detached(operation: { Office.slides(d) }).value, !l.isEmpty else { throw Bad("Die Präsentation lässt sich nicht lesen.") }; return .text(l.enumerated().map { "Folie \($0 + 1)\n\($1.isEmpty ? "Ohne Text" : $1)" }.joined(separator: "\n\n")) },
        FileKind(id: "pdf", name: "PDF", emoji: "📄", ends: ["pdf"], mimes: ["application/pdf"], fits: { d, _, _ in d.prefix(1024).range(of: Data("%PDF".utf8)) != nil }) { d, _ in .view(try await FilePaper(pdf: d)) },
        FileKind(id: "picture", name: "Bild", emoji: "🖼️", ends: ["jpg", "jpeg", "png", "heic", "gif", "webp", "tif", "tiff", "bmp"], mimes: ["image/jpeg", "image/jpg", "image/png", "image/heic", "image/heif", "image/gif", "image/webp", "image/tiff", "image/bmp"], fits: { d, _, _ in drawn(d) }) { d, _ in
            guard let p = await Task.detached(operation: { FilePaper.picture(d) }).value else { throw Bad("Das Bild lässt sich nicht lesen.") }; return .view(FilePaper(p)) },
        FileKind(id: "date", name: "Termin", emoji: "📅", ends: ["ics", "ical"], mimes: ["text/calendar", "application/ics"], fits: { d, _, _ in starts(d, "BEGIN:VCALENDAR") }) { d, f in FileDate.look(Csv.text(d, f.charset)) },
        FileKind(id: "person", name: "Kontakt", emoji: "👤", ends: ["vcf", "vcard"], mimes: ["text/vcard", "text/x-vcard", "text/directory"], fits: { d, _, _ in starts(d, "BEGIN:VCARD") }) { d, f in .text(FileCard.people(Csv.text(d, f.charset))) },
        FileKind(id: "sound", name: "Ton", emoji: "🔊", ends: ["mp3", "m4a", "wav", "aac"], mimes: ["audio/mpeg", "audio/mp3", "audio/mp4", "audio/x-m4a", "audio/wav", "audio/x-wav", "audio/wave", "audio/aac"], fits: { d, f, _ in (f.kind == nil || f.kind?.id == "sound") && !d.starts(with: [0xFF, 0xFE]) && McpShow.sound(d) != nil }) { d, _ in .view(try FileSound(d)) },
        FileKind(id: "page", name: "Seite", emoji: "📰", ends: ["html", "htm", "xhtml"], mimes: ["text/html", "application/xhtml+xml"], fits: { d, f, z in z.isEmpty && f.kind?.id == "page" && wordy(d) }) { d, f in
            let s = String(Csv.text(d, f.charset).prefix(2_000_000)), (t, l) = await Task.detached(operation: { MailHtml.read(s) }).value; return .text(Mime.clean(t), l) },
        FileKind(id: "text", name: "Text", emoji: "📝", ends: ["txt", "md", "markdown", "json", "log", "xml", "yml", "yaml"], mimes: ["text/plain", "text/markdown", "application/json", "text/xml", "application/xml"], fits: { d, f, z in z.isEmpty && (f.kind == nil || f.kind?.id == "text") && wordy(d) }) { d, f in
            let t = Csv.text(d, f.charset).replacing("\r\n", with: "\n"); if f.end == "json" || f.mime.hasSuffix("json"), let j = try? JSONSerialization.jsonObject(with: d), let p = try? JSONSerialization.data(withJSONObject: j, options: [.prettyPrinted, .withoutEscapingSlashes, .sortedKeys]) { return .text(Mime.clean(String(decoding: p.prefix(200_000), as: UTF8.self))) }
            return .text(f.end == "md" || f.end == "markdown" || f.mime == "text/markdown" ? McpShow.plain(t) : Mime.clean(t)) },
    ]
    /// By the end of the name, otherwise by the type; senders get the type wrong more often.
    static func guess(_ f: FileItem) -> FileKind? { let e = f.end; return (e.isEmpty ? nil : all.first { $0.ends.contains(e) }) ?? all.first { $0.mimes.contains(f.mime) } }
    /// Who can show these bytes. Nil: nobody.
    static func of(_ d: Data, _ f: FileItem) -> FileKind? { let z = d.starts(with: Array("PK".utf8)) ? Zip(d, want: { _ in false })?.names ?? ["?"] : []; return all.first { $0.fits(d, f, z) } }
    @MainActor static func look(_ d: Data, _ f: FileItem) async throws -> FileLook {
        if let k = of(d, f) { return try await k.make(d, f) }
        if d.starts(with: [0xD0, 0xCF, 0x11, 0xE0]) { throw Bad("Altes Office-Format. Das Ei liest nur xlsx, docx und pptx.") }
        throw Bad(f.kind.map { $0.id == "picture" ? "Das Bild lässt sich nicht lesen." : "\($0.name): Die Datei lässt sich nicht lesen." } ?? "Das kann das Ei nicht zeigen.")
    }

    // ---- recognising
    private static func starts(_ d: Data, _ t: String) -> Bool { var d = d.prefix(400); if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }; return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).uppercased().hasPrefix(t) }
    /// Text in any alphabet, but no machine code: hardly any control signs, unless two bytes make a letter.
    private static func wordy(_ d: Data) -> Bool { if d.isEmpty { return false }; if d.starts(with: [0xFF, 0xFE]) || d.starts(with: [0xFE, 0xFF]) { return true }; let p = d.prefix(4000); return p.filter { $0 < 32 && $0 != 9 && $0 != 10 && $0 != 13 && $0 != 12 }.count * 100 <= p.count }
    private static func drawn(_ d: Data) -> Bool {
        let b = [UInt8](d.prefix(12)); if b.count == 12, Array(b[4..<8]) == Array("ftyp".utf8) { return ["heic", "heix", "hevc", "mif1", "msf1", "avif"].contains(String(decoding: b[8...], as: UTF8.self)) }
        return [[0x89, 0x50, 0x4E, 0x47], [0xFF, 0xD8, 0xFF], [0x47, 0x49, 0x46, 0x38], [0x49, 0x49, 0x2A, 0], [0x4D, 0x4D, 0, 0x2A], [0x42, 0x4D]].contains { b.starts(with: $0) } || b.count == 12 && b.starts(with: Array("RIFF".utf8)) && Array(b[8...]) == Array("WEBP".utf8) }
}

/// What shows one file, inside `FileApp`. Everything has an answer already; a viewer says only what it does differently.
@MainActor class FileView {
    weak var host: FileApp?; var egg: Egg? { host?.egg }
    /// For reading aloud, and for the AI when somebody asks. Nil: there is none, or it stays on the egg.
    var words: String? { nil }
    var gist: String { "" }
    /// Another page or place inside; false: there is none in this direction.
    func step(_ d: Int) -> Bool { false }
    /// From the end back to the beginning, if it is the only file.
    func again() {}
    var many: Bool { false }
    func draw(_ s: Canvas) {}
    func press() {}
    func back() -> Bool { false }
    var acts: [Act] { [] }
    func heard(_ t: String) -> Bool { false }
    func drag(_ d: Drag) -> Bool { false }
    var wantsDouble: Bool { false }
    func double(_ p: CGPoint) -> Bool { false }
    func pinch(_ d: Pinch) -> Bool { false }
    func close() {}
}

/// The program around the viewers: asks before it loads much, loads, shows, and goes on to the next file. What stands in a file starts nothing, and it reaches the AI only with a question about it.
final class FileApp: App {
    private enum Look { case asks, loads, shows(FileView), fails(String) }
    private let files: [FileItem]; private(set) var i: Int; private var look = Look.asks, part = 0.0, task: Task<Void, Never>?
    private var f: FileItem { files[i] }
    var view: FileView? { if case .shows(let v) = look { return v }; return nil }
    init(_ e: Egg, _ f: [FileItem], _ i: Int = 0) { files = f; self.i = min(max(0, i), f.count - 1); super.init(e) }
    override var fps: Double { if case .loads = look { 12 } else { 4 } }
    override var awake: Bool { egg.sound.speaking }
    /// A text is an app of its own and takes this place; if something lies above, when that is gone.
    private var ready: FileText?
    private func turn() { guard let p = ready else { return }; ready = nil; egg.leave(); egg.open(p) }
    override func open() { if ready != nil { turn() } else if case .asks = look, task == nil { begin() } }
    override func close() { if !egg.keeps(self) { task?.cancel(); view?.close() }; egg.sound.stopTalk() }
    /// Small ones come at once, large ones only when asked for, ones too large not at all.
    private func begin() { task?.cancel(); task = nil; view?.close(); part = 0; look = .asks; if f.size > FileItem.most { look = .fails("Zu gross für das Ei: Mehr als \(FileItem.size(FileItem.most)) gehen nicht.") } else if f.kind == nil, f.size > 0, !["", "application/octet-stream", "binary/octet-stream"].contains(f.mime) { look = .fails("Das kann das Ei nicht zeigen.") } else if f.size < 1_000_000 { load() } }
    private func load() {
        look = .loads; let f = f, n = i
        task = Task {
            do {
                let d = try await f.load { [weak self] x in self?.part = x; self?.egg.dirty = true }; guard !Task.isCancelled, n == i else { return }; guard d.count <= FileItem.most else { throw FileKind.Bad("Zu gross für das Ei.") }
                let l = try await FileKind.look(d, f); guard !Task.isCancelled, n == i, egg.keeps(self) else { return }
                switch l { case .view(let v): v.host = self; look = .shows(v); case .text(let t, let links, let acts): ready = FileText(egg, f.title, t, links, acts); if egg.base === self { egg.lay(nil); turn() } }
            } catch { if !Task.isCancelled, n == i { look = .fails((error as? LocalizedError)?.errorDescription ?? EggError.offline.localizedDescription) } }
            egg.dirty = true
        }
    }

    override func draw(_ s: Canvas) {
        switch look {
        case .asks: Self.plate(s, f); s.text(233, 300, "etwa \(Words.lasts(max(1, Double(f.size) / max(1, egg.net.rate))))", 25, C.sub, 400, fit: 360); s.pill(233, 350, 180, 60, "Laden", C.btn) { [self] in load() }; s.tabs(next: files.count > 1)
        case .loads: Self.plate(s, f); s.rect(113, 300, 353, 312, C.dark, 6); s.rect(113, 300, 113 + 240 * max(0.05, part), 312, C.acc, 6); s.text(233, 352, "lädt", 26, C.sub, 400); s.tabs(next: false)
        case .fails(let t): Self.plate(s, f); s.para(t, 28, C.white, y: 312, lh: 36, until: 380); s.tabs(next: files.count > 1)
        case .shows(let v): v.draw(s) }
    }
    var several: Bool { files.count > 1 }
    static func plate(_ s: Canvas, _ f: FileItem) { let n = f.title; s.emo(233, 108, f.emoji, 76); s.para(n.count > 44 ? n.prefix(24) + "… " + n.suffix(16) : n, 31, C.white, 600, y: 192, lh: 38, until: 232); s.text(233, 264, f.line, 25, C.sub, 400) }

    private func step(_ d: Int) { egg.sound.stopTalk(); if let v = view, v.step(d) { return }; guard files.count > 1 else { if d > 0 { view?.again() }; return }; i = (i + d + files.count) % files.count; begin() }
    override func next() { step(1) }
    override func swipe(_ dx: Int, _ dy: Int) { step(dx + dy < 0 ? 1 : -1) }
    override func back() -> Bool { view?.back() ?? false }
    override func press() { switch look { case .asks: load(); case .loads: break; case .fails: if f.size <= FileItem.most { load() }; case .shows(let v): v.press() } }
    override func drag(_ d: Drag) -> Bool { view?.drag(d) ?? false }
    override var wantsDouble: Bool { view?.wantsDouble ?? false }
    override func double(_ p: CGPoint) -> Bool { view?.double(p) ?? false }
    override func pinch(_ d: Pinch) -> Bool { view?.pinch(d) ?? false }
    override var gist: String? { let n = f.title; switch look { case .asks: return "\(n), \(FileItem.size(f.size)). Zum Laden den Knopf drücken."; case .loads: return "\(n) lädt noch."; case .fails(let t): return "\(n). \(t)"; case .shows(let v): return v.gist.replacingOccurrences(of: "%", with: n) } }
    override func heard(_ t: String) {
        let l = t.lowercased(); if let v = view, v.heard(t) { return }
        if l.contains("vorlesen") || l.firstMatch(of: /\blies\b/) != nil { egg.sound.say(view?.words.map { String($0.prefix(3000)) } ?? gist!) } else if l.hasPrefix("nächste") || l.hasPrefix("weiter") { step(1) } else if l.hasPrefix("vorige") || l.hasPrefix("vorherige") { step(-1) } else if let w = view?.words, Self.asks(t) { Self.ask(egg, t, f.title, w) } else { egg.command(t) } }
    override func more(_ k: Int?) -> More { guard let v = view else { return More(title: f.title, common: false) }; return More(title: f.title, acts: v.acts + (v.words != nil && Self.may(egg) ? [Act("💬", "Kurz gesagt") { [self] in Self.ask(egg, Self.brief, f.title, v.words ?? "") }] : []) + (many ? [Act("⏭️", "Weiter") { [self] in step(1) }] : []), common: false) }
    private var many: Bool { files.count > 1 || view?.many == true }

    static let brief = "Fasse das in höchstens zwei kurzen Sätzen zusammen. Nenne nur, was dasteht."
    /// Questions about what is open; others go their own way, without the file.
    static func asks(_ t: String) -> Bool { t.lowercased().firstMatch(of: /worum|fass|zusammenfass|übersetz|\bsteht\b|\bdarin\b|\bdrin\b|\bdiese[rsm]?\b|bedeutet das|heisst das|\b(datei|tabelle|liste|text|dokument|pdf|folie|blatt|spalte|zeile|summe|durchschnitt)\b/) != nil }
    static func may(_ e: Egg) -> Bool { e.hasAI && !e.sealed }
    static func ask(_ e: Egg, _ q: String, _ name: String, _ words: String) { guard !e.sealed else { e.note("Telegram erlaubt hier keine KI"); return }; guard e.hasAI else { e.note("Dafür fehlt die KI (Zahnrad)"); return }; let a = Answer(e, q, about: Egg.foreign("Datei \(name):\n\(words.prefix(12_000))")); a.keeps = false; e.open(a) }
}

/// A file as text in the large letters of the reader, with its links and what can be done with it.
final class FileText: Scroller {
    let name: String, links: [MailLink], all: String, does: [(String, String, @MainActor (Egg) -> Void)]
    init(_ e: Egg, _ n: String, _ t: String, _ l: [MailLink] = [], _ a: [(String, String, @MainActor (Egg) -> Void)] = []) { name = n; links = Array(l.prefix(60)); all = String(t.prefix(60_000)) + (t.count > 60_000 ? "\n\nHier ist der Text gekürzt. Er ist zu lang für das Ei." : ""); does = a; super.init(e); px = 31; append(all.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Die Datei ist leer." : all) }
    override func draw(_ s: Canvas) { text(s, top: 158); s.rect(100, 0, 366, 108, C.black); s.text(233, 88, name, 24, C.sub, 500, fit: 210); s.tabs() }
    override var gist: String? { String(visible.prefix(220)) }
    override func heard(_ t: String) { let l = t.lowercased(); if l.contains("vorlesen") || l.firstMatch(of: /\blies\b/) != nil { aloud() } else if FileApp.asks(t) { FileApp.ask(egg, t, name, all) } else { egg.command(t) } }
    override func more(_ i: Int?) -> More { More(title: name, acts: does.map { d in Act(d.0, d.1) { [egg] in d.2(egg) } } + [Act("🔊", "Vorlesen") { [self] in aloud() }] + (FileApp.may(egg) ? [Act("💬", "Kurz gesagt") { [self] in FileApp.ask(egg, FileApp.brief, name, all) }] : []) + (links.isEmpty ? [] : [Act("🔗", "Links") { [self] in egg.open(MailLinks(egg, links)) }]), common: false) }
}

// ---------------------------------------------------------------- pictures and PDF
/// A picture or the pages of a PDF, larger with two fingers or two touches.
final class FilePaper: FileView {
    private var pic: UIImage?, pdf: PDFDocument?, scale: CGFloat = 1, mid = CGPoint.zero, last = CGPoint.zero, grip: (CGFloat, Double)?; private(set) var page = 0
    init(_ p: UIImage) { pic = p }
    init(pdf d: Data) async throws { guard let x = PDFDocument(data: d), x.pageCount > 0 else { throw FileKind.Bad("Das PDF lässt sich nicht lesen.") }; if x.isLocked { throw FileKind.Bad("Das PDF hat ein Passwort. Das Ei kann es nicht öffnen.") }; pdf = x; super.init(); await turn(0) }
    /// Scaled while it is decoded: a small file can unfold to a picture that fills the memory.
    nonisolated static func picture(_ d: Data) -> UIImage? {
        guard let s = CGImageSourceCreateWithData(d as CFData, nil), let a = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as? [CFString: Any], let w = a[kCGImagePropertyPixelWidth] as? Int, let h = a[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0, w < 30_000, h < 30_000, w * h < 80_000_000 else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1600] as CFDictionary).map { UIImage(cgImage: $0) }
    }
    private func turn(_ n: Int) async {
        guard let pdf, let g = pdf.page(at: n) else { return }; page = n; fit(); let b = g.bounds(for: .cropBox).size, t = g.rotation % 180 == 0 ? b : CGSize(width: b.height, height: b.width), k = 1600 / max(t.width, t.height, 1); nonisolated(unsafe) let q = g
        let im = await Task.detached { q.thumbnail(of: CGSize(width: max(1, t.width * k), height: max(1, t.height * k)), for: .cropBox) }.value; if page == n { pic = im; egg?.dirty = true } }
    private var pages: Int { pdf?.pageCount ?? 1 }
    private var size: CGSize { pic?.size ?? CGSize(width: 1, height: 1) }
    /// The whole picture inside the circle; of a PDF a little less, for the number of the page.
    private var base: CGFloat { (pdf == nil ? 452 : 400) / max(1, hypot(size.width, size.height)) }
    private func fit() { scale = 1; mid = .zero }
    private func hold() { let w = size.width * base * scale / 2, h = size.height * base * scale / 2; mid.x = min(w, max(-w, mid.x)); mid.y = min(h, max(-h, mid.y)) }
    private func zoom(_ k: CGFloat, _ at: CGPoint = CGPoint(x: 233, y: 233)) { let n = min(8, max(1, k)), f = n / scale, x = at.x - 233, y = at.y - 233; mid = CGPoint(x: x - (x - mid.x) * f, y: y - (y - mid.y) * f); scale = n; if n == 1 { mid = .zero }; hold() }
    private var wide: CGFloat { 466 / max(1, size.width * base) }
    override func draw(_ s: Canvas) {
        if let pic { let w = pic.size.width * base * scale, h = pic.size.height * base * scale; s.image(pic, CGRect(x: 233 + mid.x - w / 2, y: 233 + mid.y - h / 2, width: w, height: h)) }
        if scale == 1 { if pdf != nil { s.text(233, egg?.worn == true ? 430 : 52, "\(page + 1) / \(pages)", 24, C.sub, 500) }; s.tabs(next: pages > 1 || host?.several == true) }
    }
    override func step(_ d: Int) -> Bool { guard pdf != nil, page + d >= 0, page + d < pages else { return false }; Task { await turn(page + d) }; return true }
    override func again() { if pages > 1 { Task { await turn(0) } } }
    override var many: Bool { pages > 1 }
    override func back() -> Bool { if scale > 1 { fit(); return true }; return false }
    private var here: String? { guard let t = pdf?.page(at: page)?.string.map(Mime.clean)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }; return Mime.unwrap(t) }
    /// This page first, then the others: a question may be about any of them.
    override var words: String? { guard let pdf else { return nil }; var o = here ?? ""; for n in 0..<min(40, pages) where n != page && o.utf8.count < 12_000 { if let t = pdf.page(at: n)?.string { o += "\n\nSeite \(n + 1)\n" + Mime.unwrap(Mime.clean(t)) } }; return o.isEmpty ? nil : o }
    /// Reads the page; a picture fills the glass.
    override func press() { if let t = here { egg?.sound.say(t) } else { scale > 1 ? fit() : zoom(wide) } }
    override var gist: String { pdf == nil ? "Bild %." : "%, Seite \(page + 1) von \(pages). \(here?.prefix(200) ?? "Die Seite hat keinen Text.")" }
    override var acts: [Act] { (here == nil ? [] : [Act("🔊", "Vorlesen") { [self] in press() }, Act("📝", "Als Text") { [self] in if let w = here, let egg { egg.open(FileText(egg, "Seite \(page + 1)", w)) } }]) + [Act("🔍", scale > 1 ? "Ganz" : "Grösser") { [self] in scale > 1 ? fit() : zoom(max(2.6, wide)) }] }
    override func drag(_ d: Drag) -> Bool { guard scale > 1 else { return false }; switch d { case .began(let p): last = p; case .moved(let p): mid.x += p.x - last.x; mid.y += p.y - last.y; last = p; hold(); case .ended(let p): if tapped(p) { return true } }; return true }
    private var tap = (Date.distantPast, CGPoint.zero)
    /// While the finger moves the picture, two quick touches have to be recognised here.
    private func tapped(_ p: CGPoint) -> Bool { let was = tap; tap = (Date(), p); guard -was.0.timeIntervalSinceNow < 0.35, hypot(p.x - was.1.x, p.y - was.1.y) < 40 else { return false }; tap.0 = .distantPast; fit(); return true }
    override var wantsDouble: Bool { true }
    override func double(_ p: CGPoint) -> Bool { scale > 1 ? fit() : zoom(max(2.6, wide), p); return true }
    override func pinch(_ d: Pinch) -> Bool { switch d { case .began(_, let r): grip = (scale, max(1, r)); case .moved(let p, let r): if let g = grip { zoom(g.0 * CGFloat(r / g.1), p) }; case .ended: grip = nil }; return true }
}

// ---------------------------------------------------------------- tickets
/// A pass of Apple Wallet: what stands on it, and its code. It is only looked at until somebody keeps it, and no AI sees it.
final class FileTicket: FileView {
    private let pass: Pass, rows: [(String, String)], state: String, code: [[Bool]]; private var kept = false; private(set) var page = 0
    init(_ d: Data) throws {
        guard let z = Zip(d, most: 20_000_000, want: { $0 == "pass.json" }), let j = z.files["pass.json"] else { throw FileKind.Bad("Das Ticket lässt sich nicht lesen.") }; do { pass = try Importer.pass(j) } catch { throw FileKind.Bad((error as? Importer.Bad)?.t ?? "Das Ticket lässt sich nicht lesen.") }
        rows = Self.fields(j); state = Self.state(j); code = Ticket.matrix(pass); super.init(); guard !code.isEmpty else { throw FileKind.Bad("Diesen Code kann das Ei nicht zeigen.") } }
    private static func fields(_ d: Data) -> [(String, String)] {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let k = ["boardingPass", "eventTicket", "coupon", "storeCard", "generic"].compactMap({ j[$0] as? [String: Any] }).first else { return [] }
        return ["primaryFields", "headerFields", "secondaryFields", "auxiliaryFields"].flatMap { k[$0] as? [[String: Any]] ?? [] }.compactMap { f in let v = Mime.line((f["value"] as? String) ?? (f["value"] as? NSNumber)?.stringValue ?? "", most: 60), l = Mime.line(f["label"] as? String ?? "", most: 30); return v.isEmpty ? nil : (l.contains("_") ? "" : l, when(v)) } }
    private static func when(_ v: String) -> String { ISO8601DateFormatter().date(from: v).map { "\(dayText($0)), \(clockText($0))" } ?? v }
    private static func state(_ d: Data) -> String { guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return "" }; if j["voided"] as? Bool == true { return "Nicht mehr gültig" }; if let t = (j["expirationDate"] as? String).flatMap({ ISO8601DateFormatter().date(from: $0) }), t < Date() { return "Abgelaufen" }; return "" }
    private func keep() { guard let egg, !kept else { return }; if Store.get("passes", [Pass]()).contains(where: { $0.code == pass.code && $0.title == pass.title }) { kept = true; egg.note("Schon bei den Tickets"); return }; do { _ = try Importer.ticket(pass); kept = true; egg.motor.buzz([0.06]); egg.note("Bei den Tickets") } catch { egg.note("Code nicht sicher lesbar") } }
    override func draw(_ s: Canvas) {
        if page == 1 { s.rect(0, 0, 466, 466, C.white); Ticket.paint(s, code); s.text(233, 72, Mime.line(pass.title), 28, C.black, 600, fit: 260); s.text(233, 418, kept ? "Gespeichert" : "Nur angeschaut", 24, rgb(70, 70, 70), 400, fit: 240); return }
        s.emo(233, 74, "🎟️", 54); s.text(233, 136, Mime.line(pass.title), 33, fit: 360); s.text(233, 170, state.isEmpty ? pass.note : state, 25, state.isEmpty ? C.sub : C.red, state.isEmpty ? 400 : 600, fit: 380)
        for (k, r) in rows.prefix(3).enumerated() { let y = 214 + CGFloat(k) * 38; if r.0.isEmpty { s.text(233, y, r.1, 27, fit: 390) } else { s.text(222, y, r.0, 24, C.sub, 400, .right, fit: 160); s.text(238, y, r.1, 27, C.white, 500, .left, fit: 176) } }
        s.pill(233, 352, 250, 62, kept ? "Gespeichert" : "Zu den Tickets", kept ? C.key : C.btn, 28) { [self] in keep() }; s.tabs() }
    override func step(_ d: Int) -> Bool { guard page + d == 0 || page + d == 1 else { return false }; page += d; return true }
    override func again() { page = 0 }
    override func press() { page = 1 - page }
    override var gist: String { "Ticket: \(pass.title). \(state.isEmpty ? pass.note : state)" }
    override var acts: [Act] { [Act("🎟️", "Speichern") { [self] in keep() }, Act("🔢", page == 0 ? "Code" : "Angaben") { [self] in page = 1 - page }] }
    override func heard(_ t: String) -> Bool { let l = t.lowercased(); guard l.contains("speicher") || l.contains("zu den tickets") else { return false }; keep(); return true }
}

// ---------------------------------------------------------------- tables
/// A table on a round glass: three rows at a time by their name, and a touch opens one with everything in it.
final class FileTable: FileView {
    private let sheets: [Sheet]; private(set) var n = 0, page = 0; private var filter = "", hits: [Int] = []
    init(_ l: [Sheet]) { sheets = l; super.init(); n = l.firstIndex { !$0.rows.isEmpty } ?? 0; hits = Array(sheets[n].rows.indices) }
    private var s: Sheet { sheets[n] }
    private var pages: Int { max(1, (hits.count + 2) / 3) }
    private func go(_ k: Int) { n = k; page = 0; filter = ""; hits = Array(s.rows.indices); egg?.dirty = true }
    private var label: String { filter.isEmpty ? s.name.isEmpty ? "Tabelle" : s.name : "«\(filter)»" }
    private func name(_ r: [String]) -> (String, String) { let t = s.title, a = r.count > t ? r[t] : ""; let rest = r.indices.filter { $0 != t && !r[$0].isEmpty }; return a.isEmpty ? (rest.first.map { r[$0] } ?? "", rest.dropFirst().prefix(3).map { r[$0] }.joined(separator: ", ")) : (a, rest.prefix(3).map { r[$0] }.joined(separator: ", ")) }
    override func draw(_ c: Canvas) {
        c.text(233, 88, label, 30, C.acc, 600, fit: 210)
        if hits.isEmpty { c.para(filter.isEmpty ? "Dieses Blatt ist leer." : "Nichts gefunden.", 32, C.white, 500, y: 230) }
        for (k, i) in hits.dropFirst(page * 3).prefix(3).enumerated() {
            let y = 160 + CGFloat(k) * 84, (a, b) = name(s.rows[i]); c.rect(38, y - 40, 428, y + 36, C.dark, 36); c.text(66, y - 5, Self.middle(a, 30, 334), 30, C.white, 500, .left); c.text(66, y + 23, Self.cut(b, 23, 320), 23, C.sub, 400, .left); c.hit(CGRect(x: 30, y: y - 42, width: 406, height: 82), id: k) { [weak self] in self?.show(i) } }
        if hits.count > 3 || s.cut || sheets.count > 1 { c.text(233, 406, "\(page + 1) / \(pages)\(s.cut ? "+" : "")", 22, C.sub, 400) }; c.tabs(next: many || host?.several == true)
    }
    private static func cut(_ t: String, _ px: CGFloat, _ w: CGFloat, _ k: CGFloat = 400) -> String { guard Canvas.width(t, px, k) > w else { return t }; var t = t.prefix(80); while t.count > 1, Canvas.width(t + "…", px, k) > w { t = t.dropLast() }; return t + "…" }
    /// Long names often differ only at the end.
    private static func middle(_ t: String, _ px: CGFloat, _ w: CGFloat) -> String { guard Canvas.width(t, px, 500) > w else { return t }; let c = Array(t.prefix(200)); var n = min(20, (c.count - 1) / 2); while n > 2, Canvas.width(String(c.prefix(n)) + "…" + String(c.suffix(n)), px, 500) > w { n -= 1 }; return String(c.prefix(n)).trimmingCharacters(in: .whitespaces) + "…" + String(c.suffix(n)).trimmingCharacters(in: .whitespaces) }
    private func show(_ i: Int) { guard let egg else { return }; let r = s.rows[i]; egg.open(FileText(egg, "Zeile \(i + 1)", s.said(r).joined(separator: "\n\n"))) }
    override var many: Bool { pages > 1 || sheets.count > 1 }
    override func step(_ d: Int) -> Bool { if page + d >= 0, page + d < pages { page += d; return true }; if filter.isEmpty, n + d >= 0, n + d < sheets.count { go(n + d); if d < 0 { page = pages - 1 }; return true }; return false }
    override func again() { go(0) }
    override func back() -> Bool { guard !filter.isEmpty else { return false }; go(n); return true }
    override var gist: String { "%. \(sheets.count > 1 ? "Blatt \(n + 1) von \(sheets.count), \(s.name). " : "")\(s.rows.count) Zeilen\(s.cut ? " oder mehr" : ""). " + hits.dropFirst(page * 3).prefix(3).map { s.said(s.rows[$0]).prefix(4).joined(separator: ", ") }.joined(separator: ". ") + "." }
    override func press() { egg?.sound.say(hits.dropFirst(page * 3).prefix(3).map { s.said(s.rows[$0]).joined(separator: ", ") }.joined(separator: ". ")) }
    override var words: String? { var o = ""; for (k, x) in ([s] + sheets.enumerated().filter { $0.offset != n }.map(\.element)).enumerated() { if sheets.count > 1 { o += "\(k == 0 ? "" : "\n")Blatt \(x.name)\n" }; for r in x.rows { o += x.said(r).joined(separator: ", ") + "\n"; if o.utf8.count > 12_000 { return o + "(gekürzt)" } } }; return o.isEmpty ? nil : o }
    override var acts: [Act] { sheets.enumerated().filter { $0.offset != n }.prefix(3).map { k, x in Act("📄", x.name.isEmpty ? "Blatt \(k + 1)" : x.name) { [self] in go(k) } } + [Act("🔊", "Vorlesen") { [self] in press() }] }
    /// «Suche Meier», or the name of a sheet.
    override func heard(_ t: String) -> Bool {
        if let m = t.firstMatch(of: /(?i)^(?:suche?|finde|zeige?)\s+(?:nach\s+|mir\s+|blatt\s+)?(.+?)[.?!]?$/) { let q = String(m.1); if let k = sheets.firstIndex(where: { $0.name.caseInsensitiveCompare(q) == .orderedSame }) { go(k); return true }
            hits = s.rows.indices.filter { s.rows[$0].contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }; filter = q; page = 0; egg?.sound.say(hits.isEmpty ? "Nichts gefunden." : hits.count == 1 ? "Eine Zeile." : "\(hits.count) Zeilen."); return true }; return false }
}

// ---------------------------------------------------------------- sound
final class FileSound: FileView {
    private let d: Data, secs: Double; private var at: URL?
    init(_ d: Data) throws {
        self.d = d; let u = try Self.write(d); defer { try? FileManager.default.removeItem(at: u) }; guard let f = try? AVAudioFile(forReading: u), f.length > 0 else { throw FileKind.Bad("Der Ton lässt sich nicht lesen.") }; secs = Double(f.length) / f.processingFormat.sampleRate; super.init()
        guard secs < 600 else { throw FileKind.Bad("Zu lang für das Ei: Mehr als zehn Minuten gehen nicht.") } }          // unpacked it stands in the memory as a whole
    private static func write(_ d: Data) throws -> URL { let u = FileManager.default.temporaryDirectory.appending(path: "ton-\(UUID().uuidString).\(McpShow.sound(d) ?? "mp3")"); try d.write(to: u, options: .completeFileProtection); return u }
    override func draw(_ s: Canvas) { s.emo(233, 180, "🔊", 90); s.text(233, 270, Words.lasts(secs), 28, C.sub, 400); s.pill(233, 340, 200, 60, "Abspielen", C.btn) { [self] in press() }; s.tabs(next: host?.several == true) }
    override func press() { guard let egg else { return }; if egg.silent { egg.note("Ton ist aus"); return }; close(); guard let u = try? Self.write(d) else { return }; at = u; egg.sound.stopTalk(); if !Egg.testing { egg.sound.play(file: u) } }
    override func close() { egg?.sound.stopTone(); if let u = at { try? FileManager.default.removeItem(at: u); at = nil } }
    override var gist: String { "Ton %, \(Words.lasts(secs))." }
}

// ---------------------------------------------------------------- dates and people
/// The lines of iCalendar and vCard files: long ones are folded, and some letters stand behind a backslash.
enum FileCard {
    static func lines(_ t: String) -> [(key: String, with: String, value: String)] {
        var l: [String] = []; for x in t.prefix(400_000).replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") { if let f = x.first, f == " " || f == "\t", !l.isEmpty { if l[l.count - 1].utf8.count < 20_000 { l[l.count - 1] += x.dropFirst() } } else { l.append(x) } }
        return l.compactMap { x in var q = false; guard let c = x.firstIndex(where: { if $0 == "\"" { q.toggle() }; return $0 == ":" && !q }) else { return nil }; let h = x[..<c].split(separator: ";", maxSplits: 1), k = (h.first ?? "").split(separator: ".").last ?? ""; return (k.uppercased(), h.count > 1 ? h[1].uppercased() : "", String(x[x.index(after: c)...])) } }
    static func plain(_ v: String, _ with: String = "") -> String { var s = with.contains("QUOTED-PRINTABLE") ? Mime.text(Data(Mime.quoted(Array(v.utf8)))) : v; for (a, b) in [("\\n", "\n"), ("\\N", "\n"), ("\\,", ","), ("\\;", ";"), ("\\\\", "\\")] { s = s.replacingOccurrences(of: a, with: b) }; return Mime.clean(s).trimmingCharacters(in: .whitespacesAndNewlines) }
    static func people(_ t: String) -> String {
        var o: [String] = []; for l in lines(t) { let v = plain(l.value.replacingOccurrences(of: "(?<!\\\\);", with: " ", options: .regularExpression), l.with).split(separator: " ").joined(separator: " "); guard !v.isEmpty else { continue }
            switch l.key { case "BEGIN": if !o.isEmpty { o.append("") }; case "FN": o.append(v); case "ORG": o.append("Firma: \(v)"); case "TITLE": o.append("Funktion: \(v)"); case "TEL": o.append("\(l.with.contains("CELL") ? "Mobil" : l.with.contains("WORK") ? "Telefon Arbeit" : "Telefon"): \(v.replacingOccurrences(of: "tel:", with: ""))"); case "EMAIL": o.append("Mail: \(v)"); case "ADR": o.append("Adresse: \(v)"); case "BDAY": o.append("Geburtstag: \(v)"); case "URL": o.append("Web: \(v)"); case "NOTE": o.append(v); default: break }; if o.count > 2000 { break } }
        return o.joined(separator: "\n") }
}
/// Dates of an iCalendar file. They go into the calendar only when somebody chooses that.
struct FileDate {
    var title = "", place = "", text = "", start: Date?, end: Date?, whole = false, often = false, off = false
    static func read(_ t: String) -> [FileDate] {
        var o: [FileDate] = [], e: FileDate?, deep = 0; for l in FileCard.lines(t) {
            if l.key == "BEGIN" { if l.value.uppercased().hasPrefix("VEVENT") { e = FileDate(); deep = 0 } else if e != nil { deep += 1 }; continue }; if l.key == "END" { if l.value.uppercased().hasPrefix("VEVENT") { if let x = e, x.start != nil { o.append(x) }; e = nil; if o.count >= 200 { break } } else { deep -= 1 }; continue }; guard e != nil, deep <= 0 else { continue }          // an alarm inside has words of its own
            switch l.key { case "SUMMARY": e!.title = FileCard.plain(l.value).split(whereSeparator: \.isWhitespace).joined(separator: " "); case "LOCATION": e!.place = FileCard.plain(l.value).split(whereSeparator: \.isWhitespace).joined(separator: " "); case "DESCRIPTION": e!.text = String(FileCard.plain(l.value).prefix(4000)); case "RRULE": e!.often = true; case "STATUS": e!.off = l.value.uppercased().hasPrefix("CANCELLED")
            case "DTSTART": e!.start = day(l.value, l.with); e!.whole = l.value.trimmingCharacters(in: .whitespaces).count == 8; case "DTEND": e!.end = day(l.value, l.with); default: break } }; return o.sorted { $0.start! < $1.start! } }
    /// "20270109T102000Z", or the time in the zone that stands beside it, or simply the time here.
    static func day(_ v: String, _ with: String) -> Date? {
        let v = v.trimmingCharacters(in: .whitespacesAndNewlines), f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.dateFormat = v.count == 8 ? "yyyyMMdd" : v.count < 15 ? "yyyyMMdd'T'HHmm" : "yyyyMMdd'T'HHmmss"
        if v.hasSuffix("Z") { f.timeZone = TimeZone(identifier: "UTC") } else if let m = with.firstMatch(of: /TZID="?([^";:]+)/), let z = TimeZone.knownTimeZoneIdentifiers.first(where: { $0.uppercased() == String(m.1) }) { f.timeZone = TimeZone(identifier: z) }; return f.date(from: v.hasSuffix("Z") ? String(v.dropLast()) : v) }
    private var when: String { guard let s = start else { return "" }; let same = end.map { Calendar.current.isDate($0, inSameDayAs: s) } ?? true; if whole { let last = end.map { $0.addingTimeInterval(-3600) }; return dayText(s) + (last.map { !Calendar.current.isDate($0, inSameDayAs: s) && $0 > s ? " bis \(dayText($0))" : "" } ?? "") }; return "\(dayText(s)), \(clockText(s))" + (end.map { " bis \(same ? "" : dayText($0) + ", ")\(clockText($0))" } ?? "") }
    @MainActor static func look(_ t: String) -> FileKind.FileLook {
        let l = read(t); guard !l.isEmpty else { return .text("In dieser Datei steht kein Termin.") }
        let s = l.map { [$0.title.isEmpty ? "Termin" : $0.title, $0.off ? "Abgesagt" : "", $0.when + ($0.often ? ", wiederholt sich" : ""), $0.place, $0.text].filter { !$0.isEmpty }.joined(separator: "\n") }.joined(separator: "\n\n"); guard l.count == 1, !l[0].off else { return .text(s) }
        let one = l[0], put: @MainActor (Egg) -> Void = { e in e.top.run { e.note(try await add(one) ? "Im Kalender" : "Steht schon im Kalender") } }; return .text(s, [], [("📅", "Eintragen", put)]) }
    /// Replaced in tests: they never touch a real calendar. False: it was there already.
    @MainActor static var add: (FileDate) async throws -> Bool = { d in
        guard (try? await Agenda.db.requestFullAccessToEvents()) == true else { throw FileKind.Bad("Kalender nicht erlaubt") }; let db = Agenda.db, s = d.start!, c = Calendar.current.startOfDay(for: s), n = d.title.isEmpty ? "Termin" : d.title
        if db.events(matching: db.predicateForEvents(withStart: c, end: c.addingTimeInterval(86400), calendars: nil)).contains(where: { $0.title == n && $0.startDate == s }) { return false }; guard let k = db.defaultCalendarForNewEvents else { throw FileKind.Bad("Kein Kalender da") }
        let x = EKEvent(eventStore: db); x.calendar = k; x.title = n; x.startDate = s; x.isAllDay = d.whole; x.endDate = d.whole ? max(s, (d.end ?? s).addingTimeInterval(-3600)) : max(s, d.end ?? s.addingTimeInterval(3600)); x.location = d.place; x.notes = [d.text, d.often ? "Die Wiederholung ist nicht übernommen." : "", EventPlanner.sign].filter { !$0.isEmpty }.joined(separator: "\n"); try db.save(x, span: .thisEvent, commit: true); return true }
}

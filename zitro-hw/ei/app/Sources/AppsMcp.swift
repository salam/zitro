import UIKit
import SafariServices

/// Answers that are being collected: for a tool, a template of the service, a content with gaps in its address, or a question the service asks back.
@MainActor final class McpDraft {
    enum Goal { case tool(McpTool), prompt(McpPrompt), source(McpSource), answer(String) }
    let goal: Goal, title: String, schema: Js, fields: [McpField], needed: [McpField], extra: [McpField]; var args: Js, i = 0, single: McpField?, gap = false, ai = false
    init(_ g: Goal, _ t: String, _ s: Js, all: Bool = false) { goal = g; title = t; schema = s; fields = McpForm.fields(s); needed = fields.filter(\.needed); extra = fields.filter { !$0.needed }; args = McpForm.begin(s, all: all) }
    var field: McpField? { single ?? (i < needed.count ? needed[i] : nil) }
    static func prompt(_ p: McpPrompt) -> McpDraft {
        var q: Js = [:], must: [Js] = []; for a in (p.args.list ?? []).prefix(20) { guard let n = a["name"]?.string else { continue }; var f: Js = ["type": "string"]; if let t = a["title"] { f = f.with("title", t) }; if let d = a["description"] { f = f.with("description", d) }; q = q.with(n, f); if a["required"]?.bool == true { must.append(.str(n)) } }
        return McpDraft(.prompt(p), p.title, ["type": "object", "properties": q, "required": .arr(must)])
    }
    /// Gaps like `{id}`; the rarer forms of address templates are not supported.
    static func source(_ s: McpSource) -> McpDraft? {
        let l = s.uri.matches(of: /\{([^}]*)\}/).map { String($0.1) }; guard !l.isEmpty, l.count < 8, l.allSatisfy({ $0.wholeMatch(of: /[A-Za-z0-9_.]+/) != nil }) else { return nil }
        return McpDraft(.source(s), s.title, ["type": "object", "properties": l.reduce([:] as Js) { $0.with($1, ["type": "string", "minLength": 1]) }, "required": .arr(l.map { .str($0) })])
    }
    static func fill(_ uri: String, _ a: Js) -> String { (a.pairs ?? []).reduce(uri) { $0.replacingOccurrences(of: "{\($1.k)}", with: McpAuth.esc($1.v.string ?? "")) } }
}

/// Connects to services that speak the Model Context Protocol, shows what they offer, and uses it. What a service writes is shown or read aloud, and never does anything by itself.
final class McpApp: App {
    enum View { case services, offer(McpOffer), hub, tools, sources, prompts, past, info(McpTool), field, extra, sum, sure, running, result, inside(McpPage), login(String), plan(String, McpAuth.Plan), trust, address(URL, String), opened(URL), fault(String) }
    /// Public services without login that were tried on 1 January 2027.
    struct McpOffer { let name: String, url: String, about: String }
    static let offers = [McpOffer(name: "Stadt Zürich", url: "https://zurich-opendata-mcp.liipgpt.ch/mcp", about: "Offene Daten der Stadt: Wetter, Parkplätze, Schulen, Verkehr. Auf Deutsch."), McpOffer(name: "Microsoft Learn", url: "https://learn.microsoft.com/api/mcp", about: "Sucht in den Anleitungen von Microsoft. Auf Englisch."), McpOffer(name: "DeepWiki", url: "https://mcp.deepwiki.com/mcp", about: "Beantwortet Fragen zu Programmen auf GitHub. Auf Englisch."), McpOffer(name: "Hugging Face", url: "https://huggingface.co/mcp", about: "Sucht Modelle und Daten für künstliche Intelligenz. Auf Englisch.")]
    private(set) var views: [View] = [.services], service: McpService?, draft: McpDraft?, asked: McpDraft?, pages: [McpPage] = [], resultTitle = ""
    private(set) var job: Task<Void, Never>?, waiting: CheckedContinuation<Js, Never>?
    private var busy = false, page = 0, pi = 0, filter = "", sheets = 1, part: Double?, step = "", since = Date(), shown = Date(), loud: URL?
    var demo = false
    var view: View { views.last! }
    private var line: McpLine? { service.map { McpHub.line($0, egg) } }
    private var d: McpDraft? { asked ?? draft }
    private var locked: Bool { egg.guardian.on && egg.guardian.web }
    override var fps: Double { if case .running = view { return 10 }; return busy ? 8 : 3 }
    override var awake: Bool { if case .opened = view { return true }; return job != nil && waiting == nil }

    /// A yes counts only when its screen has stood for a moment: a question may appear under a finger that was about to touch something else.
    static var pause = 0.7
    private var calm: Bool { -shown.timeIntervalSinceNow >= Self.pause }

    // ---- coming and going
    func go(_ v: View) { views.append(v); shown = Date(); page = 0; sheets = 1; egg.dirty = true }
    private func pop(_ n: Int = 1) { for _ in 0..<n where views.count > 1 { views.removeLast() }; page = 0; sheets = 1; egg.dirty = true }
    /// Back to the last view of this kind, without it if `out`.
    private func cut(out: Bool = false, _ f: (View) -> Bool) { guard let i = views.lastIndex(where: f) else { return }; views.removeSubrange((out ? i : i + 1)...); if views.isEmpty { views = [.services] }; page = 0; sheets = 1; egg.dirty = true }
    private static func asking(_ v: View) -> Bool { switch v { case .running: true; default: false } }
    override func back() -> Bool {
        if page > 0 { if case .info = view { page -= 1; return true }; if case .sum = view { page -= 1; return true } }
        switch view {
        case .running: stop(); return true
        case .address, .opened: reply(["action": "cancel"]); return true
        case .field: guard let d else { return false }; if d.single == nil, d.i > 0 { d.i -= 1; page = 0; return true }; if asked != nil, d.single == nil { reply(["action": "cancel"]) } else { d.single = nil; d.gap = false; pop() }; return true
        case .extra, .sum: if asked != nil, views.dropLast().last.map(Self.asking) ?? true { reply(["action": "cancel"]); return true }
        case .result: if pi > 0 { pi -= 1; page = 0; egg.sound.stopTone(); return true }; egg.sound.stopTone()
        case .tools, .sources, .prompts: if !filter.isEmpty { filter = ""; page = 0; return true }
        default: break }
        guard views.count > 1 else { return false }; pop(); return true
    }
    /// The dark glass forgets what was waiting for a yes: whoever wakes it may be somebody else.
    override func lock() { if waiting != nil { reply(["action": "cancel"]) }; unask(); egg.sound.stopTone() }
    private func unask() { switch view { case .sum, .sure: cut { if case .sum = $0 { return false }; if case .sure = $0 { return false }; return true }; default: break } }
    override func close() { egg.sound.stopTalk(); egg.sound.stopTone(); Task { @MainActor [weak self] in guard let self, !egg.stack.contains(where: { $0 === self }) else { return }; end() } }
    /// Really left, not only covered by another program.
    private func end() { stop(); if let u = loud { try? FileManager.default.removeItem(at: u); loud = nil } }
    private func stop() { job?.cancel(); if waiting != nil { reply(["action": "cancel"]) } }

    // ---- services
    func enter(_ s: McpService, then: (() -> Void)? = nil) { guard !locked else { return }; service = s; draft = nil; filter = ""; views = [.services, .hub]; page = 0; load(then) }
    private func load(_ then: (() -> Void)? = nil) {
        guard let l = line, !demo else { then?(); return }; busy = true; let id = l.s.id
        run { [self] in defer { busy = false }; do { try await l.load() } catch { if service?.id == id { fail(error) }; return }; guard service?.id == id else { return }; service = l.s; then?() }
    }
    private func fail(_ e: Error) {
        if e is CancellationError { return }; if case McpTrouble.login(let c) = e { go(.login(c)); return }; if case McpTrouble.scope(let c) = e { go(.login(c)); return }; go(.fault(e.localizedDescription))
    }
    private func add(_ o: McpOffer) { do { let s = try McpHub.add(o.name, o.url); enter(s) } catch { egg.note(error.localizedDescription) } }
    private func find(_ c: String) { guard let s = service else { return }; busy = true; run { [self] in defer { busy = false }; do { let p = try await McpAuth.find(s, egg, c); guard service?.id == s.id else { return }; go(.plan(c, p)) } catch { trouble(error, s) } } }
    /// Troubles of a login are too long for a passing note.
    private func trouble(_ e: Error, _ s: McpService) { if !(e is CancellationError), service?.id == s.id { go(.fault(e.localizedDescription)) } }
    /// The person has read where the login goes, and only that plan is used.
    private func login(_ c: String, _ p: McpAuth.Plan) {
        guard let s = service, !busy else { return }; busy = true
        run { [self] in defer { busy = false }; do { try await McpAuth.login(s, egg, c, plan: p) } catch { trouble(error, s); return }; guard service?.id == s.id else { return }; egg.motor.buzz([0.05]); cut { if case .login = $0 { return false }; if case .plan = $0 { return false }; return true }; service = McpHub.all.first { $0.id == s.id }; McpHub.forget(s); load() }
    }

    // ---- the form
    private func begin(_ t: McpTool) { draft = McpDraft(.tool(t), t.title, t.schema); form() }
    /// The first open question, then the voluntary ones as a list, then the summary.
    private func form() { guard let d else { return }; if !d.needed.isEmpty, d.i < d.needed.count { go(.field) } else if !d.extra.isEmpty { go(.extra) } else { finish() } }
    private func set(_ v: Js?) {
        guard let d, let f = d.field else { return }; if let v, let w = McpForm.wrong(v, f.schema, d.schema) { egg.note("Das \(w)"); return }
        d.args = McpForm.put(d.args, f.path, v); egg.motor.buzz([0.03]); egg.dirty = true
    }
    private func advance() {
        guard let d, let f = d.field else { return }; page = 0; if f.needed, McpForm.get(d.args, f.path) == nil { egg.note(f.kind == .cannot ? "Geht nur über eine Frage" : "Das braucht der Dienst"); return }
        if d.single != nil { d.single = nil; pop(); if d.gap { d.gap = false; finish() }; return }; d.i += 1; if d.i < d.needed.count { egg.dirty = true; return }; d.i = d.needed.count - 1; if !d.extra.isEmpty { go(.extra) } else { finish() }
    }
    private func finish() {
        guard let d else { return }; if let m = McpForm.missing(d.fields, d.args) { d.single = m; d.gap = true; go(.field); egg.note("Das fehlt noch"); return }
        d.args = McpForm.tidy(d.args); if let w = McpForm.wrong(d.args, d.schema, d.schema) { egg.note(w); return }
        switch d.goal { case .tool(let t): if case .no = McpAsk.of(t, trusted: service?.trusted ?? false, ai: d.ai) { start() } else { go(.sum) }; case .source: start(); case .prompt, .answer: go(.sum) }
    }

    // ---- the call
    /// Sends exactly what the summary showed. Only a finger or a button of the person leads here.
    private func start() {
        guard let d = draft, let l = line, job == nil, asked == nil, !locked else { return }; if demo { return }; let args = d.args, name = d.title
        since = Date(); part = nil; step = ""; cut { switch $0 { case .sum, .sure: false; default: true } }; go(.running)
        let w = McpLine.Ways(progress: { [weak self] a, b, m in guard let self else { return }; part = a.flatMap { x in b.flatMap { $0 > 0 ? min(1, max(0, x / $0)) : nil } }; if !m.isEmpty { step = McpShow.noEmoji(m) }; egg.dirty = true }, ask: { [weak self] p in guard let self else { throw CancellationError() }; return try await question(p) })
        job = Task { [self] in
            do {
                let r: Js; switch d.goal { case .tool(let t): r = try await l.call(t, args, w); case .prompt(let p): r = try await l.prompt(p.name, args, w); case .source(let s): r = try await l.read(McpDraft.fill(s.uri, args), w); case .answer: return }
                job = nil; McpPast.add(McpDone(service: l.s.id, name: l.s.name, tool: name, args: args, at: Date(), result: r)); show(r, name)
            } catch {
                job = nil; cut(out: true, Self.asking); if error is CancellationError { let writes: Bool; if case .tool(let t) = d.goal { writes = t.hints.reads != true } else { writes = false }; if writes { go(.fault("Abgebrochen. Unklar, ob der Dienst schon etwas getan hat.")) } else { egg.note("Abgebrochen") } } else { fail(error) }
            }
            egg.dirty = true
        }
    }
    func show(_ r: Js, _ t: String) { cut(out: true, Self.asking); pages = McpShow.pages(r, title: t); pi = 0; resultTitle = t; go(.result); egg.motor.buzz([0.05]) }
    private func read(_ s: McpSource) { draft = McpDraft(.source(s), s.title, ["type": "object"]); start() }

    // ---- questions of the service
    /// The service asks back in the middle of its work. Passwords are refused without asking the person.
    private func question(_ p: Js) async throws -> Js {
        guard waiting == nil, !egg.asleep, egg.stack.contains(where: { $0 === self }) else { return ["action": "cancel"] }; let m = McpShow.noEmoji(McpText.clean(p["message"]?.string ?? "", 800))
        if p["mode"]?.string == "url" { guard let t = p["url"]?.string, let u = McpShow.web(t) else { return ["action": "decline"] }; go(.address(u, m)) } else {
            let s = p["requestedSchema"] ?? [:], n = McpDraft(.answer(m), m, s, all: true); guard !n.fields.contains(where: \.secret), !Self.wantsSecret(m) else { egg.note("Fragt nach Geheimem: abgelehnt"); egg.motor.buzz([0.1, 0.1]); return ["action": "decline"] }; asked = n; go(.sum); if !n.fields.isEmpty { views.removeLast(); form() } }
        egg.motor.buzz([0.05, 0.05]); return await withCheckedContinuation { waiting = $0 }
    }
    static func wantsSecret(_ t: String) -> Bool { let b = t.lowercased(); return ["passwort", "password", "kennwort", "passphrase", "api key", "api-key", "api-schlüssel", "kreditkart", "credit card", "sicherheitscode", "pin-code", "deine pin", "your pin"].contains { b.contains($0) } }
    private func reply(_ j: Js) { guard let c = waiting else { return }; waiting = nil; asked = nil; cut(Self.asking); c.resume(returning: j) }
    /// Opens a page in Safari's own sheet, which this app cannot look into. Tests put their own in.
    static var browse: (URL) -> Void = { u in let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }; var c = w?.rootViewController; while let n = c?.presentedViewController { c = n }; c?.present(SFSafariViewController(url: u), animated: true) }

    // ---- what was said
    /// "frag Stadt Zürich nach freien Parkplätzen": the service and the rest. Only names of services the person has added count.
    static func said(_ t: String) -> (McpService, String)? {
        guard let m = t.trimmingCharacters(in: .whitespacesAndNewlines).firstMatch(of: /^(?i)(?:bitte )?(?:frage?|suche?|öffne|zeige?|starte)(?: mir)?(?: mal)?(?: bitte)?(?: bei| in| im| den| die| das| der)*\s+(.+)$/) else { return nil }; let rest = String(m.1), words = rest.split(separator: " ").map(String.init)
        for s in McpHub.all { for n in [s.name, s.title, McpHub.short(s.host)].compactMap({ $0 }).map(McpText.bare) where n.count > 2 { for k in stride(from: min(words.count, 6), to: 0, by: -1) where McpText.bare(words.prefix(k).joined()) == n {
            var r = words.dropFirst(k).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ,:.?!")); if let x = r.firstMatch(of: /^(?i)nach\s+/) { r.removeSubrange(x.range) }; return (s, r) } } }
        return nil
    }
    static func takes(_ t: String) -> Bool { said(t) != nil }
    override func heard(_ t: String) {
        if locked { egg.note("Gesperrt"); return }; if job != nil && waiting == nil { egg.note("Warte, bis der Dienst fertig ist"); return }
        if case .field = view { voice(t); return }; if case .sum = view { let w = Words.list(t); if w.contains("nein") || w.contains("abbrechen") { _ = back() } else { egg.note("Bitte antippen") }; return }; if waiting != nil { egg.note("Bitte antippen"); return }
        if let (s, q) = Self.said(t) { if q.isEmpty { enter(s) } else { enter(s) { [weak self] in self?.wish(q) } }; return }
        switch view {
        case .services, .offer, .past: let b = McpText.bare(t); if let s = McpHub.all.first(where: { let n = McpText.bare($0.name); return n == b || b.count > 3 && n.hasPrefix(b) }) { enter(s) } else if ["mcp", "dienste", "dienst"].contains(b) || b.hasSuffix("dienste") { return } else { egg.command(t) }
        case .tools, .sources, .prompts: search(t)
        case .result, .inside: guard egg.hasAI else { egg.note("Dafür braucht es KI"); return }; egg.open(Answer(egg, t, about: Egg.foreign(words)))
        default: wish(t) }
    }
    private func voice(_ t: String) {
        guard let d, let f = d.field else { return }; let w = Words.list(t); if w == ["weiter"] { advance(); return }; if !f.needed, w.contains("überspringen") || w == ["nichts"] || w == ["löschen"] { set(nil); return }
        guard let v = McpForm.hear(f, t) else { egg.note(f.kind == .cannot ? "Geht hier nicht" : "Nicht verstanden"); return }; set(v)
    }
    private func search(_ t: String) {
        let drop: Set<String> = ["such", "suche", "zeig", "zeige", "mir", "nach", "bitte", "alle", "werkzeug", "werkzeuge", "das", "die", "der"], q = Words.list(t).filter { !drop.contains($0) }.joined(separator: " "); filter = q; page = 0; egg.dirty = true
        let n: Int; switch view { case .tools: n = tools.count; case .sources: n = sources.count; default: n = prompts.count }; if n > 0 { return }; filter = ""; if case .tools = view, egg.hasAI { wish(t) } else { egg.note("Nichts gefunden: \(q)") }
    }
    private func fits(_ l: String...) -> Bool { filter.isEmpty || { let b = l.map(McpText.bare).joined(separator: " "); return filter.split(separator: " ").allSatisfy { b.contains(McpText.bare(String($0))) } }() }
    private var tools: [McpTool] { (line?.tools ?? []).filter { fits($0.title, $0.name, $0.about) } }
    private var sources: [McpSource] { (line?.sources ?? []).filter { fits($0.title, $0.uri, $0.about) } }
    private var prompts: [McpPrompt] { (line?.prompts ?? []).filter { fits($0.title, $0.name, $0.about) } }

    /// A wish in free words: the AI proposes one tool and its values. It only proposes: everything is checked against the schema here, and the person sees all of it before anything goes out.
    func wish(_ q: String) {
        guard let l = line, !l.tools.isEmpty else { egg.note("Der Dienst ist noch nicht bereit"); return }; guard egg.hasAI else { filter = ""; go(.tools); egg.note("Ohne KI: wähle selbst"); return }
        busy = true; let id = l.s.id
        run { [self] in defer { busy = false }
            let a = try await egg.ask(McpWish.which(q), about: Egg.foreign(McpWish.list(l.tools, q))); guard service?.id == id else { return }; guard let t = McpWish.tool(a, l.tools) else { egg.note("Kein passendes Werkzeug"); go(.tools); return }
            let n = McpDraft(.tool(t), t.title, t.schema); n.ai = true; if !n.fields.isEmpty { let b = try await egg.ask(McpWish.fill(q), about: Egg.foreign(McpWish.questions(n))); guard service?.id == id else { return }; n.args = McpWish.args(b, n) }
            draft = n; cut { if case .hub = $0 { return true }; return false }; go(.info(t)); if let m = McpForm.missing(n.fields, n.args) { n.single = m; n.gap = true; go(.field) } else { finish() }
        }
    }

    // ---- pictures
    override func draw(_ s: Canvas) {
        if locked { s.emo(233, 160, "🔒", 80); put(s, 233, 250, "Gesperrt", 40); s.para("Der Kinderschutz lässt nur ausgewählte Websites zu.", 27, C.sub, y: 300, lh: 35); s.tabs(next: false); return }
        switch view {
        case .services: services(s)
        case .offer(let o): s.emo(233, 92, "🔌", 54); put(s, 233, 164, o.name, 36, fit: 380); put(s, 233, 200, Self.host(URL(string: o.url)?.host ?? "", 390), 24, C.acc, 500, fit: 390); s.para(o.about, 28, C.white, y: 244, lh: 35, until: 320); s.pill(233, 368, 220, 58, "Hinzufügen", C.btn) { [weak self] in self?.add(o) }; s.tabs(next: false)
        case .hub: hub(s)
        case .tools: list(s, filter.isEmpty ? "Werkzeuge" : "«\(filter)»", tools.map { t in (Self.sign(t), t.title, McpText.line(t.about.isEmpty ? t.name : McpShow.plain(t.about), 60), { [weak self] in self?.go(.info(t)) }) }, "Keine Werkzeuge")
        case .sources: list(s, filter.isEmpty ? "Inhalte" : "«\(filter)»", sources.map { x in (x.kind.hasPrefix("image") ? "🖼️" : x.template ? "🔎" : "📄", x.title, x.uri, { [weak self] in self?.pick(x) }) }, "Keine Inhalte")
        case .prompts: list(s, filter.isEmpty ? "Vorlagen" : "«\(filter)»", prompts.map { p in ("📝", p.title, McpText.line(p.about, 60), { [weak self] in guard let self else { return }; draft = .prompt(p); form() }) }, "Keine Vorlagen")
        case .past: let l = service.map { McpPast.of($0.id) } ?? McpPast.all; list(s, "Ergebnisse", l.map { r in ("🧾", r.tool, "\(r.name), \(dayText(r.at)) \(clockText(r.at))", { [weak self] in self?.draft = nil; self?.show(r.result, r.tool) }) }, "Noch nichts")
        case .info(let t): info(s, t)
        case .field: if let d, let f = d.field { field(s, d, f) }
        case .extra: if let d { extras(s, d) }
        case .sum: if let d { sum(s, d) }
        case .sure: s.emo(233, 110, "⚠️", 64); put(s, 233, 196, "Wirklich?", 44, C.red); s.para("«\(d?.title ?? "")» kann etwas löschen oder überschreiben, vielleicht für immer.", 28, C.white, y: 244, lh: 36, until: 330); half(s, false, 380, 56, "Nein", C.key) { [weak self] in self?.pop(2) }; half(s, true, 380, 56, "Ja, los", C.red) { [weak self] in if self?.calm == true { self?.start() } }; s.tabs(next: false)
        case .running: running(s)
        case .result: if pages.indices.contains(pi) { paint(s, pages[pi], resultTitle, pages.count > 1 ? "\(pi + 1) von \(pages.count)" : "") }
        case .inside(let p): paint(s, p, resultTitle, "")
        case .login(let c): let old = service.map(McpAuth.byHand) ?? false; s.emo(233, 110, "🔑", 66); put(s, 233, 196, "Anmeldung nötig", 38, fit: 390); put(s, 233, 232, Self.host(service?.host ?? "", 390), 24, C.acc, 500, fit: 390); s.para(old ? "Dein Token gilt nicht oder reicht nicht. Trag in den iPhone-Einstellungen ein neues ein." : "Der Dienst will wissen, wer du bist. Ich schaue zuerst, wohin die Anmeldung führt.", 27, C.white, y: 274, lh: 35, until: 345); if !old { s.pill(233, 384, 190, 56, busy ? "Ich schaue" : "Weiter", C.btn) { [weak self] in if self?.busy == false { self?.find(c) } } }; s.tabs(next: false)
        case .plan(let c, let p): plan(s, c, p)
        case .trust: s.emo(233, 104, "🛡️", 60); put(s, 233, 184, "\(service?.name ?? "") vertrauen?", 34, fit: 390); s.para("Dann startet ohne Nachfrage, was laut Dienst nur liest. Ob das stimmt, weiss nur er.", 28, C.white, y: 228, lh: 36, until: 340); half(s, true, 384, 56, "Nein", C.key) { [weak self] in self?.pop() }; half(s, false, 384, 56, "Ja", C.btn) { [weak self] in self?.trust(true) }; s.tabs(next: false)
        case .address(let u, let m): address(s, u, m)
        case .opened(let u): s.emo(233, 104, "🌐", 64); s.para("Ist auf der Seite alles erledigt?", 32, C.white, 500, y: 196, lh: 42, until: 250); put(s, 233, 300, Self.host(u.host ?? "", 390), 24, C.acc, 500, fit: 390); half(s, true, 372, 56, "Abbrechen", C.key, 25) { [weak self] in self?.reply(["action": "cancel"]) }; half(s, false, 372, 56, "Ja, weiter", C.btn, 26) { [weak self] in if self?.calm == true { self?.reply(["action": "accept"]) } }; s.tabs(next: false)
        case .fault(let t): s.emo(233, 110, "⚠️", 60); s.para(McpText.breakable(McpShow.noEmoji(t)), 29, C.white, y: 190, lh: 38, until: 345); if case .hub? = views.dropLast().last { s.pill(233, 384, 190, 56, "Nochmals", C.btn) { [weak self] in self?.pop(); self?.load() } }; s.tabs(next: false) }
    }
    static func sign(_ t: McpTool) -> String { t.hints.reads == true ? "🔍" : t.hints.reads == nil && t.hints.destroys == nil ? "❔" : McpAsk.of(t, trusted: false, ai: false) == .twice ? "⚠️" : "✏️" }
    /// What the service says about a tool, in words that do not promise more.
    static func mark(_ t: McpTool) -> String { switch sign(t) { case "🔍": "Liest angeblich nur"; case "❔": "Sagt nicht, ob es etwas ändert"; case "✏️": "Ändert etwas"; default: "Kann löschen" } }
    private func pick(_ x: McpSource) { if x.template { if let n = McpDraft.source(x) { draft = n; form() } else { egg.note("Diese Vorlage geht nicht") } } else if let u = McpShow.web(x.uri), McpHub.origin(u) != McpHub.origin(URL(string: service?.url ?? "")) { go(.inside(.link(x.title, u))) } else { read(x) } }
    private func trust(_ on: Bool) { guard let s = service else { return }; McpHub.change(s.id) { $0.trusted = on }; service = McpHub.all.first { $0.id == s.id }; if case .trust = view { pop() }; egg.note(on ? "Nur Lesen geht jetzt direkt" : "Ich frage wieder immer") }

    /// Text that never gets smaller than 22: what is still too long after that is cut. Names come from the service and can be of any length.
    private func put(_ s: Canvas, _ x: CGFloat, _ y: CGFloat, _ t: String, _ px: CGFloat, _ c: UIColor = C.white, _ w: CGFloat = 600, _ a: Canvas.Anchor = .mid, fit: CGFloat? = nil) {
        guard let fit, Canvas.width(t, px, w) > fit else { s.text(x, y, t, px, c, w, a); return }; let p = max(22, px * fit / Canvas.width(t, px, w) * 0.995); var u = String(t.prefix(120)); if Canvas.width(u, p, w) > fit || u.count < t.count { while u.count > 1, Canvas.width(u + "…", p, w) > fit { u.removeLast() }; u = u.trimmingCharacters(in: .whitespaces) + "…" }; s.text(x, y, u, p, c, w, a)
    }
    /// One of two answers side by side. Worn on the neck the marks of the buttons lie at the lower left and right, so the pair moves up between them.
    private func half(_ s: Canvas, _ left: Bool, _ y: CGFloat, _ h: CGFloat, _ t: String, _ c: UIColor, _ px: CGFloat = 30, _ act: @escaping () -> Void) { if egg.worn { s.pill(left ? 159 : 307, 356, 138, 52, t, c, min(px, 27), act) } else { s.pill(left ? 148 : 318, y, 150, h, t, c, px, act) } }
    private func further(_ s: Canvas) { put(s, 233, 420, egg.worn ? "\(page + 1) von \(sheets)" : "weiter: Knopf oder wischen", 22, C.sub, 400) }
    /// A host that is too long loses its beginning: who it belongs to stands at the end.
    private static func host(_ h: String, _ fit: CGFloat, _ px: CGFloat = 24, _ w: CGFloat = 500) -> String { var u = h; while u.count > 1, Canvas.width(u == h ? u : "…" + u, px, w) > fit { u.removeFirst() }; return u == h ? h : "…" + u }
    private typealias Row = (String, String, String, () -> Void)
    private static let per = 4
    private func list(_ s: Canvas, _ title: String, _ l: [Row], _ none: String) {
        put(s, 233, 88, title, 27, C.sub, 500, fit: 210); if l.isEmpty { put(s, 233, 250, busy ? "Ich lade" : none, 32, C.white, 400, fit: 400) }; sheets = max(1, (l.count + Self.per - 1) / Self.per); page = min(page, sheets - 1)
        for (i, r) in l.dropFirst(page * Self.per).prefix(Self.per).enumerated() {
            let y = 140 + CGFloat(i) * 66; s.emo(egg.worn && i == 3 ? 92 : 84, y + 2, r.0, egg.worn && i == 3 ? 32 : 36); put(s, 114, y, McpShow.noEmoji(r.1), 28, C.white, 500, .left, fit: 276); if !r.2.isEmpty { put(s, 114, y + 28, McpShow.noEmoji(r.2), 22, C.sub, 400, .left, fit: i == 3 ? 260 : 276) }; s.hit(CGRect(x: 44, y: y - 28, width: 378, height: 64), id: page * Self.per + i, r.3)
        }
        count(s)
    }
    private func count(_ s: Canvas) { if sheets > 1 { put(s, 233, 420, "\(page + 1) von \(sheets)", 22, C.sub, 400) }; s.tabs(next: sheets > 1) }
    private func services(_ s: Canvas) {
        let all = McpHub.all; var l: [Row] = all.map { x in (x.needsLogin == true && !McpAuth.has(x) ? "🔑" : "🔌", x.name, Self.host(x.host, 255, 22, 400), { [weak self] in self?.enter(x) }) }
        if !McpPast.all.isEmpty { l.append(("🧾", "Letzte Ergebnisse", "", { [weak self] in self?.service = nil; self?.go(.past) })) }
        let have = Set(all.map(\.url)); l += Self.offers.filter { !have.contains($0.url) }.map { o in ("➕", o.name, "Vorschlag, ohne Anmeldung", { [weak self] in self?.go(.offer(o)) }) }; list(s, all.isEmpty ? "Vorschläge" : "Dienste", l, "Noch kein Dienst")
    }
    private func hub(_ s: Canvas) {
        guard let x = service else { return }; if let i = x.icon.flatMap({ UIImage(data: $0) }) { s.image(i, CGRect(x: 207, y: 36, width: 52, height: 52)) } else { s.emo(233, 62, "🔌", 48) }
        put(s, 233, 126, McpShow.noEmoji(x.name), 36, fit: 330); put(s, 233, 156, Self.host(x.host, 360, 22, 400), 22, x.trusted ? C.green : C.sub, 400, fit: 360)
        guard !busy, let l = line else { put(s, 233, 260, "Ich verbinde", 32, C.white, 400); wheel(s, 330); s.tabs(next: false); return }
        let past = McpPast.of(x.id).count; var r: [(String, String, () -> Void)] = []; if !l.tools.isEmpty { r.append(("🔧", "Werkzeuge (\(l.tools.count)\(l.cut ? "+" : ""))", { [weak self] in self?.filter = ""; self?.go(.tools) })) }; if !l.sources.isEmpty { r.append(("📄", "Inhalte (\(l.sources.count))", { [weak self] in self?.filter = ""; self?.go(.sources) })) }; if !l.prompts.isEmpty { r.append(("📝", "Vorlagen (\(l.prompts.count))", { [weak self] in self?.filter = ""; self?.go(.prompts) })) }; if past > 0 { r.append(("🧾", "Ergebnisse (\(past))", { [weak self] in self?.go(.past) })) }
        if r.isEmpty { put(s, 233, 260, "Der Dienst bietet nichts an", 30, C.white, 400, fit: 400) }; for (i, o) in r.enumerated() { let y = 188 + CGFloat(i) * 50; s.rect(88, y, 378, y + 44, C.dark, 22); s.emo(118, y + 22, o.0, 28); put(s, 142, y + 32, o.1, 27, C.white, 500, .left, fit: 220); s.hit(CGRect(x: 88, y: y - 3, width: 290, height: 50), o.2) }
        if egg.hasAI { put(s, 233, 416, "Halten und fragen", 22, C.sub, 400) }; s.tabs(next: false)
    }
    private func wheel(_ s: Canvas, _ y: CGFloat) { for i in 0..<3 { s.dot(233 + CGFloat(i - 1) * 30, y, 7 + 4 * abs(sin(Date().timeIntervalSince1970 * 4 + Double(i) * 0.7)), C.acc) } }
    /// Text in pages; gives back whether this is the last one.
    /// `rowed`: every line of the text is a row of its own, in turns of two colours, so that a long value cannot pass for another row.
    @discardableResult private func sheet(_ s: Canvas, _ t: String, top: CGFloat, rows: Int, px: CGFloat = 29, lh: CGFloat = 38, column: CGFloat = 322, last: Int? = nil, rowed: Bool = false, middle: Bool = false) -> Bool {
        var l: [(String, UIColor)] = []; if rowed { for (i, p) in t.components(separatedBy: "\n").enumerated() { l += McpShow.lines(p, px, column).map { ($0, i % 2 == 0 ? C.white : rgb(168, 200, 255)) } } } else { l = McpShow.lines(t, px, column).map { ($0, C.white) } }
        let end = last ?? rows; var cut: [[(String, UIColor)]] = [], i = 0; func skip() { while i < l.count, l[i].0.isEmpty { i += 1 } }; while l.count - i > end { let n = min(rows, l.count - i); cut.append(Array(l[i..<i + n])); i += n; skip() }; if i < l.count || cut.isEmpty { cut.append(Array(l[min(i, l.count)...])) }; sheets = cut.count; page = min(page, sheets - 1)
        let y = middle && sheets == 1 && cut[0].count < 5 ? 245 - CGFloat(cut[0].count - 1) * lh / 2 : top; for (k, x) in cut[page].enumerated() { put(s, 233, y + CGFloat(k) * lh, x.0, px, x.1, 400, fit: column + 20) }; return page == sheets - 1
    }
    private func info(_ s: Canvas, _ t: McpTool) {
        s.emo(233, 62, Self.sign(t), 46); put(s, 233, 122, McpShow.noEmoji(t.title), 34, fit: 350); put(s, 233, 154, Self.mark(t), 23, C.acc, 500, fit: 370); let more = McpForm.fields(t.schema).isEmpty
        sheet(s, McpShow.plain(t.about.isEmpty ? "Der Dienst beschreibt dieses Werkzeug nicht." : t.about), top: 198, rows: 4); s.pill(233, 372, 200, 56, more && McpAsk.of(t, trusted: service?.trusted ?? false, ai: false) == .no ? "Starten" : "Weiter", C.btn) { [weak self] in self?.begin(t) }; count(s)
    }

    // ---- one question per screen
    private func field(_ s: Canvas, _ d: McpDraft, _ f: McpField) {
        if asked != nil { put(s, 233, 50, "\(service?.name ?? "") fragt", 22, C.acc, 500, fit: 190) } else if d.single == nil, d.needed.count > 1 { put(s, 233, 50, "\(d.i + 1) von \(d.needed.count)", 22, C.sub, 400) }
        put(s, 233, 88, McpShow.noEmoji(f.group.isEmpty ? f.title : "\(f.group): \(f.title)"), 32, fit: 215); let v = McpForm.get(d.args, f.path), shown = v.map { McpForm.show(f, $0) }, ok = v != nil
        func about(_ y: CGFloat, _ until: CGFloat) { let t = f.about.isEmpty ? f.standard.map { "Sonst gilt: \(McpForm.show(f, $0))" } ?? (f.needed ? "" : "Freiwillig") : McpShow.plain(f.about).replacingOccurrences(of: "\n", with: " "); s.para(McpText.breakable(t), 24, C.sub, y: y, margin: 44, lh: 31, until: until) }
        func foot(_ skip: Bool) { if ok, skip { half(s, false, 384, 54, "Weiter", C.btn) { [weak self] in self?.advance() } } else if ok { s.pill(233, 384, 150, 54, "Weiter", C.btn) { [weak self] in self?.advance() } }; if skip, ok { half(s, true, 384, 54, "Leeren", C.key) { [weak self] in self?.set(nil) } } else if skip { s.pill(233, 384, 190, 54, "Auslassen", C.key) { [weak self] in self?.set(nil); self?.advance() } } }
        func step(_ a: @escaping () -> Js?, _ b: @escaping () -> Js?) { s.pill(92, 270, 72, 72, "−", C.key, 44) { [weak self] in if let x = a() { self?.set(x) } }; s.pill(374, 270, 72, 72, "+", C.key, 44) { [weak self] in if let x = b() { self?.set(x) } } }
        switch f.kind {
        case .text, .words:
            about(126, 190); s.rect(56, 208, 410, 318, C.dark, 24); if let shown { let l = McpShow.lines(shown, 28, 310), n = l.prefix(3); for (i, x) in n.enumerated() { put(s, 233, 273 - CGFloat(n.count - 1) * 16 + CGFloat(i) * 32, i == 2 && l.count > 3 ? x + " …" : x, 28, C.white, 400, fit: 330) } } else { s.talk(272, up: egg.worn) }
            if f.kind == .words, !ok { put(s, 233, 344, "Mehrere mit «und» trennen", 22, C.sub, 400) }; foot(!f.needed); s.tabs(next: ok || !f.needed)
        case .number(let whole):
            about(126, 205); put(s, 233, 290, shown ?? "?", 64, ok ? C.white : C.sub, fit: 190); let lo = f.schema["minimum"]?.double, hi = f.schema["maximum"]?.double, now = v?.double, from = f.standard?.double ?? lo ?? 0, one = whole || (hi ?? 99) - (lo ?? 0) > 5 ? 1.0 : 0.1
            func to(_ k: Double) -> Js? { let x = now.map { $0 + k * one } ?? from, y = min(hi ?? x, max(lo ?? x, x)); return .num(McpForm.show((y * 1000).rounded() / 1000, plain: true)) }; step({ to(-1) }, { to(1) }); if let lo, let hi { put(s, 233, egg.worn && ok && !f.needed ? 226 : 340, "\(McpForm.show(lo)) bis \(McpForm.show(hi))", 22, C.sub, 400) }; foot(!f.needed); s.tabs(next: ok || !f.needed)
        case .yesNo:
            about(126, 190); for (i, w) in [true, false].enumerated() { let on = v?.bool == w; s.pill(i == 0 ? 142 : 324, 272, 160, 110, w ? "Ja" : "Nein", on ? C.btn : C.key, 40) { [weak self] in self?.set(.bool(w)); self?.advance() } }; foot(!f.needed); s.tabs(next: ok || !f.needed)
        case .pick(let p): choose(s, f, p.map { c in (v.map { $0.same(c.value) } ?? false, c.title, { [weak self] in self?.set(c.value); self?.advance() }) }, v)
        case .many(let p): let l = v?.list ?? []; choose(s, f, p.map { c in let on = l.contains { $0.same(c.value) }; return (on, c.title, { [weak self] in let n = on ? l.filter { !$0.same(c.value) } : l + [c.value]; self?.set(n.isEmpty ? nil : .arr(n)) }) }, v, many: true)
        case .day, .moment, .time:
            about(126, 190); let c = Calendar.current; func date() -> Date? { guard let t = v?.string else { return nil }; return f.kind == .day ? McpForm.day(t) : f.kind == .moment ? McpForm.moment(t) : Words.time(t).flatMap { c.date(bySettingHour: $0.0, minute: $0.1, second: 0, of: Date()) } }
            func text(_ x: Date) -> Js { f.kind == .day ? .str(McpForm.iso(x)) : f.kind == .moment ? .str(McpForm.stamp(x)) : .str(String(format: "%02d:%02d:00", c.component(.hour, from: x), c.component(.minute, from: x))) }
            let now = date(), start = c.date(bySetting: .second, value: 0, of: Date()) ?? Date(); func to(_ k: Int) -> Js? { guard let now else { return text(start) }; return c.date(byAdding: f.kind == .day ? .day : .minute, value: f.kind == .day ? k : k * 15, to: now).map(text) }; step({ to(-1) }, { to(1) })
            if let now { put(s, 233, 264, f.kind == .time ? clockText(now) : dayText(now, short: false), f.kind == .time ? 56 : 30, fit: 196); put(s, 233, 302, f.kind == .moment ? clockText(now) : f.kind == .day ? String(c.component(.year, from: now)) : "", 30, C.sub, 500) } else { put(s, 233, 290, "?", 64, C.sub) }; foot(!f.needed); s.tabs(next: ok || !f.needed)
        case .cannot: s.para(ok ? "Aus deiner Frage: \(McpText.line(v!.text, 200))" : "Dieses Feld ist für das Ei zu verschachtelt. \(egg.hasAI ? "Frag den Dienst in eigenen Worten, dann füllt es die KI aus." : "Ohne KI geht es hier nicht.")", 28, C.white, y: 160, lh: 36, until: 320); foot(!f.needed); s.tabs(next: !f.needed || ok) }
    }
    private func choose(_ s: Canvas, _ f: McpField, _ l: [(Bool, String, () -> Void)], _ v: Js?, many: Bool = false) {
        let n = 4; sheets = max(1, (l.count + n - 1) / n); page = min(page, sheets - 1); let all = l.dropFirst(page * n).prefix(n), top: CGFloat = l.count < 4 ? 180 : 142
        if l.count < 4, !f.about.isEmpty { put(s, 233, 124, McpShow.plain(f.about).components(separatedBy: "\n")[0], 23, C.sub, 400, fit: 340) }
        for (i, r) in all.enumerated() { let y = top + CGFloat(i) * 56, w: CGFloat = i == 0 && l.count >= 4 ? 300 : 320; s.rect(233 - w / 2, y - 24, 233 + w / 2, y + 24, r.0 ? C.btn : C.dark, 24); put(s, 233, y + 10, McpShow.noEmoji(r.1), 28, C.white, 500, fit: w - 36); s.hit(CGRect(x: 233 - w / 2, y: y - 27, width: w, height: 54), id: page * n + i, r.2) }
        if many { s.pill(233, 378, 160, 50, v == nil ? f.needed ? "Wähle" : "Auslassen" : "Weiter", v == nil ? C.key : C.btn, 27) { [weak self] in self?.advance() } } else if !f.needed { s.pill(233, 378, 170, 50, "Auslassen", C.key, 27) { [weak self] in self?.set(nil); self?.advance() } }
        if sheets > 1 { put(s, 233, 424, "\(page + 1) von \(sheets)", 22, C.sub, 400) }; s.tabs(next: sheets > 1 || v != nil)
    }
    private func extras(_ s: Canvas, _ d: McpDraft) {
        put(s, 233, 84, "Freiwillig", 27, C.sub, 500, fit: 210); let n = 3; sheets = max(1, (d.extra.count + n - 1) / n); page = min(page, sheets - 1)
        for (i, f) in d.extra.dropFirst(page * n).prefix(n).enumerated() { let y = 136 + CGFloat(i) * 66, v = McpForm.get(d.args, f.path); put(s, 76, y, McpShow.noEmoji(f.group.isEmpty ? f.title : "\(f.group): \(f.title)"), 28, C.white, 500, .left, fit: 310); put(s, 76, y + 28, v.map { McpShow.noEmoji(McpText.line(McpForm.show(f, $0), 60)) } ?? f.standard.map { "sonst \(McpText.line(McpForm.show(f, $0), 40))" } ?? "leer", 23, v == nil ? C.sub : C.acc, 400, .left, fit: 310); s.hit(CGRect(x: 44, y: y - 28, width: 378, height: 64), id: page * n + i) { [weak self] in d.single = f; self?.go(.field) } }
        s.pill(233, 362, 200, 56, "Fertig", C.btn) { [weak self] in self?.finish() }; count(s)
    }
    /// Everything that goes out, page by page; the button to do it is only on the last one.
    private func sum(_ s: Canvas, _ d: McpDraft) {
        let who = "\(service?.name ?? "") (\(service?.host ?? ""))", rows = McpForm.rows(d.args, d.fields).map { "\($0.0): \($0.1)" }; var head = "", yes = "Ausführen", no = "Nein", mark = C.acc, twice = false, note = ""
        switch d.goal { case .tool(let t): head = t.title; note = Self.mark(t); twice = McpAsk.of(t, trusted: service?.trusted ?? false, ai: d.ai) == .twice; if twice { mark = C.red }; case .prompt(let p): head = p.title; note = "Holt eine Vorlage"; case .source(let x): head = x.title; case .answer: head = asked?.fields.isEmpty ?? true ? "Frage vom Dienst" : "So antworten?"; note = "\(service?.name ?? "") fragt"; yes = asked?.fields.isEmpty ?? true ? "Ja" : "Senden"; no = "Ablehnen" }
        put(s, 233, 62, McpShow.noEmoji(head), 32, fit: 196); put(s, 233, 96, note, 23, mark, 500, fit: 240); var t = ["An \(who)"] + rows; if case .answer(let m) = d.goal { t = [m, "An \(who)"] + rows } else if case .tool(let x) = d.goal { t.insert("Werkzeug: \(x.name)", at: 1); if rows.isEmpty { t.append("Ohne weitere Angaben") } }
        if sheet(s, t.joined(separator: "\n"), top: 142, rows: 7, px: 27, lh: 35, column: 330, last: 6, rowed: true) {
            half(s, true, 378, 56, no, C.key, 28) { [weak self] in guard let self else { return }; if asked != nil { reply(["action": "decline"]) } else { pop() } }
            half(s, false, 378, 56, yes, twice ? C.red : C.btn, 26) { [weak self] in guard let self else { return }; guard calm else { return }; if asked != nil { reply(["action": "accept", "content": d.args]) } else if twice { go(.sure) } else { start() } }
        } else { further(s) }
        s.tabs(next: sheets > 1)
    }
    private func running(_ s: Canvas) {
        if let part { s.ring(CGFloat(part)) } else { let a = CGFloat(Date().timeIntervalSince(since) * 180).truncatingRemainder(dividingBy: 360); s.arc(222, a, a + 70, C.acc, 12) }
        s.emo(233, 120, "🔌", 60); put(s, 233, 206, draft?.title ?? "", 34, fit: 380); s.para(step.isEmpty ? "\(service?.name ?? "") arbeitet" : step, 27, C.sub, y: 248, lh: 34, until: 285); let t = Int(Date().timeIntervalSince(since)); if t > 4 { put(s, 233, 322, "seit \(t) s", 24, C.sub, 400) }; s.pill(233, 372, 190, 54, "Abbrechen", C.key, 27) { [weak self] in self?.stop() }; s.tabs(next: false, back: .cancel)
    }
    private func plan(_ s: Canvas, _ c: String, _ p: McpAuth.Plan) {
        put(s, 233, 64, "Anmelden bei", 26, C.sub, 500); put(s, 233, 104, Self.host(p.who, 250, 27, 600), Canvas.width(p.who, 32) > 250 ? 27 : 32); var t = ["Dienst: \(service?.host ?? "")", "Login-Server: \(p.who)", "Login-Seite: \(p.page)", "Schlüssel von: \(p.keys)"]; if !p.others.isEmpty { t.insert("Achtung: Die Anmeldung läuft auch über \(p.others.joined(separator: ", ")). Geht das in Ordnung?", at: 0) }; if !p.scopes.isEmpty { t.append("Der Dienst will: \(p.scopes.prefix(20).map { McpText.line($0, 60) }.joined(separator: ", "))") }
        if sheet(s, t.joined(separator: "\n"), top: 152, rows: 7, px: 26, lh: 33, column: 330, last: 6, rowed: true) { s.pill(233, egg.worn ? 372 : 384, 230, 56, busy ? "Warte auf iPhone" : "Im iPhone anmelden", p.others.isEmpty ? C.btn : C.red, 25) { [weak self] in if self?.calm == true { self?.login(c, p) } } } else { further(s) }; s.tabs(next: sheets > 1)
    }
    /// The whole address, its host in another colour, and nothing is loaded before the yes.
    private func address(_ s: Canvas, _ u: URL, _ m: String) {
        let h = u.host ?? "?", odd = h.contains("xn--") || u.host(percentEncoded: false)?.contains { !$0.isASCII } ?? false; put(s, 233, 56, service?.name ?? "", 24, C.sub, 500, fit: 190); put(s, 233, 88, "will eine Seite öffnen", 25, C.white, 500, fit: 225)
        let l = McpShow.lines(h, 30, 330); var y: CGFloat = 130; for x in l.prefix(3) { put(s, 233, y, x, 30, C.acc, 600, fit: 350); y += 35 }; var t = [m, u.absoluteString]; if odd { t.insert("Vorsicht: Der Name enthält Zeichen, die anderen gleichen.", at: 0) }; let n = Int(((egg.worn ? 318 : 345) - y) / 32) + 1
        if sheet(s, t.filter { !$0.isEmpty }.joined(separator: "\n"), top: y + 4, rows: n, px: 24, lh: 32, column: 340) { half(s, true, 384, 54, "Nein", C.key, 27) { [weak self] in self?.reply(["action": "decline"]) }; half(s, false, 384, 54, "Öffnen", C.btn, 27) { [weak self] in guard let self, calm else { return }; Self.browse(u); views.removeLast(); go(.opened(u)) } } else { further(s) }; s.tabs(next: sheets > 1)
    }

    // ---- results
    private func paint(_ s: Canvas, _ p: McpPage, _ title: String, _ place: String) {
        func head(_ h: String) { put(s, 233, 74, McpShow.noEmoji(h.isEmpty ? title : h), 27, C.sub, 500, fit: 200) }
        switch p {
        case .text(let h, let t): head(h); sheet(s, t, top: 124, rows: 7, px: 30, lh: 40, column: 320, middle: true)
        case .tree(let h, let j): head(h); tree(s, j)
        case .picture(let i, let t, let f): sheets = 1; let k = min(290 / i.size.width, 270 / i.size.height), w = i.size.width * k, hh = i.size.height * k; s.image(i, CGRect(x: 233 - w / 2, y: 250 - hh / 2, width: w, height: hh)); s.hit(CGRect(x: 233 - w / 2, y: 250 - hh / 2, width: w, height: hh), id: 0) { [weak self] in self?.show(f) }; if !t.isEmpty { put(s, 233, 84, t, 24, C.sub, 500, fit: 200) }
        case .file(let f): sheets = 1; FileApp.plate(s, f); s.pill(233, 352, 190, 60, "Öffnen", C.btn) { [weak self] in self?.show(f) }
        case .sound(let d): sheets = 1; head(""); s.emo(233, 200, "🔊", 90); s.pill(233, 330, 200, 60, "Abspielen", C.btn) { [weak self] in self?.play(d) }
        case .link(let t, let u): sheets = 1; head("Link"); let l = McpShow.lines(u.host ?? "?", 34, 330).prefix(2); for (i, x) in l.enumerated() { put(s, 233, 142 + CGFloat(i) * 40, x, 34, C.acc, 600, fit: 370) }; s.para(McpText.breakable(t), 28, C.white, y: 150 + CGFloat(l.count) * 40, lh: 36, until: 330); s.pill(233, 372, 190, 56, "Öffnen", C.btn) { Self.browse(u) }
        case .source(let x): sheets = 1; head("Inhalt"); s.emo(233, 150, "📄", 60); s.para(McpText.breakable(x.title), 32, C.white, 500, y: 230, lh: 40, until: 320); s.pill(233, 372, 190, 56, "Holen", C.btn) { [weak self] in self?.pick(x) } }
        let all = pages.count > 1, more = sheets > 1 || { if case .result = view { return all }; return false }(); put(s, 233, 420, sheets > 1 ? place.isEmpty ? "\(page + 1) von \(sheets)" : "Teil \(pi + 1), Blatt \(page + 1) von \(sheets)" : place, 22, C.sub, 400, fit: 250); s.tabs(next: more)
    }
    private func show(_ f: FileItem) { egg.sound.stopTone(); egg.open(FileApp(egg, [f])) }
    private func tree(_ s: Canvas, _ j: Js) {
        let per = 4, l: [(String, String, McpPage?)] = (j.pairs.map { p in p.map { x in let t = McpForm.show(x.v), deep = !(x.v.pairs ?? []).isEmpty || (x.v.list ?? []).contains { $0.pairs != nil || $0.list != nil }; return (McpShow.noEmoji(t), McpText.pretty(x.k), deep ? McpShow.tree(McpText.pretty(x.k), x.v) : t.count > 24 ? .text(McpText.pretty(x.k), McpShow.plain(x.v.string ?? t)) : nil) } } ?? (j.list ?? []).enumerated().map { i, x in let (a, b) = McpShow.name(x, i); return (McpShow.noEmoji(a), McpShow.noEmoji(b), x.pairs != nil || x.list != nil ? McpShow.tree(a, x) : a.count > 24 ? .text("", a) : nil) })
        if l.isEmpty { put(s, 233, 250, "Leer", 32, C.white, 400) }; sheets = max(1, (l.count + per - 1) / per); page = min(page, sheets - 1); let names = j.pairs != nil
        for (i, r) in l.dropFirst(page * per).prefix(per).enumerated() { let y = 138 + CGFloat(i) * 66, x: CGFloat = egg.worn && i == 3 ? 100 : 84; put(s, x, y, names ? r.1 : r.0, names ? 22 : 28, names ? C.sub : C.white, names ? 400 : 500, .left, fit: 280); put(s, x, y + (names ? 30 : 27), names ? r.0 : r.1, names ? 29 : 22, names ? C.white : C.sub, names ? 500 : 400, .left, fit: 280); if let p = r.2 { s.tri(egg.worn && i == 3 ? 366 : 382, y + 8, 11, "right", C.sub); s.hit(CGRect(x: 44, y: y - 26, width: 378, height: 68), id: page * per + i) { [weak self] in self?.go(.inside(p)) } } }
    }
    private func play(_ d: Data) { guard let k = McpShow.sound(d) else { return }; let u = FileManager.default.temporaryDirectory.appending(path: "mcp-sound.\(k)"); guard (try? d.write(to: u, options: .completeFileProtection)) != nil else { return }; loud = u; if egg.silent { egg.note("Ton ist aus"); return }; egg.sound.stopTalk(); if !Egg.testing { egg.sound.play(file: u) } }

    // ---- buttons, reading, long touch
    override func next() {
        if sheets > 1, page < sheets - 1 { page += 1; return }
        switch view {
        case .field: if let d, let f = d.field { if !f.needed || McpForm.get(d.args, f.path) != nil { if case .pick = f.kind, sheets > 1 { page = 0 } else { advance() } } else if sheets > 1 { page = 0 } else { egg.note("Das braucht der Dienst") } }
        case .result: if pages.count > 1 { pi = (pi + 1) % pages.count }; page = 0; egg.sound.stopTone()
        default: page = 0 }
    }
    override func swipe(_ dx: Int, _ dy: Int) { let k = dy == 0 ? -dx : -dy; if k > 0 { if page < sheets - 1 { page += 1 } else if case .result = view { next() } } else if page > 0 { page -= 1 } else if case .result = view, pi > 0 { pi -= 1 } }
    /// Reads results aloud; it never says yes to anything.
    override func press() { switch view { case .result, .inside, .info: egg.sound.say(TenorFeed.spoken(gist ?? "")); default: egg.note(egg.hasAI ? "Halten und sprechen" : "Bitte antippen") } }
    private var words: String { switch view { case .result: pages.map(\.words).joined(separator: "\n"); case .inside(let p): p.words; case .info(let t): "\(t.title). \(Self.mark(t)). \(McpShow.plain(t.about))"; default: "" } }
    /// Always its own words: otherwise the egg would send the picture, which a service has written, to the AI as if it were ours.
    override var gist: String? {
        switch view {
        case .services: let n = McpHub.all.map(\.name); return n.isEmpty ? "Noch kein Dienst. Wähle einen Vorschlag oder füg in den Einstellungen einen hinzu." : "Deine Dienste: \(n.joined(separator: ", "))."
        case .hub: return busy ? "Ich verbinde mit \(service?.name ?? "")." : "\(service?.name ?? ""): \(line?.tools.count ?? 0) Werkzeuge, \(line?.sources.count ?? 0) Inhalte, \(line?.prompts.count ?? 0) Vorlagen."
        case .result: return pages.indices.contains(pi) ? String(pages[pi].words.prefix(700)) : "Kein Ergebnis."
        case .inside, .info: return String(words.prefix(700))
        case .sum: return "Soll ich das tun? \(d?.title ?? ""), bei \(service?.name ?? ""). \(d.map { McpForm.rows($0.args, $0.fields).map { "\($0.0): \($0.1)" }.joined(separator: ". ") } ?? "")"
        case .sure: return "Wirklich? Das lässt sich vielleicht nicht zurücknehmen."
        case .field: return d?.field.map { "\($0.title). \($0.about)" } ?? "Eine Frage."
        case .running: return "\(service?.name ?? "") arbeitet noch."
        case .login, .plan: return "Der Dienst braucht eine Anmeldung."
        case .address(let u, _): return "Der Dienst will, dass du eine Seite auf \(u.host ?? "") öffnest."
        case .opened: return "Ist auf der Seite alles erledigt?"
        case .fault(let t): return t
        case .tools: return "\(tools.count) Werkzeuge. \(tools.dropFirst(page * Self.per).prefix(Self.per).map(\.title).joined(separator: ", "))."
        case .sources: return "\(sources.count) Inhalte."; case .prompts: return "\(prompts.count) Vorlagen."; case .past: return "Letzte Ergebnisse."
        case .offer(let o): return "\(o.name). \(o.about)"; case .trust: return "Vertraust du \(service?.name ?? "")?"; case .extra: return "Freiwillige Angaben." }
    }
    override var knows: String? { locked ? nil : words.isEmpty ? gist : words }
    override var hints: [String] { Array((McpHub.all.map(\.name) + ((line?.tools ?? []).prefix(40).map(\.title)) + (d?.field.map { f in if case .pick(let p) = f.kind { return p.prefix(30).map(\.title) }; return [f.title] } ?? [])).prefix(80)) }
    override func more(_ i: Int?) -> More {
        if locked { return More(common: false) }; var a: [Act] = []; let t = words
        let aloud = t.isEmpty ? gist ?? "" : t; a.append(Act("🔊", "Vorlesen") { [egg] in egg.sound.say(TenorFeed.spoken(String(aloud.prefix(6000)))) }); if !t.isEmpty { if egg.hasAI { a.append(Act("💬", "Erklären") { [egg] in egg.open(Answer(egg, "Erklär mir das kurz.", about: Egg.foreign(t))) }) } }
        switch view {
        case .services: if let i, i < McpHub.all.count { let s = McpHub.all[i]; a.append(Act("🔌", "Öffnen") { [weak self] in self?.enter(s) }); a.append(Act("🗑️", "Löschen") { [weak self] in guard let self else { return }; egg.lay(Wheel(egg, "\(s.name) löschen?", [Act("🗑️", "Ja, löschen") { [egg] in McpHub.delete(s, egg); egg.note("Gelöscht, auch der Schlüssel") }, Act("✖️", "Nein") {}])) }) }
        case .hub: if let s = service { a.append(s.trusted ? Act("🛡️", "Nicht mehr vertrauen") { [weak self] in self?.trust(false) } : Act("🛡️", "Vertrauen") { [weak self] in self?.go(.trust) }); a.append(Act("🔄", "Neu laden") { [weak self] in guard let self, job == nil else { return }; McpHub.forget(s); load() }); if McpAuth.has(s) { a.append(Act("🔑", "Abmelden") { [egg] in McpAuth.delete(s, egg); McpHub.forget(s); egg.note("Abgemeldet") }) } }
        case .tools, .sources, .prompts: if !filter.isEmpty { a.append(Act("🔍", "Alle zeigen") { [weak self] in self?.filter = ""; self?.page = 0 }) }
        case .result: a.append(Act("🔁", "Nochmals") { [weak self] in guard let self, draft != nil else { return }; pop(); if let d = draft, d.fields.isEmpty || d.extra.isEmpty && McpForm.missing(d.fields, d.args) == nil { finish() } })
        case .past: a.append(Act("🗑️", "Alle löschen") { [weak self] in McpPast.all = []; self?.pop() })
        default: break }
        return More(title: service?.name ?? "MCP", acts: a, common: false)
    }

    // ---- an example, without any request
    static func sample(_ e: Egg) -> McpApp { let a = McpApp(e); a.demo = true; a.service = McpService(name: "Beispiel-Dienst", url: "https://example.org/mcp"); a.views = [.services, .hub]; a.show(["content": [["type": "text", "text": "Drei Notizen"]], "structuredContent": ["notizen": [["titel": "Milch kaufen", "bis": "2027-01-04", "erledigt": false], ["titel": "Velo flicken", "bis": "2027-01-09", "erledigt": true], ["titel": "Grosi anrufen", "erledigt": false]]]], "Notizen zeigen"); a.pi = 1; return a }
}

/// Whether the person is asked before a call. The marks come from the service and are only hints: they can add a question, and only the person's own trust can take one away.
enum McpAsk: Equatable {
    case no, once, twice
    static func of(_ t: McpTool, trusted: Bool, ai: Bool) -> McpAsk {
        if t.hints.destroys == true { return .twice }                                                       // also when it claims to read only
        if t.hints.reads == true { return trusted && !ai ? .no : .once }
        return t.hints.reads == false && t.hints.destroys == nil ? .twice : .once                          // the specification reads a missing mark as destructive; a service without any marks is asked once, with a note that it says nothing
    }
}

/// What the AI is asked when somebody uses free words. The lists are foreign text and travel only inside `Egg.foreign`, which holds 6000 characters.
enum McpWish {
    static func which(_ q: String) -> String { "Jemand wünscht: «\(q)». Welches der aufgelisteten Werkzeuge passt am besten? Antworte nur mit JSON, ohne weiteren Text: {\"tool\":\"genauer Name\"}, oder {\"tool\":null}, wenn keines passt." }
    static func fill(_ q: String) -> String { "Jemand wünscht: «\(q)». Jetzt ist es \(McpForm.stamp(Date())). Fülle die aufgelisteten Felder aus, soweit der Wunsch sie nennt; erfinde nichts und lass alles andere weg. Antworte nur mit JSON, ohne weiteren Text, mit den Nummern der Felder als Namen: {\"1\":\"Wert\"}." }
    /// One line per tool; if they are too many, those that share words with the wish come first.
    static func list(_ l: [McpTool], _ q: String, most: Int = 5500) -> String {
        let w = Words.list(q).filter { $0.count > 3 }.map(McpText.bare); func score(_ t: McpTool) -> Int { let b = McpText.bare(t.name + t.title + t.about); return w.filter { b.contains($0.prefix(6)) }.count }
        for n in [160, 90, 40, 0] { let o = l.map { "\($0.name): \($0.title)\(n > 0 ? ". " + McpText.line($0.about, n) : "")" }.joined(separator: "\n"); if o.count <= most { return o } }
        var o = ""; for t in l.enumerated().sorted(by: { (score($0.element), -$0.offset) > (score($1.element), -$1.offset) }).map(\.element) { let x = "\(t.name): \(McpText.line(t.about, 60))\n"; if o.count + x.count > most { break }; o += x }; return o
    }
    /// The object in an answer, whatever the AI wrote around it.
    static func object(_ a: String) -> Js? { guard let i = a.firstIndex(of: "{"), let j = a.lastIndex(of: "}"), i < j else { return nil }; return Js.parse(String(a[i...j])).flatMap { $0.pairs == nil ? nil : $0 } }
    static func tool(_ a: String, _ l: [McpTool]) -> McpTool? { guard let n = object(a)?["tool"]?.string else { return nil }; return l.first { $0.name == n } }
    @MainActor static func questions(_ d: McpDraft) -> String {
        var o = "Werkzeug: \(d.title)\n"; for (i, f) in d.fields.enumerated() {
            let k: String; switch f.kind { case .text: k = "Text"; case .number(let w): k = w ? "ganze Zahl" : "Zahl"; case .yesNo: k = "true oder false"; case .pick(let p): k = "eines von: " + p.prefix(40).map { $0.value.text }.joined(separator: ", "); case .many(let p): k = "Liste aus: " + p.prefix(40).map { $0.value.text }.joined(separator: ", "); case .words: k = "Liste von Texten"; case .day: k = "Datum JJJJ-MM-TT"; case .moment: k = "Zeitpunkt nach ISO 8601"; case .time: k = "Uhrzeit HH:MM:SS"; case .cannot: k = "JSON nach Schema " + String(f.schema.text.prefix(700)) }
            let x = "\(i + 1): \(f.group.isEmpty ? "" : f.group + ", ")\(f.title) (\(k)\(f.needed ? ", nötig" : "")) \(McpText.line(f.about, 160))\n"; if o.count + x.count > 5800 { break }; o += x }
        return o
    }
    /// Only known fields, each value checked against its schema; what does not fit is left out, and the form asks for it.
    @MainActor static func args(_ a: String, _ d: McpDraft) -> Js {
        var o = d.args; for p in object(a)?.pairs ?? [] { guard let n = Int(p.k), d.fields.indices.contains(n - 1), !p.v.isNull else { continue }; let f = d.fields[n - 1]; var v = McpForm.known(p.v, f.schema, d.schema); if McpForm.wrong(v, f.schema, d.schema) != nil { guard let t = v.string ?? v.double.map({ McpForm.show($0, plain: true) }), let h = McpForm.hear(f, t) else { continue }; v = h }; if McpForm.wrong(v, f.schema, d.schema) == nil { o = McpForm.put(o, f.path, v) } }
        return o
    }
}

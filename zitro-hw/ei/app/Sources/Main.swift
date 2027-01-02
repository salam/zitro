import LocalAuthentication
import SwiftUI

@main struct ZitroEi: SwiftUI.App {
    @StateObject private var egg = Egg()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { Bench(egg: egg).onAppear { if !Egg.testing { egg.sano.begin() }; if let k = ProcessInfo.processInfo.environment["FOODALLY_KEY"], !k.isEmpty { Secret.set("foodallyKey", k) }; if let k = ProcessInfo.processInfo.environment["EGG_KEY"], !k.isEmpty { Secret.set("eggKey", k) } }.onOpenURL { u in if u.isFileURL { do { egg.note(try Importer.take(u)) } catch { egg.note(error.localizedDescription) } } }.task { if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-figure"), let f = Study.all.first(where: { $0.id == ProcessInfo.processInfo.arguments[i + 1] }) { egg.open(f.make(egg), id: f.app) } else if let i = ProcessInfo.processInfo.arguments.firstIndex(of: "-app") { egg.open(ProcessInfo.processInfo.arguments[i + 1]); let v = UserDefaults.standard.double(forKey: "due"); if v > 0 { (egg.top as? TimerApp)?.start(v, "Testtimer") } } } }
        .onChange(of: phase) { _, p in if p != .active { egg.lock(); egg.step() }
            switch p { case .background: egg.diary.enter(nil, net: ""); let t = UIApplication.shared.beginBackgroundTask(); Task { await egg.clock.handOver(); UIApplication.shared.endBackgroundTask(t) }
            case .active: egg.clock.takeBack(); if !egg.asleep { egg.use(true) }; default: break } }
    }
}

/// The battery as on the egg: three blocks.
struct Cell: View {
    let n: Int, low: Bool, charging: Bool
    var body: some View { HStack(spacing: 1.5) { HStack(spacing: 2) { ForEach(0..<3, id: \.self) { i in RoundedRectangle(cornerRadius: 1).fill(i < n ? (charging ? Color.green : low ? .red : .primary) : Color.primary.opacity(0.18)).frame(width: 6, height: 9) } }.padding(2.5).overlay(RoundedRectangle(cornerRadius: 3.5).stroke(Color.primary.opacity(0.5), lineWidth: 1.2)); RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.5)).frame(width: 2, height: 5) }.accessibilityElement() }
}
/// Opens from the battery above the egg: sets the charge and the cable, and says what is being used right now.
struct Power: View {
    @ObservedObject var egg: Egg
    private var rest: String { guard let h = egg.hours else { return "–" }; return h >= 48 ? "\(Int(h / 24)) Tage" : h >= 2 ? "\(Int(h.rounded())) Stunden" : "\(Int((h * 60).rounded())) Minuten" }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            VStack(alignment: .leading, spacing: 14) {
                HStack { Text("Akku").font(.headline); Spacer(); Text("\(egg.percent) %").font(.title2.monospacedDigit().weight(.semibold)) }
                Slider(value: Binding(get: { egg.charge / 4.8 }, set: { egg.fill($0.rounded()) }), in: 0...100).accessibilityLabel("Ladung")
                HStack(spacing: 6) { ForEach([0, 10, 50, 100], id: \.self) { p in Button { egg.fill(Double(p)) } label: { Text("\(p) %").font(.subheadline).lineLimit(1).fixedSize().frame(maxWidth: .infinity) }.buttonStyle(.bordered).controlSize(.small) } }
                Toggle("Am Kabel", isOn: Binding(get: { egg.charging }, set: { egg.charging = $0 }))
                LabeledContent(egg.charging ? "Lädt mit" : "Braucht jetzt", value: "\(Int((egg.charging ? 240 : egg.draw).rounded())) mA"); LabeledContent(egg.charging ? "Voll in" : "So noch", value: rest)
                Text("Gerechnet, nicht gemessen. Bei 0 % läuft das Ei hier weiter.").font(.footnote).foregroundStyle(.secondary)
            }.padding(18).frame(width: 300)
        }
    }
}
/// The phone around the egg: network, size, rating. None of it exists on the device.
struct Bench: View {
    @ObservedObject var egg: Egg
    @AppStorage("real") private var real = true
    @State private var side = Side.front
    @State private var sheet: Sheet?
    @State private var voted: Bool?
    @State private var note = ""
    @State private var power = false
    private var signal: Image { switch egg.net.mode { case .off: Image(systemName: "wifi.slash"); case .wifi: Image(systemName: "wifi", variableValue: Double(egg.net.level) / 3); default: Image(systemName: "cellularbars", variableValue: Double(egg.net.level) / 4) } }
    private var nets: some View { Menu { ForEach(Net.Mode.allCases, id: \.self) { m in Button(m.rawValue) { egg.net.mode = m; egg.state += 1; egg.dirty = true } } } label: { signal.font(.title3).foregroundStyle(Color.primary).frame(minWidth: 44, minHeight: 44, alignment: .leading) }.accessibilityLabel("Netz: \(egg.net.mode.rawValue)") }
    private var meter: some View {
        let sent = ByteCountFormatter.string(fromByteCount: Int64(egg.net.total), countStyle: .file)
        return HStack(spacing: 10) { Button { power = true } label: { HStack(spacing: 5) { Cell(n: egg.cells, low: egg.percent < 15, charging: egg.charging); Text("\(egg.percent) %").font(.footnote.monospacedDigit()) }.frame(minHeight: 44).contentShape(Rectangle()) }.accessibilityLabel("Akku \(egg.percent) Prozent")
            .popover(isPresented: $power) { Power(egg: egg).presentationCompactAdaptation(.popover) }; Text(sent).font(.footnote.monospacedDigit()).foregroundStyle(.secondary).accessibilityLabel("Übertragen: \(sent)") }
    }
    /// The knit is busy: what lies on it gets a frosted strip to be readable.
    @ViewBuilder private var frost: some View { if side == .neck { Capsule().fill(.regularMaterial).padding(.horizontal, 6) } }
    enum Sheet: String, Identifiable { case study, diary, settings; var id: String { rawValue } }
    var body: some View {
        VStack(spacing: 10) {
            HStack {
                nets
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { _ in meter }
                Spacer()
                Button { sheet = .settings } label: { Image(systemName: "gearshape").frame(width: 44, height: 44) }.accessibilityLabel("Einstellungen")
            }.padding(.horizontal).background { frost }
            GeometryReader { g in
                let full = min((g.size.width - 8) / 51, (g.size.height - 8) / 64); EggFace(egg: egg, mm: real ? Shell.pointsPerMM : full, side: $side)
            }.zIndex(-1)
            Picker("Ansicht", selection: $side) { ForEach(Side.allCases, id: \.self) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented).background { if side == .neck { Capsule().fill(.regularMaterial) } }.padding(.horizontal, 40)
            HStack(spacing: 4) {
                Button { real.toggle() } label: { Label(real ? side == .neck ? "Wie am Hals" : "Originalgrösse" : "Vergrössert", systemImage: real ? "ruler" : "plus.magnifyingglass").lineLimit(1).fixedSize().frame(minHeight: 44) }
                Spacer()
                if let id = egg.openID { Button { voted = true } label: { Image(systemName: "hand.thumbsup").frame(width: 44, height: 44) }.accessibilityLabel("\(name(id)) ist nützlich"); Button { voted = false } label: { Image(systemName: "hand.thumbsdown").frame(width: 44, height: 44) }.accessibilityLabel("\(name(id)) ist nicht nützlich") }
                Button { sheet = .diary } label: { Image(systemName: "chart.bar").frame(width: 44, height: 44) }.accessibilityLabel("Tagebuch")
                Button { sheet = .study } label: { Image(systemName: "square.grid.2x2").frame(width: 44, height: 44) }.accessibilityLabel("Alle Bilder der Studie")
            }.padding(.horizontal).background { frost }.tint(.primary)
        }
        .background(Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(62, 62, 60) : rgb(214, 213, 209) }).ignoresSafeArea()).tint(.primary)
        .sheet(item: $sheet) { s in switch s { case .study: StudyList(egg: egg); case .diary: DiaryView(egg: egg); case .settings: Settings(egg: egg) } }
        .alert(voted == true ? "Nützlich: \(name(egg.openID ?? ""))" : "Nicht nützlich: \(name(egg.openID ?? ""))", isPresented: Binding(get: { voted != nil }, set: { if !$0 { voted = nil } })) {
            TextField("Warum? (freiwillig)", text: $note)
            Button("Speichern") { if let v = voted, let id = egg.openID { egg.diary.votes.append(Vote(app: id, at: Date(), useful: v, note: note)) }; note = ""; voted = nil }
            Button("Abbrechen", role: .cancel) { note = ""; voted = nil }
        }
    }
}
@MainActor func name(_ id: String) -> String { id == "ask" ? "Fragen" : Catalog.all.first { $0.id == id }?.name ?? id }

struct StudyList: View {
    let egg: Egg; @Environment(\.dismiss) private var dismiss
    var body: some View { NavigationStack { List { ForEach(Catalog.all, id: \.id) { e in let l = Study.all.filter { $0.app == e.id }; if !l.isEmpty { Section { ForEach(l) { f in
        Button { if Catalog.allowed(e, egg.guardian) { egg.home(); egg.wake(); egg.open(f.make(egg), id: f.app, look: true) }; dismiss() } label: { HStack { Text(f.title); Spacer(); Text(["ok": "passt", "mid": "knapp", "no": "passt nicht"][f.verdict]!).font(.footnote).foregroundStyle(f.verdict == "ok" ? Color.secondary : f.verdict == "mid" ? .orange : .red) } } } } header: { HStack { Symbol(e: e.emoji); Text(e.name) } } } } }.navigationTitle("Studie").toolbar { Button("Fertig") { dismiss() } } }.tint(.primary) }
}

struct DiaryView: View {
    let egg: Egg; @Environment(\.dismiss) private var dismiss
    private struct Row: Identifiable { let id: String, n: Int, days: Int, mins: Double, up: Int, down: Int }
    private var rows: [Row] { let d = egg.diary; return Set(d.uses.map(\.app) + d.votes.map(\.app)).map { a in let u = d.uses.filter { $0.app == a }, v = d.votes.filter { $0.app == a }; return Row(id: a, n: u.count, days: Set(u.map { Calendar.current.startOfDay(for: $0.at) }).count, mins: u.reduce(0) { $0 + $1.seconds } / 60, up: v.filter(\.useful).count, down: v.filter { !$0.useful }.count) }.sorted { ($0.days, $0.n) > ($1.days, $1.n) } }
    var body: some View { NavigationStack { List {
        if rows.isEmpty { Text("Noch nichts benutzt. Hier siehst du später, welche Apps du an wie vielen Tagen öffnest und wie du sie bewertest.").foregroundStyle(.secondary) }
        ForEach(rows) { r in VStack(alignment: .leading) { Text(name(r.id)).font(.headline); Text("\(r.n)× an \(r.days) Tag\(r.days == 1 ? "" : "en"), \(r.mins, specifier: "%0.0f") Min.   👍 \(r.up)   👎 \(r.down)").font(.subheadline).foregroundStyle(.secondary) } }
        let notes = egg.diary.votes.filter { !$0.note.isEmpty }.reversed(); if !notes.isEmpty { Section("Notizen") { ForEach(Array(notes)) { v in VStack(alignment: .leading) { Text("\(v.useful ? "👍" : "👎") \(name(v.app))").font(.subheadline); Text(v.note) } } } }
        let never = Catalog.all.filter { e in !egg.diary.uses.contains { $0.app == e.id } }; if !rows.isEmpty, !never.isEmpty { Section("Noch nie geöffnet") { Text(never.map(\.name).joined(separator: ", ")).foregroundStyle(.secondary) } }
    }.navigationTitle("Tagebuch").toolbar { ToolbarItem(placement: .topBarLeading) { ShareLink(item: egg.diary.export()) }; ToolbarItem(placement: .topBarTrailing) { Button("Fertig") { dismiss() } } } }.tint(.primary) }
}

struct Settings: View {
    @ObservedObject var egg: Egg; @Environment(\.dismiss) private var dismiss
    @State private var wifi = 400.0
    @State private var cardIn = true
    @State private var cardPace = Card.Pace.safe
    @State private var cardGB = 32
    @State private var timeout = 30.0
    @State private var gps = false
    @State private var sim = Cells.net
    @State private var speaker = true
    @State private var motor = true
    @State private var charging = false
    @State private var people = ""
    @State private var tokens: [Token] = []
    @State private var tName = ""
    @State private var tKey = ""
    @State private var tBad = ""
    @State private var cOpen = false
    @State private var cAsk = false
    @State private var cReset = false
    @State private var cText = ""
    @State private var cNew = ""; @State private var cNo = false
    @Environment(\.scenePhase) private var phase
    @State private var passes: [Pass] = []
    @State private var pTitle = ""
    @State private var pCode = ""
    @State private var ai = ""
    @State private var aiURL = ""
    @State private var aiModel = ""
    @State private var pin = ""
    @State private var ask = false
    @State private var wrong = false
    @State private var g = Guardian()
    var body: some View { NavigationStack { Form {
        Section { NavigationLink { DataView(egg: egg) } label: { Label("Daten holen und verbinden", systemImage: "square.and.arrow.down") }; NavigationLink { MailSetup(egg: egg) } label: { Label("Mail", systemImage: "envelope") }; NavigationLink { ChatSettings(egg: egg) } label: { Label("Chat-Konten", systemImage: "bubble.left.and.bubble.right") }; NavigationLink { VoiceSettings(egg: egg, sano: egg.sano) } label: { Label("Stimme", systemImage: "waveform") }; NavigationLink { McpSetup(egg: egg) } label: { Label("MCP-Dienste", systemImage: "powerplug") } }
        Section { LabeledContent("4G", value: "80 KB/s, 75 ms"); LabeledContent("4G schwach", value: "15 KB/s, 350 ms"); VStack(alignment: .leading) { Text("WLAN: \(Int(wifi)) KB/s"); Slider(value: $wifi, in: 50...1500, step: 50) }.onChange(of: wifi) { egg.net.wifiKB = wifi } } header: { Text("Netz") } footer: { Text("4G folgt der Studie. Der WLAN-Wert ist eine Annahme, bisher nicht gemessen.") }
        Section {
            Toggle("Karte eingesteckt", isOn: $cardIn).onChange(of: cardIn) { egg.card.inside = cardIn; egg.dirty = true }
            if cardIn {
                Picker("Grösse", selection: $cardGB) { ForEach([8, 16, 32], id: \.self) { Text("\($0) GB") } }.onChange(of: cardGB) { egg.card.giga = cardGB }
                Picker("Takt", selection: $cardPace) { ForEach(Card.Pace.allCases, id: \.self) { Text($0.rawValue) } }.onChange(of: cardPace) { egg.card.pace = cardPace }
                let c = Card.Pace.allCases.first { $0 == cardPace }!.wire; LabeledContent("Lesen / Schreiben", value: String(format: "%.1f / %.1f MB/s", c * 3.66 / 5e6, c * 2.74 / 5e6).replacingOccurrences(of: ".", with: ","))
            }
        } header: { Text("microSD") } footer: { Text("Eine Datenleitung, wie auf dem Board. Das Tempo ist aus einer fremden Messung am gleichen Chip gerechnet, auf dem Ei ist es noch nicht gemessen. Die Firmware soll mit 20 MHz beginnen. Auf der Karte liegen Bücher und Memos. Ziehst du sie, bleiben die Dateien auf dem iPhone erhalten.") }
        Section {
            Toggle("Klang des Ei-Lautsprechers", isOn: $speaker).onChange(of: speaker) { EggSpeaker.on = speaker; Store.set("eggSpeaker", speaker) }
            Picker("Bildschirm aus nach", selection: $timeout) { ForEach([15.0, 30, 60, 120], id: \.self) { Text("\(Int($0)) s").tag($0) } }.onChange(of: timeout) { egg.timeout = timeout }
            Toggle("Vibration", isOn: $motor).onChange(of: motor) { egg.motor.on = motor; egg.motor.buzz([0.2]) }
            Toggle("GPS und Kompass eingebaut", isOn: $gps).onChange(of: gps) { egg.place.gps = gps }
            if !gps { Picker("SIM-Karte", selection: $sim) { ForEach(Cells.nets, id: \.self) { Text($0) } }.onChange(of: sim) { if Cells.net != sim { Cells.net = sim; egg.place.forget() } }; if let f = egg.place.fix { LabeledContent("Ortung aus Funkzellen", value: "± \(Where.far(f.radius))"); if let o = egg.place.off { LabeledContent("Abstand zum iPhone jetzt", value: Where.far(o)) } } }
            Toggle("Am Kabel", isOn: $charging).onChange(of: charging) { egg.charging = charging }; Button("Akku füllen (\(egg.percent) %)") { egg.fill(100) }
        } header: { Text("Gerät") } footer: { Text("Ohne GPS schätzt das Ei seinen Ort aus Funkzellen. iOS verrät Apps die echten Zellen nicht: Die App rechnet mit den Antennen des BAKOM (nur Schweiz) nach, was das Modem hören würde, und fragt dafür geo.admin.ch nach Antennen in einem auf etwa 2 km gerundeten Umkreis. Die Strassenkarte zeichnet zitro.spot aus Daten von © swisstopo, ohne Schlüssel und im Ausland Apple; der gezeigte Ausschnitt geht dafür dorthin. Die Adresse kommt von Apple. Atlas: Natural Earth. Erde: NASA Blue Marble. Sonne, Mond und Planeten: Solar System Scope, CC BY 4.0, verkleinert. Der Klang folgt dem Datenblatt des vorgesehenen Lautsprechers (20 × 14 mm, 1 W, mono): kaum Bass unter 400 Hz. Am genauesten klingt es mit Kopfhörern, weil der Lautsprecher des iPhones selbst mitfärbt.") }
        Section { Toggle("Kinderschutz", isOn: Binding(get: { g.on }, set: { on in if on { g.on = true } else if Secret.get("pin") == nil { g.on = false } else { ask = true } }))
            if g.on { Toggle("Geld und Codes sperren", isOn: $g.money).disabled(locked); Toggle("Anrufe und Chat sperren", isOn: $g.calls).disabled(locked); Toggle("Schwere Nachrichten weglassen", isOn: $g.news).disabled(locked); Toggle("Nur ausgewählte Websites", isOn: $g.web).disabled(locked); Toggle("Ruhezeit", isOn: $g.hours).disabled(locked)
                if g.hours { Stepper("Von \(g.from) Uhr", value: $g.from, in: 0...23).disabled(locked); Stepper("Bis \(g.to) Uhr", value: $g.to, in: 0...23).disabled(locked) }
                if !locked { SecureField("PIN festlegen", text: $pin).keyboardType(.numberPad); Button("PIN speichern") { Secret.set("pin", pin); pin = "" }.disabled(pin.count < 4) } else { Button("Mit PIN ändern") { ask = true } } }
        } header: { Text("Familie") } footer: { Text("Im Normalfall aus. Die Auswahl der Nachrichten ist ein einfacher Wortfilter und kein sicherer Schutz.") }
        Section { TextField("Papa, Oma, Mama", text: $people) } header: { Text("Leute zum Anrufen") } footer: { Text("Mit Komma getrennt. Echte Anrufe gehen mit gekoppelten Leuten im selben WLAN, solange die App auf beiden Handys offen ist. Im Testanruf hörst du nur dein Echo.") }
        Section {
            if Codes.hasPin, !cOpen { Button("Konten anzeigen und ändern") { cText = ""; cAsk = true }; Button("PIN vergessen", role: .destructive) { cReset = true } }
            else { ForEach(tokens) { t in LabeledContent(t.name, value: t.account ?? "") }.onDelete { for i in $0 { Codes.remove(tokens[i]) }; tokens = Codes.all }
                if !Codes.mayChoose { Text(cNo ? "Das hat nicht geklappt. Das iPhone muss selbst einen Code haben und dich erkennen." : "Ohne PIN zeigt das Ei die Codes und Mails nicht.").foregroundStyle(cNo ? .red : .secondary) }; SecureField(Codes.hasPin ? "Neue PIN (4 Ziffern)" : "PIN festlegen (4 Ziffern)", text: $cNew).keyboardType(.numberPad); Button("Codes-PIN speichern") { let p = cNew; cNew = ""; if Codes.mayChoose { cOpen = Codes.setPin(p) } else { Task { cOpen = await Owner.here() && Codes.setPin(p, owner: true); cNo = !cOpen; egg.dirty = true } } }.disabled(!Codes.isPin(cNew)) }
            Scanner { tokens = Codes.all; egg.dirty = true }
            TextField("Name", text: $tName); SecureField("Schlüssel (Base32)", text: $tKey); Button("Hinzufügen") { do { tBad = try Codes.add(Token(name: tName), tKey) ? "" : "Dieses Konto ist schon da."; tName = ""; tKey = ""; tokens = Codes.all } catch { tBad = error.localizedDescription } }.disabled(tName.isEmpty || Codes.base32(tKey) == nil); if !tBad.isEmpty { Text(tBad).foregroundStyle(.red) }
        } header: { Text("Codes (2FA)") } footer: { Text("Authy kann nicht exportieren. Beim neuen Einrichten eines Kontos wird der alte Code meist ungültig: Scanne den neuen QR-Code mit Authy und mit dem Ei, bevor du bestätigst, und bewahre die Notfallcodes auf. Aus Google Authenticator geht «Konten übertragen», aus 2FAS und Aegis die Sicherung ohne Passwort. Die Schlüssel liegen nur auf diesem iPhone, nicht im Backup. Wird diese App gelöscht, sind die Konten hier weg.") }
        Section("Tickets") { ForEach(passes) { Text($0.title) }.onDelete { passes.remove(atOffsets: $0); Store.set("passes", passes) }; TextField("Titel", text: $pTitle); TextField("Inhalt des QR-Codes", text: $pCode).textInputAutocapitalization(.never).autocorrectionDisabled(); Button("Hinzufügen") { passes.append(Pass(title: pTitle, note: "", code: pCode)); Store.set("passes", passes); pTitle = ""; pCode = "" }.disabled(pTitle.isEmpty || pCode.isEmpty || pCode.utf8.count > 200) }
        Section { SecureField(Secret.get("aiKey") == nil ? "Schlüssel" : "Schlüssel gespeichert", text: $ai); TextField("Adresse", text: $aiURL).textInputAutocapitalization(.never); TextField("Modell", text: $aiModel).textInputAutocapitalization(.never)
            Button("Speichern") { if !ai.isEmpty { Secret.set("aiKey", ai); ai = "" }; Store.set("aiURL", aiURL); Store.set("aiModel", aiModel) }; if Secret.get("aiKey") != nil { Button("Schlüssel löschen", role: .destructive) { Secret.set("aiKey", nil); egg.state += 1 } }
        } header: { Text("KI für Fragen") } footer: { Text("Ohne Schlüssel antwortet Apple Intelligence auf dem iPhone, falls es eingeschaltet ist. Der Schlüssel bleibt im Schlüsselbund dieses iPhones.") }
    }.onAppear { wifi = egg.net.wifiKB; cardIn = egg.card.inside; cardPace = egg.card.pace; cardGB = egg.card.giga; speaker = EggSpeaker.on; timeout = egg.timeout; gps = egg.place.gps; motor = egg.motor.on; charging = egg.charging; people = Store.get("people", Contacts.start).joined(separator: ", "); tokens = Codes.all; passes = Store.get("passes", []); g = egg.guardian; aiURL = Store.get("aiURL", "https://api.openai.com/v1/chat/completions"); aiModel = Egg.aiModel }       // on the form, so that going to the import page saves and coming back reads again
        .onDisappear { let l = people.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }; Store.set("people", l.isEmpty ? ["Mama"] : l) }
        .navigationTitle("Einstellungen").toolbar { Button("Fertig") { dismiss() } }
        .onChange(of: phase) { if phase != .active { cOpen = false } }
        .alert("PIN für Codes", isPresented: $cAsk) { SecureField("PIN", text: $cText).keyboardType(.numberPad); Button("OK") { cOpen = Codes.opens(cText); cText = ""; tBad = cOpen ? "" : Codes.wait > 0 ? "Zu viele Versuche. Warte \(Codes.wait) s." : "Die PIN stimmt nicht." }; Button("Abbrechen", role: .cancel) {} }
        .confirmationDialog("Ohne PIN lassen sich die Codes nur löschen. Alle 2FA-Konten, die Karte zum Bezahlen, das Postfach und die behaltenen Gespräche von diesem iPhone entfernen?", isPresented: $cReset, titleVisibility: .visible) { Button("Alle Konten löschen", role: .destructive) { Codes.reset(); tokens = []; cOpen = false; egg.dirty = true } }
        .alert("PIN", isPresented: $ask) { SecureField("PIN", text: $pin).keyboardType(.numberPad); Button("OK") { if pin == Secret.get("pin") { Secret.set("pin", nil); g.on = false } else { wrong = true }; pin = "" }; Button("Abbrechen", role: .cancel) { pin = "" } } message: { Text(wrong ? "Die PIN stimmt nicht." : "Schaltet den Kinderschutz aus.") }
    }.tint(.primary)
        .onChange(of: g) { if g != egg.guardian { egg.guardian = g } } }
    private var locked: Bool { Secret.get("pin") != nil }
}

/// One of our own pictures in the iPhone's settings; the emoji itself where there is none yet.
struct Symbol: View { let e: String; var size: CGFloat = 26
    var body: some View { if let n = Canvas.icon(e), let i = UIImage(named: n) { Image(uiImage: i).resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true) } else { Text(e) } }
}

/// Is the owner of the iPhone holding it? Face, finger or the code of the iPhone; without a code anybody is.
enum Owner {
    static func here() async -> Bool {
        let c = LAContext(); var e: NSError?; guard c.canEvaluatePolicy(.deviceOwnerAuthentication, error: &e) else { return false }          // an iPhone without a code cannot tell who holds it
        return (try? await c.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Damit nur du die erste PIN festlegst.")) ?? false
    }
}

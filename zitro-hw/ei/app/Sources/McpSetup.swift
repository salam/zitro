import SwiftUI

/// The services of the MCP program, in the settings of the iPhone: long addresses and tokens are typed or scanned here, never on the egg.
struct McpSetup: View {
    let egg: Egg
    @State private var list = McpHub.all
    @State private var name = ""
    @State private var url = ""
    @State private var token = ""
    @State private var client = ""
    @State private var result = ""
    @State private var bad = false
    @State private var gone: McpService?
    private var locked: Bool { egg.guardian.on && egg.guardian.web }
    private var host: String? { (try? McpHub.check(url))?.host }
    var body: some View { Form {
        if locked { Section { Label("Der Kinderschutz lässt nur ausgewählte Websites zu. MCP ist gesperrt.", systemImage: "lock") } }
        Section {
            if list.isEmpty { Text("Noch kein Dienst").foregroundStyle(.secondary) }
            ForEach(list) { s in NavigationLink { McpServiceView(egg: egg, id: s.id) { refresh() } } label: { VStack(alignment: .leading) { Text(s.name); Text(s.host).font(.footnote).foregroundStyle(.secondary) } }.swipeActions { Button("Löschen") { gone = s }.tint(.red) } }
        } header: { Text("Deine Dienste") }
        Section {
            TextField("https://…", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL); TextField("Name auf dem Ei", text: $name); SecureField("Token, falls nötig", text: $token); TextField("Client-ID, falls verlangt", text: $client).textInputAutocapitalization(.never).autocorrectionDisabled()
            Scanner(take: { t in try fill(t) }) {}; PasteButton(payloadType: String.self) { l in do { result = try fill(l.joined(separator: "\n")); bad = false } catch { result = error.localizedDescription; bad = true } }
            Button(host.map { "\($0) hinzufügen" } ?? "Hinzufügen") { add(name, url, token, client) }.disabled(url.isEmpty || locked)
            if !result.isEmpty { Text(result).foregroundStyle(bad ? .red : .green) }
        } header: { Text("Neuer Dienst") } footer: { Text("Es gehen nur Dienste mit einer Adresse (https). Programme, die ein Computer selber startet (stdio, zum Beispiel mit «npx»), laufen weder auf dem iPhone noch auf dem Ei. Der Token bleibt im Schlüsselbund und geht nur an diesen Dienst. Braucht ein Dienst eine Anmeldung, fragt das Ei beim ersten Öffnen.") }
        Section { ForEach(McpApp.offers.filter { o in !list.contains { $0.url == o.url } }, id: \.url) { o in Button { add(o.name, o.url, "", "") } label: { VStack(alignment: .leading) { Text(o.name); Text(o.about).font(.footnote).foregroundStyle(.secondary) } }.disabled(locked) } } header: { Text("Vorschläge ohne Anmeldung") } footer: { Text("Fremde Dienste, am 1. Januar 2027 ausprobiert. Was du sie fragst, lesen sie mit.") }
    }.navigationTitle("MCP-Dienste").navigationBarTitleDisplayMode(.inline).onAppear { refresh() }
        .confirmationDialog("\(gone?.name ?? "") mit Schlüssel und Ergebnissen löschen?", isPresented: Binding(get: { gone != nil }, set: { if !$0 { gone = nil } }), titleVisibility: .visible) { Button("Löschen", role: .destructive) { if let g = gone { McpHub.delete(g, egg); refresh() } } } }
    private func refresh() { list = McpHub.all; egg.dirty = true }
    /// A scanned or pasted text only fills the fields; the person sees the host and adds it.
    private func fill(_ t: String) throws -> String { let f = try McpHub.read(t); url = f.url; if !f.name.isEmpty { name = f.name }; if !f.token.isEmpty { token = f.token }; return "Gelesen: \(URL(string: f.url)?.host ?? ""). Zum Speichern «hinzufügen» antippen." }
    private func add(_ n: String, _ u: String, _ t: String, _ c: String) { do { let s = try McpHub.add(n, u, token: t, client: c.trimmingCharacters(in: .whitespaces)); name = ""; url = ""; token = ""; client = ""; result = "\(s.name) ist auf dem Ei."; bad = false } catch { result = error.localizedDescription; bad = true }; refresh() }
}
struct McpServiceView: View {
    let egg: Egg, id: UUID, changed: () -> Void
    @State private var name = ""
    @State private var trusted = false
    @State private var token = ""
    @State private var note = ""
    @State private var client = ""
    @Environment(\.dismiss) private var dismiss
    private var s: McpService? { McpHub.all.first { $0.id == id } }
    var body: some View { Form { if let s {
        Section { TextField("Name auf dem Ei", text: $name).onSubmit { rename() }; LabeledContent("Adresse") { Text(s.url).textSelection(.enabled) }; if let t = s.title { LabeledContent("Nennt sich", value: t) }; if let v = s.version { LabeledContent("MCP-Version", value: v) } }
        Section { Toggle("Diesem Dienst vertrauen", isOn: $trusted).onChange(of: trusted) { McpHub.change(id) { $0.trusted = trusted }; changed() } } footer: { Text("Dann startet das Ei ohne Nachfrage, was laut Dienst nur liest. Ob das stimmt, weiss nur der Dienst. Alles andere bestätigst du immer auf dem Ei.") }
        Section { LabeledContent("Anmeldung", value: McpAuth.byHand(s) ? "mit Token" : McpAuth.issuer(s).flatMap { URL(string: $0)?.host } ?? "keine"); SecureField("Neuer Token", text: $token); Button("Token speichern") { McpAuth.keep(token, for: s); McpHub.forget(s); note = McpAuth.has(s) ? "Gespeichert" : "Der Token enthält unerlaubte Zeichen"; token = "" }.disabled(token.isEmpty); if McpAuth.has(s) { Button("Abmelden", role: .destructive) { McpAuth.delete(s, egg); McpHub.forget(s); note = "Abgemeldet" } }; if !note.isEmpty { Text(note).foregroundStyle(.secondary) } }
        Section { TextField("Client-ID, falls verlangt", text: $client).textInputAutocapitalization(.never).autocorrectionDisabled().onSubmit { number() }; if client != (s.client ?? "") { Button("Client-ID speichern") { number() } }; if let b = s.back { LabeledContent("Rücksprung-Adresse") { Text(b).textSelection(.enabled) } } } footer: { Text("Nur nötig, wenn der Login-Server das Ei nicht selber aufnimmt. Dann meldest du das Ei dort an, mit der Rücksprung-Adresse, die hier nach dem ersten Versuch steht.") }
        Section { Button("Dienst löschen", role: .destructive) { McpHub.delete(s, egg); changed(); dismiss() } }
    } }.navigationTitle(s?.name ?? "").navigationBarTitleDisplayMode(.inline).onAppear { name = s?.name ?? ""; trusted = s?.trusted ?? false; client = s?.client ?? "" }.onDisappear { rename() } }
    /// Another number belongs to another registration: the old login goes, and the login server is noted anew.
    private func number() { guard let s else { return }; let c = client.trimmingCharacters(in: .whitespaces); guard c != (s.client ?? "") else { return }; McpAuth.delete(s, egg); McpHub.change(id) { $0.client = c.isEmpty ? nil : c; $0.clientIssuer = nil }; McpHub.forget(s); changed() }
    private func rename() { let n = McpText.line(name, 40); guard !n.isEmpty else { return }; McpHub.change(id) { $0.name = n }; changed() }
}

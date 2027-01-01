import SwiftUI

/// The accounts of «Chat». Signing in happens here on the iPhone, never on the egg; first the server is looked up and shown, only then is there a field for the password.
struct ChatSettings: View {
    let egg: Egg
    var body: some View { Form {
        if !ChatWeb.open(egg) { Section { Label("Der Kinderschutz sperrt Chat. Solange geht hier keine Anmeldung.", systemImage: "lock") } }
        ChatLogin(egg: egg, id: "matrix", hint: "@name:server.ch", note: "Bei jedem Matrix-Server, mit Passwort. Server, die nur die Anmeldung im Browser zulassen, gehen noch nicht. Verschlüsselte Räume kann das Ei weder lesen noch beschreiben, und das sind bei Matrix viele: Private Chats sind meist von Anfang an verschlüsselt. Einladungen nimmst du in einer anderen Matrix-App an.")
        ChatLogin(egg: egg, id: "xmpp", hint: "name@server.ch", note: "Gespräche zu zweit, auch Jabber genannt. Der Server braucht einen Zugang über WebSocket und ein Archiv. Das Passwort wird nicht gespeichert, nur ein daraus berechneter Schlüssel. Mit OMEMO verschlüsselte Nachrichten kann das Ei nicht lesen, und in solchen Chats schreibt es nicht.")
        Section { Text("WhatsApp und Signal lassen kein fremdes Programm zu. Telegram schon, verlangt aber eine eigene Kennung und eine Technik, die das Ei noch nicht hat. Der Umweg heisst Brücke: ein Programm auf einem eigenen Matrix-Server, das dein Konto dort anmeldet und die Chats nach Matrix trägt. Ist sie eingerichtet, erscheint sie oben bei Matrix. Erst wenn du sie dort bestätigst, zeigt das Ei das Zeichen des echten Dienstes."); Text("Dafür brauchst du einen eigenen Matrix-Server und darauf je Dienst eine Brücke, zum Beispiel von mautrix. Die Räume der Brücke müssen unverschlüsselt sein, damit das Ei sie lesen kann.")
            Label("Die Brücke liest alle Nachrichten mit. Betreibe sie selbst oder nur bei jemandem, dem du ganz vertraust.", systemImage: "eye"); Label("WhatsApp und Telegram sperren Konten, die ihnen auffallen. Das Risiko trägst du.", systemImage: "exclamationmark.triangle"); Link("Anleitung der mautrix-Brücken", destination: URL(string: "https://docs.mau.fi/bridges/")!)
        } header: { Text("WhatsApp, Signal, Telegram und andere") }
        Section { Text("SMS, RCS und iMessage gehen über die Nachrichten-App des iPhones: Das Ei füllt sie aus, abschicken musst du sie dort. Antworten kommen nur aufs iPhone.") } header: { Text("iPhone") } footer: { Text("Nachrichten bleiben höchstens \(Int(ChatBook.days)) Tage und \(ChatBook.most) je Chat auf diesem iPhone. Das Ei liest nur mit, solange Chat offen ist. Ohne Konto zeigt Chat erfundene Leute.") }
    }.navigationTitle("Chat-Konten").navigationBarTitleDisplayMode(.inline) }
}
private struct ChatLogin: View {
    let egg: Egg, id: String, hint: String, note: String
    @State private var user = ""
    @State private var word = ""
    @State private var host = ""
    @State private var matrix: ChatMatrix.Door?
    @State private var xmpp: ChatXmpp.Door?
    @State private var busy = false
    @State private var bad = ""
    @State private var ask = false
    @State private var turn = 0
    private var account: ChatAccount? { _ = turn; return ChatBook.shared.accounts.first { $0.id == id } }
    var body: some View {
        Section {
            if let a = account {
                LabeledContent("Angemeldet", value: a.name); if let p = a.problem { Text(p).foregroundStyle(.red) }; if let n = (a as? ChatMatrix)?.invites, n > 0 { LabeledContent("Offene Einladungen", value: "\(n)") }; if (a as? ChatXmpp)?.partly == true { Text("Das Archiv deines Servers behält nur Nachrichten deiner Kontakte. Was Unbekannte schreiben, fehlt hier.").foregroundStyle(.secondary) }
                if let m = a as? ChatMatrix { let l = m.bridges(.shared); if !l.isEmpty { ForEach(l, id: \.bot) { x in Toggle(isOn: Binding { x.on } set: { m.trust(x.bot, $0, .shared); turn += 1; egg.dirty = true }) { Text("Brücke " + x.services.map { $0 == ChatService.other.id ? "unbekannt" : ChatService.of($0).name }.joined(separator: ", ")); Text(x.bot).font(.footnote).foregroundStyle(.secondary) } }; Text("Schalte nur deine eigene Brücke ein und vergleiche die Adresse genau. Jemand anders könnte sich als Brücke ausgeben und mitlesen, ohne dass das Ei ihn zeigt.").font(.footnote).foregroundStyle(.secondary) } }
                Button("Abmelden", role: .destructive) { ask = true }.disabled(busy).confirmationDialog("Abmelden und die Nachrichten dieses Kontos von diesem iPhone löschen? Beim Dienst bleiben sie.", isPresented: $ask, titleVisibility: .visible) { Button("Abmelden", role: .destructive) { run { bad = await a.leave(egg) ? "" : "Hier abgemeldet. Der Server hat es nicht bestätigt: Entferne dort das Gerät «Zitro Ei» in einer anderen App." } } }
            } else {
                TextField(hint, text: $user).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress).disabled(busy).onChange(of: user) { host = ""; word = ""; matrix = nil; xmpp = nil; bad = "" }
                if host.isEmpty { Button("Server suchen") { run { if id == "matrix" { let d = try await ChatMatrix.find(user, egg); matrix = d; host = d.host } else { let d = try await ChatXmpp.find(user, egg); xmpp = d; host = d.host } } }.disabled(busy || user.isEmpty || !ChatWeb.open(egg)) }
                else { LabeledContent("Dein Passwort geht an", value: host); SecureField("Passwort", text: $word).textContentType(.password).disabled(busy)
                    Button("Anmelden") { let p = word; word = ""; run { if let matrix { try await ChatMatrix.enter(matrix, p, .shared, egg) } else if let xmpp { try await ChatXmpp.enter(xmpp, p, .shared, egg) }; user = "" } }.disabled(busy || word.isEmpty || !ChatWeb.open(egg)) }
            }
            if busy { ProgressView() }; if !bad.isEmpty { Text(bad).foregroundStyle(.red) }
        } header: { Text(ChatService.of(id).name) } footer: { Text(note) }
    }
    private func run(_ f: @escaping () async throws -> Void) { busy = true; bad = ""; Task { do { try await f() } catch { bad = ChatWeb.word(error) }; busy = false; turn += 1; egg.dirty = true } }
}

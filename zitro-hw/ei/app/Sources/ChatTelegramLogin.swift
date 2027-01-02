import SwiftUI

/// Signing in to Telegram: first the program's own name at Telegram, then the person's number, the code, and the password if there is one. One step at a time, and every step says what happens next.
struct TelegramLogin: View {
    let egg: Egg
    @State private var number = ""
    @State private var hash = ""
    @State private var phone = ""
    @State private var code = ""
    @State private var word = ""
    @State private var busy = false
    @State private var bad = ""
    @State private var ask = false
    @State private var turn = 0
    private var account: ChatTelegram? { _ = turn; return ChatBook.shared.accounts.first { $0.id == "telegram" } as? ChatTelegram }
    private var app: TgApp? { _ = turn; return TgApp.saved }
    private var door: TgDoor? { _ = turn; return TgDoor.open }
    private var free: Bool { !busy && ChatWeb.open(egg) }
    var body: some View {
        Section {
            if let a = account { inside(a) } else if let app { if let d = door { step(d) } else { start(app) } } else { name }
            if busy { ProgressView() }; if !bad.isEmpty { Text(bad).foregroundStyle(.red) }
        } header: { Text("Telegram") } footer: { Text("Inoffiziell: Das Ei nutzt die Schnittstelle von Telegram (Telegram API), gehört aber nicht zu Telegram. Telegram beobachtet Konten in fremden Programmen und kann sie sperren. Geheime Chats gibt es hier nicht. Videos, Sprachnachrichten und Umfragen nennt das Ei nur. Die KI sieht Chats von Telegram nicht, weil Telegram das nicht erlaubt.") }
    }
    @ViewBuilder private func inside(_ a: ChatTelegram) -> some View {
        LabeledContent("Angemeldet", value: a.name); if let p = a.problem { Text(p).foregroundStyle(.red) }
        Toggle(isOn: Binding { _ = turn; return ChatTelegram.tells } set: { ChatTelegram.tells = $0; turn += 1 }) { Text("«Gelesen» und «online» melden"); Text("Aus: Das Ei sendet nichts von selbst. Telegram verlangt in seinen Regeln, dass es an ist.").font(.footnote).foregroundStyle(.secondary) }
        Button("Abmelden", role: .destructive) { ask = true }.disabled(busy).confirmationDialog("Abmelden und die Nachrichten dieses Kontos von diesem iPhone löschen? Bei Telegram bleiben sie.", isPresented: $ask, titleVisibility: .visible) { Button("Abmelden", role: .destructive) { run { bad = await a.leave(egg) ? "" : "Hier abgemeldet. Telegram hat es nicht bestätigt: Beende die Sitzung «Zitro Ei» in der Telegram-App unter «Geräte»." } } }
    }
    @ViewBuilder private var name: some View {
        Text("Telegram verlangt von jedem Programm eine eigene Kennung. Du bekommst sie gratis auf my.telegram.org unter «API development tools».").font(.footnote); Link("my.telegram.org öffnen", destination: URL(string: "https://my.telegram.org")!)
        TextField("api_id", text: $number).keyboardType(.numberPad); SecureField("api_hash", text: $hash).textInputAutocapitalization(.never).autocorrectionDisabled()
        Button("Kennung speichern") { if let a = TgApp(number, hash) { TgApp.saved = a; number = ""; hash = ""; bad = "" } else { bad = "Die api_id ist eine Zahl, der api_hash hat 32 Zeichen." }; turn += 1 }.disabled(number.isEmpty || hash.isEmpty)
    }
    @ViewBuilder private func start(_ app: TgApp) -> some View {
        TextField("+41 79 …", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber).disabled(busy); Button("Code schicken") { run { _ = try await TgDoor.begin(phone, app, .shared, egg); phone = "" } }.disabled(!free || phone.isEmpty)
        Button("Kennung löschen", role: .destructive) { TgApp.saved = nil; turn += 1 }.disabled(busy)
    }
    @ViewBuilder private func step(_ d: TgDoor) -> some View {
        switch d.step {
        case .code(let how): Text(how); TextField("Code", text: $code).textContentType(.oneTimeCode).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(busy); Button("Anmelden") { let c = code; code = ""; run { try await d.code(c) } }.disabled(!free || code.isEmpty); Button("Code anders schicken") { run { try await d.again() } }.disabled(!free)
        case .password(let hint): Text("Dein Konto hat noch ein Passwort." + (hint.map { " Dein Hinweis dazu: \($0)" } ?? "")); SecureField("Passwort", text: $word).textContentType(.password).disabled(busy); Button("Anmelden") { let w = word; word = ""; run { try await d.password(w) } }.disabled(!free || word.isEmpty)
        case .done: EmptyView() }
        Button("Abbrechen", role: .cancel) { d.cancel(); code = ""; word = ""; bad = ""; turn += 1 }.disabled(busy)
    }
    private func run(_ f: @escaping () async throws -> Void) { busy = true; bad = ""; Task { do { try await f() } catch { bad = ChatWeb.word(error) }; busy = false; turn += 1; egg.dirty = true } }
}

import SwiftUI
import dnssd

/// Who runs a mailbox, and what one has to know before its password works. Servers from the help pages of the providers, 1 January 2027; the ones marked with «?» only answered when asked, no page names them.
struct MailHost { let name: String, host: String?, domains: [String], mx: [String], hint: String
    static let all = [
        MailHost(name: "Gmail", host: "imap.gmail.com", domains: ["gmail.com", "googlemail.com"], mx: ["google.com", "googlemail.com"], hint: "Google verlangt ein App-Passwort, das normale geht nicht. Schalte im Google-Konto die Bestätigung in zwei Schritten ein und erstelle dort unter «App-Passwörter» eines für das Ei."),
        MailHost(name: "iCloud", host: "imap.mail.me.com", domains: ["icloud.com", "me.com", "mac.com"], mx: ["icloud.com"], hint: "Apple verlangt ein app-spezifisches Passwort, das normale geht nicht. Du erstellst es auf account.apple.com unter «Anmeldung und Sicherheit»."),
        MailHost(name: "GMX", host: "imap.gmx.net", domains: ["gmx.ch", "gmx.net", "gmx.de", "gmx.at", "gmx.li"], mx: ["gmx.net"], hint: "Schalte zuerst auf gmx.ch in den Mail-Einstellungen den Zugriff über IMAP ein. Mit Zwei-Faktor-Anmeldung brauchst du dort ein anwendungsspezifisches Passwort."),
        MailHost(name: "GMX", host: "imap.gmx.com", domains: ["gmx.com", "gmx.us"], mx: [], hint: "Schalte zuerst auf gmx.com in den Mail-Einstellungen den Zugriff über IMAP ein. Mit Zwei-Faktor-Anmeldung brauchst du dort ein anwendungsspezifisches Passwort."),
        MailHost(name: "WEB.DE", host: "imap.web.de", domains: ["web.de"], mx: ["web.de"], hint: "Schalte zuerst auf web.de in den Mail-Einstellungen den Zugriff über IMAP ein. Mit Zwei-Faktor-Anmeldung brauchst du dort ein anwendungsspezifisches Passwort."),
        MailHost(name: "Bluewin", host: "imaps.bluewin.ch", domains: ["bluewin.ch"], mx: ["bluewin.ch"], hint: "Es gilt das Passwort der Mailadresse. Du änderst es in My Swisscom."),
        MailHost(name: "Sunrise", host: "imap.sunrise.ch", domains: ["sunrise.ch"], mx: ["sunrise.ch"], hint: "Es gilt das Passwort der Mailadresse."),
        MailHost(name: "Hispeed", host: "imap.hispeed.ch", domains: ["hispeed.ch"], mx: ["hispeed.ch"], hint: "Es gilt das Passwort der Mailadresse."),                                               // ?
        MailHost(name: "Hostpoint", host: "imap.mail.hostpoint.ch", domains: [], mx: ["hostpoint.ch"], hint: "Es gilt das Passwort der Mailadresse aus dem Control Panel von Hostpoint."),
        MailHost(name: "Infomaniak", host: "mail.infomaniak.com", domains: ["ik.me", "ikmail.com"], mx: ["infomaniak.com", "infomaniak.ch"], hint: "Es gilt ein Passwort der Mailadresse, nicht das deines Infomaniak-Kontos. Du erstellst es in der Verwaltung der Mailadresse."),
        MailHost(name: "Cyon", host: "mail.cyon.ch", domains: [], mx: ["cyon.ch"], hint: "Es gilt das Passwort der Mailadresse. Klappt es nicht, vergleiche den Server mit den Angaben im Konto bei Cyon."),          // ?
        MailHost(name: "Yahoo", host: "imap.mail.yahoo.com", domains: ["yahoo.com", "yahoo.de", "yahoo.fr", "yahoo.it", "yahoo.co.uk", "ymail.com"], mx: ["yahoodns.net"], hint: "Yahoo verlangt ein App-Passwort, das normale geht nicht. Du erstellst es in der Kontosicherheit von Yahoo."),
        MailHost(name: "Posteo", host: "posteo.de", domains: ["posteo.de", "posteo.ch", "posteo.net", "posteo.at"], mx: ["posteo.de"], hint: "Es gilt das Passwort deines Postfachs."),
        MailHost(name: "mailbox.org", host: "imap.mailbox.org", domains: ["mailbox.org"], mx: ["mailbox.org"], hint: "Mit Zwei-Faktor-Anmeldung brauchst du ein Anwendungspasswort aus den Einstellungen von mailbox.org."),
        MailHost(name: "Fastmail", host: "imap.fastmail.com", domains: ["fastmail.com", "fastmail.fm"], mx: ["messagingengine.com"], hint: "Fastmail verlangt ein App-Passwort, das normale geht nicht. Der kleinste Tarif kann kein IMAP."),
        MailHost(name: "Microsoft", host: nil, domains: ["outlook.com", "outlook.de", "outlook.fr", "hotmail.com", "hotmail.ch", "hotmail.de", "hotmail.fr", "live.com", "live.de", "msn.com"], mx: ["outlook.com"], hint: "Das geht nicht: Microsoft (Outlook, Hotmail, Live, Microsoft 365) lässt keine Anmeldung mit Passwort mehr zu, auch nicht mit einem App-Passwort. Die Anmeldung über die Website von Microsoft kann das Ei noch nicht."),
        MailHost(name: "Proton", host: nil, domains: ["proton.me", "protonmail.com", "protonmail.ch", "pm.me"], mx: ["protonmail.ch"], hint: "Das geht nicht: Proton verschlüsselt die Mails so, dass nur die eigenen Programme sie lesen können."),
    ]
    static func domain(_ a: String) -> String? { let p = a.trimmingCharacters(in: .whitespaces).lowercased().split(separator: "@", omittingEmptySubsequences: false); return p.count == 2 && !p[0].isEmpty && p[1].contains(".") && !p[1].hasSuffix(".") && !p[1].hasPrefix(".") ? String(p[1]) : nil }
    static func known(_ domain: String) -> MailHost? { all.first { $0.domains.contains(domain) } }
    /// Who receives the mails of a domain of one's own, by the names of its mail servers.
    static func behind(_ mx: [String]) -> MailHost? { for m in mx { if let h = all.first(where: { $0.mx.contains { m == $0 || m.hasSuffix("." + $0) } }) { return h } }; return nil }
    /// The servers that take mail for a domain, the first choice first. Only the domain is asked for, never the address.
    static func mx(_ domain: String) async -> [String] {
        final class Box: @unchecked Sendable { var l: [(Int, String)] = [], ref: DNSServiceRef?, done: (([String]) -> Void)?; func end() { guard let d = done else { return }; done = nil; if let r = ref { DNSServiceRefDeallocate(r); ref = nil }; d(l.sorted { $0.0 < $1.0 }.map(\.1)) } }
        let b = Box(), q = DispatchQueue(label: "mx")
        return await withCheckedContinuation { c in q.async {
            b.done = { c.resume(returning: $0) }
            let e = DNSServiceQueryRecord(&b.ref, 0, 0, domain, UInt16(kDNSServiceType_MX), UInt16(kDNSServiceClass_IN), { _, flags, _, err, _, _, _, len, data, _, me in
                let b = Unmanaged<Box>.fromOpaque(me!).takeUnretainedValue(); guard err == 0, let data, len > 2 else { b.end(); return }
                let d = [UInt8](UnsafeRawBufferPointer(start: data, count: Int(len))); var i = 2, n: [String] = []; while i < d.count, d[i] > 0, d[i] < 64, i + Int(d[i]) < d.count { n.append(String(decoding: d[(i + 1)...(i + Int(d[i]))], as: UTF8.self)); i += Int(d[i]) + 1 }
                b.l.append((Int(d[0]) << 8 | Int(d[1]), n.joined(separator: ".").lowercased())); if flags & UInt32(kDNSServiceFlagsMoreComing) == 0 { b.end() }
            }, Unmanaged.passUnretained(b).toOpaque())
            guard e == 0, let r = b.ref else { b.end(); return }; DNSServiceSetDispatchQueue(r, q); q.asyncAfter(deadline: .now() + 4) { b.end() }
        } }
    }
}

/// The mailbox of the egg, in the settings of the iPhone.
struct MailSetup: View {
    let egg: Egg
    @State private var address = ""
    @State private var word = ""
    @State private var server = ""
    @State private var who: MailHost?
    @State private var on = MailAccount.now
    @State private var busy = false
    @State private var bad = ""
    @State private var good = ""
    @State private var ask = false
    @State private var pin = ""
    @State private var has = Codes.hasPin
    private var ready: Bool { MailHost.domain(address) != nil && !word.isEmpty && server.contains(".") && !busy && (has || Codes.isPin(pin)) && (who == nil || who?.host != nil) }
    private var choose: some View { SecureField("PIN für das Ei festlegen (4 Ziffern)", text: $pin).keyboardType(.numberPad) }
    var body: some View { Form {
        if let a = on {
            Section { LabeledContent("Adresse", value: a.address); LabeledContent("Server", value: a.host); if !good.isEmpty { Label(good, systemImage: "checkmark.circle").foregroundStyle(.green) }; if !bad.isEmpty { Text(bad).foregroundStyle(.red) }
                Button { test(a, Secret.get(MailAccount.key) ?? "", save: false) } label: { HStack { Text("Verbindung prüfen"); if busy { Spacer(); ProgressView() } } }.disabled(busy); Button("Postfach entfernen", role: .destructive) { ask = true }
                if !has { Text("Ohne PIN bleibt das Postfach auf dem Ei zu. Zum Festlegen braucht es das Passwort des Postfachs."); SecureField("Passwort des Postfachs", text: $word); choose; Button("PIN speichern") { has = Codes.setPin(pin, mail: word); bad = has ? "" : "Das Passwort stimmt nicht."; word = ""; pin = ""; egg.dirty = true }.disabled(word.isEmpty || !Codes.isPin(pin)) }
            } header: { Text("Postfach") } footer: { Text("Auf dem Ei öffnet sich das Postfach mit der PIN der 2FA-Codes. Das Ei liest nur: Es sendet, löscht und verschiebt nichts und markiert nichts als gelesen. Mails bleiben im Arbeitsspeicher und werden nicht gespeichert.") }
        } else {
            Section { TextField("Adresse", text: $address, prompt: Text(verbatim: "name@example.com")).keyboardType(.emailAddress).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityLabel("Adresse"); SecureField("Passwort", text: $word).textContentType(.password)
                TextField("Server", text: $server).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                if let w = who { Label(w.hint, systemImage: w.host == nil ? "xmark.octagon" : "info.circle").font(.callout).foregroundStyle(w.host == nil ? Color.red : .secondary) }
                if !has { choose }
                Button { test(MailAccount(address: address.trimmingCharacters(in: .whitespaces), host: server.trimmingCharacters(in: .whitespaces).lowercased()), word, save: true) } label: { HStack { Text("Prüfen und speichern"); if busy { Spacer(); ProgressView() } } }.disabled(!ready); if !bad.isEmpty { Text(bad).foregroundStyle(.red) }
            } header: { Text("Postfach") } footer: { Text("Auf dem Ei öffnet sich das Postfach mit der PIN der 2FA-Codes. Den Server schlägt die App aus der Adresse vor. Die Verbindung ist immer verschlüsselt (IMAP über TLS, Port 993), ein ungültiges Zertifikat wird abgelehnt. Das Passwort liegt nur im Schlüsselbund dieses iPhones. Das Ei liest nur: Es sendet, löscht und verschiebt nichts und markiert nichts als gelesen.") }
        }
        Section { Text("Bilder aus dem Netz lädt das Ei nie, damit niemand sieht, dass du eine Mail liest. Links öffnen sich erst, wenn du sie antippst, und zeigen vorher, wohin sie führen. An die KI geht eine Mail nur, wenn du nach ihr fragst.").font(.callout).foregroundStyle(.secondary) } header: { Text("Gut zu wissen") }
    }.navigationTitle("Mail").navigationBarTitleDisplayMode(.inline)
        .task(id: address) { await look() }.onDisappear { word = ""; pin = "" }.onAppear { has = Codes.hasPin }
        .confirmationDialog("Postfach von diesem iPhone entfernen? Das Passwort und alle geladenen Mails werden gelöscht. Im Postfach selbst ändert sich nichts.", isPresented: $ask, titleVisibility: .visible) { Button("Entfernen", role: .destructive) { MailBox.remove(); on = nil; good = ""; bad = ""; egg.home() } } }
    /// Half a second after the last letter: who runs this mailbox?
    private func look() async {
        guard on == nil, let d = MailHost.domain(address) else { who = nil; return }; try? await Task.sleep(for: .milliseconds(600)); if Task.isCancelled { return }
        if let h = MailHost.known(d) { who = h; server = h.host ?? ""; return }; let m = await MailHost.mx(d); if Task.isCancelled { return }; who = MailHost.behind(m); server = who.map { $0.host ?? "" } ?? "mail.\(d)" }
    private func test(_ a: MailAccount, _ pass: String, save: Bool) {
        busy = true; bad = ""; good = ""; Task { do { let (user, n) = try await Self.check(a, pass); var a = a; a.user = user; if save { if !Codes.hasPin { guard Codes.setPin(pin) else { bad = "Leg zuerst eine PIN mit 4 Ziffern fest."; busy = false; return } }; has = true; pin = ""; Secret.set(MailAccount.key, pass); MailAccount.now = a; MailBox.now = nil; word = ""; on = a; egg.dirty = true }; good = n.map { "Verbunden, \($0) ungelesen" } ?? "Verbunden" }
            catch { let t = error as? MailTrouble ?? .offline; bad = t.localizedDescription + (t == .login && who?.host != nil && save ? ". Beachte den Hinweis oben." : t == .offline ? ". Stimmt der Server?" : ".") }; busy = false } }
    /// Logs in and opens the inbox for reading. Apple wants the name before the @ in most cases and the whole address in the others.
    static func check(_ a: MailAccount, _ pass: String) async throws -> (String?, Int?) {
        let short = a.name == "imap.mail.me.com" ? a.address.split(separator: "@").first.map(String.init) : nil, users = short == nil ? [nil] : [short, nil]
        for (k, u) in users.enumerated() { let i = Imap(a.name, a.port); do { try await i.open(u ?? a.address, pass); let n = try await i.inbox(); await i.hang(); return (u, n) } catch { await i.hang(); if k == users.count - 1 || error as? MailTrouble != .login { throw error } } }; throw MailTrouble.login
    }
}

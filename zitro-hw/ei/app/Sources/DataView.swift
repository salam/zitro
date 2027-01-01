import SwiftUI
import PhotosUI
import ContactsUI
import UniformTypeIdentifiers
import VisionKit
import AVFoundation

/// Everything that comes into the egg from outside.
struct DataView: View {
    let egg: Egg
    @State private var files = false
    @State private var contacts = false
    @State private var photo: PhotosPickerItem?
    @State private var result = ""
    @State private var bad = false
    @State private var busy = false
    @State private var board = Mati.join
    @State private var url = Mati.origin
    @State private var word = ""
    @State private var name = Store.get("matiName", "")
    @State private var food = Secret.get("foodallyKey") ?? ""
    @State private var frog = Secret.get("eventfrogKey") ?? ""
    @State private var clear = false
    var body: some View { Form {
        Section { Button { files = true } label: { Label("Datei holen", systemImage: "folder") }; PhotosPicker(selection: $photo, matching: .images) { Label("Bild mit Code holen", systemImage: "qrcode") }
            Scanner { egg.dirty = true }
            PasteButton(payloadType: String.self) { l in done { try Importer.take(text: l.joined(separator: "\n")) } }
            if busy { ProgressView() } else if !result.isEmpty { Text(result).foregroundStyle(bad ? .red : .green) }
        } header: { Text("Import") } footer: { Text("Bankauszug (camt.053, MT940, CSV), Buch (EPUB, TXT), Ticket (Wallet, PDF, Bild), Podcasts (OPML), Kontakte (VCF), 2FA-Codes (QR-Code, Google Authenticator, 2FAS, Aegis), Preise (CSV mit Produkt;Laden;Preis). Alles bleibt auf diesem iPhone.") }
        Section { Button { contacts = true } label: { Label("Kontakte auswählen", systemImage: "person.crop.circle") }; Button { wait { try await Importer.reminders() } } label: { Label("Offene Erinnerungen holen", systemImage: "checklist") } } header: { Text("Vom iPhone") } footer: { Text("Termine und Musik liest das Ei direkt vom iPhone.") }
        Section { LabeledContent("Echte Preise", value: "\(Food.real.count)"); Button { wait { "\(try await Food.refresh(egg)) Preise geladen" } } label: { Label("Schweizer Preise laden", systemImage: "arrow.down.circle") }; SecureField("FoodAlly-Schlüssel für Aktionen", text: $food).onSubmit { Secret.set("foodallyKey", food.isEmpty ? nil : food); egg.state += 1 } } header: { Text("Einkaufen") } footer: { Text("Ladenpreise: FoodAlly, einmal am Tag, höchstens 100 Produkte. Dazu Open Prices und Open Food Facts (Lizenz ODbL), von Freiwilligen erfasst. Der Schlüssel öffnet nur die Aktionen und bleibt im Schlüsselbund.") }
        Section { TextField("river-canvas-amber", text: $board).textInputAutocapitalization(.never).autocorrectionDisabled(); SecureField("Passwort, falls gesperrt", text: $word); TextField("Dein Name am Board", text: $name); TextField("Adresse", text: $url).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Verbinden") { let c = board.lowercased().trimmingCharacters(in: .whitespaces).split { " -/".contains($0) }.suffix(3).joined(separator: "-"); Mati.origin = url; Mati.me = name.trimmingCharacters(in: .whitespaces); if !word.isEmpty { Secret.set(Mati.key(c, url), word); word = "" }; MatiLive.shared?.stop(); MatiLive.shared = nil; Mati.go(c, egg); board = c; result = ""; egg.state += 1 }.disabled(board.isEmpty); if !Mati.join.isEmpty { if let u = URL(string: "\(Mati.origin)/r/\(Mati.join)") { ShareLink("Board teilen", item: u) }; Button("Board schliessen") { Mati.join = ""; _ = MatiLive.now(egg); board = ""; egg.state += 1 } }
            ForEach(Mati.boards.filter { $0.code != Mati.join || $0.origin != Mati.origin }, id: \.key) { b in Button(b.code) { board = b.code; url = b.origin; Mati.go(b.code, at: b.origin, egg); egg.state += 1 }.swipeActions { Button("Vergessen", role: .destructive) { Mati.forget(b.code, at: b.origin); egg.state += 1 } } }
        } header: { Text("MATI-Board") } footer: { Text("Drei Wörter eines Boards, oder oben dessen QR-Code scannen. Ein neues Board legst du auf dem Ei an. MATI vergisst ein Board, wenn es niemand offen hat; das Ei behält eine Kopie der Notizen.") }
        Section { SecureField("Eventfrog-Schlüssel", text: $frog).onSubmit { Secret.set("eventfrogKey", frog.isEmpty ? nil : frog.trimmingCharacters(in: .whitespaces)); egg.state += 1 } } header: { Text("Anlässe") } footer: { Text("Ohne Schlüssel kennt das Ei vor allem Konzerte und Clubs. Mit einem eigenen, kostenlosen Schlüssel aus deinem Eventfrog-Konto kommen Anlässe aller Art dazu.") }
        Section("Bank") { LabeledContent("Buchungen", value: "\(Bank.tx.count)"); if !Bank.tx.isEmpty { Button("Buchungen löschen", role: .destructive) { clear = true } } }
    }.navigationTitle("Daten").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $files, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in done { try r.get().map { try Importer.take($0) }.joined(separator: ", ") } }
        .onChange(of: photo) { _, p in guard let p else { return }; photo = nil; wait { guard let d = try await p.loadTransferable(type: Data.self) else { throw Importer.Bad("Das Bild lässt sich nicht lesen.") }; return try Importer.take(d, "") } }
        .sheet(isPresented: $contacts) { People { n in result = Importer.people(n); bad = false }.ignoresSafeArea() }
        .confirmationDialog("Alle Buchungen von diesem iPhone löschen?", isPresented: $clear, titleVisibility: .visible) { Button("Löschen", role: .destructive) { Bank.tx = []; result = "Buchungen gelöscht" } } }
    private func done(_ f: () throws -> String) { do { result = try f(); bad = false } catch { result = error.localizedDescription; bad = true }; egg.dirty = true }
    private func wait(_ f: @escaping () async throws -> String) { busy = true; Task { do { result = try await f(); bad = false } catch { result = error.localizedDescription; bad = true }; busy = false; egg.dirty = true } }
}
/// The picker of iOS: the app only gets the names that are chosen.
struct People: UIViewControllerRepresentable {
    let done: ([String]) -> Void
    func makeCoordinator() -> Pick { Pick(done) }
    func makeUIViewController(context: Context) -> CNContactPickerViewController { let c = CNContactPickerViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: CNContactPickerViewController, context: Context) {}
    final class Pick: NSObject, CNContactPickerDelegate { let done: ([String]) -> Void; init(_ d: @escaping ([String]) -> Void) { done = d }
        func contactPicker(_ p: CNContactPickerViewController, didSelect c: [CNContact]) { done(c.map { $0.givenName.isEmpty ? $0.familyName.isEmpty ? $0.organizationName : $0.familyName : $0.givenName }) } }
}

/// Reads QR codes with the camera of the iPhone; the egg has none. It stays open, so that several accounts go in one after the other.
struct Scanner: View {
    let changed: () -> Void, take: @MainActor (String) throws -> String
    init(take: @escaping @MainActor (String) throws -> String = { try Importer.take(text: $0) }, changed: @escaping () -> Void) { self.take = take; self.changed = changed }
    @State private var on = false
    @State private var text = ""
    @State private var bad = false
    @State private var denied = false
    var body: some View {
        if DataScannerViewController.isSupported {
            Button { Task { if await AVCaptureDevice.requestAccess(for: .video) { text = ""; on = true } else { denied = true } } } label: { Label("QR-Code scannen", systemImage: "qrcode.viewfinder") }
                .alert("Die Kamera ist gesperrt. Erlaube sie in den iOS-Einstellungen unter «Zitro Ei».", isPresented: $denied) { Button("OK") {} }
                .sheet(isPresented: $on) { NavigationStack { Lens(failed: { text = "Die Kamera startet nicht. Nimm «Bild mit Code holen» oder tippe den Schlüssel ein."; bad = true }) { s in do { text = try take(s); bad = false } catch { text = error.localizedDescription; bad = true }; changed() }.ignoresSafeArea()
                    .overlay(alignment: .bottom) { Text(text.isEmpty ? "Halte die Kamera auf den QR-Code." : text).foregroundStyle(bad ? .red : .primary).padding().background(.regularMaterial, in: .capsule).padding(.bottom, 30) }
                    .navigationTitle("QR-Code").navigationBarTitleDisplayMode(.inline).toolbar { Button("Fertig") { on = false } } } }
        }
    }
    private struct Lens: UIViewControllerRepresentable {
        let failed: () -> Void, found: (String) -> Void
        func makeCoordinator() -> Eye { Eye(found) }
        func makeUIViewController(context: Context) -> DataScannerViewController { let c = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .accurate, isHighlightingEnabled: true); c.delegate = context.coordinator; return c }
        func updateUIViewController(_ c: DataScannerViewController, context: Context) { if !c.isScanning { do { try c.startScanning() } catch { let f = failed, e = context.coordinator; if !e.told { e.told = true; Task { f() } } } } }
        static func dismantleUIViewController(_ c: DataScannerViewController, coordinator: Eye) { c.stopScanning() }
        final class Eye: NSObject, DataScannerViewControllerDelegate { let found: (String) -> Void; var told = false; private var last = ""; init(_ f: @escaping (String) -> Void) { found = f }
            func dataScanner(_ s: DataScannerViewController, didAdd l: [RecognizedItem], allItems: [RecognizedItem]) { for case .barcode(let b) in l { if let t = b.payloadStringValue, t != last { last = t; found(t) } } } }
    }
}

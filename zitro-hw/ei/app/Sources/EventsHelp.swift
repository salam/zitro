import EventKit
import SafariServices

/// Writes an event into the calendar of the iPhone and takes it out again. Behind closures, so that tests and examples never touch a real calendar.
@MainActor struct EventPlanner {
    enum Trouble: LocalizedError { case denied, none, foreign; var errorDescription: String? { switch self { case .denied: "Kalender nicht erlaubt"; case .none: "Kein Kalender da"; case .foreign: "Den Eintrag habe nicht ich gemacht" } } }
    /// Stands in the notes of every entry the egg wrote; only such an entry may be deleted.
    static let sign = "Eingetragen vom Zitro-Ei."
    /// The identifier of an entry, and whether it was there before.
    var add: (Happening) async throws -> (String, Bool)
    var there: (String) -> Bool
    /// Refuses whatever the egg did not write itself.
    var remove: (String) throws -> Void

    /// Nobody knows the end of most events: two hours then, and the note in the entry says so.
    static func times(_ e: Happening) -> (Date, Date) { (e.start, e.end ?? e.start.addingTimeInterval(7200)) }
    static func note(_ e: Happening) -> String { [e.timed ? nil : "Zeit nicht angegeben.", e.timed && e.end == nil ? "Ende geschätzt." : nil, e.price.map { "Preis: \($0)." }, "Quelle: \(EventSource.named(e.source)?.name ?? "Zitro").", sign].compactMap { $0 }.joined(separator: " ") }
    static func place(_ e: Happening) -> String { [e.place, [e.zip, e.town].filter { !$0.isEmpty }.joined(separator: " ")].filter { !$0.isEmpty }.joined(separator: ", ") }

    static let real = EventPlanner(add: { e in
        guard (try? await Agenda.db.requestFullAccessToEvents()) == true else { throw Trouble.denied }
        let db = Agenda.db, c = Calendar.current, d = c.startOfDay(for: e.start)
        // the same title on the same day is the same event, whoever wrote it there
        if let old = db.events(matching: db.predicateForEvents(withStart: d, end: c.date(byAdding: .day, value: 1, to: d)!, calendars: nil)).first(where: { $0.title == e.title }) { return (old.eventIdentifier, true) }
        guard let k = db.defaultCalendarForNewEvents else { throw Trouble.none }
        let x = EKEvent(eventStore: db); x.calendar = k; x.title = e.title; (x.startDate, x.endDate) = times(e); x.isAllDay = !e.timed; if x.isAllDay { x.endDate = x.startDate }
        x.location = place(e); x.url = URL(string: e.link); x.notes = note(e); try db.save(x, span: .thisEvent, commit: true); return (x.eventIdentifier, false)
    }, there: { EKEventStore.authorizationStatus(for: .event) != .fullAccess || Agenda.db.event(withIdentifier: $0) != nil },
       remove: { if let x = Agenda.db.event(withIdentifier: $0) { guard x.notes?.contains(sign) == true else { throw Trouble.foreign }; try Agenda.db.remove(x, span: .thisEvent, commit: true) } })
    /// A calendar on paper; `others`: what somebody else wrote there.
    static func pretend(_ others: [Happening] = []) -> EventPlanner {
        final class Box { var l: [String: Happening] = [:] }; let b = Box(); for o in others { b.l["fremd-\(o.id)"] = o }
        return EventPlanner(add: { e in if let o = b.l.first(where: { $0.value.name == e.name && Calendar.current.isDate($0.value.start, inSameDayAs: e.start) }) { return (o.key, true) }; let k = "k\(b.l.count)-\(e.id)"; b.l[k] = e; return (k, false) }, there: { b.l[$0] != nil }, remove: { if $0.hasPrefix("fremd-") { throw Trouble.foreign }; b.l[$0] = nil })
    }
}

/// The seller's own page, with Apple Pay and the cards of the iPhone. The program sees nothing of it, only that it was closed.
@MainActor final class EventCheckout: NSObject, SFSafariViewControllerDelegate {
    private static var now: EventCheckout?
    private let done: () -> Void
    private init(_ d: @escaping () -> Void) { done = d }
    static func open(_ u: URL, _ done: @escaping () -> Void) -> Bool {
        guard now == nil, u.scheme?.lowercased() == "https", var v = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow?.rootViewController }).first else { return false }
        while let p = v.presentedViewController { v = p }
        // over the full screen: then the only way out is «Fertig», and that is always reported
        let s = SFSafariViewController(url: u), c = EventCheckout(done); s.delegate = c; s.dismissButtonStyle = .done; s.modalPresentationStyle = .fullScreen; now = c; v.present(s, animated: true); return true
    }
    func safariViewControllerDidFinish(_ c: SFSafariViewController) { Self.now = nil; done() }
}

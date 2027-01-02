import UIKit

// ---------------------------------------------------------------- whose mark a chat bears
/// Two letters on a colour of our own: nobody's logo, and told apart also by those who do not see colours.
struct ChatService: Equatable {
    let id, name, sign: String, color: UIColor
    /// What the egg speaks itself. Everything else can only come in over a bridge, on a Matrix server.
    static let direct: Set<String> = ["matrix", "xmpp", "telegram", "rcs", "sms", "phone"]
    /// The ids behind the first five are those the mautrix bridges write into a room, without the «go» that some of them carry at the end.
    static let all = [
        ChatService(id: "matrix", name: "Matrix", sign: "Ma", color: rgb(0, 118, 98)), ChatService(id: "xmpp", name: "XMPP", sign: "Xm", color: rgb(128, 78, 176)), ChatService(id: "rcs", name: "RCS", sign: "Rc", color: rgb(40, 102, 190)),
        ChatService(id: "sms", name: "SMS", sign: "Sm", color: rgb(104, 104, 108)), ChatService(id: "phone", name: "iPhone", sign: "iP", color: rgb(70, 92, 122)),
        ChatService(id: "whatsapp", name: "WhatsApp", sign: "Wa", color: rgb(30, 130, 62)), ChatService(id: "signal", name: "Signal", sign: "Si", color: rgb(66, 84, 204)), ChatService(id: "telegram", name: "Telegram", sign: "Te", color: rgb(20, 122, 172)),
        ChatService(id: "facebook", name: "Messenger", sign: "Me", color: rgb(150, 60, 190)), ChatService(id: "instagram", name: "Instagram", sign: "In", color: rgb(190, 50, 110)), ChatService(id: "discord", name: "Discord", sign: "Di", color: rgb(88, 88, 190)),
        ChatService(id: "slack", name: "Slack", sign: "Sl", color: rgb(112, 46, 104)), ChatService(id: "gmessages", name: "Google Messages", sign: "Go", color: rgb(40, 102, 190)), ChatService(id: "linkedin", name: "LinkedIn", sign: "Li", color: rgb(20, 96, 160)),
        ChatService(id: "twitter", name: "X", sign: "X", color: rgb(84, 84, 88)), ChatService(id: "bluesky", name: "Bluesky", sign: "Bl", color: rgb(20, 110, 200)), ChatService(id: "irc", name: "IRC", sign: "Ir", color: rgb(120, 96, 40)), ChatService(id: "zulip", name: "Zulip", sign: "Zu", color: rgb(70, 90, 170)),
    ]
    /// A bridge this list does not know.
    static let other = ChatService(id: "bridge", name: "Brücke", sign: "Br", color: rgb(150, 84, 30))
    static func of(_ id: String?) -> ChatService { all.first { $0.id == id } ?? other }
    /// From the name a bridge gives its service; only known ones have a name here, because a made-up one could say anything.
    static func bridged(_ protocol: String) -> String { let p = `protocol`.lowercased(), q = p.hasSuffix("go") ? String(p.dropLast(2)) : p; return all.first { $0.id == q && $0.id != "phone" && $0.id != "matrix" }?.id ?? other.id }
    /// Bridges often write the service behind the name; the mark already says it.
    static func plain(_ name: String) -> String {
        guard name.hasSuffix(")"), let o = name.lastIndex(of: "("), o > name.startIndex else { return name }; let x = name[name.index(after: o)...].dropLast().lowercased()
        return all.contains { $0.name.lowercased() == x || $0.id == x } || x == "wa" || x == "tg" ? name[..<o].trimmingCharacters(in: .whitespaces) : name
    }
}

// ---------------------------------------------------------------- accounts
/// A real service with an account of the person. It listens only while «Chat» is open, and it writes into the book by itself.
@MainActor protocol ChatAccount: ChatCarrier {
    var id: String { get }
    /// One's own address.
    var name: String { get }
    /// What keeps it from working now, in words.
    var problem: String? { get }
    /// True once it has asked since it was started, with or without success.
    var fresh: Bool { get }
    func start(_ b: ChatBook, _ egg: Egg)
    func stop()
    /// The address of the chat that is open, or nothing. Asked at every beat.
    func look(at room: String?)
    /// The reactions that this service allows.
    var signs: [String] { get }
    /// Forgets the key at once, then tells the server; false if the server did not confirm.
    func leave(_ egg: Egg) async -> Bool
    func fetch(_ f: ChatFile, _ egg: Egg, _ progress: (Double) -> Void) async throws -> Data
}
extension ChatAccount {
    func look(at room: String?) {}
    var signs: [String] { Messenger.signs }
    func fetch(_ f: ChatFile, _ egg: Egg, _ progress: (Double) -> Void) async throws -> Data { throw ChatError.unable }
}
@MainActor enum ChatAccounts {
    static func saved() -> [ChatAccount] { [ChatMatrix.saved as ChatAccount?, ChatXmpp.saved, ChatTelegram.saved].compactMap { $0 } }
}

// ---------------------------------------------------------------- the net, for keys and passwords
struct ChatReply { let code: Int, data: Data
    var json: [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] } }
/// Requests that carry a key: encrypted only, never to another address than the one that was shown, nothing kept, and cut off when too much comes.
enum ChatWeb {
    private static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.urlCache = nil; c.httpCookieStorage = nil; c.httpShouldSetCookies = false; c.urlCredentialStorage = nil; c.requestCachePolicy = .reloadIgnoringLocalCacheData; c.timeoutIntervalForResource = 300; return URLSession(configuration: c) }()
    /// Asked before each request and after each answer.
    @MainActor static func open(_ egg: Egg) -> Bool { !(egg.guardian.on && egg.guardian.calls) && !egg.guardian.closed() }
    /// Plain http only for the little servers of the tests, on this very machine.
    static func safe(_ u: URL, _ kind: String = "http") -> Bool {
        guard let h = u.host, !h.isEmpty, u.user == nil, u.password == nil else { return false }; if u.scheme?.lowercased() == kind + "s" { return true }
        #if DEBUG
        return Self.testing && u.scheme == kind && h == "127.0.0.1"
        #else
        return false
        #endif
    }
    nonisolated(unsafe) static var testing = false
    /// The first part of all addresses of a server; what it says about itself is taken only in this form.
    static func base(_ s: String) -> URL? { guard s.utf8.count < 300, let u = URL(string: s), safe(u), u.query == nil, u.fragment == nil else { return nil }; return URL(string: s.hasSuffix("/") ? String(s.dropLast()) : s) }
    static func front(_ server: String) -> String { testing && server.hasPrefix("127.0.0.1:") ? "http://" + server : "https://" + server }
    /// Ids come from outside: everything but letters, numbers and four signs is written as a number, so that no id can turn into another path.
    static func code(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: free) ?? "" }
    private static let free = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// For requests that were only a question.
    static func word(_ e: Error) -> String { switch e { case ChatError.unclear, ChatError.failed: "Der Server antwortet nicht"; case let e as LocalizedError: e.errorDescription ?? "Geht nicht"; default: "Geht nicht" } }
    /// For the one line above the list.
    static func brief(_ e: Error) -> String { switch e { case ChatError.unclear, ChatError.failed: "keine Antwort"; default: word(e) } }
    /// Throws `offline` if nothing can have left, `unclear` if it may have. What comes back is not yet paid for.
    @MainActor static func ask(_ egg: Egg, _ method: String, _ url: String, _ body: [String: Any]? = nil, key: String? = nil, most: Int = 200_000, timeout: Double = 20, follows: Bool = false) async throws -> ChatReply {
        guard let u = URL(string: url), safe(u) else { throw ChatError.bad("Keine sichere Adresse") }; guard open(egg) else { throw ChatError.barred }
        var r = URLRequest(url: u, timeoutInterval: timeout); r.httpMethod = method; r.setValue("ZitroEi/0.1", forHTTPHeaderField: "User-Agent"); if let key { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body); r.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        try await egg.net.connect(u.host ?? ""); try await egg.net.pay(300 + (r.httpBody?.count ?? 0)); guard open(egg) else { throw ChatError.barred }; try Task.checkCancellation()
        let take = Taker(most, follows), task = session.dataTask(with: r); task.delegate = take
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { take.done = $0; task.resume() } } onCancel: { task.cancel() }
    }
    private final class Taker: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let most: Int, follows: Bool; var done: CheckedContinuation<ChatReply, Error>?, have = Data(), code = 0, big = false
        init(_ m: Int, _ f: Bool) { most = m; follows = f }
        /// Refused, the redirect itself is the answer. Followed, a key still stays with the server it belongs to.
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection h: HTTPURLResponse, newRequest r: URLRequest) async -> URLRequest? {
            guard follows, let u = r.url, ChatWeb.safe(u) else { return nil }; var r = r; if let o = task.originalRequest?.url, o.scheme != u.scheme || o.host != u.host || o.port != u.port { r.setValue(nil, forHTTPHeaderField: "Authorization") }; return r }
        func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive r: URLResponse) async -> URLSession.ResponseDisposition { code = (r as? HTTPURLResponse)?.statusCode ?? 0; if r.expectedContentLength > Int64(most) { big = true; return .cancel }; return .allow }
        func urlSession(_ s: URLSession, dataTask t: URLSessionDataTask, didReceive d: Data) { if have.count + d.count > most { big = true; t.cancel() } else { have.append(d) } }
        func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError e: Error?) {
            let d = done; done = nil; guard let e else { d?.resume(returning: ChatReply(code: code, data: have)); return }; if big { d?.resume(throwing: ChatError.large); return }
            let c = (e as? URLError)?.code; if c == .cancelled { d?.resume(throwing: CancellationError()) } else { d?.resume(throwing: [.notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot].contains(c) ? EggError.offline : ChatError.unclear) }
        }
    }
}
/// Reads what a server sent without believing any of it: a wrong kind is the same as nothing.
enum ChatJson {
    static func dict(_ x: Any?) -> [String: Any] { x as? [String: Any] ?? [:] }
    static func list(_ x: Any?, _ most: Int = 2000) -> [[String: Any]] { (x as? [Any] ?? []).prefix(most).compactMap { $0 as? [String: Any] } }
    static func text(_ x: Any?, _ most: Int = 255) -> String? { guard let s = x as? String, !s.isEmpty, s.utf8.count <= most else { return nil }; return s }
    /// Between limits also if it is negative, huge or a fraction.
    static func int(_ x: Any?, _ r: ClosedRange<Int>) -> Int? { guard let d = (x as? NSNumber)?.doubleValue, d.isFinite else { return nil }; return Int(min(Double(r.upperBound), max(Double(r.lowerBound), d))) }
    /// A time in milliseconds; never later than now, or a message could stay on top for years.
    static func time(_ x: Any?) -> Date { let n = Date(); guard let d = (x as? NSNumber)?.doubleValue, d.isFinite, d > 0 else { return n }; return min(n, Date(timeIntervalSince1970: d / 1000)) }
}

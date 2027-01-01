import AuthenticationServices
import CryptoKit
import Network
import UIKit

/// What opens one service, as it lies in the Keychain: the token, and what is needed to renew it. Bound to the address of the service and to the login server that gave it out.
struct McpKey: Codable, Equatable {
    var url: String, token: String? = nil, refresh: String? = nil, end: Date? = nil, byHand = false
    var issuer: String?, tokens: String?, revoke: String?, resource: String?, scopes: [String]?
    var client: String?, secret: String?, back: String?          // the number of this app at the login server, and the address it registered for the way back
}
/// Login as revision 2026-07-28 asks for it: OAuth 2.1 with PKCE, metadata of the service (RFC 9728) and of the login server (RFC 8414 or OpenID), resource indicators (RFC 8707) and the check of the issuer (RFC 9207).
@MainActor enum McpAuth {
    private static func slot(_ s: McpService) -> String { "mcp-\(s.id.uuidString)" }
    private static func key(_ s: McpService) -> McpKey? { guard let t = Secret.get(slot(s)), let k = try? JSONDecoder().decode(McpKey.self, from: Data(t.utf8)), k.url == s.url else { return nil }; return k }
    /// Saves only if nothing happened meanwhile: the service is still there with the same address, and its key is still the one this run began with. Otherwise what came is thrown away.
    private static func swap(_ old: McpKey?, _ new: McpKey, _ s: McpService) -> Bool { guard !Task.isCancelled, McpHub.all.contains(where: { $0.id == s.id && $0.url == s.url }), key(s) == old else { return false }; save(new, s); return true }
    private static func save(_ k: McpKey?, _ s: McpService) { Secret.set(slot(s), k.flatMap { try? JSONEncoder().encode($0) }.map { String(decoding: $0, as: UTF8.self) }) }
    static func has(_ s: McpService) -> Bool { key(s)?.token != nil }
    static func byHand(_ s: McpService) -> Bool { key(s)?.byHand ?? false }
    static func issuer(_ s: McpService) -> String? { key(s).flatMap { $0.token == nil ? nil : $0.issuer } }
    static func now(_ s: McpService) -> String? { key(s)?.token }
    static func keep(_ token: String, for s: McpService) { halt(s); let t = token.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, t.utf8.count < 8000, t.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }) else { return }; save(McpKey(url: s.url, token: t, byHand: true), s) }
    /// Out of the Keychain first; then the login server is asked to forget it too, if it offers that.
    static func delete(_ s: McpService, _ e: Egg) {
        let k = key(s); save(nil, s); halt(s)
        if let k, let r = k.revoke, let t = k.refresh ?? k.token, let u = URL(string: r), (try? McpHub.gate(e)) != nil { var f = ["token": t, "token_type_hint": k.refresh == nil ? "access_token" : "refresh_token"]; let q = form(u, &f, k.client ?? "", k.secret); Task { _ = try? await send(q, e) } }
    }

    // ---- the token in use
    private static var busy: [UUID: (UUID, Task<Bool, Error>)] = [:], logins: [UUID: (UUID, Task<Void, Error>)] = [:]
    /// Ends a running login and a running renewal of this service.
    static func halt(_ s: McpService) { busy.removeValue(forKey: s.id)?.1.cancel(); logins.removeValue(forKey: s.id)?.1.cancel() }
    /// The only way from here into the net: the child protection and the switched-off net are asked before every single request.
    private static func send(_ r: URLRequest, _ e: Egg) async throws -> (Data, HTTPURLResponse) { try McpHub.gate(e); guard let u = r.url, McpHub.safe(u.scheme, u.host) else { throw McpTrouble.address("Nur Adressen mit https gehen.") }; try await e.net.connect(u.host ?? ""); try McpHub.gate(e); let a = try await McpPost.whole(r); try await e.net.pay(a.0.count + 700); return a }
    /// The token for the next request, renewed shortly before it runs out.
    static func token(_ s: McpService, _ e: Egg) async throws -> String? { guard let k = key(s) else { return nil }; if let end = k.end, end.timeIntervalSinceNow < 30, k.refresh != nil { _ = try await renew(s, e, k.token) }; return now(s) }
    /// False: only a new login helps. Two requests at once share one renewal, because a refresh token works only once.
    static func renew(_ s: McpService, _ e: Egg, _ used: String?) async throws -> Bool {
        try McpHub.gate(e); if let b = busy[s.id] { return try await b.1.value }; guard let k = key(s) else { return false }; if let t = k.token, t != used { return true }
        guard let r = k.refresh, let to = k.tokens, let u = URL(string: to), let c = k.client else { return false }
        let me = UUID(), t = Task { @MainActor () throws -> Bool in
            defer { if busy[s.id]?.0 == me { busy[s.id] = nil } }; var f = ["grant_type": "refresh_token", "refresh_token": r]; f["resource"] = k.resource; let (d, h) = try await send(form(u, &f, c, k.secret), e); try Task.checkCancellation()
            guard h.statusCode == 200, let j = Js.parse(d), let n = take(j, k) else { if (400..<500).contains(h.statusCode), h.statusCode != 408, h.statusCode != 429 { var o = k; o.token = nil; o.refresh = nil; o.end = nil; _ = swap(k, o, s); return false }; throw McpTrouble.auth("Der Login-Server antwortet gerade nicht.") }
            return swap(k, n, s) }
        busy[s.id] = (me, t); return try await t.value
    }
    private static func take(_ j: Js, _ k: McpKey) -> McpKey? {
        guard let t = j["access_token"]?.string, !t.isEmpty, t.unicodeScalars.allSatisfy({ (0x21...0x7E).contains($0.value) }), (j["token_type"]?.string ?? "bearer").lowercased() == "bearer" else { return nil }
        var n = k; n.token = t; n.refresh = j["refresh_token"]?.string ?? k.refresh; n.end = j["expires_in"]?.double.map { Date().addingTimeInterval(min(max($0, 0), 1e8)) }; n.byHand = false; if let g = j["scope"]?.string { n.scopes = g.split(separator: " ").map(String.init) }; return n
    }
    /// Everything in the body, nothing in the address.
    private static func form(_ u: URL, _ f: inout [String: String], _ client: String, _ secret: String?) -> URLRequest {
        f["client_id"] = client; if let secret { f["client_secret"] = secret }; var r = URLRequest(url: u, timeoutInterval: 30); r.httpMethod = "POST"; r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type"); r.setValue("application/json", forHTTPHeaderField: "Accept"); r.httpBody = Data(f.map { "\(esc($0.key))=\(esc($0.value))" }.sorted().joined(separator: "&").utf8); return r
    }
    static func esc(_ t: String) -> String { t.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? "" }

    // ---- finding the login
    /// The parts of `WWW-Authenticate: Bearer a="b", c=d`.
    static func challenge(_ h: String) -> [String: String] {
        guard let b = h.range(of: "bearer", options: .caseInsensitive) else { return [:] }; var o: [String: String] = [:]; for m in h[b.upperBound...].matches(of: /([A-Za-z0-9_\-]+)\s*=\s*(?:"((?:[^"\\]|\\.)*)"|([^\s,"]+))/) { let k = String(m.1).lowercased(); if o[k] == nil { o[k] = (m.2.map { String($0).replacingOccurrences(of: "\\", with: "") } ?? m.3.map(String.init)) ?? "" } }; return o
    }
    struct Plan: Equatable { var resource = "", issuer = "", authorize = "", tokens = "", register: String?, revoke: String?, scopes: [String] = [], says = false, documents = false
        /// What the person sees before the login: who it is, where the page is, and who gets the code and gives out the key.
        var who: String { Self.place(issuer) }; var page: String { Self.place(authorize) }; var keys: String { Self.place(tokens) }
        static func place(_ t: String) -> String { guard let u = URL(string: t), let h = u.host else { return "?" }; return h + (u.port.map { ":\($0)" } ?? "") }
        /// The places that are not the login server itself. Large providers do that, but so does somebody who wants to catch the code: then only the person can say yes, after seeing them. Compared is the whole origin, because neighbours under one domain may be strangers.
        var others: [String] { var l: [String] = []; for x in [authorize, tokens, register].compactMap({ $0 }) where McpHub.origin(URL(string: x)) != McpHub.origin(URL(string: issuer)) { let h = Self.place(x); if !l.contains(h) { l.append(h) } }; return l }
        var pageIsHome: Bool { McpHub.origin(URL(string: authorize)) == McpHub.origin(URL(string: issuer)) }
    }
    private static func fetch(_ u: URL, _ e: Egg) async throws -> Js? { guard McpHub.safe(u.scheme, u.host) else { return nil }; var r = URLRequest(url: u, timeoutInterval: 20); r.setValue("application/json", forHTTPHeaderField: "Accept"); r.setValue(McpLine.modern, forHTTPHeaderField: "MCP-Protocol-Version"); let (d, h) = try await send(r, e); return h.statusCode == 200 ? Js.parse(d) : nil }
    /// `https://host/.well-known/<name>` and then the path of the address.
    static func known(_ u: URL, _ name: String, path: Bool = true) -> URL? { var c = URLComponents(); c.scheme = u.scheme; c.host = u.host; c.port = u.port; let p = u.path.hasSuffix("/") ? String(u.path.dropLast()) : u.path; c.path = "/.well-known/\(name)" + (path ? p : ""); return c.url }
    static func find(_ s: McpService, _ e: Egg, _ challenge: String) async throws -> Plan {
        try McpHub.gate(e); guard let u = URL(string: s.url) else { throw McpTrouble.address("Das ist keine Adresse.") }; let ch = Self.challenge(challenge); var p = Plan(), meta: Js?
        for x in (ch["resource_metadata"].flatMap(URL.init).map { [$0] } ?? [known(u, "oauth-protected-resource"), u.path.isEmpty ? nil : known(u, "oauth-protected-resource", path: false)]).compactMap({ $0 }) { if let j = try await fetch(x, e), j["resource"] != nil || j["authorization_servers"] != nil { meta = j; break } }
        p.resource = meta?["resource"]?.string ?? s.url; guard covers(p.resource, s.url) else { throw McpTrouble.auth("Der Dienst gibt sich für einen anderen aus. Ich melde mich nicht an.") }
        let list = (meta?["authorization_servers"]?.list ?? []).compactMap(\.string); p.scopes = (ch["scope"].map { $0.split(separator: " ").map(String.init) }) ?? (meta?["scopes_supported"]?.list ?? []).compactMap(\.string); var why = "Der Login-Server ist nicht zu finden."
        for i in (list.isEmpty ? [home(u)] : Array(list.prefix(3))) {
            guard let a = URL(string: i), McpHub.safe(a.scheme, a.host) else { continue }; let long = !(a.path.isEmpty || a.path == "/")
            for x in [known(a, "oauth-authorization-server"), known(a, "openid-configuration"), long ? a.appending(path: ".well-known/openid-configuration") : nil].compactMap({ $0 }) {
                guard let j = try await fetch(x, e), let iss = j["issuer"]?.string else { continue }; guard iss == i || list.isEmpty && iss == i + "/" else { why = "Der Login-Server nennt einen falschen Namen. Ich melde mich nicht an."; continue }       // the exact text, as RFC 8414 wants it
                guard (j["code_challenge_methods_supported"]?.list ?? []).contains("S256") else { throw McpTrouble.auth("Der Login-Server kennt den sicheren Ablauf (PKCE) nicht.") }
                guard let au = j["authorization_endpoint"]?.string, let to = j["token_endpoint"]?.string, [au, to].allSatisfy({ URL(string: $0).map { McpHub.safe($0.scheme, $0.host) } ?? false }) else { throw McpTrouble.auth("Die Angaben des Login-Servers sind unvollständig.") }
                p.issuer = iss; p.authorize = au; p.tokens = to; p.register = j["registration_endpoint"]?.string; p.revoke = j["revocation_endpoint"]?.string.flatMap { McpHub.origin(URL(string: $0)) == McpHub.origin(a) ? $0 : nil }; p.says = j["authorization_response_iss_parameter_supported"]?.bool ?? false; p.documents = j["client_id_metadata_document_supported"]?.bool ?? false
                if (j["scopes_supported"]?.list ?? []).contains("offline_access"), !p.scopes.contains("offline_access") { p.scopes.append("offline_access") }; return p
            }
        }
        throw McpTrouble.auth(why)
    }
    /// The address of a server without path, and without the port everybody has.
    static func home(_ u: URL) -> String { let o = McpHub.origin(u); return o.hasPrefix("https://") && o.hasSuffix(":443") ? String(o.dropLast(4)) : o }
    /// The token is for the service itself or for the part of the same server that contains it, never for another one.
    static func covers(_ resource: String, _ url: String) -> Bool { guard let r = URL(string: resource), let u = URL(string: url), r.fragment == nil, McpHub.origin(r) == McpHub.origin(u) else { return false }; let a = r.path.hasSuffix("/") ? String(r.path.dropLast()) : r.path; return u.path == a || u.path.hasPrefix(a + "/") }

    // ---- who we are
    /// The description of this app that login servers may fetch (Client ID Metadata Document, the file is web/mcp-client.json). It counts only once it really lies there.
    #if DEBUG
    static var document = "https://zitro.spot/egg/mcp-client.json"
    #else
    static let document = "https://zitro.spot/egg/mcp-client.json"
    #endif
    /// Such a document names one fixed way back for all login servers. That is only safe with one that always says who it is (`iss`); every other one gets a way back of its own.
    private static func described(_ p: Plan, _ s: McpService, _ e: Egg) async -> Bool { guard p.documents, p.says, s.client == nil, let u = URL(string: document), let j = try? await fetch(u, e) else { return false }; return j["client_id"]?.string == document && (j["redirect_uris"]?.list ?? []).contains(.str(McpDoor.common)) }
    private static func number(_ p: Plan, _ s: McpService, _ back: String, _ e: Egg) async throws -> (String, String?) {
        if let c = s.client { guard s.clientIssuer == nil || s.clientIssuer == p.issuer else { throw McpTrouble.auth("Die Client-ID gehört zu einem anderen Login-Server. Trag sie neu ein.") }; McpHub.change(s.id) { if $0.client == c { $0.clientIssuer = p.issuer } }; return (c, nil) }
        if back == McpDoor.common { return (document, nil) }
        if let k = key(s), k.issuer == p.issuer, k.back == back, let c = k.client { return (c, k.secret) }
        guard let r = p.register, let u = URL(string: r), McpHub.safe(u.scheme, u.host) else { McpHub.change(s.id) { $0.back = back }; throw McpTrouble.auth("Dieser Login-Server kennt das Ei nicht. Melde das Ei dort an und trag die Client-ID in den iPhone-Einstellungen beim Dienst ein. Dort steht auch die Rücksprung-Adresse.") }
        let b: Js = ["client_name": "Zitro Ei", "redirect_uris": [.str(back)], "application_type": "native", "grant_types": ["authorization_code", "refresh_token"], "response_types": ["code"], "token_endpoint_auth_method": "none"]; var q = URLRequest(url: u, timeoutInterval: 30); q.httpMethod = "POST"; q.setValue("application/json", forHTTPHeaderField: "Content-Type"); q.httpBody = Data(b.text.utf8)
        let (d, h) = try await send(q, e); guard [200, 201].contains(h.statusCode), let j = Js.parse(d), let c = j["client_id"]?.string else { throw McpTrouble.auth("Der Login-Server nimmt das Ei nicht auf (\(h.statusCode)).") }; return (c, j["client_secret"]?.string)
    }

    // ---- the login itself
    /// Opens the login page and gives back the address it ended at. Tests put their own in.
    static var browser: (URL, McpDoor) async throws -> URL = { u, d in try await McpBrowser.open(u, d) }
    /// The whole way: find, register, browser, token. `more`: a service asked for further rights; they are added to the ones already given.
    /// `plan`: what the person has seen and agreed to; without it a login that involves other places is refused.
    static func login(_ s: McpService, _ e: Egg, _ challenge: String, plan: Plan? = nil) async throws {
        try McpHub.gate(e); let before = logins[s.id]?.1; halt(s); let me = UUID(), t = Task { @MainActor in _ = await before?.result; try Task.checkCancellation(); defer { if logins[s.id]?.0 == me { logins[s.id] = nil } }; try await go(s, e, challenge, plan) }
        logins[s.id] = (me, t); try await withTaskCancellationHandler { try await t.value } onCancel: { t.cancel() }
    }
    private static func go(_ s: McpService, _ e: Egg, _ challenge: String, _ plan: Plan?) async throws {
        let s = McpHub.all.first { $0.id == s.id } ?? s, p: Plan; if let plan { p = plan } else { p = try await find(s, e, challenge) }; guard plan != nil || p.others.isEmpty else { throw McpTrouble.auth("Die Anmeldung bei \(p.who) läuft über \(p.others.joined(separator: " und ")). Das musst du zuerst bestätigen.") }
        let old = key(s), door = try await McpDoor.open(p.issuer, common: described(p, s, e)); defer { door.close() }; let (client, secret) = try await number(p, s, door.address, e)
        var scopes = p.issuer == old?.issuer ? old?.scopes ?? [] : []; for x in p.scopes where !scopes.contains(x) { scopes.append(x) }
        var k = McpKey(url: s.url); k.issuer = p.issuer; k.tokens = p.tokens; k.revoke = p.revoke; k.resource = p.resource; k.client = client; k.secret = secret; k.back = door.address; if let old, old.issuer == p.issuer { k.token = old.token; k.refresh = old.refresh; k.end = old.end; k.scopes = old.scopes }; guard swap(old, k, s), let begun = key(s) else { throw CancellationError() }
        // a login server may have forgotten this app: after a failure the next try introduces itself again
        var good = false; defer { if !good, begun.token == nil, s.client == nil { var n = begun; n.client = nil; n.secret = nil; _ = swap(begun, n, s) } }
        let proof = random(), state = random(); guard var c = URLComponents(string: p.authorize) else { throw McpTrouble.strange }
        let q = [("response_type", "code"), ("client_id", client), ("redirect_uri", door.address), ("state", state), ("code_challenge", code(Data(SHA256.hash(data: Data(proof.utf8))))), ("code_challenge_method", "S256"), ("resource", p.resource)] + (scopes.isEmpty ? [] : [("scope", scopes.joined(separator: " "))])
        c.percentEncodedQuery = ([c.percentEncodedQuery].compactMap { $0 }.filter { !$0.isEmpty } + q.map { "\($0.0)=\(esc($0.1))" }).joined(separator: "&"); guard let page = c.url else { throw McpTrouble.strange }
        try McpHub.gate(e); let end = try await browser(page, door), a = answer(end); guard end.path == door.path else { throw McpTrouble.auth("Die Antwort des Logins gehört nicht zu dieser Anfrage.") }
        // whose answer is it? Before that, not even its error is believed
        guard a["state"] == state else { throw McpTrouble.auth("Die Antwort des Logins gehört nicht zu dieser Anfrage.") }; guard a["iss"].map({ $0 == p.issuer }) ?? (!p.says && p.pageIsHome) else { throw McpTrouble.auth("Die Antwort kam vom falschen Login-Server.") }
        if let x = a["error"] { throw McpTrouble.auth(x == "access_denied" ? "Die Anmeldung wurde abgelehnt." : "Der Login-Server meldet: «\(McpText.line(a["error_description"] ?? x, 120))»") }; guard let got = a["code"], let u = URL(string: p.tokens) else { throw McpTrouble.auth("Der Login-Server gab keinen Code zurück.") }
        var f = ["grant_type": "authorization_code", "code": got, "redirect_uri": door.address, "code_verifier": proof, "resource": p.resource]; let (d, h) = try await send(form(u, &f, client, secret), e)
        k.scopes = scopes; k.refresh = nil; guard h.statusCode == 200, let j = Js.parse(d), let n = take(j, k) else { throw McpTrouble.auth("Der Login-Server gab keinen Schlüssel heraus (\(h.statusCode)).") }; guard swap(begun, n, s) else { throw CancellationError() }; good = true; McpHub.change(s.id) { $0.needsLogin = true }
    }
    private static func answer(_ u: URL) -> [String: String] { var o: [String: String] = [:]; for p in (URLComponents(url: u, resolvingAgainstBaseURL: false)?.percentEncodedQuery ?? "").split(separator: "&") { let l = p.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false); let k = String(l[0]); if o[k] == nil { o[k] = l.count > 1 ? String(l[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? "" : "" } }; return o }
    private static func code(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
    private static func random() -> String { var b = [UInt8](repeating: 0, count: 32); let ok = SecRandomCopyBytes(kSecRandomDefault, b.count, &b) == errSecSuccess; precondition(ok); return code(Data(b)) }
}

/// The way back from the login page: a door on this phone alone, open only during one login. The specification allows addresses on `localhost` or with https, no app schemes.
final class McpDoor: @unchecked Sendable {
    static let port: UInt16 = 47711                                                     // always the same if free, because a registration names it exactly
    static let common = "http://127.0.0.1:\(port)/callback"
    let address: String, path: String; private let l: NWListener, lock = NSLock(); private var got: URL?, over = false
    private init(_ l: NWListener, _ port: UInt16, _ p: String) { self.l = l; path = p; address = "http://127.0.0.1:\(port)\(p)" }
    /// Every login server gets a way back of its own, so that the answer of one is never taken for that of another.
    static func open(_ issuer: String, common: Bool = false) async throws -> McpDoor {
        let own = "/callback/" + SHA256.hash(data: Data(issuer.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        for p in [port, 0] { let path = common && p == port ? "/callback" : own
            let o = NWParameters.tcp; o.requiredInterfaceType = .loopback; o.allowLocalEndpointReuse = true; o.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: p) ?? .any); guard let l = try? NWListener(using: o) else { continue }
            let hold = Holder(); l.newConnectionHandler = { c in hold.door?.serve(c) ?? c.cancel() }; l.start(queue: .global())
            for _ in 0..<40 { if case .ready = l.state, let n = l.port?.rawValue { let d = McpDoor(l, n, path); hold.door = d; return d }; if case .failed = l.state { break }; try await Task.sleep(for: .milliseconds(25)) }; l.cancel()
        }
        throw McpTrouble.auth("Der Rückweg vom Login lässt sich nicht öffnen.")
    }
    private final class Holder: @unchecked Sendable { weak var door: McpDoor? }
    private func serve(_ c: NWConnection) {
        c.start(queue: .global()); c.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] d, _, _, _ in
            let path = self?.path ?? "-"
            let first = String(decoding: d ?? Data(), as: UTF8.self).split(separator: "\r\n").first.map(String.init) ?? "", w = first.split(separator: " "), ok = w.count == 3 && w[0] == "GET" && w[1].hasPrefix(path + "?")
            if ok, let self, let u = URL(string: "http://127.0.0.1" + w[1]) { self.lock.lock(); if self.got == nil { self.got = u }; self.lock.unlock() }
            let t = ok ? "<!doctype html><meta charset=utf-8><meta name=viewport content='width=device-width'><title>Zitro Ei</title><p style='font:22px -apple-system;text-align:center;margin-top:35vh'>Fertig. Du kannst zurück zum Ei." : ""
            c.send(content: Data("HTTP/1.1 \(ok ? "200 OK" : "404 Not Found")\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(t.utf8.count)\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n\(t)".utf8), completion: .contentProcessed { _ in c.cancel() })
        }
    }
    func take() -> URL? { lock.lock(); defer { lock.unlock() }; return got }
    func close() { l.cancel() }
}
/// The login page in the browser sheet of iOS. The app cannot look into it, and it keeps no cookies: whoever finds the phone is not still logged in.
@MainActor final class McpBrowser: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for s: ASWebAuthenticationSession) -> ASPresentationAnchor { let w = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }; return w.flatMap(\.windows).first { $0.isKeyWindow } ?? w.first.map { ASPresentationAnchor(windowScene: $0) } ?? ASPresentationAnchor() }
    static func open(_ u: URL, _ door: McpDoor) async throws -> URL {
        let me = McpBrowser(); var done = false; let s = ASWebAuthenticationSession(url: u, callbackURLScheme: nil) { _, _ in Task { @MainActor in done = true } }; s.presentationContextProvider = me; s.prefersEphemeralWebBrowserSession = true
        guard s.start() else { throw McpTrouble.auth("Die Login-Seite lässt sich nicht öffnen.") }; defer { s.cancel() }; let until = Date().addingTimeInterval(600)
        while true { if let g = door.take() { try? await Task.sleep(for: .milliseconds(300)); return g }; if done || until < Date() { throw CancellationError() }; try await Task.sleep(for: .milliseconds(150)) }
    }
}

// ---------------------------------------------------------------- results to open again
struct McpDone: Codable, Identifiable { var id = UUID(); var service: UUID, name: String, tool: String, args: Js, at: Date, result: Js }
@MainActor enum McpPast {
    static let most = 12, size = 300_000
    static var all: [McpDone] { get { Vault.get("mcp-past.json", []) } set { Vault.set("mcp-past.json", newValue) } }
    static func add(_ d: McpDone) { guard d.result.text.utf8.count < size else { return }; all = Array(([d] + all).prefix(most)) }
    static func of(_ s: UUID) -> [McpDone] { all.filter { $0.service == s } }
    static func drop(_ s: UUID) { let l = all; if l.contains(where: { $0.service == s }) { all = l.filter { $0.service != s } } }
}

import UIKit

/// Turns a sketch into a photo, a watercolour and so on, through the image model behind the same key as the questions.
@MainActor enum Atelier {
    struct Style { let name: String, emoji: String, words: [String], prompt: String }
    static let styles = [
        Style(name: "Foto", emoji: "📷", words: ["foto", "fotografie", "echt", "realistisch"], prompt: "Make a realistic photograph of what is drawn: real materials, natural light, a plausible place."),
        Style(name: "Aquarell", emoji: "🎨", words: ["aquarell", "gemälde", "malerei"], prompt: "Paint it as a watercolour on white paper, with soft washes and visible paper texture."),
        Style(name: "Comic", emoji: "💥", words: ["comic", "cartoon"], prompt: "Draw it as a clean comic panel with bold outlines and flat, bright colours."),
        Style(name: "Symbol", emoji: "🔷", words: ["symbol", "icon", "logo"], prompt: "Reduce it to one simple flat icon with few shapes, centred, on a plain background."),
        Style(name: "Knete", emoji: "🧸", words: ["knete", "plastilin", "3d", "figur"], prompt: "Show it as a small modelling clay figure, photographed in a bright studio."),
        Style(name: "Bauplan", emoji: "📐", words: ["bauplan", "plan", "technisch"], prompt: "Redraw it as a tidy technical drawing: thin dark lines on white, straight edges, the written measures kept.")]
    /// "als Foto", "mach daraus ein Aquarell".
    static func style(_ t: String) -> Style? { guard t.contains("als ") || t.contains("daraus") || t.contains("umwandeln") || t.contains("in ein") || Words.list(t).count == 1 else { return nil }; let w = Words.list(t); return styles.first { $0.words.contains(where: w.contains) } }
    static var can: Bool { Secret.get("aiKey") != nil }
    static var model: String { get { let m = Store.get("imageModel", ""); return m.isEmpty ? "gpt-image-2.6-flare" : m } set { Store.set("imageModel", newValue) } }
    /// The image service of the same provider as the questions.
    static var url: URL? { URL(string: Egg.aiURL.replacingOccurrences(of: "chat/completions", with: "images/edits")) }
    static func text(_ prompt: String, _ hint: String, child: Bool) -> String {
        "The input is a hand drawing from a small round screen. Keep its subject, the arrangement and the proportions. \(prompt)\(hint.isEmpty ? "" : " The drawing shows or says: «\(hint.prefix(300))».") The result is seen in a circle: keep everything important away from the corners. Add no text that is not in the drawing.\(child ? " A child is looking: keep it friendly and harmless." : "")"
    }
    /// POST /v1/images/edits with the sketch as a data address; the answer is a JPEG in base64.
    static func request(_ png: Data, _ prompt: String, key: String) throws -> URLRequest {
        guard let url else { throw EggError.empty }; var r = URLRequest(url: url, timeoutInterval: 180); r.httpMethod = "POST"; r.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization"); r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["model": model, "prompt": prompt, "images": [["image_url": "data:image/png;base64," + png.base64EncodedString()]], "size": "1024x1024", "quality": "medium", "output_format": "jpeg"] as [String: Any]); return r
    }
    static func answer(_ d: Data, _ code: Int) throws -> UIImage {
        let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any]
        guard code == 200 else { let e = j?["error"] as? [String: Any], c = "\(e?["code"] ?? "")"; throw c.contains("moderation") || c.contains("policy") ? EggError.refused : code == 401 ? EggError.badKey : code == 429 ? EggError.quota : EggError.server(code) }
        guard let b = (j?["data"] as? [[String: Any]])?.first?["b64_json"] as? String, let x = Data(base64Encoded: b), let i = UIImage(data: x) else { throw EggError.empty }; return i
    }
    static func convert(_ im: UIImage, _ prompt: String, _ hint: String, _ egg: Egg) async throws -> UIImage {
        guard let key = Secret.get("aiKey") else { throw EggError.noKey }; guard let png = square(im, 1024).pngData() else { throw EggError.empty }
        try await egg.net.connect("ai"); try await egg.net.pay(40_000)                     // the strokes as a small picture; the Zitro server enlarges it
        let (d, r) = try await URLSession.shared.data(for: request(png, text(prompt, hint, child: egg.guardian.on), key: key)); let out = square(try answer(d, (r as? HTTPURLResponse)?.statusCode ?? 0), 466)
        try await egg.net.pay(out.jpegData(compressionQuality: 0.8)?.count ?? 50_000); return out
    }
    /// A picture as the ground of a new sketch.
    static func sketch(on im: UIImage, _ egg: Egg) { do { let f = try keep(square(im, 466)); var p: [Page] = Store.get("pages", []); p.insert(Page(photo: f), at: 0); Store.set("pages", p); egg.open("sketch") } catch { egg.note(error.localizedDescription) } }
    /// The middle square of a picture in the wanted size.
    static func square(_ im: UIImage, _ n: CGFloat) -> UIImage { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; let k = n / min(im.size.width, im.size.height), w = im.size.width * k, h = im.size.height * k; return UIGraphicsImageRenderer(size: CGSize(width: n, height: n), format: f).image { _ in im.draw(in: CGRect(x: (n - w) / 2, y: (n - h) / 2, width: w, height: h)) } }

    // ---- files, next to the other protected data
    private static let cache = NSCache<NSString, UIImage>()
    static func keep(_ im: UIImage) throws -> String { let n = "bild-\(UUID().uuidString).jpg"; guard let d = im.jpegData(compressionQuality: 0.88) else { throw EggError.empty }; try d.write(to: Vault.url(n), options: [.atomic, .completeFileProtection]); cache.setObject(im, forKey: n as NSString); return n }
    static func load(_ n: String) -> UIImage? { if let i = cache.object(forKey: n as NSString) { return i }; guard let i = UIImage(contentsOfFile: Vault.url(n).path) else { return nil }; cache.setObject(i, forKey: n as NSString); return i }
    /// Removes a picture unless another page still uses it.
    static func drop(_ n: String, _ others: [Page]) { if !others.contains(where: { $0.photo == n || $0.made?.contains(n) == true }) { try? FileManager.default.removeItem(at: Vault.url(n)); cache.removeObject(forKey: n as NSString) } }
}

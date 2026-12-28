import XCTest
@testable import ZitroEi

/// Draws every picture of the study in the app and puts it below the original (path in SHEET, original folder in SCREENS).
@MainActor final class SheetTests: XCTestCase {
    override func setUp() async throws { Vault.folder = "test"; Egg.testing = true; let b = UserDefaults(suiteName: "test")!; b.removePersistentDomain(forName: "test"); Store.box = b }

    func testEveryStudyPictureOpens() throws {
        let env = ProcessInfo.processInfo.environment, egg = Egg()
        var made: [(String, UIImage)] = []
        for f in Study.all {
            egg.home(); egg.open(f.make(egg), id: f.app)
            _ = egg.render(); let img = try XCTUnwrap(egg.render(), f.id); made.append((f.id, UIImage(cgImage: img)))
            XCTAssertTrue(Catalog.all.contains { $0.id == f.app }, "\(f.id) has no app \(f.app)")
        }
        XCTAssertEqual(Set(made.map(\.0)).count, Study.all.count)
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].path
        guard let want = env["SHEET"] else { return }; let out = want == "device" ? docs + "/sheet" : want, src = env["SCREENS"] ?? ""
        let names = (try? FileManager.default.contentsOfDirectory(atPath: src))?.filter { $0.hasSuffix(".png") }.map { String($0.dropLast(4)) } ?? []
        print("MISSING IN APP:", names.filter { n in !made.contains { $0.0 == n } }.sorted(), "ONLY IN APP:", made.map(\.0).filter { !names.contains($0) })
        let per = 24, cols = 6, d: CGFloat = 300
        for part in 0...((made.count - 1) / per) {
            let l = Array(made.dropFirst(part * per).prefix(per)), rows = (l.count + cols - 1) / cols, size = CGSize(width: CGFloat(cols) * (d + 10), height: CGFloat(rows) * (2 * d + 34))
            let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
            let sheet = UIGraphicsImageRenderer(size: size, format: fmt).image { c in
                UIColor(white: 0.45, alpha: 1).setFill(); c.fill(CGRect(origin: .zero, size: size))
                for (i, x) in l.enumerated() {
                    let o = CGPoint(x: CGFloat(i % cols) * (d + 10), y: CGFloat(i / cols) * (2 * d + 34))
                    (x.0 as NSString).draw(at: CGPoint(x: o.x + 4, y: o.y), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 18), .foregroundColor: UIColor.white])
                    for (k, im) in [UIImage(contentsOfFile: "\(src)/\(x.0).png"), x.1].enumerated() {
                        let r = CGRect(x: o.x, y: o.y + 24 + CGFloat(k) * (d + 2), width: d, height: d)
                        c.cgContext.saveGState(); c.cgContext.addEllipse(in: r); c.cgContext.clip(); UIColor.black.setFill(); c.fill(r); im?.draw(in: r); c.cgContext.restoreGState()
                    }
                }
            }
            try sheet.pngData()!.write(to: URL(fileURLWithPath: "\(out)-\(part).png"))
        }
    }
}

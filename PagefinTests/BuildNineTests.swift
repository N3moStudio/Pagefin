import PDFKit
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
final class BuildNineTests: XCTestCase {
    @MainActor func testTrashSurvivesRestartAndOnlyPurgesUnreferencedPages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: archive).fixture(1)
        let doc = Scan(title: "Example", draft: false, pages: [page])
        try library.save(doc)
        library.delete(doc)
        let other = Library(folder: root)
        XCTAssertTrue(other.scans.isEmpty)
        XCTAssertEqual(other.trash.first?.id, doc.id)
        try other.moveToTrash([doc.id], restore: true)
        try other.label([doc.id], text: "Tax,2019")
        XCTAssertEqual(other.scans.first?.labels, ["Tax", "2019"])
        let second = Scan.copy(doc.pages, title: "Duplicate")
        try other.insertCopies([second])
        other.delete(doc)
        try other.erase([doc.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(page.image).path))
        other.delete(second)
        try other.erase([second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.image(page.image).path))
    }
    @MainActor func testRedactedPDFHasNoTextCommentsOrOriginalPixels() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        var page = try await Processor(archive: archive).fixture(1)
        page.comments = [PageNote(author: "Private", body: "Hidden note")]
        page.correction = "123-SECRET"
        let scan = Scan(title: "Secret name", pages: [page])
        var plan = MarkupPlan()
        plan.watermark = "SAMPLE"
        plan.numbers = true
        plan.marks[0] = [PageMark(kind: .redact, points: [.zero, CGPoint(x: 1, y: 1)])]
        let url = try plan.export(scan, archive: archive)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let data = try Data(contentsOf: url)
        XCTAssertNil(data.range(of: Data("123-SECRET".utf8)))
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        let out = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertEqual(out.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", "")
        XCTAssertEqual(out.annotations.count, 0)
        let image = try XCTUnwrap(out.thumbnail(of: CGSize(width: 100, height: 140), for: .mediaBox).cgImage)
        let (pixels, w, h) = Processor.grayscale(image)
        XCTAssertLessThan(pixels[(h / 2) * w + w / 2], 10)
        XCTAssertEqual(page.text, "123-SECRET")
    }
    @MainActor func testBackupRestoreAndConflictPreserveLocalEdits() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        var page = try await Processor(archive: archive).fixture(1)
        page.original = UUID()
        page.beforeEdits = PageReading(page)
        let scan = Scan(title: "Letters", draft: false, pages: [page])
        try library.save(scan)
        let local = try XCTUnwrap(library.scans.first)
        let snapshot = try ScanSnapshot(local, archive: archive)
        let data = try PropertyListEncoder().encode(snapshot)
        let copy = try PropertyListDecoder().decode(ScanSnapshot.self, from: data)
        var restored = try copy.restore(into: archive)
        XCTAssertNil(restored.pages[0].original)
        XCTAssertNil(restored.pages[0].beforeEdits)
        XCTAssertNotEqual(restored.pages[0].image, page.image)
        restored.title = "Other device"
        try library.applySync(restored, replacing: local, keepLocal: true)
        XCTAssertEqual(library.scans.count, 2)
        XCTAssertEqual(library.syncable.count, 1)
        try await library.setPassword("skip-protected", for: local.id)
        XCTAssertTrue(library.syncable.isEmpty)
        XCTAssertThrowsError(try ScanSnapshot(Scan(pages: [page]), archive: archive))
    }
    func testDetectionUsesExplicitActions() {
        let actions = TextAction.find("Email hello@example.com or phone +1 (415) 555-0123 on June 5, 2027.")
        XCTAssertTrue(actions.contains { $0.url?.scheme == "tel" })
        XCTAssertTrue(actions.contains { $0.url?.scheme == "mailto" })
        XCTAssertTrue(actions.contains { $0.date != nil })
    }
    func testRecoverOriginalExperimentalFrame() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let processor = Processor(archive: try Archive(folder: root))
        let source = try await processor.cameraSample(1)
        let pending = try PendingCapture(Processor.fixtureImage(2), original: source)
        let staged = try await processor.stage(pending.load(), original: pending.original)
        XCTAssertTrue(staged.awaitingOCR == true)
        let restored = try await processor.restore(staged)
        XCTAssertNil(restored.original)
        XCTAssertFalse(restored.lines.isEmpty)
        let frame = try await processor.preview(restored)
        XCTAssertEqual(frame.size.width / frame.size.height, 0.75, accuracy: 0.01)
    }
    func testEdgeCleaningKeepsCenterAndLiftsShadows() throws {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 480), format: f).image { c in
            UIColor(white: 0.64, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 360, height: 480))
            UIColor(red: 0.66, green: 0.40, blue: 0.33, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 100, width: 32, height: 60))
            c.fill(CGRect(x: 150, y: 200, width: 60, height: 80))
        }
        let edited = try PageEdits(removeFingers: true).render(image)
        let (gray, w, h) = Processor.grayscale(try XCTUnwrap(edited.cgImage))
        XCTAssertGreaterThan(gray[Int(0.27 * Double(h)) * w + w / 30], 220)
        XCTAssertLessThan(gray[h / 2 * w + w / 2], 165)
        let even = try PageEdits(liftShadows: true).render(image)
        let (fixed, _, _) = Processor.grayscale(try XCTUnwrap(even.cgImage))
        XCTAssertGreaterThan(fixed[w * 15 + 10], 170)
    }
}
#endif

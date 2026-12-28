#if os(iOS) && targetEnvironment(simulator) && DEBUG
import CoreImage
import PDFKit
import UIKit
import XCTest

@testable import Pagefin

final class Build12OCRTests: XCTestCase {
    func testVisionReadsAnIsolatedReferenceAtItsOriginalPagePosition() throws {
        let source = CIImage(cgImage: try XCTUnwrap(Processor.fixtureImage(1).cgImage))
        let prior = TextLine(
            value: "Booking reference MS-2604",
            box: CGRect(x: 0.07, y: 0.65, width: 0.65, height: 0.031), confidence: 0.44)
        let crop = try XCTUnwrap(
            TextRecovery.windows([prior], in: source.extent.size, thorough: false, handwriting: false).first)
        let rows = try Processor.readWindow(crop, from: source, handwriting: false, options: ReadingOptions())
        let result = try XCTUnwrap(rows.first { $0.value.contains("2604") })
        XCTAssertEqual(result.box.midY, prior.box.midY, accuracy: 0.025)
        XCTAssertGreaterThanOrEqual(result.box.minX, crop.normalized.minX)
        XCTAssertLessThanOrEqual(result.box.maxX, crop.normalized.maxX)
        XCTAssertGreaterThanOrEqual(result.box.minY, crop.normalized.minY)
        XCTAssertLessThanOrEqual(result.box.maxY, crop.normalized.maxY)
    }

    func testHandwritingHintSurvivesDraftAndRunsOnlyAfterCaptureFinishes() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let processor = Processor(archive: storage)
        _ = try storage.load()
        var staged = try await processor.stage(Processor.fixtureImage(1))
        staged.recognition = .handwriting
        try storage.save([Scan(pages: [staged])])
        let reopened = try XCTUnwrap(storage.load().first?.pages.first)
        XCTAssertTrue(reopened.lines.isEmpty)
        XCTAssertTrue(reopened.awaitingOCR == true)
        let image = storage.image(reopened.image)
        let unmodified = try Data(contentsOf: image)
        let analyzed = try await processor.read(reopened)
        XCTAssertEqual(analyzed.recognition, .handwriting)
        XCTAssertTrue(analyzed.text.contains("2604"))
        XCTAssertNil(analyzed.awaitingOCR)
        XCTAssertEqual(analyzed.image, reopened.image)
        XCTAssertEqual(try Data(contentsOf: image), unmodified)

        let weak = TextLine(
            value: "Marina Studio", box: CGRect(x: 0.1, y: 0.90, width: 0.7, height: 0.04),
            confidence: 0.4, uncertainWords: ["Marina", "Studio"])
        var page = analyzed
        page.lines = [weak]
        page.original = UUID()  // There is deliberately no backing original image.
        let warning = try XCTUnwrap(page.wordsForReview(in: page.text).first)
        let strip = try await processor.wordReviewImage(warning)
        XCTAssertGreaterThan(strip.width, 800)
        XCTAssertLessThan(strip.height, 110)
        XCTAssertGreaterThan(strip.height, 90)
    }

    func testLongReceiptRestoresByIDAndPreservesDetailForReadingAndPDF() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let processor = Processor(archive: storage)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(x: 0, y: 0, width: 864, height: 4200)
        let receipt = UIGraphicsImageRenderer(bounds: bounds, format: format).image { context in
            UIColor.white.setFill()
            context.fill(bounds)
            for (line, y) in [("Marina Studio", 220), ("Invoice 74829", 1960), ("Total 128", 3920)] {
                (line as NSString).draw(
                    at: CGPoint(x: 64, y: CGFloat(y)),
                    withAttributes: [.font: UIFont.systemFont(ofSize: 72), .foregroundColor: UIColor.black])
            }
        }
        var page = try await processor.stage(Processor.fixtureImage(1), originalLayout: receipt)
        let original = try XCTUnwrap(page.original)
        let data = try Data(contentsOf: storage.image(original))
        XCTAssertEqual(try Processor.readingImage(data).size, bounds.size)
        XCTAssertEqual(try PDFWriter.pageImage(data, quality: 0.90, edge: 2600).size, bounds.size)
        XCTAssertLessThanOrEqual(try PDFWriter.pageImage(data, quality: 0.72, edge: 2600).size.height, 2600)
        XCTAssertLessThanOrEqual(try PDFWriter.pageImage(data, quality: 0.90, edge: 1900).size.height, 1900)
        let thumbnail = storage.image(original, thumbnail: true)
        try FileManager.default.removeItem(at: thumbnail)
        page.comments = [PageNote(author: "Test", body: "Verify amount")]
        page.correction = "Old transcript"
        page.tables = [TableData(rows: [["Old value"]])]
        let restored = try await processor.restore(page)
        XCTAssertEqual(restored.id, page.id)
        XCTAssertEqual(restored.image, original)
        XCTAssertEqual(restored.comments, page.comments)
        XCTAssertNil(restored.original)
        XCTAssertNil(restored.awaitingOCR)
        XCTAssertNil(restored.correction)
        XCTAssertNil(restored.tables)
        XCTAssertTrue(restored.text.contains("74829"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: thumbnail.path))
        let retry = try await processor.retry(restored, handwriting: false)
        XCTAssertEqual(retry.image, original)
        XCTAssertTrue(retry.text.contains("74829"))
        XCTAssertEqual(try Data(contentsOf: storage.image(original)), data)
        let url = root.appendingPathComponent("receipt.pdf")
        _ = try PDFWriter(archive: storage).render(pages: [retry], into: url, quality: 0.90, limit: nil)
        let text = try XCTUnwrap(PDFDocument(url: url)?.page(at: 0)?.string)
        XCTAssertTrue(text.contains("74829"))
        XCTAssertFalse(text.contains("Old transcript"))
        XCTAssertFalse(text.contains("Verify amount"))
    }
}
#endif

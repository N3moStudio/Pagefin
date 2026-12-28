#if os(iOS) && targetEnvironment(simulator) && DEBUG
import CoreImage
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
}
#endif

import PDFKit
import UIKit
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
final class ProcessingTests: XCTestCase {
    func testOnDeviceRecognitionAndMeasuredPDF() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let processor = Processor(archive: storage)
        let first = try await processor.fixture(1)
        let third = try await processor.fixture(3)
        XCTAssertTrue(first.text.localizedCaseInsensitiveContains("Marina Studio"))
        XCTAssertTrue(first.text.contains("2604"))
        var scan = Scan()
        scan.insert(first, at: 0)
        scan.insert(third, at: 1)
        XCTAssertTrue(scan.title.contains("Marina"))
        XCTAssertEqual(scan.gap?.missing, 2)
        let second = try await processor.fixture(2)
        scan.insert(second, at: 1)
        XCTAssertNil(scan.gap)
        let url = root.appendingPathComponent("agreement.pdf")
        let writer = PDFWriter(archive: storage)
        let result = try writer.render(pages: scan.pages, into: url, quality: 0.9, limit: 2_000_000)
        XCTAssertLessThanOrEqual(result.bytes, 2_000_000)
        XCTAssertEqual(result.bytes, try Data(contentsOf: url).count)
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(pdf.pageCount, 3)
        XCTAssertTrue(pdf.page(at: 0)?.string?.contains("2604") == true)
        let importedCount = try await processor.pdfCount(url)
        XCTAssertEqual(importedCount, 3)
        let imported = try await processor.pdfPage(url, index: 1)
        XCTAssertEqual(imported.recognition, .embedded)
        XCTAssertTrue(imported.text.contains("2604"))
        XCTAssertEqual(imported.printedPage?.number, 2)
        let impossible = root.appendingPathComponent("too-small.pdf")
        XCTAssertThrowsError(try writer.render(pages: [first], into: impossible, quality: 0.8, limit: 16))
        XCTAssertFalse(FileManager.default.fileExists(atPath: impossible.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.image(first.image).path))
    }

    func testFinePrintAndCorrectedPDFLayer() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let bounds = CGRect(x: 0, y: 0, width: 1400, height: 2000)
        let receipt = UIGraphicsImageRenderer(bounds: bounds, format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(bounds)
            for (value, size, y) in [
                ("Receipt", 72, 120), ("Invoice reference 74829", 30, 840),
                ("Thank you for your order", 32, 925),
            ] {
                (value as NSString).draw(
                    at: CGPoint(x: 100, y: CGFloat(y)),
                    withAttributes: [
                        .font: UIFont.systemFont(ofSize: CGFloat(size)), .foregroundColor: UIColor.black,
                    ])
            }
        }
        let processor = Processor(archive: storage)
        var page = try await processor.save(receipt)
        XCTAssertTrue(page.text.contains("74829"), page.text)
        let retry = try await processor.retry(page, handwriting: false)
        XCTAssertEqual(retry.text.components(separatedBy: "74829").count, 2)
        page.lines = [TextLine(value: "StaleReference", box: CGRect(x: 0.1, y: 0.6, width: 0.5, height: 0.05))]
        page.correction = "VerifiedReference"
        let url = root.appendingPathComponent("corrected.pdf")
        _ = try PDFWriter(archive: storage).render(pages: [page], into: url, quality: 0.9, limit: nil)
        let content = try XCTUnwrap(PDFDocument(url: url)?.string)
        XCTAssertTrue(content.contains("VerifiedReference"))
        XCTAssertFalse(content.contains("StaleReference"))
    }

    func testReviewedNumberReachesPDFWithoutChangingOriginalScan() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let page = try await Processor(archive: storage).disputedFixture()
        let bytes = try Data(contentsOf: storage.image(page.image))
        let conflict = try XCTUnwrap(page.numberConflicts.first)
        let reviewed = try XCTUnwrap(page.resolving(conflict, with: "Booking reference MS-2604"))
        let url = root.appendingPathComponent("reviewed.pdf")
        _ = try PDFWriter(archive: storage).render(pages: [reviewed], into: url, quality: 0.9, limit: nil)
        let content = try XCTUnwrap(PDFDocument(url: url)?.string)
        XCTAssertTrue(content.contains("2604"))
        XCTAssertFalse(content.contains("2601"))
        XCTAssertEqual(reviewed.image, page.image)
        XCTAssertEqual(try Data(contentsOf: storage.image(reviewed.image)), bytes)
    }

    func testHeaderDoesNotHideScannedBody() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let url = root.appendingPathComponent("mixed.pdf")
        let body = Processor.fixtureImage(1)
        let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 600, height: 930))
        try pdf.writePDF(to: url) { ctx in
            ctx.beginPage()
            ("Digital header" as NSString).draw(
                at: CGPoint(x: 35, y: 24),
                withAttributes: [.font: UIFont.systemFont(ofSize: 18), .foregroundColor: UIColor.black])
            body.draw(in: CGRect(x: 0, y: 100, width: 600, height: 810))
        }
        let page = try await Processor(archive: storage).pdfPage(url, index: 0)
        XCTAssertEqual(page.recognition, .embedded)
        XCTAssertEqual(page.text.components(separatedBy: "Digital header").count, 2)
        XCTAssertTrue(page.text.contains("2604"))
    }

    func testCameraCropCleanupAndRestore() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let processor = Processor(archive: storage)
        let sample = try await processor.cameraSample(2)
        let bytes = try XCTUnwrap(sample.jpegData(compressionQuality: 0.97))
        let cropped = try await processor.capture(bytes, autoCrop: true)
        XCTAssertNotNil(cropped.original)
        XCTAssertTrue(cropped.text.contains("2604"))
        let uncut = try await processor.restore(cropped)
        XCTAssertNil(uncut.original)
        let image = try XCTUnwrap(UIImage(contentsOfFile: storage.image(uncut.image).path))
        XCTAssertEqual(image.size.width, 1440)
        var base = try await processor.fixture(1)
        base.correction = "Manual correction"
        base.tables = [TableData(rows: [["001"]])]
        let edits = PageEdits(
            corners: [
                CGPoint(x: 0.02, y: 0.03), CGPoint(x: 0.97, y: 0.02), CGPoint(x: 0.97, y: 0.97),
                CGPoint(x: 0.02, y: 0.96),
            ], bow: 0.25, strokes: [[CGPoint(x: 0.04, y: 0.4), CGPoint(x: 0.04, y: 0.6)]], contrast: true)
        let cleaned = try await processor.apply(edits, to: base)
        XCTAssertEqual(cleaned.original, base.image)
        XCTAssertNotEqual(cleaned.image, base.image)
        XCTAssertTrue(cleaned.text.contains("2604"))
        try storage.save([Scan(pages: [cleaned])])
        try storage.removeUnusedImages(in: storage.load())
        let restored = try await processor.restore(cleaned)
        XCTAssertEqual(restored.image, base.image)
        XCTAssertEqual(restored.text, base.text)
        XCTAssertEqual(restored.tables, base.tables)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.image(base.image, thumbnail: true).path))
        XCTAssertFalse(PageEdits(corners: Array(PageEdits.full.reversed())).valid)
    }

    func testTableAndInkPass() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let processor = Processor(archive: try Archive(folder: root))
        let page = try await processor.fixture(0)
        let tables = try await processor.detectTables(page)
        let table = try XCTUnwrap(tables.first)
        XCTAssertTrue(table.rows.flatMap { $0 }.joined().contains("Camera"))
        XCTAssertGreaterThanOrEqual(table.rows.count, 3)
        let ink = try await processor.retry(page, handwriting: true)
        XCTAssertEqual(ink.recognition, .handwriting)
        XCTAssertTrue(ink.text.contains("2604"))
    }

    func testScannerBatchRecoveryKeepsOrderAndOriginalPages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        var draft = Scan()
        draft.awaitingTitle = true
        for number in 1...2 {
            let page = try await processor.stage(Processor.fixtureImage(number))
            XCTAssertTrue(page.lines.isEmpty)
            XCTAssertNil(page.recognition)
            XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(page.image, thumbnail: true).path))
            draft.insert(page, at: draft.pages.count)
        }
        let ids = draft.pages.map(\.image)
        XCTAssertTrue(draft.hasUnprocessedPages)
        draft.finishReading(try await processor.read(draft.pages[0]), at: 0)
        XCTAssertTrue(draft.title.contains("Marina"))
        try archive.save([draft])
        var resumed = try XCTUnwrap(archive.load().first)
        XCTAssertEqual(resumed.pages.map { $0.awaitingOCR == true }, [false, true])
        resumed.finishReading(try await processor.read(resumed.pages[1]), at: 1)
        XCTAssertFalse(resumed.hasUnprocessedPages)
        XCTAssertEqual(resumed.pages.map(\.image), ids)
        XCTAssertEqual(resumed.pages.compactMap { $0.printedPage?.number }, [1, 2])
        XCTAssertTrue(resumed.pages.allSatisfy { $0.text.contains("2604") })
    }

    func testExportOneImagePerPDFPage() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        let pdf = root.appendingPathComponent("pages.pdf")
        let size = CGRect(x: 0, y: 0, width: 260, height: 360)
        try UIGraphicsPDFRenderer(bounds: size).writePDF(to: pdf) { renderer in
            for number in 1...2 {
                renderer.beginPage()
                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 32)]
                ("Page \(number) of 2" as NSString).draw(at: CGPoint(x: 25, y: 40), withAttributes: attributes)
            }
        }
        let count = try await processor.pdfCount(pdf)
        XCTAssertEqual(count, 2)
        var pages: [Sheet] = []
        for i in 0..<count { pages.append(try await processor.pdfPage(pdf, index: i)) }
        for format in [Format.jpeg, .png] {
            let output = try format.export(pages: pages, archive: archive, name: "Pages", quality: 1, limit: nil)
            let folder = try XCTUnwrap(output.files.first?.deletingLastPathComponent())
            defer { try? FileManager.default.removeItem(at: folder) }
            XCTAssertEqual(output.files.count, 2)
            var bytes = 0
            for (index, file) in output.files.enumerated() {
                let data = try Data(contentsOf: file)
                let source = try Data(contentsOf: archive.image(pages[index].image))
                let jpeg = format == .jpeg
                let ext = jpeg ? "jpg" : "png"
                XCTAssertEqual(file.lastPathComponent, "Pages-00\(index+1).\(ext)")
                XCTAssertTrue(data.starts(with: jpeg ? [0xff, 0xd8] : [0x89, 0x50, 0x4e, 0x47]))
                if jpeg { XCTAssertEqual(data, source) }
                let image = try XCTUnwrap(UIImage(data: data))
                XCTAssertEqual(image.size, UIImage(data: source)?.size)
                bytes += data.count
            }
            XCTAssertEqual(output.bytes, bytes)
        }
    }

    func testConvertedCopies() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        var sheet = try await Processor(archive: storage).fixture(1)
        sheet.correction = "My edit & <notes>"
        for format in [Format.word, .txt, .jpeg, .png] {
            let output = try format.export(pages: [sheet], archive: storage, name: "Copy", quality: 1, limit: nil)
            let url = try XCTUnwrap(output.files.first)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            let data = try Data(contentsOf: url)
            XCTAssertEqual(output.bytes, data.count)
            switch format {
            case .word:
                XCTAssertTrue(data.starts(with: [0x50, 0x4b, 0x03, 0x04]))
                XCTAssertNotNil(data.range(of: Data("My edit &amp; &lt;notes&gt;".utf8)))
            case .txt: XCTAssertEqual(String(decoding: data, as: UTF8.self), sheet.text)
            case .jpeg, .png: XCTAssertNotNil(UIImage(data: data))
            default: XCTFail()
            }
        }
    }
}
#endif

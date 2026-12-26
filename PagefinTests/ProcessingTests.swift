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

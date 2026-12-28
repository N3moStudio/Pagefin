import CoreImage
import PDFKit
import Vision
import WebKit
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
@MainActor private final class PrintPageLoad: NSObject, WKNavigationDelegate {
    let completed = XCTestExpectation(description: "WebKit finished the local print fixture")
    private(set) var success: Bool?

    private func complete(_ loaded: Bool) {
        guard success == nil else { return }
        success = loaded
        completed.fulfill()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { complete(true) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { complete(false) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        complete(false)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { complete(false) }
}

final class FeatureTests: XCTestCase {
    func testSmartDocReplay() throws {
        let bundle = Bundle(for: Self.self)
        let manifest = try XCTUnwrap(bundle.url(forResource: "SmartDoc", withExtension: "json"))
        let rows = try JSONDecoder().decode([String: [[Double]]].self, from: Data(contentsOf: manifest))
        XCTAssertEqual(rows.count, 10)
        var detected = 0
        var close = 0
        for name in rows.keys.sorted() {
            let url = try XCTUnwrap(bundle.url(forResource: name, withExtension: "jpeg"))
            let image = try XCTUnwrap(Processor.decoded(Data(contentsOf: url), maxEdge: 950).cgImage)
            let truth = try XCTUnwrap(rows[name]).map { CGPoint(x: $0[0], y: $0[1]) }
            XCTAssertEqual(truth.count, 4)
            guard let quad = PageEdits.detect(image) else {
                print("Replay \(name) deferred")
                continue
            }
            detected += 1
            XCTAssertTrue(PageEdits(corners: quad).valid)
            let worst = truth.map { p in quad.map { hypot($0.x - p.x, $0.y - p.y) }.min() ?? 1 }.max() ?? 1
            XCTAssertLessThanOrEqual(worst, 0.05, "An incorrect automatic crop in \(name) risks losing content")
            if worst <= 0.05 { close += 1 }
            print("Replay \(name) max corner distance \(worst)")
        }
        XCTAssertGreaterThanOrEqual(close, 3, "Keep finding clear sheets across different backgrounds")
        print("SmartDoc import replay returned \(detected)/10, within 0.05 on \(close)/10")
    }

    @MainActor func testFolderAccessAndImageRetention() async throws {
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let folder = Folder(id: UUID(), name: "Paperwork")
        let library = Library(folder: url)
        let archive = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: archive).fixture(1)
        let doc = Scan(title: "Example", pages: [page])
        try library.save(doc)
        library.edit {
            $0.folders = [folder]
            $0.membership[doc.id] = folder.id
        }
        try await library.setPassword("sample-pass", for: doc.id)
        try await library.setPassword("folder-pass", for: folder.id)
        library.clean()
        XCTAssertTrue(library.scans.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(page.image).path))
        let restored = Library(folder: url)
        let wrong = try await restored.verify("wrong", for: folder.id, remove: false)
        XCTAssertFalse(wrong)
        let opened = try await restored.verify("folder-pass", for: folder.id, remove: false)
        XCTAssertTrue(opened)
        XCTAssertTrue(restored.scans.isEmpty)
        XCTAssertEqual(restored.lockedScans(in: folder.id), [doc.id])
        let unlocked = try await restored.verify("sample-pass", for: doc.id, remove: true)
        XCTAssertTrue(unlocked)
        XCTAssertEqual(restored.scans.first?.id, doc.id)
        restored.lockAll()
        XCTAssertTrue(restored.scans.isEmpty)
    }

    func testReviewCopiesAndPasswords() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = try Archive(folder: root)
        let processor = Processor(archive: storage)
        var sheet = try await processor.fixture(1)
        sheet.comments = [
            PageNote(author: "A", body: "Check date"), PageNote(author: "B", body: "Done", replyTo: "Check date"),
        ]
        let writer = PDFWriter(archive: storage)
        let file = root.appendingPathComponent("test.pdf")
        _ = try writer.render(pages: [sheet], into: file, quality: 0.8, limit: nil, comments: true)
        let reviewed = try await processor.pdfPage(file, index: 0)
        XCTAssertEqual(reviewed.comments?.count, 2)
        XCTAssertTrue(reviewed.comments?.contains { $0.body.contains("Done") } == true)
        _ = try writer.render(pages: [sheet], into: file, quality: 0.8, limit: nil, password: "test-pass")
        let pdf = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertTrue(pdf.isLocked)
        XCTAssertFalse(pdf.unlock(withPassword: "wrong"))
        XCTAssertTrue(pdf.unlock(withPassword: "test-pass"))
        XCTAssertEqual(pdf.page(at: 0)?.annotations.count, 0)
    }

    func testQRAndIdentityLayouts() throws {
        let first = Processor.fixtureImage(1)
        let second = Processor.fixtureImage(2)
        let sheet = try CaptureStyle.idCard.compose([first, second])
        XCTAssertEqual(sheet.size, CGSize(width: 1754, height: 2480))
        XCTAssertThrowsError(try CaptureStyle.passport.compose([first, second]))
        XCTAssertNoThrow(try CaptureStyle.passport.compose([first]))
        let filter = try XCTUnwrap(CIFilter(name: "CIQRCodeGenerator"))
        filter.setValue(Data("Pagefin scanner".utf8), forKey: "inputMessage")
        let code = try XCTUnwrap(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 14, y: 14))
        let white = CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -70, dy: -70))
        let cg = try XCTUnwrap(CIContext().createCGImage(code.composited(over: white), from: white.extent))
        let png = try XCTUnwrap(UIImage(cgImage: cg).pngData())
        XCTAssertEqual(try QRDecoder.decode(png), "Pagefin scanner")
    }

    func testSigningAndFilters() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let processor = Processor(archive: try Archive(folder: root))
        var page = try await processor.fixture(1)
        page.correction = "Check this text"
        let ink = Ink(strokes: [[.zero, CGPoint(x: 0.5, y: 0.6), CGPoint(x: 1, y: 0.2)]])
        let result = try await processor.sign(page, with: ink)
        XCTAssertEqual(result.correction, page.correction)
        XCTAssertNotEqual(result.image, page.image)
        let restored = try await processor.restore(result)
        XCTAssertEqual(restored.image, page.image)
        for filter in PageEdits.Filter.allCases {
            let preview = try await processor.preview(page, edits: PageEdits(filter: filter, denoise: true))
            XCTAssertGreaterThan(preview.size.width, 100)
        }
    }

    @MainActor func testWebPrintLayout() async throws {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 790), configuration: config)
        let load = PrintPageLoad()
        view.navigationDelegate = load
        defer {
            view.navigationDelegate = nil
            view.stopLoading()
        }
        XCTAssertThrowsError(try DocumentConverter.renderWebPage(view))
        let html = "<html><body><h1>Pagefin</h1><p>Printed from a web page.</p></body></html>"
        _ = try XCTUnwrap(view.loadHTMLString(html, baseURL: nil))
        await fulfillment(of: [load.completed], timeout: 60)
        guard load.success == true else { return XCTFail("The local page did not finish loading") }
        XCTAssertFalse(view.isLoading)
        let url = try DocumentConverter.renderWebPage(view)
        defer { try? FileManager.default.removeItem(at: url) }
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertTrue(pdf.string?.contains("Pagefin") == true)
        XCTAssertTrue(pdf.string?.contains("Printed from a web page.") == true)
    }

    @MainActor func testCreatePDF() throws {
        let doc = try WordDocument.make(pages: ["Pagefin & test"])
        XCTAssertTrue(try OfficeText.read(doc, kind: "docx").contains("Pagefin & test"))
        let book = try Workbook.make(tables: [TableData(rows: [["A", "B"], ["Receipt", "42"]])])
        XCTAssertTrue(try OfficeText.read(book, kind: "xlsx").contains("Receipt"))
        let deck = try WordDocument.package([
            ("ppt/slides/slide1.xml", "<a:p xmlns:a=\"test\"><a:t>Summary</a:t></a:p>")
        ])
        XCTAssertTrue(try OfficeText.read(deck, kind: "pptm").contains("Summary"))
        XCTAssertThrowsError(try OfficeText.read(Data(doc.prefix(200)), kind: "docx"))
        let url = try DocumentConverter.printText(String(repeating: "Pagefin report\n", count: 150))
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertGreaterThan(try XCTUnwrap(PDFDocument(url: url)).pageCount, 1)
    }
}
#endif

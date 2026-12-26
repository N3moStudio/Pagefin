import XCTest

@testable import Pagefin

final class PagefinTests: XCTestCase {
    private func page(_ value: String) -> Sheet { Sheet(lines: [TextLine(value: value, box: .zero)]) }

    func testMissingPageInsertIgnoreAndMove() throws {
        var scan = Scan()
        let one = page("Receipt\nPage 1 of 3")
        let two = page("2 / 3")
        let three = page("3 of 3")
        scan.insert(one, at: 0)
        scan.insert(three, at: 1)
        XCTAssertEqual(scan.gap?.missing, 2)
        var ignored = scan
        ignored.ignoredGaps.insert(try XCTUnwrap(scan.gap).key)
        XCTAssertNil(ignored.gap)
        scan.insert(two, at: 1)
        XCTAssertNil(scan.gap)
        scan.move(two.id, to: three.id)
        XCTAssertEqual(scan.pages.map(\.id), [one.id, three.id, two.id])
        XCTAssertNil(scan.gap)
        XCTAssertEqual(scan.pageIssue?.kind, .order(2, 1))
        XCTAssertNil(Scan(pages: [page("3"), page("5")]).gap)
        XCTAssertNil(Scan(pages: [one, page("Page 3 of 4")]).gap)
    }

    func testRetakeUndoAndDraftRecovery() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try Archive(folder: url)
        var scan = Scan()
        scan.insert(page("Marina Studio\n2026-06-18"), at: 0)
        XCTAssertEqual(scan.title, "Marina Studio · 2026-06-18")
        scan.pages[0].correction = "Fixed"
        let original = scan.pages[0]
        let previous = scan.replace(at: 0, with: page("New scan"))
        XCTAssertEqual(scan.pages[0].id, original.id)
        XCTAssertNotEqual(scan.pages[0].image, original.image)
        XCTAssertEqual(scan.pages[0].text, "New scan")
        _ = scan.replace(at: 0, with: previous)
        XCTAssertEqual(scan.pages[0], original)
        try store.save([scan])
        var restored = try XCTUnwrap(Archive(folder: url).load().first)
        XCTAssertTrue(restored.draft)
        XCTAssertEqual(scan, restored)
        restored.insert(page("Append"), at: 1)
        XCTAssertEqual(restored.id, scan.id)
        XCTAssertEqual(restored.title, scan.title)
        XCTAssertEqual(restored.pages.first?.text, "Fixed")
    }

    func testTitleSafetyAndNoIncidentalGaps() throws {
        XCTAssertTrue(Scan.suggestTitle(from: "", fallback: Date()).hasPrefix("Scan · "))
        XCTAssertEqual(Scan(title: "../Memo:ABC").filename, "-Memo-ABC")
        XCTAssertNil(Scan(pages: [page("12/03/2026"), page("14/03/2026")]).gap)
        XCTAssertNil(Scan(pages: [page("Page 1 of 3"), page("Page 5 of 6")]).gap)
        let xml = try WordDocument.make(pages: ["One & two", "Three"])
        XCTAssertNotNil(xml.range(of: Data("One &amp; two".utf8)))
        XCTAssertNotNil(xml.range(of: Data("<w:pageBreakBefore/>".utf8)))
    }

    func testArchiveCleanupAndDamagedCatalog() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try Archive(folder: url)
        let current = page("Source")
        let obsolete = page("Obsolete")
        for item in [current, obsolete] {
            for thumb in [true, false] { try Data([1]).write(to: archive.image(item.image, thumbnail: thumb)) }
        }
        try archive.removeUnusedImages(in: [Scan(pages: [current])])
        for thumb in [true, false] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(current.image, thumbnail: thumb).path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: archive.image(obsolete.image, thumbnail: thumb).path))
        }
        try Data("not JSON".utf8).write(to: url.appendingPathComponent("scans.json"))
        XCTAssertThrowsError(try archive.load())
    }

    func testStackAuditAndCatalogMigration() throws {
        let stack = { (names: [String]) in Scan(pages: names.map(self.page)) }
        let range = stack(["Page 1 of 4", "Page 4 of 4"])
        XCTAssertEqual(range.gap?.missing, 2)
        XCTAssertEqual(range.gap?.end, 3)
        XCTAssertEqual(stack(["Page 1", "Page 2", "Page 2", "Page 3"]).pageIssue?.kind, .duplicate(1, 2))
        XCTAssertEqual(stack(["1", "3", "2"]).pageIssue?.kind, .order(2, 1))
        XCTAssertNil(stack(["3/12", "5/12"]).pageIssue)
        XCTAssertNil(stack(["Page 1", "Unnumbered", "Page 3"]).gap)
        XCTAssertNil(stack(["Page 1", "Page 2", "Page 3"]).pageIssue)
        XCTAssertEqual(stack(["INVOICE"]).category, .invoice)
        XCTAssertEqual(stack(["Sales tax and subtotal"]).category, .receipt)
        XCTAssertEqual(stack(["Rental Agreement"]).category, .contract)
        let previous = """
            {"id":"886C5CEE-D037-4D1C-8C99-ABB9F4585A55","title":"Old","modified":10,"draft":true,
            "pages":[{"id":"38C55822-AC47-491F-AC2A-75A72E2DC544","image":"E52458FB-E3D5-4C2F-B540-4713954B6B80","lines":[]}],"ignoredGaps":[]}
            """
        XCTAssertEqual(try JSONDecoder().decode(Scan.self, from: Data(previous.utf8)).pages.count, 1)
    }
}

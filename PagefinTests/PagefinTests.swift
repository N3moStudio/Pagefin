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

    func testTiltedPaperBoundary() throws {
        let w = 240
        let h = 320
        var image = [UInt8](repeating: 65, count: w * h)
        XCTAssertNil(PaperEdges.detect(image, width: w, height: h))
        for y in 0..<h {
            for x in 0..<w {
                let u = Double(x) - 120
                let v = Double(y) - 160
                if abs(u - 0.048 * v) < 100 && abs(v + 0.048 * u) < 135 {
                    image[y * w + x] = ((y % 25) < 3 && x > 50 && x < 190) ? 0 : 250
                }
            }
        }
        let p = try XCTUnwrap(PaperEdges.detect(image, width: w, height: h))
        XCTAssertEqual(p[0].x, 0.057, accuracy: 0.012)
        XCTAssertEqual(p[0].y, 0.094, accuracy: 0.012)
        XCTAssertEqual(p[2].x, 0.944, accuracy: 0.012)
        XCTAssertEqual(p[2].y, 0.906, accuracy: 0.012)
    }

    func testQualityWarnings() {
        let white = [UInt8](repeating: 255, count: 64 * 64)
        XCTAssertEqual(QualityCheck.assess(white, width: 64, height: 64, lines: []), [.blank])
        var faded = white
        faded[100] = 220
        XCTAssertEqual(QualityCheck.assess(faded, width: 64, height: 64, lines: []), [.lowContrast])
        var dark = white
        for i in 0..<64 * 32 { dark[i] = 90 }
        let clipped = TextLine(value: "Cut off", box: CGRect(x: 0.001, y: 0.1, width: 0.4, height: 0.08))
        let issues = QualityCheck.assess(dark, width: 64, height: 64, lines: [clipped])
        XCTAssertTrue(issues.contains(.shadow))
        XCTAssertTrue(issues.contains(.clipped))
        var glare = [UInt8](repeating: 182, count: 4096)
        for y in 16..<24 { for x in 16..<24 { glare[64 * y + x] = 255 } }
        XCTAssertTrue(QualityCheck.assess(glare, width: 64, height: 64, lines: []).contains(.glare))
        let blur = (0..<4096).map { UInt8(abs($0 % 32 - 16) * 12) }
        XCTAssertTrue(QualityCheck.assess(blur, width: 64, height: 64, lines: []).contains(.blur))
    }

    func testTablesAndXLSX() throws {
        let lines = ["Item", "Cost", "Camera", "$50"].enumerated().map { i, value in
            TextLine(
                value: value, box: CGRect(x: i % 2 == 0 ? 0.1 : 0.6, y: i < 2 ? 0.7 : 0.5, width: 0.2, height: 0.05))
        }
        let table = try XCTUnwrap(TableData.aligned(lines.reversed()))
        XCTAssertEqual(table.rows, [["Item", "Cost"], ["Camera", "$50"]])
        XCTAssertEqual(Workbook.column(26), "AA")
        XCTAssertEqual(Workbook.column(16383), "XFD")
        let file = try Workbook.make(tables: [table, TableData(rows: [["=1+1", "x&y"]])])
        for text in ["xl/worksheets/sheet2.xml", "=1+1", "x&amp;y", "inlineStr"] {
            XCTAssertNotNil(file.range(of: Data(text.utf8)))
        }
        XCTAssertNil(file.range(of: Data("<f>".utf8)))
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
        XCTAssertEqual(stack(["Page 2 of 3", "Page 3 of 3"]).gap?.after, -1)
        XCTAssertEqual(stack(["Page 1 of 4", "Page 2 of 4"]).gap?.end, 4)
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

extension PagefinTests {
    func testPaperAgainstUnevenLight() throws {
        let w = 384
        let h = 216
        var pixels = (0..<(w * h)).map { UInt8(60 + ($0 % w) / 3) }
        XCTAssertNil(PaperEdges.contour(pixels, width: w, height: h))
        for y in 35..<175 {
            for x in 140..<243 { pixels[y * w + x] = 15 }
        }
        XCTAssertNil(PaperEdges.contour(pixels, width: w, height: h), "A dark screen is not paper")
        for y in 35..<175 {
            for x in 140..<243 { pixels[y * w + x] = UInt8(204 + y / 7) }
        }
        let corners = try XCTUnwrap(PaperEdges.contour(pixels, width: w, height: h))
        XCTAssertEqual(corners[0].x, 140.0 / 384, accuracy: 0.02)
        XCTAssertEqual(corners[2].y, 175.0 / 216, accuracy: 0.02)
    }

    func testImportedPhotoEdgeSupport() {
        let corners = [
            CGPoint(x: 0.2, y: 0.15), CGPoint(x: 0.8, y: 0.15), CGPoint(x: 0.8, y: 0.85), CGPoint(x: 0.2, y: 0.85),
        ]
        var pixels = [UInt8](repeating: 218, count: 10000)
        func sides() -> Int { PaperEdges.supportedSides(corners, pixels: pixels, width: 100, height: 100) }
        XCTAssertEqual(sides(), 0)
        for y in 15..<85 {
            for x in 20..<80 { pixels[y * 100 + x] = 235 }
        }
        XCTAssertEqual(sides(), 4)
        for i in pixels.indices { pixels[i] = UInt8(130 + (i / 100) / 2 + (i % 100) / 3) }
        XCTAssertEqual(sides(), 0)
        XCTAssertNil(PaperEdges.detect(pixels, width: 100, height: 100))
    }

    func testDiagnosticsOptInRotationAndErasure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = Trace(folder: folder, limit: 180)
        log.record("private.off")
        var snapshot = await log.snapshot()
        XCTAssertTrue(snapshot.text.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        log.setEnabled(true)
        for i in 1...25 { log.record("test.metrics", ["sample": i]) }
        log.setEnabled(false)
        log.record("ignored")
        snapshot = await log.snapshot()
        XCTAssertFalse(snapshot.failed)
        XCTAssertLessThanOrEqual(snapshot.text.utf8.count, 360)
        XCTAssertTrue(snapshot.text.contains("sample=25"))
        XCTAssertFalse(snapshot.text.contains("sample=1\n"))
        XCTAssertFalse(snapshot.text.contains("ignored"))
        let next = Trace(folder: folder)
        let restored = await next.snapshot()
        XCTAssertEqual(restored.text, snapshot.text)
        let cleared = await next.snapshot(clear: true)
        XCTAssertFalse(cleared.failed)
        XCTAssertTrue(cleared.text.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

extension PagefinTests {
    func testCropLoupeStaysOnScreenAndOutOfTheWay() {
        for size in [
            CGSize(width: 310, height: 400), CGSize(width: 342, height: 552),
            CGSize(width: 298, height: 270), CGSize(width: 330, height: 185),
        ] {
            for u in 0...10 {
                for v in 0...10 {
                    let touch = CGPoint(x: CGFloat(u) * size.width / 10, y: CGFloat(v) * size.height / 10)
                    let lens = Loupe(touch: touch, bounds: size)
                    let radius = lens.diameter / 2
                    XCTAssertGreaterThanOrEqual(lens.center.x, radius)
                    XCTAssertLessThanOrEqual(lens.center.x + radius, size.width)
                    XCTAssertGreaterThanOrEqual(lens.center.y, radius)
                    XCTAssertLessThanOrEqual(lens.center.y + radius, size.height)
                    XCTAssertGreaterThanOrEqual(hypot(lens.center.x - touch.x, lens.center.y - touch.y) - radius, 40)
                }
            }
        }
    }
}

extension PagefinTests {
    func testToolDescriptionsAndSources() {
        let tools = Tool.allCases
        XCTAssertEqual(Set(tools.map(\.id)).count, tools.count)
        XCTAssertEqual(Set(tools.map(\.heading)).count, tools.count)
        for tool in tools {
            XCTAssertFalse(tool.detail.isEmpty)
            XCTAssertFalse(tool.purpose.isEmpty)
            XCTAssertEqual(tool.pdfOnly, tool == .compress || tool == .images)
        }
        XCTAssertTrue(Tool.images.purpose.contains("JPEG"))
        XCTAssertTrue(Tool.images.purpose.contains("PNG"))
        XCTAssertTrue(Tool.handwriting.purpose.contains("ink"))
    }
}

extension PagefinTests {
    private var outline: LiveFrame {
        LiveFrame(
            corners: [
                CGPoint(x: 0.12, y: 0.2), CGPoint(x: 0.88, y: 0.2),
                CGPoint(x: 0.88, y: 0.8), CGPoint(x: 0.12, y: 0.8),
            ],
            mode: 1, edgeScore: 73, light: 180, sharpness: 330, detail: 65)
    }

    func testShutterRequiresStablePageAndRemoval() {
        var shutter = LiveShutter()
        for i in 0..<4 {
            XCTAssertEqual(shutter.update(outline, at: Double(i) / 8, auto: true), i == 3)
        }
        XCTAssertEqual(shutter.steadyMS, 375)
        shutter.saved()
        for i in 4..<20 {
            // A momentary loss of detection must not duplicate the page.
            let frame = (6...10).contains(i) ? LiveFrame() : outline
            XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true))
        }
        for i in 0..<16 {
            XCTAssertFalse(shutter.update(LiveFrame(light: 150, detail: 22), at: 2.5 + Double(i) / 100, auto: true))
        }
        XCTAssertEqual(shutter.guide, .turn)
        for i in 20..<28 { XCTAssertFalse(shutter.update(LiveFrame(), at: Double(i) / 8, auto: true)) }
        for i in 28..<32 {
            XCTAssertEqual(shutter.update(outline, at: Double(i) / 8, auto: true), i == 31)
        }
    }

    func testShutterRejectsGlareBlurWeakEdgesAndJumps() {
        var shutter = LiveShutter()
        for i in 0..<16 {
            var frame = outline
            if i.isMultiple(of: 2) { frame.corners[1].x -= 0.055 }
            XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true))
        }
        for reason in [LiveShutter.Guide.dark, .focus, .reflection, .angle, .contrast, .back, .searching] {
            var frame = outline
            switch reason {
            case .dark: frame.light = 24
            case .focus: frame.sharpness = 60
            case .reflection: frame.glare = true
            case .angle: frame.skew = 155
            case .contrast: frame.edgeScore = 44
            case .back: frame.corners[0].x = 0.002
            default: frame.mode = 0
            }
            for i in 0..<6 { XCTAssertFalse(shutter.update(frame, at: 3 + Double(i) / 8, auto: true)) }
            XCTAssertEqual(shutter.guide, reason)
        }
        XCTAssertEqual(outline.vertices["trX"], 880)
        XCTAssertEqual(outline.vertices.count, 8)
        for i in 0..<10 { XCTAssertFalse(shutter.update(outline, at: 5 + Double(i) / 8, auto: false)) }
        XCTAssertEqual(shutter.guide, .ready)
        XCTAssertFalse(shutter.update(outline, at: 12, auto: true))
    }
}

extension PagefinTests {
    func testFavoritesMatchCompletePhrasesAndKeepAmbiguousMatches() throws {
        let tax = ExportFavorite(name: "Taxes", keywords: "tax, income statement", automatic: true)
        let travel = ExportFavorite(name: "Travel", keywords: "cafe, train", automatic: true)
        let list = [tax, travel]
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("Taxi, training")]), [])
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("INCOME\nStatement")]), [tax])
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("Café"), page("Tax")]), list)
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("income"), page("statement")]), [])
        let preset = ExportFavorite(name: "Studio", naming: .merchant)
        let filename = preset.filename(for: Scan(pages: [page("Receipt\nMarina/Studio")]))
        XCTAssertTrue(filename.contains("Marina"))
        XCTAssertFalse(filename.contains("/"))
        XCTAssertEqual(try JSONDecoder().decode(ExportFavorite.self, from: JSONEncoder().encode(preset)), preset)
    }

    func testAutomaticFilingRequiresOneApprovedFolderAndReadablePages() {
        var favorite = ExportFavorite(name: "Tax", bookmark: Data([1]), keywords: "Tax", automatic: true)
        var invoice = page("Tax receipt")
        invoice.recognition = .automatic
        var scan = Scan(pages: [invoice])
        func route() -> ExportFavorite? { ExportFavorite.automaticDestination([favorite], scan: scan) }
        XCTAssertEqual(route(), favorite)
        XCTAssertNil(ExportFavorite.automaticDestination([favorite, favorite], scan: scan))
        favorite.automatic = false
        XCTAssertNil(route())
        favorite.automatic = true
        favorite.bookmark = nil
        XCTAssertNil(route())
        favorite.bookmark = Data([2])
        var second = page("Account summary")
        second.recognition = .failed
        scan.pages.append(second)
        XCTAssertNil(route())
        scan.pages[1].recognition = .automatic
        scan.pages[1].awaitingOCR = true
        XCTAssertNil(route())
        scan.pages[1].awaitingOCR = nil
        scan.pages[1].quality = [.clipped]
        XCTAssertNil(route())
        scan.pages[1].quality = []
        XCTAssertEqual(route(), favorite)
        scan.pages[1].recognition = .empty
        XCTAssertNil(route())
    }

    func testFilingRollsBackFailedBatchesAndKeepsExistingFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = dir.appendingPathComponent("Filed")
        let file = dir.appendingPathComponent("Invoice.pdf")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data([1]).write(to: file)
        let saved = try XCTUnwrap(ExportFavorite.copy([file], into: folder).first)
        try Data([2]).write(to: file)
        XCTAssertThrowsError(try ExportFavorite.copy([file, dir.appendingPathComponent("Missing")], into: folder))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Invoice.pdf"])
        let copy = try XCTUnwrap(ExportFavorite.copy([file], into: folder).first)
        XCTAssertEqual(copy.lastPathComponent, "Invoice 2.pdf")
        XCTAssertEqual(try Data(contentsOf: saved), Data([1]))
        XCTAssertEqual(try Data(contentsOf: copy), Data([2]))
    }
}

extension PagefinTests {
    func testSplitKeepsSelectionOrderAndRejectsMistakes() throws {
        let doc = Scan(title: "Mixed", pages: [page("one"), page("two"), page("three"), page("four")])
        let selection = try XCTUnwrap(doc.extracted("4, 1–2", separate: false).first)
        XCTAssertEqual(selection.pages.map(\.text), ["four", "one", "two"])
        XCTAssertNotEqual(selection.pages[0].id, doc.pages[3].id)
        XCTAssertEqual(try doc.extracted("", separate: true).count, 4)
        for invalid in ["0", "1-9", "1,1", "2,,3", "-1", "1-2,2", "3-1", "1-2-3"] {
            XCTAssertThrowsError(try doc.extracted(invalid, separate: true))
        }
    }
    func testSmartFoldersAndTags() {
        var a = page("Union Station")
        a.signature = "image1"
        var b = page("Invoice")
        b.signature = "image2"
        var first = Scan(pages: [a, b])
        first.tags = Scan.tags(from: " Auto ,auto, 2026, ")
        let second = Scan(pages: [a, b])
        let third = Scan(pages: [b, a])
        XCTAssertEqual(first.tags, ["Auto", "2026"])
        XCTAssertTrue(first.matches("AUTO"))
        XCTAssertTrue(first.matches("station"))
        XCTAssertEqual(SmartGroup.duplicateIDs([first, second, third]), [first.id, second.id])
    }
    func testReceiptPreservesPrintedAmounts() {
        let details = ReceiptDetails(
            "Marina Cafe\nReceipt\n2026-09-11\nSubtotal  $12.00\nSales Tax  $1.20\nTotal $13.20")
        XCTAssertEqual(details.merchant, "Marina Cafe")
        XCTAssertEqual(details.date, "2026-09-11")
        XCTAssertEqual(details.subtotal, "$12.00")
        XCTAssertEqual(details.tax, "$1.20")
        XCTAssertEqual(details.total, "$13.20")
        XCTAssertNil(ReceiptDetails("Subtotal 42.00").total)
    }
    func testSeparatedReceiptLabelsAndFalseTotals() {
        let receipt = ReceiptDetails(
            "West Pier\nSubtotal\n1.020,00 €\nVAT 20%\n204,00 €\nGratuity 6,00 €\nGrand total:\nEUR 1.230,00\nTotal savings 3,00\nTotal items 18"
        )
        XCTAssertEqual(receipt.subtotal, "1.020,00 €")
        XCTAssertEqual(receipt.tax, "204,00 €")
        XCTAssertEqual(receipt.tip, "6,00 €")
        XCTAssertEqual(receipt.total, "EUR 1.230,00")
        XCTAssertNil(ReceiptDetails("Tax ID 1234567\nTotal discounts 200").tax)
        XCTAssertNil(ReceiptDetails("Total points 200\nTotal items 4").total)
        let copied = ReceiptDetails("=SUM(1,2)\nTotal $14.00").table
        XCTAssertTrue(copied.contains("\n'=SUM(1,2)\t"))
    }
    func testBookModeKeepsTheSavedPrintUntilTheNextSuccessfulShot() {
        let original = (0..<384).map { $0.isMultiple(of: 3) ? 6 : 56 }
        let other = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: original)
        var shutter = LiveShutter()
        shutter.saved()
        var time = 0.0
        func step(_ page: [Int]?, auto: Bool = true) -> Bool {
            time += 0.125
            return shutter.update(
                page == nil ? LiveFrame() : outline, at: time, auto: auto, turn: &turn, printGrid: page)
        }
        for frames in 4...6 {
            for _ in 0..<2 { XCTAssertFalse(step(nil)) }
            for _ in 0..<frames { XCTAssertFalse(step(other)) }
            XCTAssertTrue(turn.ready)
            XCTAssertEqual(shutter.guide, .steady)
            for _ in 0..<9 { XCTAssertFalse(step(original)) }
            XCTAssertEqual(shutter.guide, .turn)
            XCTAssertFalse(turn.ready)
            XCTAssertEqual(turn.reference, original)
        }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        XCTAssertFalse(step(other, auto: false))
        for _ in 0..<8 { XCTAssertFalse(step(other)) }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        time += 2
        for _ in 0..<8 { XCTAssertFalse(step(other)) }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        XCTAssertTrue(step(other))
        XCTAssertEqual(turn.reference, original)
        // No saved() call. Simulate a failed write followed by the old page.
        for _ in 0..<6 { XCTAssertFalse(step(original)) }
        XCTAssertEqual(shutter.guide, .turn)
    }

    func testBookPrintHandlesPaddedCameraRowsAndInvalidInput() {
        let width = 160
        let height = 240
        let stride = width * 4 + 64
        var padded = [UInt8](repeating: 220, count: height * stride)
        var packed = [UInt8](repeating: 220, count: height * width * 4)
        for y in Swift.stride(from: 0, to: height, by: 20) {
            for x in 0..<width {
                padded[(y + 1) * stride + x * 4 + 1] = 40
                packed[((y + 1) * width + x) * 4 + 1] = 40
            }
        }
        let corners = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        func sample(_ pixels: [UInt8], _ rowBytes: Int, _ q: [CGPoint]) -> [Int] {
            pixels.withUnsafeBytes { BookPrint.sample($0, width: width, height: height, stride: rowBytes, corners: q) }
        }
        let grid = sample(packed, width * 4, corners)
        XCTAssertEqual(grid.count, 384)
        XCTAssertEqual(grid.max(), 60)
        XCTAssertEqual(grid.min(), 0)
        XCTAssertEqual(sample(padded, stride, corners), grid)
        XCTAssertTrue(sample(Array(padded.dropLast()), stride, corners).isEmpty)
        XCTAssertTrue(sample(packed, width * 4 - 1, corners).isEmpty)
        XCTAssertTrue(sample(packed, width * 4, []).isEmpty)
        var bad = corners
        bad[1].x = .nan
        XCTAssertTrue(sample(packed, width * 4, bad).isEmpty)
    }

    func testBookPrintKeepsRowsAlignedWhenTheTopEdgeIsFartherAway() {
        let width = 160
        let height = 960
        let corners = [
            CGPoint(x: 0.25, y: 0), CGPoint(x: 0.75, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1),
        ]
        // The far edge is half as wide as the near edge. Horizontal rules
        // equally spaced on paper appear at v / (2 - v) on the camera.
        var pixels = [UInt8](repeating: 220, count: height * width * 4)
        for row in Swift.stride(from: 0, to: 24, by: 2) {
            let v = (Double(row) + 0.5) / 24
            let center = Int(v / (2 - v) * Double(height))
            for y in (center - 1)...(center + 1) {
                for x in 0..<width { pixels[(y * width + x) * 4 + 1] = 40 }
            }
        }
        func sample(_ q: [CGPoint]) -> [Int] {
            pixels.withUnsafeBytes {
                BookPrint.sample($0, width: width, height: height, stride: width * 4, corners: q)
            }
        }
        let grid = sample(corners)
        XCTAssertEqual(grid.count, 384)
        XCTAssertTrue(
            grid.enumerated().allSatisfy { i, value in
                value == ((i / 16).isMultiple(of: 2) ? 60 : 0)
            })
        XCTAssertTrue(sample(Array(repeating: .zero, count: 4)).isEmpty)
        XCTAssertTrue(sample([corners[0], corners[2], corners[1], corners[3]]).isEmpty)
    }

    func testBookModeAcceptsDistinctSparsePagesAfterACompleteTurn() {
        // Two lightly printed pages, each occupying one sixteenth of the
        // grid, with no overlapping text. A few changed cells alone still
        // cannot arm the shutter.
        let left = (0..<384).map { $0 % 16 == 2 ? 55 : 4 }
        let right = (0..<384).map { $0 % 16 == 13 ? 55 : 4 }
        var turn = PageTurn(reference: left)
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(right, disrupted: false)) }
        XCTAssertTrue(turn.update(right, disrupted: false))

        var edited = left
        for i in 0..<16 { edited[i] = 55 }
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<8 { XCTAssertFalse(turn.update(edited, disrupted: false)) }
        XCTAssertFalse(turn.ready)
    }

    func testBookModeRejectsReframedPrintAfterLosingTheOutline() {
        func pattern(_ dx: Int, _ dy: Int) -> [Int] {
            var cells = [Int](repeating: 2, count: 16 * 24)
            for y in 2...21 {
                for x in 1...14 where (x * 7 + y * 11 + x * y) % 13 < 5 {
                    cells[(y + dy) * 16 + x + dx] = dx == 0 && dy == 0 ? 60 : 48
                }
            }
            return cells
        }
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1)] {
            var turn = PageTurn(reference: pattern(0, 0))
            for _ in 0..<3 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
            for _ in 0..<8 { XCTAssertFalse(turn.update(pattern(dx, dy), disrupted: false)) }
        }
    }

    func testBookModeRejectsTransientDisruptionsAndSamePrint() {
        let a = (0..<384).map { $0.isMultiple(of: 3) ? 6 : 56 }
        let b = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: a)
        for _ in 0..<5 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<7 { XCTAssertFalse(turn.update(a, disrupted: false)) }
        // The old page returned, so a new interruption is required.
        for _ in 0..<5 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        XCTAssertTrue(turn.update(b, disrupted: false))
        XCTAssertFalse(turn.update(b, disrupted: false))
    }
    func testBookModeGuardsAgainstExposureAndLongBlankInterruptions() {
        let page = (0..<384).map { $0.isMultiple(of: 4) ? 6 : 56 }
        let darker = page.map { $0 / 2 }
        let next = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: page)
        var shutter = LiveShutter()
        shutter.saved()
        for i in 1...20 {
            XCTAssertFalse(shutter.update(LiveFrame(), at: Double(i) / 10, auto: true, waitForNewPrint: true))
            XCTAssertEqual(shutter.guide, .turn)
            XCTAssertFalse(turn.update(nil, disrupted: true))
        }
        for _ in 1...7 { XCTAssertFalse(turn.update(darker, disrupted: false)) }
        for _ in 1...4 {
            XCTAssertFalse(turn.update(nil, disrupted: true))
            XCTAssertFalse(turn.update(next, disrupted: false))
        }
        for _ in 1...5 { XCTAssertFalse(turn.update(next, disrupted: false)) }
    }
    func testAutoCaptureDefersSmallOffAxisAndAmbiguousLandscapeRegions() {
        func frame(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> LiveFrame {
            LiveFrame(
                corners: [
                    CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y + h), CGPoint(x: x, y: y + h),
                ],
                mode: 1, edgeScore: 65, light: 160, sharpness: 140, detail: 120)
        }
        let offAxis = frame(0.07, 0.30, 0.46, 0.4)
        XCTAssertFalse(offAxis.trusted)
        XCTAssertEqual(offAxis.problem, .center)
        XCTAssertTrue(frame(0.27, 0.30, 0.46, 0.4).trusted)
        var landscape = frame(0.07, 0.32, 0.86, 0.36)
        landscape.edgeScore = 62
        XCTAssertFalse(landscape.trusted)
        landscape.edgeScore = 70
        XCTAssertTrue(landscape.trusted)
        var card = frame(0.10, 0.36, 0.80, 0.28)
        card.edgeScore = 62
        XCTAssertTrue(card.trusted)
    }
    func testSharperFrameNeedsMatchingStableCorners() {
        var frame = LiveFrame(
            corners: [
                CGPoint(x: 0.15, y: 0.2), CGPoint(x: 0.85, y: 0.2), CGPoint(x: 0.85, y: 0.8), CGPoint(x: 0.15, y: 0.8),
            ], mode: 1, edgeScore: 80, light: 170, sharpness: 130, detail: 75)
        var prior = frame
        prior.sharpness = 200
        XCTAssertTrue(FrameChoice.preferPrior(prior, over: frame))
        prior.glare = true
        XCTAssertFalse(FrameChoice.preferPrior(prior, over: frame))
        prior.glare = false
        frame.corners[0].x += 0.12
        XCTAssertFalse(FrameChoice.preferPrior(prior, over: frame))
    }
}

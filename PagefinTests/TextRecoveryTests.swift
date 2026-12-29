import XCTest

@testable import Pagefin

final class TextRecoveryTests: XCTestCase {
    private func row(_ value: String, _ y: CGFloat, confidence: Float? = 0.96) -> TextLine {
        TextLine(value: value, box: CGRect(x: 0.1, y: y, width: 0.7, height: 0.04), confidence: confidence)
    }

    func testRetryAndSparsePDFDecisions() {
        let page = [row("Title", 0.9), row("Body", 0.7), row("Credit", 0.1)]
        XCTAssertFalse(TextRecovery.needsRetry(page))
        XCTAssertTrue(TextRecovery.needsRetry([]))
        XCTAssertTrue(TextRecovery.needsRetry(page + [row("Faint", 0.4, confidence: 0.3)]))
        XCTAssertTrue(TextRecovery.sparseLayer([page[0], page[2]]))
        XCTAssertFalse(TextRecovery.sparseLayer(page))
    }

    func testRetryFillsGapsAndKeepsTypedTextAndNumbers() {
        let original = [row("Heading", 0.9, confidence: nil), row("TotaI 128", 0.4, confidence: 0.5)]
        let extra = [
            row("HEADING", 0.9), row("New line", 0.6), row("New line", 0.601),
            row("noise", 0.5, confidence: 0.32), row("Total 123", 0.4),
        ]
        let lines = TextRecovery.combine(original, with: extra)
        XCTAssertEqual(lines.map(\.value), ["Heading", "New line", "TotaI 128"])
        XCTAssertEqual(lines.last?.uncertainWords, ["TotaI", "128"])
        let better = TextRecovery.combine(original, with: [row("Total 128", 0.401)])
        XCTAssertEqual(better.last?.value, "Total 128")
    }

    func testRetryPreservesAmountsDatesAndIdentifiersWhenOnlyTheDigitsMatch() {
        let cases = [
            ("Total $12.34", "Total $1234"),
            ("Refund -42.75", "Refund 42.75"),
            ("Total (42.75)", "Total 42.75"),
            ("VAT 8.5%", "VAT 85%"),
            ("Total EUR 9,99", "Total USD 9,99"),
            ("Total DKK 60", "Total NOK 60"),
            ("Total 1.200,00 €", "Total 1,200.00 €"),
            ("Due 1/12/26", "Due 11/2/26"),
            ("Serial AX-2041", "Serial AY-2041"),
            ("Qty 12 34", "Qty 1 234"),
            ("Balance − 19.00", "Balance + 19.00"),
        ]
        for (original, retry) in cases {
            let lines = TextRecovery.combine([row(original, 0.6, confidence: 0.42)], with: [row(retry, 0.6)])
            XCTAssertEqual(lines.map(\.value), [original])
            XCTAssertEqual(lines.first?.alternatives?.first, retry)
            XCTAssertFalse(lines.first?.uncertainWords?.isEmpty ?? true)
        }
    }

    func testReceiptDetailsPreserveSignedAndGroupedAmountsAfterReview() throws {
        for printed in ["− $42.75", "$−42.75", "(€ 1.020,00)", "1\u{202F}234,50 €", "12.50-", "١٬٢٣٤٫٥٠", "DKK 60"] {
            var line = row("Total 4275", 0.7)
            line.alternatives = ["Total \(printed)"]
            let page = Sheet(lines: [line])
            let conflict = try XCTUnwrap(page.numberConflicts.first)
            let reviewed = try XCTUnwrap(page.resolving(conflict, with: "Total \(printed)"))
            let details = ReceiptDetails(reviewed.text)
            XCTAssertEqual(details.total, printed)
            XCTAssertTrue(details.table.hasSuffix("\t" + printed), details.table)
            XCTAssertEqual(ReceiptDetails("Total\n\(printed)").total, printed)
        }
        XCTAssertEqual(ReceiptDetails("Total -12.50").total, "-12.50")
        XCTAssertTrue(ReceiptDetails("Total -12.50").table.hasSuffix("\t'-12.50"))
        for malformed in ["12.3.4", "12/24/26", "12.3456", "(12.50", "34.50)", "1,23,45"] {
            XCTAssertNil(ReceiptDetails("Total \(malformed)").total, malformed)
        }
    }

    func testConflictingStrongReadingsKeepOriginalAndPauseAutomaticFiling() throws {
        let primary = row("Total $12.34", 0.7, confidence: 0.92)
        let other = row("Total $1234", 0.7, confidence: 0.97)
        let lines = TextRecovery.combine([primary], with: [other])
        XCTAssertEqual(lines.first?.value, primary.value)
        XCTAssertEqual(lines.first?.alternatives, [other.value])
        let favorite = ExportFavorite(name: "Receipts", bookmark: Data([1]), keywords: "Total", automatic: true)
        let page = Sheet(lines: lines, recognition: .automatic)
        let matches = ExportFavorite.matching([favorite], pages: [page])
        XCTAssertEqual(matches, [favorite])
        XCTAssertNil(ExportFavorite.automaticDestination(matches, scan: Scan(pages: [page])))
        XCTAssertEqual(ReceiptDetails(page.text).total, "$12.34")
    }

    func testAcceptingOneRepeatedAmountPreservesOtherRowsAndPDFCoordinates() throws {
        var first = row("Fee $7.00", 0.75)
        first.alternatives = ["Fee $700", "Fee $700", "FEE $7.00"]
        first.uncertainWords = ["$7.00"]
        var second = first
        second.box.origin.y = 0.25
        let page = Sheet(lines: [row("Receipt", 0.9), first, second], recognition: .automatic)
        let conflicts = page.numberConflicts
        XCTAssertEqual(conflicts.map(\.id), [1, 2])
        let dispute = try XCTUnwrap(conflicts.last)
        XCTAssertEqual(dispute.alternatives, ["Fee $700"])
        XCTAssertNil(page.resolving(dispute, with: "Fee $1.00"))
        let corrected = try XCTUnwrap(page.resolving(dispute, with: "Fee $700"))
        XCTAssertEqual(corrected.text, "Receipt\nFee $7.00\nFee $700")
        XCTAssertEqual(corrected.numberConflicts.map(\.id), [1])
        XCTAssertEqual(corrected.searchableLines.map(\.box), page.lines.map(\.box))
        XCTAssertEqual(corrected.searchableLines.map(\.value), ["Receipt", "Fee $7.00", "Fee $700"])
        XCTAssertNil(corrected.resolving(dispute, with: "Fee $7.00"))
        let reviewed = try XCTUnwrap(corrected.resolving(try XCTUnwrap(conflicts.first), with: "Fee $7.00"))
        XCTAssertFalse(reviewed.hasDisputedNumbers)
        XCTAssertEqual(reviewed.text, corrected.text)
        XCTAssertEqual(reviewed.image, page.image)
        XCTAssertEqual(try JSONDecoder().decode(Sheet.self, from: JSONEncoder().encode(reviewed)), reviewed)
        XCTAssertEqual(page.text, "Receipt\nFee $7.00\nFee $7.00")
    }

    func testReviewPreservesManualEditsAndRejectsStaleOrAmbiguousTargets() throws {
        var line = row("Order #341", 0.6)
        line.alternatives = ["Order #347"]
        var page = Sheet(lines: [row("Name", 0.8), line])
        let conflict = try XCTUnwrap(page.numberConflicts.first)
        page.correction = "Edited name\r\n\r\nOrder #341\r\nExtra"
        let reviewed = try XCTUnwrap(page.resolving(conflict, with: "Order #347"))
        XCTAssertEqual(reviewed.text, "Edited name\r\n\r\nOrder #347\r\nExtra")
        XCTAssertTrue(Scan(pages: [reviewed]).matches("#347"))
        XCTAssertFalse(Scan(pages: [reviewed]).matches("#341"))
        for edited in ["", "Name\nManually verified #340", "Name\nOrder #341\nOrder #341"] {
            page.correction = edited
            XCTAssertNil(page.resolving(conflict, with: "Order #347"))
        }
        page.correction = nil
        page.image = UUID()
        XCTAssertNil(page.resolving(conflict, with: "Order #347"))
    }

    func testEmbeddedTextAndUncontestedLabelFixesStillWork() throws {
        let original = row("Total 205", 0.5, confidence: nil)
        XCTAssertEqual(TextRecovery.combine([original], with: [row("Total 2.05", 0.5)]), [original])
        let weak = row("TotaI 205", 0.5, confidence: 0.5)
        let correct = row("Total 205", 0.5)
        XCTAssertEqual(TextRecovery.combine([weak], with: [correct]), [correct])
        let other = row("Total 2.05", 0.5)
        let retry = TextRecovery.combine([weak], with: [other, correct, other])
        XCTAssertEqual(retry.first?.value, weak.value)
        XCTAssertEqual(retry.first?.disputedReadings, [other.value])
        XCTAssertEqual(TextRecovery.combine([weak], with: [row("Total 805", 0.5, confidence: 0.3)]), [weak])
        XCTAssertFalse(TextRecovery.numbersDisagree("Name", "Narne"))
        XCTAssertTrue(TextRecovery.numbersDisagree("١٢٫٣٤", "١٢٣٤"))
    }

    func testBatchReviewAndFilingResumeOnlyAfterAllDisputesAreChecked() throws {
        var line = row("Invoice 201", 0.7)
        line.alternatives = ["Invoice 207"]
        let clean = Sheet(lines: [row("Statement", 0.8)], recognition: .automatic)
        var scan = Scan(pages: [
            clean, Sheet(lines: [line], recognition: .automatic),
            Sheet(lines: [line], recognition: .automatic),
        ])
        let favorite = ExportFavorite(name: "Bills", bookmark: Data([1]), keywords: "Invoice", automatic: true)
        XCTAssertEqual(scan.pageForNumberReview(prefer: 0), 1)
        XCTAssertEqual(scan.pageForNumberReview(prefer: 2), 2)
        for i in [1, 2] {
            XCTAssertTrue(scan.needsReview)
            XCTAssertNil(ExportFavorite.automaticDestination([favorite], scan: scan))
            let conflict = try XCTUnwrap(scan.pages[i].numberConflicts.first)
            scan.pages[i] = try XCTUnwrap(scan.pages[i].resolving(conflict, with: line.value))
        }
        XCTAssertFalse(scan.needsReview)
        XCTAssertNil(scan.pageForNumberReview(prefer: 0))
        XCTAssertEqual(ExportFavorite.automaticDestination([favorite], scan: scan), favorite)
    }

    func testReviewCropUsesImageCoordinatesAndStaysOnPage() throws {
        var item = row("USD 30", 0.75)
        item.alternatives = ["USD 3.0"]
        let size = CGSize(width: 1000, height: 2000)
        func box() throws -> CGRect? { try XCTUnwrap(Sheet(lines: [item]).numberConflicts.first).previewRect(in: size) }
        let rect = try XCTUnwrap(box())
        XCTAssertEqual(rect.midY, 460, accuracy: 1)
        XCTAssertEqual(rect.midX, 450, accuracy: 1)
        XCTAssertTrue(rect.width > 700 && rect.height > 80)
        item.box = CGRect(x: -0.03, y: 0.95, width: 0.6, height: 0.1)
        XCTAssertEqual(try box()?.origin, .zero)
        item.box = .zero
        XCTAssertNil(try box())
        item.box = CGRect(x: 1.4, y: 0.8, width: 0.1, height: 0.1)
        XCTAssertNil(try box())
    }

    func testMergedObservationDoesNotReplaceTableCells() {
        var left = row("Price", 0.4, confidence: 0.4)
        left.box.size.width = 0.3
        var right = row("Amount", 0.4, confidence: 0.4)
        right.box = CGRect(x: 0.5, y: 0.4, width: 0.3, height: 0.04)
        let result = TextRecovery.combine([left, right], with: [row("Price Amount", 0.4)])
        XCTAssertEqual(result, [left, right])
    }

    func testSearchableLayerReflectsCorrectionsAndDeletions() {
        let original = [row("A", 0.9), row("Old", 0.65), row("C", 0.15)]
        var page = Sheet(lines: original)
        XCTAssertEqual(page.searchableLines, original)
        for value in ["A\nCorrected\nC", "A\nC", "A\nOld\nInserted\nC", "A\nOne\nTwo\nC"] {
            page.correction = value
            let output = page.searchableLines
            XCTAssertEqual(output.map(\.value).joined(separator: "\n"), value)
            XCTAssertEqual(output.first?.box, original.first?.box)
            XCTAssertEqual(output.last?.box, original.last?.box)
            XCTAssertTrue(output.allSatisfy { !$0.box.isEmpty })
        }
        page.correction = ""
        XCTAssertTrue(page.searchableLines.isEmpty)
        XCTAssertEqual(Sheet(lines: [], correction: "Typed").searchableLines.first?.value, "Typed")
    }
}

extension TextRecoveryTests {
    func testLongReceiptKeepsFinePrintWithoutGrowingOrdinaryScans() {
        XCTAssertEqual(TextRecovery.readingEdge(width: 3000, height: 4000), 2600)
        XCTAssertEqual(TextRecovery.readingEdge(width: 0, height: Int.max), 2600)
        XCTAssertEqual(TextRecovery.readingEdge(width: 1080, height: 7680), 7680)
        XCTAssertGreaterThanOrEqual(TextRecovery.readingEdge(width: 1440, height: 4600), 4600)
        for width in stride(from: 1, through: 4000, by: 17) {
            let edge = TextRecovery.readingEdge(width: width, height: 9000)
            XCTAssertEqual(TextRecovery.readingEdge(width: 9000, height: width), edge)
            XCTAssertLessThanOrEqual(edge, 7680)
            let scaledWidth = Int(ceil(Double(edge) * Double(width) / 9000))
            XCTAssertLessThanOrEqual(edge * scaledWidth, 8_400_000)
        }
        let short = TextRecovery.textHeightScale(width: 1080, height: 3840)
        let long = TextRecovery.textHeightScale(width: 1080, height: 7680)
        XCTAssertEqual(3840 * short, 7680 * long, accuracy: 0.01)
        XCTAssertEqual(TextRecovery.textHeightScale(width: 1200, height: 1620), 1)
    }

    func testRegionalRetryFindsAnIsolatedWeakLineWithoutRereadingAFullPage() throws {
        let size = CGSize(width: 1200, height: 1600)
        let lines = [
            row("Invoice", 0.9), row("Part", 0.8), row("Studio", 0.7),
            row("Reseroation", 0.6, confidence: 0.38), row("Recorded", 0.5), row("Thank you", 0.4),
        ]
        XCTAssertFalse(TextRecovery.needsRetry(lines))
        let regions = TextRecovery.windows(lines, in: size, thorough: false, handwriting: false)
        XCTAssertEqual(regions.map(\.index), [3])
        let window = try XCTUnwrap(regions.first)
        XCTAssertFalse(window.literal)
        XCTAssertLessThan(window.normalized.minX, lines[3].box.minX)
        XCTAssertGreaterThan(window.normalized.maxX, lines[3].box.maxX)
        XCTAssertLessThan(window.normalized.minY, lines[3].box.minY)
        XCTAssertGreaterThan(window.normalized.maxY, lines[3].box.maxY)
        XCTAssertLessThan(window.normalized.height, 0.15)
        XCTAssertTrue(
            TextRecovery.windows(Array(lines.prefix(3)), in: size, thorough: false, handwriting: false).isEmpty)
    }

    func testRetryPrioritizesIDsAndCapsRequestsEvenOnNoisyPages() {
        var numeric = row("Balance 90.00", 0.4, confidence: 0.98)
        numeric.uncertainWords = ["90.00"]
        let lines = [
            row("Name", 0.8, confidence: 0.25), row("Date", 0.7, confidence: 0.28),
            row("ID 8765", 0.6, confidence: 0.77), row("ID 9O8", 0.5), numeric,
            row("Embedded 1O6", 0.3, confidence: nil),
        ]
        let size = CGSize(width: 1200, height: 1600)
        let automatic = TextRecovery.windows(lines, in: size, thorough: false, handwriting: false)
        XCTAssertEqual(automatic.map(\.index), [2, 3])
        XCTAssertTrue(automatic.allSatisfy(\.literal))
        for ink in [false, true] {
            let extra = TextRecovery.windows(lines, in: size, thorough: !ink, handwriting: ink)
            XCTAssertEqual(extra.map(\.index), [2, 3, 4, 0])
        }
        let light = [row("Pencil note", 0.4, confidence: 0.72)]
        XCTAssertTrue(TextRecovery.windows(light, in: size, thorough: false, handwriting: false).isEmpty)
        XCTAssertEqual(TextRecovery.windows(light, in: size, thorough: false, handwriting: true).count, 1)
    }

    func testRegionalObservationsReturnToPageCoordinatesAfterEdgeClipping() throws {
        let size = CGSize(width: 1234, height: 1933)
        for box in [
            CGRect(x: 0, y: 0, width: 0.3, height: 0.008),
            CGRect(x: 0.698, y: 0.989, width: 0.3, height: 0.01),
        ] {
            var original = row("Receipt", 0.4, confidence: 0.45)
            original.box = box
            let region = try XCTUnwrap(
                TextRecovery.windows([original], in: size, thorough: false, handwriting: false).first)
            XCTAssertTrue(CGRect(origin: .zero, size: size).contains(region.pixels))
            XCTAssertEqual(region.pixels, region.pixels.integral)
            XCTAssertGreaterThan(region.scale, 1)
            XCTAssertLessThanOrEqual(region.scale, 3)
            var observation = row("Receipt", 0)
            let crop = region.normalized
            observation.box = CGRect(
                x: (box.minX - crop.minX) / crop.width, y: (box.minY - crop.minY) / crop.height,
                width: box.width / crop.width, height: box.height / crop.height)
            let mapped = try XCTUnwrap(region.pageLine(observation))
            XCTAssertEqual(mapped.box.midX, box.midX, accuracy: 0.000001)
            XCTAssertEqual(mapped.box.midY, box.midY, accuracy: 0.000001)
            XCTAssertEqual(mapped.box.size.width, box.size.width, accuracy: 0.000001)
            XCTAssertEqual(mapped.box.size.height, box.size.height, accuracy: 0.000001)
            observation.box.origin.y = -0.1
            XCTAssertNil(region.pageLine(observation))
        }
    }

    func testRegionalRetryRejectsInvalidWindows() {
        let size = CGSize(width: 1200, height: 1600)
        for box in [
            CGRect.zero, .null, .infinite, CGRect(x: -0.1, y: 0, width: 0.7, height: 0.01),
            CGRect(x: 0, y: 0, width: 1, height: 0.5),
        ] {
            var bad = row("Weak", 0.5, confidence: 0.33)
            bad.box = box
            XCTAssertTrue(TextRecovery.windows([bad], in: size, thorough: true, handwriting: true).isEmpty)
        }
        for invalid in [CGSize.zero, CGSize(width: CGFloat.infinity, height: 500), CGSize(width: 8, height: 9)] {
            XCTAssertTrue(
                TextRecovery.windows(
                    [row("Weak", 0.5, confidence: 0.33)], in: invalid, thorough: true, handwriting: true
                ).isEmpty)
        }
    }

    func testRegionalRetryCannotInsertNeighborsMoveBoxesOrMergeCells() throws {
        let original = [row("TotaI", 0.48, confidence: 0.4), row("Balance", 0.42, confidence: 0.4)]
        let extra = [row("Unknown", 0.52), row("Total", 0.482), row("Balnnce", 0.421)]
        let result = TextRecovery.combine(original, with: extra, targetIndex: 0)
        XCTAssertEqual(result.map(\.value), ["Total", "Balance"])
        XCTAssertEqual(result.map(\.box), original.map(\.box))
        XCTAssertEqual(TextRecovery.combine(original, with: extra, targetIndex: 5), original)
        var fragment = row("To", 0.48)
        fragment.box.size.width = 0.3
        var merged = row("Total Balance", 0.42)
        merged.box.size.height = 0.1
        let misleading = [fragment, merged, row("To", 0.48), row(" ", 0.48), row("This\nrow", 0.48)]
        XCTAssertEqual(TextRecovery.combine(original, with: misleading, targetIndex: 0), original)
        let note = row("Pencil noto", 0.55, confidence: 0.7)
        let better = row("Pencil note", 0.55, confidence: 0.97)
        XCTAssertEqual(TextRecovery.combine([note], with: [better]), [note])
        XCTAssertEqual(TextRecovery.combine([note], with: [better], targetIndex: 0), [better])
    }

    func testRegionalRetryChecksNumberAlternativesAndPreservesTheOriginalForReview() throws {
        let original = row("Due $12.00", 0.5, confidence: 0.38)
        var retry = row("Due $12.00", 0.501)
        retry.alternatives = ["Due $1200", "Due $1200", "Due $12.00"]
        let updated = TextRecovery.combine([original], with: [retry], targetIndex: 0)
        let page = Sheet(lines: updated)
        XCTAssertEqual(page.text, original.value)
        XCTAssertEqual(page.lines.first?.box, original.box)
        XCTAssertTrue(page.wordsForReview(in: page.text).isEmpty)
        let conflict = try XCTUnwrap(page.numberConflicts.first)
        XCTAssertEqual(conflict.alternatives, ["Due $1200"])
        let resolved = try XCTUnwrap(page.resolving(conflict, with: original.value))
        XCTAssertFalse(resolved.hasDisputedNumbers)
        XCTAssertEqual(resolved.searchableLines.first?.box, original.box)
    }

    func testWordReviewSelectsExactRepeatedTokenAndSkipsStaleEdits() throws {
        var weak = row("May   May ✅", 0.55)
        weak.alternatives = ["May   Mary ✅"]
        weak.uncertainWords = ["May"]
        let page = Sheet(lines: [row("Maybe in May", 0.65), weak])
        for text in [page.text, "📝 Notes\r\n\r\nMaybe in May\r\nMay   May ✅"] {
            let words = page.wordsForReview(in: text)
            XCTAssertEqual(words.count, 1)
            let selected = try XCTUnwrap(words.first)
            XCTAssertEqual(selected.image, page.image)
            XCTAssertEqual(selected.box, weak.box)
            let rect = try XCTUnwrap(TextRecovery.previewRect(for: selected.box, in: CGSize(width: 1000, height: 2000)))
            XCTAssertEqual(rect.midY, 860, accuracy: 1)
            XCTAssertEqual(selected.value, "May")
            XCTAssertEqual(selected.line, text == page.text ? 2 : 4)
            XCTAssertEqual(text[selected.range], "May")
            XCTAssertTrue(text[..<selected.range.lowerBound].hasSuffix("May   "))
        }
        XCTAssertTrue(page.wordsForReview(in: "Maybe in May\nMay   Mary ✅").isEmpty)
        XCTAssertTrue(page.wordsForReview(in: "Maybe in May\nMay   May ✅\nMay   May ✅").isEmpty)
        weak.confidence = 0.4
        weak.uncertainWords = ["May", "May", "✅"]
        let duplicate = Sheet(lines: [weak, weak])
        let words = duplicate.wordsForReview(in: duplicate.text)
        XCTAssertEqual(words.map(\.value), ["May", "May", "✅", "May", "May", "✅"])
        XCTAssertEqual(Set(words.map(\.id)).count, 6)
    }
}

final class EditorLifetimePolicyTests: XCTestCase {
    func testReopeningTheSameDocumentCannotRestoreAnOldEditorsAccess() throws {
        let scan = UUID()
        var editor = EditorLifetime()
        editor.present(scan)
        let closed = editor.visit(for: scan)
        XCTAssertTrue(editor.isCurrent(closed))
        XCTAssertNil(editor.begin(editor.visit(for: UUID())))
        editor.present(nil)
        XCTAssertFalse(editor.isCurrent(closed))
        XCTAssertFalse(editor.blocksCleanup)
        editor.present(scan)
        XCTAssertNil(editor.begin(closed))
        XCTAssertFalse(editor.isCurrent(closed))
        XCTAssertTrue(editor.isCurrent(editor.visit(for: scan)))
        XCTAssertTrue(editor.blocksCleanup)
    }

    func testDeferredCleanupWaitsForAllJobsEvenWhenTheyFinishOutOfOrder() throws {
        var editor = EditorLifetime()
        let first = UUID()
        editor.present(first)
        let older = editor.visit(for: first)
        let one = try XCTUnwrap(editor.begin(older))
        let second = UUID()
        editor.present(second)
        let newer = editor.visit(for: second)
        let two = try XCTUnwrap(editor.begin(newer))
        XCTAssertFalse(editor.isCurrent(older))
        editor.present(nil)
        XCTAssertFalse(editor.isCurrent(newer))
        XCTAssertTrue(editor.blocksCleanup)
        editor.end(two)
        editor.end(two)
        editor.end(UUID())
        XCTAssertTrue(editor.blocksCleanup)
        editor.end(one)
        XCTAssertFalse(editor.blocksCleanup)
    }

    func testClosingDuringPageStagingCannotPublishFilesThatCleanupRemoves() throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let archive = try Archive(folder: folder)
        _ = try archive.load()
        let saved = Sheet(lines: [], awaitingOCR: true)
        var scan = Scan(pages: [saved])
        try Data([1]).write(to: archive.image(saved.image))
        try archive.save([scan])
        var editor = EditorLifetime()
        editor.present(scan.id)
        let old = editor.visit(for: scan.id)
        let job = try XCTUnwrap(editor.begin(old))
        let late = Sheet(lines: [], awaitingOCR: true)
        try Data([2]).write(to: archive.image(late.image))
        editor.present(nil)
        if !editor.blocksCleanup { try archive.removeUnusedImages(in: archive.load()) }
        XCTAssertEqual(try Data(contentsOf: archive.image(late.image)), Data([2]))
        editor.present(scan.id)
        scan.title = "Later edit"
        try archive.save([scan])
        if editor.isCurrent(old) {
            scan.pages.append(late)
            try archive.save([scan])
        }
        editor.end(job)
        editor.present(nil)
        if !editor.blocksCleanup { try archive.removeUnusedImages(in: archive.load()) }
        let result = try XCTUnwrap(archive.load().first)
        XCTAssertEqual(result.title, "Later edit")
        XCTAssertEqual(result.pages, [saved])
        XCTAssertTrue(result.hasUnprocessedPages)
        XCTAssertEqual(try Data(contentsOf: archive.image(saved.image)), Data([1]))
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.image(late.image).path))
    }
}

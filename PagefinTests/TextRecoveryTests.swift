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

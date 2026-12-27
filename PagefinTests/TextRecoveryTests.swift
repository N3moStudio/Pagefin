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

import XCTest

@testable import Pagefin

final class RedactionTests: XCTestCase {
    private func normalized(_ rect: CGRect, in size: CGSize) -> CGRect {
        CGRect(
            x: rect.minX / size.width, y: rect.minY / size.height,
            width: rect.width / size.width, height: rect.height / size.height)
    }

    private func assertCovers(_ outer: CGRect, _ inner: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let epsilon: CGFloat = 1e-12
        XCTAssertLessThanOrEqual(outer.minX, inner.minX + epsilon, file: file, line: line)
        XCTAssertLessThanOrEqual(outer.minY, inner.minY + epsilon, file: file, line: line)
        XCTAssertGreaterThanOrEqual(outer.maxX, inner.maxX - epsilon, file: file, line: line)
        XCTAssertGreaterThanOrEqual(outer.maxY, inner.maxY - epsilon, file: file, line: line)
    }

    func testPDFCoversEverythingBlackInTheEditor() throws {
        let region = try XCTUnwrap(
            RedactionRegion(start: CGPoint(x: 0.203, y: 0.351), end: CGPoint(x: 0.705, y: 0.421)))
        let view = CGSize(width: 320, height: 480)
        let bitmap = CGSize(width: 1600, height: 2400)
        let preview = normalized(region.rect(in: view, on: .editor(scale: 3)), in: view)
        let output = normalized(region.rect(in: bitmap, on: .bitmap), in: bitmap)
        assertCovers(output, preview)
        assertCovers(output, region.bounds)
    }

    func testReversedFastDragAndPageEdges() throws {
        let size = CGSize(width: 321.5, height: 476.5)
        let start = CGPoint(x: 285, y: 288)
        let end = CGPoint(x: 40, y: 205)
        let drag = try XCTUnwrap(RedactionRegion(dragFrom: start, to: end, in: size))
        XCTAssertEqual(drag, RedactionRegion(dragFrom: end, to: start, in: size))
        XCTAssertEqual(drag.bounds.minX, 40 / size.width, accuracy: 1e-12)
        XCTAssertEqual(drag.bounds.maxY, 288 / size.height, accuracy: 1e-12)
        let whole = try XCTUnwrap(
            RedactionRegion(dragFrom: CGPoint(x: 500, y: 700), to: CGPoint(x: -5, y: -4), in: size))
        let bitmap = CGSize(width: 1733, height: 2559)
        XCTAssertEqual(whole.rect(in: bitmap, on: .bitmap), CGRect(origin: .zero, size: bitmap))
    }

    func testRefuseEmptyAndInvalidSelections() throws {
        let size = CGSize(width: 320, height: 480)
        for end in [
            CGPoint.zero, CGPoint(x: 180, y: 1), CGPoint(x: 0, y: 25),
            CGPoint(x: CGFloat.nan, y: 40), CGPoint(x: 30, y: -50),
        ] {
            XCTAssertNil(RedactionRegion(dragFrom: .zero, to: end, in: size))
        }
        let point = CGPoint(x: 1, y: 1)
        XCTAssertNil(RedactionRegion(dragFrom: .zero, to: point, in: .zero))
        XCTAssertNil(RedactionRegion(start: point, end: point))
        XCTAssertNil(RedactionRegion(start: CGPoint(x: -1, y: 0), end: point))
        XCTAssertNil(RedactionRegion(start: .zero, end: CGPoint(x: 0.5, y: CGFloat.infinity)))
        let region = try XCTUnwrap(RedactionRegion(start: .zero, end: point))
        XCTAssertTrue(region.rect(in: .zero, on: .bitmap).isNull)
        XCTAssertTrue(region.rect(in: size, on: .editor(scale: 0)).isNull)
    }

    func testCoverageAcrossOrientationsScalesAndResolutions() throws {
        let pages = [
            CGSize(width: 1600, height: 2400), CGSize(width: 2600, height: 1605),
            CGSize(width: 893, height: 2599), CGSize(width: 301, height: 301),
        ]
        for page in pages {
            for span in [CGFloat(287), 332.5, 581.25] {
                let factor = span / max(page.width, page.height)
                let view = CGSize(width: page.width * factor, height: page.height * factor)
                for i in 0..<100 {
                    let x = CGFloat((i * 23) % 81) / 100
                    let y = CGFloat((i * 59) % 91) / 100
                    let region = try XCTUnwrap(
                        RedactionRegion(
                            start: CGPoint(x: x, y: y), end: CGPoint(x: x + 0.196, y: y + 0.096)))
                    let pixels = region.rect(in: page, on: .bitmap)
                    XCTAssertEqual(pixels, pixels.integral)
                    let output = normalized(pixels, in: page)
                    assertCovers(output, region.bounds)
                    assertCovers(CGRect(x: 0, y: 0, width: 1, height: 1), output)
                    for scale in [CGFloat(1), 2, 3] {
                        let mask = region.rect(in: view, on: .editor(scale: scale))
                        XCTAssertFalse(mask.isEmpty)
                        let preview = normalized(mask, in: view)
                        assertCovers(region.bounds, preview)
                        assertCovers(output, preview)
                    }
                }
            }
        }
    }

    func testInvalidOrMissingRedactionCannotBeSilentlyDroppedDuringExport() throws {
        let scan = Scan(pages: [Sheet(lines: []), Sheet(lines: [])])
        let size = CGSize(width: 320, height: 480)
        let mark = try XCTUnwrap(
            PageMark.redactionDrag(
                from: CGPoint(x: 260, y: 75), to: CGPoint(x: 32, y: 48), in: size))
        var plan = MarkupPlan(for: scan)
        plan.numbers = true
        XCTAssertFalse(plan.hasRedactions)
        plan.marks[1] = [mark]
        XCTAssertTrue(plan.hasRedactions)
        XCTAssertNoThrow(try plan.validate(for: scan))
        XCTAssertEqual(try XCTUnwrap(mark.redaction).bounds.minX, 0.1, accuracy: 1e-12)
        XCTAssertThrowsError(try plan.validate(for: Scan(pages: [Sheet(lines: [])])))
        plan.marks[2] = [mark]
        XCTAssertThrowsError(try plan.validate(for: scan))
        plan.marks[2] = nil
        for points in [[], [CGPoint.zero], [.zero, CGPoint(x: 1, y: 0)], [.zero, CGPoint(x: 2, y: 1)]] {
            plan.marks[0] = [PageMark(kind: .redact, points: points)]
            XCTAssertThrowsError(try plan.validate(for: scan))
        }
        plan.marks = [0: [PageMark(kind: .type, points: [.zero], text: "Label")]]
        XCTAssertNoThrow(try plan.validate(for: scan))
        XCTAssertFalse(plan.hasRedactions)
    }

    func testRedactionCannotMoveToAnotherImageOnRetakeOrReorder() throws {
        let scan = Scan(pages: [Sheet(lines: []), Sheet(lines: [])])
        var plan = MarkupPlan(for: scan)
        plan.marks[1] = [PageMark(kind: .redact, points: [.zero, CGPoint(x: 1, y: 1)])]
        var changed = scan
        changed.pages.reverse()
        XCTAssertThrowsError(try plan.validate(for: changed))
        changed = scan
        _ = changed.replace(at: 1, with: Sheet(lines: []))
        XCTAssertEqual(changed.pages[1].id, scan.pages[1].id)
        XCTAssertThrowsError(try plan.validate(for: changed))
        changed = scan
        changed.pages[1].correction = "New transcript"
        XCTAssertNoThrow(try plan.validate(for: changed))
    }
}

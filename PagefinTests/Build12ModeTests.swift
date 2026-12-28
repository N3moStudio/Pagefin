import UIKit
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
final class Build12ModeTests: XCTestCase {
    private func receipt(start: Int, seed: Int = 0, repetitive: Bool = false) throws -> ModeRaster {
        var pixels = [UInt8](repeating: 250, count: 128 * 208)
        for y in 0..<208 {
            let row = start + y
            guard row % 10 < 4 else { continue }
            let line = repetitive ? 0 : row / 10
            for x in 9..<119 {
                let column = x / 4
                let key = (line + seed) * 31 + column * 29
                if (key * key + column * line) % 23 < 11 { pixels[y * 128 + x] = 40 }
            }
        }
        return try XCTUnwrap(ModeRaster(pixels: pixels, width: 128, height: 208))
    }

    func testReceiptJoinsOnlyUniquePrintedOverlaps() throws {
        let first = try receipt(start: 0)
        let next = try receipt(start: 128)
        XCTAssertNil(first.overlap(with: first))
        let third = try receipt(start: 256)
        XCTAssertNotNil(next.overlap(with: third))
        XCTAssertNotNil(try third.overlap(with: receipt(start: 384)))
        let join = try XCTUnwrap(first.overlap(with: next))
        XCTAssertEqual(join.trimBottom + join.trimTop, 80.0 / 208, accuracy: 0.0001)
        var moved = [UInt8](repeating: 235, count: next.pixels.count)
        for y in 0..<next.height {
            for x in 0..<(next.width - 2) {
                let i = y * next.width + x
                moved[i] = next.pixels[i + 2] < 100 ? 74 : 235
            }
        }
        let shifted = try XCTUnwrap(ModeRaster(pixels: moved, width: next.width, height: next.height))
        let shiftedJoin = try XCTUnwrap(first.overlap(with: shifted))
        XCTAssertEqual(shiftedJoin.trimBottom + shiftedJoin.trimTop, 80.0 / 208, accuracy: 0.0001)
        XCTAssertNil(try first.overlap(with: receipt(start: 128, seed: 7)))
        let same = try receipt(start: 0, repetitive: true)
        XCTAssertNil(try same.overlap(with: receipt(start: 128, repetitive: true)))
        let blank = try XCTUnwrap(
            ModeRaster(pixels: [UInt8](repeating: 255, count: 128 * 208), width: 128, height: 208))
        XCTAssertNil(blank.overlap(with: blank))
    }

    private func book(bow: Double, spread: Bool = false, blankRight: Bool = false) throws -> ModeRaster {
        let w = spread ? 480 : 240
        let h = 320
        var pixels = [UInt8](repeating: 250, count: w * h)
        for y in stride(from: 40, to: 280, by: 15) {
            for x in 0..<w {
                let local = x % 240
                guard local >= 25 && local < 215, !blankRight || x < 240 else { continue }
                let u = Double(local) / 239
                let delta = bow * Double(min(y, h - y)) * 0.21 * 4 * u * (1 - u)
                let row = y + Int(delta.rounded())
                pixels[row * w + x] = 55
                pixels[(row + 1) * w + x] = 60
            }
        }
        return try XCTUnwrap(ModeRaster(pixels: pixels, width: w, height: h))
    }

    func testBookRequiresTwoPrintedPagesAndCorrectsOnlySupportedCurves() throws {
        let spread = try book(bow: 0, spread: true)
        XCTAssertEqual(try XCTUnwrap(spread.gutter), 0.5, accuracy: 0.01)
        XCTAssertNil(try book(bow: 0, spread: true, blankRight: true).gutter)
        let flat = try book(bow: 0)
        XCTAssertNil(flat.gutter)
        XCTAssertEqual(flat.bow, 0)
        XCTAssertLessThan(try book(bow: 0.30).bow, -0.10)
        XCTAssertGreaterThan(try book(bow: -0.30).bow, 0.10)
    }

    func testExpenseCopyHonorsCorrectionAndRejectsUnresolvedAmounts() throws {
        var page = Sheet(lines: [
            TextLine(value: "Cafe", box: .zero),
            TextLine(value: "Total $12.00", box: .zero, alternatives: ["Total $72.00"]),
        ])
        XCTAssertNil(ExpenseRow(page, number: 1).table)
        page.correction = "Cafe\n2026-02-04\nTotal $72.00"
        var expense = ExpenseRow(page, number: 1)
        XCTAssertEqual(expense.details.date, "2026-02-04")
        XCTAssertEqual(expense.details.total, "$72.00")
        expense.details.merchant = "=TEST\tvalue"
        XCTAssertTrue(try XCTUnwrap(expense.table).contains("'=TEST value"))
        expense.details.total = ""
        XCTAssertNil(expense.table)
        XCTAssertEqual(page.text, "Cafe\n2026-02-04\nTotal $72.00")
    }

    private func image(_ raster: ModeRaster) throws -> UIImage {
        let data = try XCTUnwrap(CGDataProvider(data: Data(raster.pixels) as CFData))
        let cg = try XCTUnwrap(
            CGImage(
                width: raster.width, height: raster.height, bitsPerComponent: 8,
                bitsPerPixel: 8, bytesPerRow: raster.width, space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data,
                decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        return UIImage(cgImage: cg)
    }

    @MainActor func testBookAndEnhancementModesKeepOriginalAndDeferOCR() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        let source = try await processor.stage(image(book(bow: 0, spread: true)))
        let original = try Data(contentsOf: archive.image(source.image))
        let pages = try await processor.prepareMode(.book, pages: [source])
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages.first?.id, source.id)
        XCTAssertEqual(Set(pages.map(\.id)).count, 2)
        XCTAssertTrue(pages.allSatisfy { $0.original == source.image && $0.awaitingOCR == true })
        for style in [CaptureStyle.whiteboard, .handwriting] {
            let enhanced = try await processor.prepareMode(style, pages: [source])
            let output = try XCTUnwrap(enhanced.first)
            XCTAssertEqual(output.id, source.id)
            XCTAssertNotEqual(output.image, source.image)
            XCTAssertEqual(output.original, source.image)
            XCTAssertTrue(output.awaitingOCR == true)
            XCTAssertEqual(output.recognition == .handwriting, style == .handwriting)
        }
        var edited = source
        edited.correction = "Manually corrected"
        let untouched = try await processor.prepareMode(.book, pages: [edited])
        XCTAssertEqual(untouched, [edited])
        XCTAssertEqual(try Data(contentsOf: archive.image(source.image)), original)
    }

    @MainActor func testFourTallOriginalsRemainRecoverableWhenReceiptFits() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        var frames = [Sheet]()
        for i in 0..<4 {
            let raw = try XCTUnwrap(
                ModeRaster(
                    pixels: [UInt8](repeating: UInt8(40 + i * 50), count: 180 * 320),
                    width: 180, height: 320))
            let page = try await processor.stage(image(receipt(start: i * 128)), originalLayout: image(raw))
            frames.append(page)
        }
        let joined = try await processor.prepareMode(.receipt, pages: frames)
        XCTAssertEqual(joined.count, 1)
        let original = try XCTUnwrap(joined.first?.original)
        let full = try Processor.decoded(Data(contentsOf: archive.image(original)), maxEdge: 7680)
        XCTAssertGreaterThanOrEqual(full.size.width, 1050)
        XCTAssertEqual(full.size.height / full.size.width, 64.0 / 9.0, accuracy: 0.04)
        let cg = try XCTUnwrap(full.cgImage)
        let (pixels, width, height) = Processor.grayscale(cg)
        var previous: UInt8 = 0
        for i in 0..<4 {
            let row = (2 * i + 1) * height / 8
            let current = pixels[row * width + width / 2]
            XCTAssertGreaterThan(current, previous)
            previous = current
        }
    }

    @MainActor func testReceiptStageProvidesWholeRecoveryLayout() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        let first = try await processor.stage(image(receipt(start: 0)))
        let second = try await processor.stage(image(receipt(start: 128)))
        let joined = try await processor.prepareMode(.receipt, pages: [first, second])
        XCTAssertEqual(joined.count, 1)
        let page = try XCTUnwrap(joined.first)
        let original = try XCTUnwrap(page.original)
        let full = try Processor.decoded(Data(contentsOf: archive.image(original)), maxEdge: 4800)
        let result = try Processor.decoded(Data(contentsOf: archive.image(page.image)), maxEdge: 4800)
        XCTAssertEqual(full.size.height / full.size.width, 416.0 / 128, accuracy: 0.025)
        XCTAssertEqual(result.size.height / result.size.width, 336.0 / 128, accuracy: 0.025)
        XCTAssertTrue(page.awaitingOCR == true)
    }
}
#endif

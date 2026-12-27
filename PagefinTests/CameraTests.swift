import UIKit
import XCTest

@testable import Pagefin

final class CameraTests: XCTestCase {
    func testPortraitDetectorAndPaddedRows() throws {
        let width = 432
        let height = 768
        let stride = 432 * 4 + 64
        var bytes = Data(repeating: 40, count: stride * height)
        var detector = LiveAnalysis()
        func read(_ bytes: Data) -> LiveFrame {
            bytes.withUnsafeBytes { detector.read($0, width: width, height: height, stride: stride) }
        }
        XCTAssertEqual(read(Data()).mode, 0)
        XCTAssertEqual(read(bytes).mode, 0)
        bytes.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            for y in 144..<624 {
                for x in 44..<388 {
                    let i = stride * y + 4 * x
                    let luma: UInt8 = (80...330).contains(x) && y % 38 < 3 ? 32 : 214
                    raw[i] = luma
                    raw[i + 1] = luma
                    raw[i + 2] = luma
                    raw[i + 3] = 255
                }
            }
        }
        let frame = read(bytes)
        XCTAssertTrue(frame.trusted)
        XCTAssertEqual(frame.corners.count, 4)
        let first = try XCTUnwrap(frame.corners.first)
        XCTAssertEqual(first.x, 44.0 / 432, accuracy: 0.01)
        XCTAssertEqual(first.y, 144.0 / 768, accuracy: 0.01)
        XCTAssertTrue(PageEdits(corners: frame.corners).valid)
        var shutter = LiveShutter()
        for i in 0..<4 {
            XCTAssertEqual(shutter.update(frame, at: Double(i) / 8, auto: true), i == 3)
        }
    }

    #if DEBUG && targetEnvironment(simulator)
    func testPendingPageRoundTrip() throws {
        let page = try PendingCapture(Processor.fixtureImage(2))
        XCTAssertLessThanOrEqual(page.thumbnail.size.height, 128)
        let source = try page.load()
        XCTAssertEqual(source.size.height, 1620)
        XCTAssertEqual(source.size.width, 1200)
    }
    #endif
}

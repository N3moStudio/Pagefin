import XCTest

@testable import Pagefin

final class HybridCaptureTests: XCTestCase {
    private func rectangle(_ margin: CGFloat = 0) -> [CGPoint] {
        [
            CGPoint(x: 0.16 - margin, y: 0.21 - margin), CGPoint(x: 0.84 + margin, y: 0.21 - margin),
            CGPoint(x: 0.84 + margin, y: 0.79 + margin), CGPoint(x: 0.16 - margin, y: 0.79 + margin),
        ]
    }

    private func detected() -> LiveFrame {
        var frame = LiveFrame()
        frame.corners = rectangle()
        frame.mode = 1
        frame.edgeScore = 76
        frame.light = 210
        frame.sharpness = 200
        frame.detail = 40
        return frame
    }

    private var pattern: [Int] {
        (0..<(BookPrint.columns * BookPrint.rows)).map { ($0 * 13) % 71 }
    }

    func testPortraitSensorCoversWiderAreaThanPreview() throws {
        let video = CGSize(width: 2160, height: 3840)
        let photo = CGSize(width: 3024, height: 4032)
        let viewport = try XCTUnwrap(HybridCapturePolicy.viewport(photo: photo, video: video))
        XCTAssertEqual(viewport.minX, 0.125, accuracy: 0.0001)
        XCTAssertEqual(viewport.width, 0.75, accuracy: 0.0001)
        XCTAssertEqual(viewport.minY, 0, accuracy: 0.0001)
        XCTAssertEqual(viewport.height, 1, accuracy: 0.0001)
        let points = HybridCapturePolicy.project(rectangle(), into: viewport)
        XCTAssertEqual(points[0].x, 0.245, accuracy: 0.0001)
        XCTAssertEqual(points[2].x, 0.755, accuracy: 0.0001)
        XCTAssertEqual(points[2].y, 0.79, accuracy: 0.0001)
        XCTAssertEqual(
            HybridCapturePolicy.viewport(photo: video, video: video), CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertNil(HybridCapturePolicy.viewport(photo: CGSize(width: 4032, height: 3024), video: video))
        XCTAssertNil(HybridCapturePolicy.viewport(photo: CGSize(width: 1080, height: 1920), video: video))
        XCTAssertNil(HybridCapturePolicy.viewport(photo: photo, video: .zero))
    }

    func testVisionCannotAuthorizeUntrustedCropsOrRemoveMargins() {
        var frame = detected()
        XCTAssertEqual(HybridCapturePolicy.compareVision(rectangle(0.003), to: frame), .extend(rectangle(0.003)))
        XCTAssertEqual(HybridCapturePolicy.compareVision(rectangle(0.05), to: frame), .conflict)
        XCTAssertEqual(HybridCapturePolicy.compareVision(rectangle(-0.004), to: frame), .unchanged)
        var partlyInward = rectangle(0.003)
        partlyInward[2].x -= 0.005
        XCTAssertEqual(HybridCapturePolicy.compareVision(partlyInward, to: frame), .unchanged)
        XCTAssertEqual(HybridCapturePolicy.compareVision([], to: frame), .unchanged)
        var nearEdge = frame
        nearEdge.corners = rectangle().map { CGPoint(x: $0.x - 0.147, y: $0.y) }
        XCTAssertTrue(nearEdge.trusted)
        let clipped = rectangle(0.003).map { CGPoint(x: $0.x - 0.147, y: $0.y) }
        XCTAssertEqual(HybridCapturePolicy.compareVision(clipped, to: nearEdge), .unchanged)
        frame.edgeScore = 40
        XCTAssertEqual(HybridCapturePolicy.compareVision(rectangle(0.003), to: frame), .unchanged)
    }

    func testReceiptNeedsIndependentSupportForPhotoReplacement() {
        var receipt = detected()
        receipt.corners = [
            CGPoint(x: 0.30, y: 0.12), CGPoint(x: 0.70, y: 0.12),
            CGPoint(x: 0.70, y: 0.88), CGPoint(x: 0.30, y: 0.88),
        ]
        receipt.ink = 18
        receipt.isolatedSheet = true
        let grid = pattern
        func accepts(_ still: LiveFrame) -> Bool {
            HybridCapturePolicy.acceptsPhoto(still, over: receipt, photoPrint: grid, videoPrint: grid)
        }
        XCTAssertTrue(accepts(receipt))
        var photo = receipt
        photo.isolatedSheet = false
        XCTAssertFalse(accepts(photo))
        photo = receipt
        photo.corners = photo.corners.map { CGPoint(x: $0.x, y: $0.y + 0.02) }
        XCTAssertFalse(accepts(photo))
        let inner = receipt.corners.map { CGPoint(x: $0.x, y: 0.5 + ($0.y - 0.5) * 0.9) }
        XCTAssertEqual(HybridCapturePolicy.compareVision(inner, to: receipt), .unchanged)
    }

    func testMatchingPhotoNeedsFreshDetectionAndEqualQuality() {
        let frame = detected()
        let grid = pattern
        func accepts(_ photo: LiveFrame) -> Bool {
            HybridCapturePolicy.acceptsPhoto(photo, over: frame, photoPrint: grid, videoPrint: grid)
        }
        XCTAssertTrue(accepts(frame))
        var later = frame
        later.sharpness = 230
        later.corners = rectangle(0.003)
        XCTAssertTrue(accepts(later))
        later.corners = frame.corners.map { CGPoint(x: $0.x + 0.04, y: $0.y) }
        XCTAssertFalse(accepts(later))
        later = frame
        later.sharpness = 165
        XCTAssertFalse(accepts(later))
        later = frame
        later.mode = 3
        XCTAssertFalse(accepts(later))
        later = frame
        later.glare = true
        XCTAssertFalse(accepts(later))
        later = frame
        later.edgeScore -= 8
        XCTAssertFalse(accepts(later))
        XCTAssertFalse(accepts(LiveFrame()))
    }

    func testTurningPageBeforeExposureCannotReplaceSelectedFrame() {
        let frame = detected()
        let grid = pattern
        let flipped = grid.map { 70 - $0 }
        let blank = [Int](repeating: 3, count: grid.count)
        XCTAssertFalse(HybridCapturePolicy.acceptsPhoto(frame, over: frame, photoPrint: flipped, videoPrint: grid))
        XCTAssertFalse(FrameChoice.matchesPrint(blank, blank))
        XCTAssertFalse(FrameChoice.matchesPrint(grid, []))
        XCTAssertFalse(FrameChoice.matchesPrint([], []))
    }

    func testSharperPriorFrameNeedsTheSamePageContent() {
        let current = detected()
        var prior = current
        prior.sharpness += 45
        let printGrid = pattern
        XCTAssertTrue(FrameChoice.preferPrior(prior, over: current))
        XCTAssertTrue(FrameChoice.matchesPrint(printGrid, printGrid.map { $0 + 2 }))
        XCTAssertFalse(FrameChoice.matchesPrint(printGrid, printGrid.map { 70 - $0 }))
        XCTAssertFalse(FrameChoice.matchesPrint(printGrid, Array(printGrid.dropLast())))
    }

    func testTapBlocksDoneUntilVideoSaveOrPhotoCompletion() throws {
        var activity = HybridCaptureActivity()
        let video = try XCTUnwrap(activity.beginTap())
        XCTAssertTrue(activity.busy)
        XCTAssertNil(activity.beginTap())
        activity.endTap(video)
        XCTAssertFalse(activity.busy)

        let photo = try XCTUnwrap(activity.beginTap())
        activity.endTap(video)
        XCTAssertTrue(activity.busy)
        activity.photographing = true
        activity.endTap(photo)
        XCTAssertTrue(activity.busy)
        activity.photographing = false
        XCTAssertFalse(activity.busy)
    }

    func testBookResumeKeepsSavedPrintAndDiscardsUnfinishedTurn() {
        let saved = pattern
        var turn = PageTurn(reference: saved)
        for _ in 0..<2 { _ = turn.update(nil, disrupted: true) }
        XCTAssertTrue(turn.needsPrint)
        let resumed = HybridCapturePolicy.interruptedTurn(turn, book: true)
        XCTAssertEqual(resumed.reference, saved)
        XCTAssertFalse(resumed.needsPrint)
        XCTAssertFalse(resumed.ready)
        XCTAssertTrue(HybridCapturePolicy.interruptedTurn(resumed, book: false).reference.isEmpty)
    }

    func testStopTimeoutAndDelayedPhotoSaveExactlyOnce() {
        var pending = HybridPending<String>()
        XCTAssertTrue(pending.begin("first", id: 31))
        XCTAssertFalse(pending.begin("second", id: 32))
        XCTAssertNil(pending.take(30))
        XCTAssertEqual(pending.take(31), "first")
        XCTAssertNil(pending.id)
        XCTAssertTrue(pending.begin("second", id: 32))
        XCTAssertNil(pending.take(31))
        XCTAssertEqual(pending.id, 32)
        XCTAssertEqual(pending.take(32), "second")
        XCTAssertNil(pending.take(32))
    }
}

#if canImport(UIKit)
import CoreImage
import UIKit

final class HybridImageTests: XCTestCase {
    private func render(size: CGSize, offset: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor(white: 0.16, alpha: 1).setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 0.84, alpha: 1).setFill()
            renderer.fill(CGRect(x: offset + 88, y: 288, width: 688, height: 960))
            UIColor(white: 0.12, alpha: 1).setFill()
            for y in stride(from: 304, through: 1216, by: 76) {
                renderer.fill(CGRect(x: offset + 160, y: CGFloat(y), width: 502, height: 6))
            }
        }
    }

    func testWiderStillUsesItsOwnCropAndRetainsUncroppedSource() throws {
        let video = CGSize(width: 864, height: 1536)
        let photo = CGSize(width: 1152, height: 1536)
        let context = CIContext(options: [.cacheIntermediates: false])
        let preview = try XCTUnwrap(render(size: video, offset: 0).cgImage)
        var pixels: CVPixelBuffer?
        XCTAssertEqual(CVPixelBufferCreate(nil, 864, 1536, kCVPixelFormatType_32BGRA, nil, &pixels), kCVReturnSuccess)
        let buffer = try XCTUnwrap(pixels)
        context.render(CIImage(cgImage: preview), to: buffer)
        let (frame, grid) = try XCTUnwrap(HybridImage.observe(buffer))
        let bytes = try XCTUnwrap(render(size: photo, offset: 144).pngData())
        let result = try XCTUnwrap(
            HybridImage.verifiedPhoto(bytes, over: frame, videoSize: video, videoPrint: grid, context: context))
        XCTAssertEqual(result.original.size, photo)
        XCTAssertEqual(result.corners[0].x, 232.0 / 1152.0, accuracy: 0.01)
        XCTAssertEqual(result.corners[0].y, 288.0 / 1536.0, accuracy: 0.01)
        XCTAssertLessThan(result.page.size.width, result.original.size.width)
        let moved = try XCTUnwrap(render(size: photo, offset: 204).pngData())
        XCTAssertNil(
            HybridImage.verifiedPhoto(moved, over: frame, videoSize: video, videoPrint: grid, context: context))
        let pending = try PendingCapture(result.page, original: result.original)
        let raw = try XCTUnwrap(pending.original)
        XCTAssertEqual(try Processor.decoded(Data(contentsOf: raw)).size, photo)
        XCTAssertNil(
            HybridImage.verifiedPhoto(Data(), over: frame, videoSize: video, videoPrint: grid, context: context))
    }

    func testPendingCaptureKeepsHighResolutionUntilDone() throws {
        let size = CGSize(width: 864, height: 3200)
        let pending = try PendingCapture(render(size: size, offset: 0))
        XCTAssertEqual(try pending.load().size, size)
        XCTAssertLessThanOrEqual(pending.thumbnail.size.height, 128)
    }
}
#endif

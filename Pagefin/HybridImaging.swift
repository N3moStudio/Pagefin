import CoreImage
import UIKit
import Vision

/// The selected image and its geometry stay paired. In particular, a
/// high-resolution photo never inherits the live preview's corner positions.
struct HybridImage {
    let original: UIImage
    let page: UIImage
    let corners: [CGPoint]

    static func checkBoundary(
        _ pixels: CVPixelBuffer, frame: LiveFrame, context: CIContext
    ) -> HybridCapturePolicy.VisionCheck {
        guard frame.trusted,
            frame.mode == 3 || frame.confirmedCard || frame.edgeScore < 68 || frame.coverage < 180
        else { return .unchanged }
        let source = CIImage(cvPixelBuffer: pixels)
        let scale = min(1, 960 / source.extent.height)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let image = context.createCGImage(small, from: small.extent) else { return .unchanged }
        let request = VNDetectDocumentSegmentationRequest()
        do {
            try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        } catch { return .unchanged }
        guard let box = request.results?.first, box.confidence >= 0.8 else { return .unchanged }
        let observed = [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft].map {
            CGPoint(x: $0.x, y: 1 - $0.y)
        }
        guard PageEdits.plausible(observed, minimumArea: 0.07) else { return .unchanged }
        let (luma, width, height) = Processor.grayscale(image)
        guard PaperEdges.supportedSides(observed, pixels: luma, width: width, height: height) == 4 else {
            return .unchanged
        }
        return HybridCapturePolicy.compareVision(observed, to: frame)
    }

    static func fromVideo(_ pixels: CVPixelBuffer, corners: [CGPoint], context: CIContext) throws -> HybridImage {
        let source = CIImage(cvPixelBuffer: pixels)
        guard let cg = context.createCGImage(source, from: source.extent) else { throw ScannerError.unreadable }
        let image = UIImage(cgImage: cg)
        let page = corners.isEmpty ? image : try PageEdits(corners: corners).render(image)
        return HybridImage(original: image, page: page, corners: corners)
    }

    static func verifiedPhoto(
        _ bytes: Data, over frame: LiveFrame, videoSize: CGSize, videoPrint: [Int], context: CIContext
    ) -> HybridImage? {
        guard let image = try? Processor.decoded(bytes, maxEdge: HybridCapturePolicy.maximumEdge),
            let viewport = HybridCapturePolicy.viewport(photo: image.size, video: videoSize),
            let cg = image.cgImage,
            let proxy = proxyImage(cg, viewport: viewport, context: context),
            let (photo, grid) = observe(proxy),
            HybridCapturePolicy.acceptsPhoto(photo, over: frame, photoPrint: grid, videoPrint: videoPrint)
        else { return nil }
        let points = HybridCapturePolicy.project(photo.corners, into: viewport)
        let crop = PageEdits(corners: points)
        guard crop.valid, let page = try? crop.render(image) else { return nil }
        return HybridImage(original: image, page: page, corners: points)
    }

    /// Render only the center common to both fields of view. The detector
    /// uses a 432 by 768 grid. Double that for its source sampling.
    private static func proxyImage(_ image: CGImage, viewport: CGRect, context: CIContext) -> CVPixelBuffer? {
        let source = CIImage(cgImage: image)
        let bounds = viewport.applying(
            CGAffineTransform(scaleX: source.extent.width, y: source.extent.height))
        let center = source.cropped(to: bounds)
            .transformed(by: CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .transformed(by: CGAffineTransform(scaleX: 864 / bounds.width, y: 1536 / bounds.height))
        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 864, 1536, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
            let buffer
        else { return nil }
        context.render(center, to: buffer)
        return buffer
    }

    static func observe(_ buffer: CVPixelBuffer) -> (LiveFrame, [Int])? {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let pixels = UnsafeRawBufferPointer(start: address, count: CVPixelBufferGetDataSize(buffer))
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        // A fresh tracker cannot "confirm" a stale rectangle from the video.
        var detector = LiveAnalysis()
        let frame = detector.read(pixels, width: width, height: height, stride: stride)
        guard frame.problem == nil else { return nil }
        let grid = BookPrint.sample(pixels, width: width, height: height, stride: stride, corners: frame.corners)
        return (frame, grid)
    }
}

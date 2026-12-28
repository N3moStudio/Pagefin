import CoreImage
import UIKit
import Vision

struct PageEdits: Equatable, Sendable {
    static let full = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
    var corners = full
    var bow: Double = 0
    var strokes = [[CGPoint]]()
    enum Filter: String, CaseIterable {
        case original = "Original"
        case gray = "Gray"
        case ink = "Ink"
        case color = "Color"
    }
    var filter = Filter.original
    var denoise = false
    var liftShadows = false
    var removeFingers = false
    var contrast = false
    var valid: Bool {
        guard corners.count == 4 else { return false }
        for i in 0..<4 {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            let c = corners[(i + 2) % 4]
            if (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x) < 0.02 { return false }
        }
        return true
    }

    static func detect(_ image: CGImage) -> [CGPoint]? {
        let (pixels, w, h) = Processor.grayscale(image)
        func supported(_ points: [CGPoint]) -> Bool {
            PaperEdges.supportedSides(points, pixels: pixels, width: w, height: h) >= 3
        }
        if let boundary = PaperEdges.detect(pixels, width: w, height: h), plausible(boundary), supported(boundary) {
            return boundary
        }
        if let outline = PaperEdges.contour(pixels, width: w, height: h), plausible(outline, minimumArea: 0.085) {
            return outline
        }
        let request = VNDetectDocumentSegmentationRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        if let document = request.results?.first, let points = quad(document), supported(points) { return points }
        let fallback = VNDetectRectanglesRequest()
        fallback.minimumConfidence = 0.75
        fallback.minimumSize = 0.32
        fallback.minimumAspectRatio = 0.22
        fallback.maximumObservations = 4
        fallback.quadratureTolerance = 28
        try? handler.perform([fallback])
        return fallback.results?.compactMap(quad).filter(supported).max { area($0) < area($1) }
    }

    static func area(_ p: [CGPoint]) -> CGFloat {
        var result: CGFloat = 0
        for i in p.indices {
            let next = p[(i + 1) % p.count]
            result += p[i].x * next.y - p[i].y * next.x
        }
        return result / 2
    }

    static func quad(_ box: VNRectangleObservation) -> [CGPoint]? {
        let points = [box.topLeft, box.topRight, box.bottomRight, box.bottomLeft].map {
            CGPoint(x: min(1, max(0, $0.x)), y: min(1, max(0, 1 - $0.y)))
        }
        guard plausible(points) else { return nil }
        return points
    }

    static func plausible(_ points: [CGPoint], minimumArea: CGFloat = 0.22) -> Bool {
        guard PageEdits(corners: points).valid, area(points) > minimumArea, area(points) < 0.98 else { return false }
        let centerX = points.reduce(CGFloat.zero) { $0 + $1.x } / 4
        let centerY = points.reduce(CGFloat.zero) { $0 + $1.y } / 4
        return (0.21...0.79).contains(centerX) && (0.21...0.79).contains(centerY)
    }

    func render(_ source: UIImage) throws -> UIImage {
        guard valid, let raw = source.cgImage else { throw ScannerError.unreadable }
        let size = source.size
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var cg = raw
        if !strokes.isEmpty {
            let result = UIGraphicsImageRenderer(size: size, format: format).image { context in
                source.draw(at: .zero)
                let canvas = context.cgContext
                canvas.setStrokeColor(UIColor.white.cgColor)
                canvas.setLineWidth(size.width * 0.065)
                canvas.setLineCap(.round)
                canvas.setLineJoin(.round)
                for stroke in strokes {
                    let scaled = stroke.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                    guard let start = scaled.first else { continue }
                    canvas.move(to: start)
                    for point in scaled { canvas.addLine(to: point) }
                    canvas.strokePath()
                }
            }
            guard let erased = result.cgImage else { throw ScannerError.unreadable }
            cg = erased
        }
        var ci = CIImage(cgImage: cg)
        if corners != Self.full {
            let points = corners.map { CIVector(x: $0.x * size.width, y: (1 - $0.y) * size.height) }
            ci = ci.applyingFilter(
                "CIPerspectiveCorrection",
                parameters: [
                    "inputTopLeft": points[0], "inputTopRight": points[1],
                    "inputBottomRight": points[2], "inputBottomLeft": points[3],
                ])
        }
        if liftShadows { ci = EdgeCleanup.liftShadows(ci) }
        if denoise {
            let extent = ci.extent
            ci = ci.clampedToExtent().applyingFilter(
                "CINoiseReduction",
                parameters: [
                    "inputNoiseLevel": 0.035, "inputSharpness": 0.45,
                ]
            ).cropped(to: extent)
        }
        switch filter {
        case .original: break
        case .gray: ci = ci.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0])
        case .ink:
            ci = ci.applyingFilter(
                "CIColorControls",
                parameters: [kCIInputSaturationKey: 0, kCIInputContrastKey: 1.8, kCIInputBrightnessKey: 0.04])
        case .color:
            ci = ci.applyingFilter(
                "CIColorControls", parameters: [kCIInputSaturationKey: 1.2, kCIInputContrastKey: 1.09])
        }
        if contrast {
            ci = ci.applyingFilter(
                "CIColorControls", parameters: [kCIInputContrastKey: 1.24, kCIInputSaturationKey: 0.15])
        }
        let bounds = ci.extent
        guard bounds.width >= 10, bounds.height >= 10, max(bounds.width, bounds.height) <= 4800,
            let transformed = CIContext().createCGImage(ci, from: bounds)
        else { throw ScannerError.unreadable }
        let corrected = removeFingers ? try EdgeCleanup.clearFingers(transformed) : transformed
        guard abs(bow) > 0.001 else { return UIImage(cgImage: corrected) }
        // Displace the central band along a parabola, tapering to zero at top and bottom.
        // All four edges stay fixed so no source rows or margin notes disappear.
        let w = corrected.width
        let h = corrected.height
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { context in
            let canvas = context.cgContext
            canvas.setShouldAntialias(false)
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: w, height: h))
            for x in 0..<w {
                let u = Double(x) / Double(w - 1)
                let delta = bow * 4 * u * (1 - u) * Double(h) * 0.105
                let split = h / 2
                let middle = Double(split) + delta
                guard let upper = corrected.cropping(to: CGRect(x: x, y: 0, width: 1, height: split)),
                    let lower = corrected.cropping(to: CGRect(x: x, y: split, width: 1, height: h - split))
                else { continue }
                UIImage(cgImage: upper).draw(in: CGRect(x: Double(x), y: 0, width: 1, height: middle))
                UIImage(cgImage: lower).draw(in: CGRect(x: Double(x), y: middle, width: 1, height: Double(h) - middle))
            }
        }
    }
}

extension Processor {
    func preview(_ page: Sheet, edits: PageEdits? = nil) throws -> UIImage {
        let source = try Self.decoded(Data(contentsOf: archive.image(page.image)), maxEdge: 1000)
        return try edits?.render(source) ?? source
    }

    func apply(_ edits: PageEdits, to page: Sheet) throws -> Sheet {
        let source = try Self.readingImage(Data(contentsOf: archive.image(page.image)), maxEdge: 4800)
        var result = try save(edits.render(source))
        result.comments = page.comments
        result.original = page.original ?? page.image
        result.beforeEdits = page.original == nil ? PageReading(page) : page.beforeEdits
        return result
    }

    func restore(_ page: Sheet) throws -> Sheet {
        guard let id = page.original else { return page }
        let data = try Data(contentsOf: archive.image(id), options: .mappedIfSafe)
        // Early imported camera originals did not have a thumbnail. Keep the
        // original bytes intact and write only a missing protected preview.
        let thumbnail = archive.image(id, thumbnail: true)
        if !FileManager.default.fileExists(atPath: thumbnail.path) {
            let preview = try Self.decoded(data, maxEdge: 220)
            guard let bytes = preview.jpegData(compressionQuality: 0.8) else { throw ScannerError.unreadable }
            try bytes.write(to: thumbnail, options: [.atomic, .completeFileProtection])
        }
        var result = page
        result.image = id
        result.original = nil
        result.beforeEdits = nil
        if let reading = page.beforeEdits {
            result.lines = reading.lines
            result.recognition = reading.recognition
            result.correction = reading.correction
            result.tables = reading.tables
            result.quality = reading.quality
            result.signature = reading.signature
        } else {
            // New geometry invalidates old text boxes, corrections and tables.
            // Re-read in place, retaining the page identity and comments.
            let hint: Recognition? = page.recognition == .handwriting ? .handwriting : nil
            result = try read(Sheet(id: page.id, image: id, lines: [], recognition: hint))
        }
        result.comments = page.comments
        return result
    }

    func capture(_ data: Data, autoCrop: Bool) throws -> Sheet {
        try autoreleasepool {
            let image = try Self.readingImage(data)
            guard autoCrop, let small = try Self.decoded(data, maxEdge: 950).cgImage,
                let points = PageEdits.detect(small), PageEdits.area(points) < 0.975,
                let cropped = try? PageEdits(corners: points).render(image)
            else {
                Trace.log("import.fullImage", ["requestedCrop": autoCrop ? 1 : 0])
                return try save(image)
            }
            Trace.log("import.cropped", ["coverage": Int(PageEdits.area(points) * 100)])
            var result = try save(cropped)
            let original = UUID()
            guard let bytes = image.jpegData(compressionQuality: 0.97) else { throw ScannerError.unreadable }
            try bytes.write(to: archive.image(original), options: [.atomic, .completeFileProtection])
            result.original = original
            return result
        }
    }
}

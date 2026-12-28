import CryptoKit
import ImageIO
import PDFKit
import UIKit
import Vision

// Bound peak memory to one decoded source page plus the Vision request.
actor Processor {
    let archive: Archive
    init(archive: Archive) { self.archive = archive }

    static func decoded(_ data: Data, maxEdge: Int = 2600) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ScannerError.unreadable }
        return try decoded(source, maxEdge: maxEdge)
    }

    /// Inspect dimensions before allocating a bitmap. Explicit thumbnail and
    /// compression sizes still use decoded(_:maxEdge:) and never grow.
    static func readingImage(_ data: Data, maxEdge: Int = 7680) throws -> UIImage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ScannerError.unreadable }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
        let edge = min(maxEdge, TextRecovery.readingEdge(width: width, height: height))
        let image = try decoded(source, maxEdge: edge)
        guard let cg = image.cgImage, cg.width <= edge, cg.height <= edge,
            cg.width * cg.height <= 8_400_000
        else { throw ScannerError.unreadable }
        return image
    }

    private static func decoded(_ source: CGImageSource, maxEdge: Int) throws -> UIImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ScannerError.unreadable }
        return UIImage(cgImage: cg)
    }

    func process(_ bytes: Data) throws -> Sheet {
        try autoreleasepool { try save(Self.readingImage(bytes)) }
    }

    func pdfCount(_ url: URL) throws -> Int {
        guard let pdf = PDFDocument(url: url) else { throw ScannerError.unreadable }
        guard !pdf.isLocked else { throw ScannerError.locked }
        guard pdf.pageCount > 0 else { throw ScannerError.unreadable }
        return pdf.pageCount
    }

    func pdfPage(_ url: URL, index: Int) throws -> Sheet {
        try autoreleasepool {
            guard let pdf = PDFDocument(url: url), let page = pdf.page(at: index) else { throw ScannerError.unreadable }
            defer { withExtendedLifetime(pdf) {} }
            let comments = page.annotations.filter { $0.type == "Text" }
            let notes = comments.compactMap { annotation -> PageNote? in
                guard let body = annotation.contents, !body.isEmpty else { return nil }
                return PageNote(
                    author: annotation.userName ?? "Reviewer", body: body, date: annotation.modificationDate ?? Date())
            }
            // Keep comments out of the page pixels and ordinary exports.
            for annotation in comments { page.removeAnnotation(annotation) }
            let size = page.bounds(for: .cropBox).size
            let edge = max(size.width, size.height)
            guard edge > 0, size.width > 0, size.height > 0 else { throw ScannerError.unreadable }
            let scale = 2400 / edge
            let raster = page.thumbnail(
                of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
            var result = try save(
                Self.decoded(raster.jpegData(compressionQuality: 0.98) ?? Data()), embedded: Self.embeddedLines(page))
            result.comments = notes.isEmpty ? nil : notes
            return result
        }
    }

    // VisionKit already cropped and corrected these pages. Save its results
    // first, then recognize one page at a time without re-encoding or re-cropping.
    func stage(_ image: UIImage, original: URL? = nil, originalLayout: UIImage? = nil) throws -> Sheet {
        try autoreleasepool {
            guard let bytes = image.jpegData(compressionQuality: 0.97) else { throw ScannerError.unreadable }
            var page = Sheet(lines: [])
            if let originalLayout {
                let id = UUID()
                guard let data = originalLayout.jpegData(compressionQuality: 0.97) else {
                    throw ScannerError.unreadable
                }
                try write(data, for: Sheet(image: id, lines: []))
                page.original = id
            } else if let original {
                let id = UUID()
                try FileManager.default.copyItem(at: original, to: archive.image(id))
                let thumb = try Self.decoded(Data(contentsOf: original), maxEdge: 220)
                try thumb.jpegData(compressionQuality: 0.8)?.write(
                    to: archive.image(id, thumbnail: true), options: [.atomic, .completeFileProtection])
                page.original = id
            }
            page.awaitingOCR = true
            try write(bytes, for: page)
            Trace.log("scanner.staged", ["bytes": bytes.count])
            return page
        }
    }

    func read(_ staged: Sheet) throws -> Sheet {
        try autoreleasepool {
            let bytes = try Data(contentsOf: archive.image(staged.image), options: .mappedIfSafe)
            guard let cg = try Self.readingImage(bytes).cgImage else { throw ScannerError.unreadable }
            return analyze(staged, cg: cg, bytes: bytes)
        }
    }

    private func write(_ bytes: Data, for page: Sheet) throws {
        try bytes.write(to: archive.image(page.image), options: [.atomic, .completeFileProtection])
        let thumbnail = try Self.decoded(bytes, maxEdge: 220)
        try thumbnail.jpegData(compressionQuality: 0.8)?.write(
            to: archive.image(page.image, thumbnail: true), options: [.atomic, .completeFileProtection])
    }

    func save(_ image: UIImage, embedded: [TextLine] = []) throws -> Sheet {
        guard let cg = image.cgImage, let bytes = image.jpegData(compressionQuality: 0.96) else {
            throw ScannerError.unreadable
        }
        let page = analyze(Sheet(lines: embedded), cg: cg, bytes: bytes)
        try write(bytes, for: page)
        return page
    }

    private func analyze(_ source: Sheet, cg: CGImage, bytes: Data) -> Sheet {
        let start = Trace.now
        var page = source
        let embedded = source.lines
        page.awaitingOCR = nil
        page.signature = SHA256.hash(data: bytes).description
        if embedded.isEmpty {
            do {
                // The mode is staged with the image so it survives a draft
                // recovery. Recognition still starts only after the batch ends.
                let handwriting = source.recognition == .handwriting
                page.lines = try Self.recognize(cg, handwriting: handwriting)
                page.recognition = page.lines.isEmpty ? .empty : (handwriting ? .handwriting : .automatic)
            } catch {
                Trace.log("ocr.failed", ["code": (error as NSError).code])
                page.recognition = .failed
            }
        } else {
            // Mixed PDFs sometimes have only a digital header or page number
            // above a raster scan. Keep that text and fill uncovered regions.
            if TextRecovery.sparseLayer(embedded), let extra = try? Self.recognize(cg, handwriting: false) {
                page.lines = TextRecovery.combine(embedded, with: extra)
                Trace.log("ocr.mixedPDF", ["added": page.lines.count - embedded.count])
            }
            page.recognition = .embedded
        }
        if embedded.isEmpty { page.quality = Self.inspect(cg, lines: page.lines) }
        Trace.log(
            "page.processed",
            [
                "ms": Trace.ms(start), "width": cg.width, "height": cg.height, "bytes": bytes.count,
                "embedded": embedded.count, "lines": page.lines.count, "warnings": page.quality?.count ?? 0,
                "blur": page.quality?.contains(.blur) == true ? 1 : 0,
                "glare": page.quality?.contains(.glare) == true ? 1 : 0,
                "shadow": page.quality?.contains(.shadow) == true ? 1 : 0,
            ])
        return page
    }

    #if targetEnvironment(simulator) && DEBUG
    func fixture(_ number: Int) throws -> Sheet { try save(Self.fixtureImage(number)) }

    // Use the printed reference on the sample sheet, with a deterministic
    // disagreement so the comparison test is independent of Vision versions.
    func disputedFixture() throws -> Sheet {
        var page = try fixture(1)
        let box = CGRect(x: 0.07, y: 0.645, width: 0.75, height: 0.045)
        let first = TextLine(value: "Booking reference MS-2601", box: box, confidence: 0.56)
        let retry = TextLine(value: "Booking reference MS-2604", box: box, confidence: 0.95)
        page.lines = TextRecovery.combine([first], with: [retry])
        return page
    }

    func cameraSample(_ number: Int) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let paper = Self.fixtureImage(number)
        return UIGraphicsImageRenderer(size: CGSize(width: 1440, height: 1920), format: format).image { context in
            UIColor(white: 0.24, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1440, height: 1920))
            context.cgContext.translateBy(x: 720, y: 960)
            context.cgContext.rotate(by: -0.048)
            paper.draw(in: CGRect(x: -600, y: -810, width: 1200, height: 1620))
        }
    }

    nonisolated static func fixtureImage(_ number: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1200, height: 1620), format: format).image { ctx in
            UIColor.white.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 1620))
            func printLine(_ text: String, _ y: CGFloat, _ size: CGFloat, _ bold: Bool = false) {
                let font = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
                (text as NSString).draw(
                    at: CGPoint(x: 94, y: y), withAttributes: [.font: font, .foregroundColor: UIColor.black])
            }
            printLine("Marina Studio", 90, 74, true)
            if number == 0 {
                printLine("Invoice 2604", 225, 56, true)
                let rows = [
                    ["Item", "Qty", "Price"], ["Tripod", "12", "$240"], ["Camera", "5", "$300"],
                    ["Backdrop", "3", "$75"],
                ]
                let canvas = ctx.cgContext
                canvas.setStrokeColor(UIColor.darkGray.cgColor)
                canvas.setLineWidth(3)
                for (r, row) in rows.enumerated() {
                    for (c, value) in row.enumerated() {
                        let x = 90 + c * 340
                        let y = 415 + r * 158
                        canvas.stroke(CGRect(x: x, y: y, width: 340, height: 158))
                        (value as NSString).draw(
                            at: CGPoint(x: x + 26, y: y + 48),
                            withAttributes: [
                                .font: UIFont.systemFont(ofSize: 49, weight: r == 0 ? .bold : .regular),
                                .foregroundColor: UIColor.black,
                            ])
                    }
                }
                return
            }
            printLine("Studio agreement", 260, 60, true)
            printLine("Date 2026-06-18", 402, 42)
            printLine("Booking reference MS-2604", 510, 48)
            printLine("Session starts at 09:00", 632, 44)
            printLine("Please return the keys before leaving.", 790, 39)
            printLine("Page \(number) of 3", 1450, 46, true)
        }
        return image
    }
    #endif
}

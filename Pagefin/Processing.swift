import ImageIO
import PDFKit
import UIKit
import Vision

// Bound peak memory to one decoded source page plus the Vision request.
actor Processor {
    let archive: Archive
    init(archive: Archive) { self.archive = archive }

    static func decoded(_ data: Data, maxEdge: Int = 2600) throws -> UIImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxEdge,
            kCGImageSourceCreateThumbnailWithTransform: true,
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw ScannerError.unreadable }
        return UIImage(cgImage: cg)
    }

    func process(_ bytes: Data) throws -> Sheet {
        try autoreleasepool { try save(Self.decoded(bytes)) }
    }

    func pdfCount(_ url: URL) throws -> Int {
        guard let pdf = PDFDocument(url: url) else { throw ScannerError.unreadable }
        guard !pdf.isLocked else { throw ScannerError.locked }
        guard pdf.pageCount > 0 else { throw ScannerError.unreadable }
        return pdf.pageCount
    }

    func pdfPage(_ url: URL, index: Int) throws -> Sheet {
        try autoreleasepool {
            guard let page = PDFDocument(url: url)?.page(at: index) else { throw ScannerError.unreadable }
            let size = page.bounds(for: .cropBox).size
            let edge = max(size.width, size.height)
            guard edge > 0, size.width > 0, size.height > 0 else { throw ScannerError.unreadable }
            let scale = 2400 / edge
            let raster = page.thumbnail(
                of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
            return try save(Self.decoded(raster.jpegData(compressionQuality: 0.98) ?? Data()))
        }
    }

    private func save(_ image: UIImage) throws -> Sheet {
        guard let cg = image.cgImage, let bytes = image.jpegData(compressionQuality: 0.96) else {
            throw ScannerError.unreadable
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        // Failed recognition must never discard a photo.
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { observation -> TextLine? in
            guard let value = observation.topCandidates(1).first?.string else { return nil }
            return TextLine(value: value, box: observation.boundingBox)
        }
        let page = Sheet(lines: lines)
        try bytes.write(to: archive.image(page.image), options: [.atomic, .completeFileProtection])
        let thumbnail = try Self.decoded(bytes, maxEdge: 220)
        try thumbnail.jpegData(compressionQuality: 0.8)?.write(
            to: archive.image(page.image, thumbnail: true), options: .atomic)
        return page
    }

    #if targetEnvironment(simulator) && DEBUG
    func fixture(_ number: Int) throws -> Sheet {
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
            printLine("Studio agreement", 260, 60, true)
            printLine("Date 2026-06-18", 402, 42)
            printLine("Booking reference MS-2604", 510, 48)
            printLine("Session starts at 09:00", 632, 44)
            printLine("Please return the keys before leaving.", 790, 39)
            printLine("Page \(number) of 3", 1450, 46, true)
        }
        return try save(image)
    }
    #endif
}

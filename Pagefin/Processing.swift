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
            guard let pdf = PDFDocument(url: url), let page = pdf.page(at: index) else { throw ScannerError.unreadable }
            defer { withExtendedLifetime(pdf) {} }
            let size = page.bounds(for: .cropBox).size
            let edge = max(size.width, size.height)
            guard edge > 0, size.width > 0, size.height > 0 else { throw ScannerError.unreadable }
            let scale = 2400 / edge
            let raster = page.thumbnail(
                of: CGSize(width: size.width * scale, height: size.height * scale), for: .cropBox)
            return try save(
                Self.decoded(raster.jpegData(compressionQuality: 0.98) ?? Data()), embedded: Self.embeddedLines(page))
        }
    }

    func save(_ image: UIImage, embedded: [TextLine] = []) throws -> Sheet {
        guard let cg = image.cgImage, let bytes = image.jpegData(compressionQuality: 0.96) else {
            throw ScannerError.unreadable
        }
        var page = Sheet(lines: embedded)
        page.signature = SHA256.hash(data: bytes).description
        if embedded.isEmpty {
            do {
                page.lines = try Self.recognize(cg, handwriting: false)
                page.recognition = page.lines.isEmpty ? .empty : .automatic
            } catch {
                page.recognition = .failed
            }
        } else {
            page.recognition = .embedded
        }
        if embedded.isEmpty { page.quality = Self.inspect(cg, lines: page.lines) }
        try bytes.write(to: archive.image(page.image), options: [.atomic, .completeFileProtection])
        let thumbnail = try Self.decoded(bytes, maxEdge: 220)
        try thumbnail.jpegData(compressionQuality: 0.8)?.write(
            to: archive.image(page.image, thumbnail: true), options: .atomic)
        return page
    }

    #if targetEnvironment(simulator) && DEBUG
    func fixture(_ number: Int) throws -> Sheet { try save(fixtureImage(number)) }

    func cameraSample(_ number: Int) throws -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let paper = fixtureImage(number)
        return UIGraphicsImageRenderer(size: CGSize(width: 1440, height: 1920), format: format).image { context in
            UIColor(white: 0.24, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1440, height: 1920))
            context.cgContext.translateBy(x: 720, y: 960)
            context.cgContext.rotate(by: -0.048)
            paper.draw(in: CGRect(x: -600, y: -810, width: 1200, height: 1620))
        }
    }

    private func fixtureImage(_ number: Int) -> UIImage {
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

import UIKit

extension Session {
    // The ordinary camera handoff has already saved every page. Do not let
    // processing failure, cancellation or an overlapping edit drop that draft.
    func prepareCameraMode(_ style: CaptureStyle?, startingAt first: Int) async {
        guard let style, !style.usesLayout, style != .batch, !retaking,
            document.pages.indices.contains(first)
        else { return }
        canFileNewBatch = false
        guard !unsaved, insertion == nil else { return }
        let sources = Array(document.pages[first...])
        let id = document.id
        progress = "Preparing \(style.rawValue.lowercased())…"
        do {
            let pages = try await processor.prepareMode(style, pages: sources)
            guard document.id == id, document.pages.dropFirst(first).elementsEqual(sources), !pages.isEmpty,
                !Task.isCancelled
            else { return }
            commit { scan in
                scan.pages.replaceSubrange(first..., with: pages)
                if style == .receipt && first == 0 { scan.categoryOverride = .receipt }
            }
            selected = document.pages.count - 1
        } catch {
            Trace.log("scanner.mode.failed", ["code": (error as NSError).code])
            message = "Couldn’t apply the scan mode. Your original pages are still here."
        }
    }
}

extension ModeRaster {
    init?(_ source: CGImage, targetWidth: Int) {
        let h = Int((Double(source.height) * Double(targetWidth) / Double(source.width)).rounded())
        guard (64...640).contains(h), (64...640).contains(targetWidth) else { return nil }
        var pixels = [UInt8](repeating: 255, count: targetWidth * h)
        let drew = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: targetWidth, height: h, bitsPerComponent: 8,
                    bytesPerRow: targetWidth, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .high
            context.draw(source, in: CGRect(x: 0, y: 0, width: targetWidth, height: h))
            return true
        }
        guard drew else { return nil }
        self.init(pixels: pixels, width: targetWidth, height: h)
    }
}

extension Processor {
    // Only freshly staged pages are eligible. Never auto-transform a saved
    // scan with edits, comments or manual text corrections.
    func prepareMode(_ style: CaptureStyle, pages: [Sheet]) throws -> [Sheet] {
        guard !pages.isEmpty, !style.usesLayout, style != .batch,
            pages.allSatisfy({
                $0.awaitingOCR == true && $0.lines.isEmpty && $0.correction == nil && $0.comments == nil
                    && $0.beforeEdits == nil && $0.tables == nil
            })
        else { return pages }
        if style == .receipt { return try joinReceipt(pages) }
        var results = [Sheet]()
        for source in pages {
            try Task.checkCancellation()
            try autoreleasepool {
                let frame = try frameImage(source.image)
                if style == .book {
                    results += try bookPages(frame, source: source)
                } else {
                    var edits = PageEdits()
                    edits.liftShadows = true
                    // Avoid a binary ink threshold, which can erase pencil.
                    if style == .whiteboard { edits.filter = .color }
                    var page = try stage(edits.render(frame))
                    page.id = source.id
                    page.original = source.original ?? source.image
                    if style == .handwriting { page.recognition = .handwriting }
                    results.append(page)
                }
            }
        }
        return results
    }

    private func frameImage(_ id: UUID, edge: Int = 3600) throws -> UIImage {
        try Self.decoded(Data(contentsOf: archive.image(id), options: .mappedIfSafe), maxEdge: edge)
    }

    private func bookPages(_ frame: UIImage, source: Sheet) throws -> [Sheet] {
        guard let cg = frame.cgImage else { throw ScannerError.unreadable }
        var parts = [cg]
        if let gutter = ModeRaster(cg, targetWidth: 400)?.gutter {
            let spine = Int((gutter * Double(cg.width)).rounded())
            // Tiny bilateral overlap protects margin notes if the spine isn't straight.
            let overlap = max(1, cg.width / 100)
            let right = spine - overlap
            guard let a = cg.cropping(to: CGRect(x: 0, y: 0, width: spine + overlap, height: cg.height)),
                let b = cg.cropping(to: CGRect(x: right, y: 0, width: cg.width - right, height: cg.height))
            else { return [source] }
            parts = [a, b]
        }
        var results = [Sheet]()
        for image in parts {
            let bow = ModeRaster(image, targetWidth: 240)?.bow ?? 0
            if parts.count == 1 && bow == 0 { return [source] }
            var rendered = UIImage(cgImage: image)
            if bow != 0 { rendered = try PageEdits(bow: bow).render(rendered) }
            var page = try stage(rendered)
            if results.isEmpty { page.id = source.id }
            page.original = source.original ?? source.image
            results.append(page)
        }
        return results
    }

    private func joinReceipt(_ pages: [Sheet]) throws -> [Sheet] {
        // Avoid turning a batch of separate purchases into one transaction.
        // Accept a short chain only when every adjacent pair has a unique match.
        guard (2...4).contains(pages.count) else { return pages }
        var trims = [(top: Double, bottom: Double)](repeating: (0, 0), count: pages.count)
        var previous: ModeRaster?
        for (i, page) in pages.enumerated() {
            try Task.checkCancellation()
            let strip = try autoreleasepool { () throws -> ModeRaster? in
                guard let image = try frameImage(page.image, edge: 800).cgImage else { return nil }
                return ModeRaster(image, targetWidth: 128)
            }
            guard let strip else { return pages }
            if let previous {
                guard let seam = previous.overlap(with: strip) else { return pages }
                trims[i - 1].bottom = seam.trimBottom
                trims[i].top = seam.trimTop
            }
            previous = strip
        }

        return try autoreleasepool {
            guard let joined = try stackReceipt(pages.map(\.image), trims: trims),
                let raw = try stackReceipt(pages.map { $0.original ?? $0.image }, trims: [])
            else { return pages }
            var page = try stage(joined, originalLayout: raw)
            page.id = pages[0].id
            return [page]
        }
    }

    // The recovery copy contains every uncropped frame in order, including
    // overlaps. Limit the long edge and refuse to collapse very tall receipts
    // to a strip of illegible pixels. Decode only one full frame at a time.
    private func stackReceipt(_ ids: [UUID], trims: [(top: Double, bottom: Double)]) throws -> UIImage? {
        var heights = [CGFloat]()
        for (i, id) in ids.enumerated() {
            let size = try frameImage(id, edge: 400).size
            let kept = trims.isEmpty ? 1 : 1 - trims[i].top - trims[i].bottom
            heights.append(size.height / size.width * CGFloat(kept))
        }
        // Four full 9:16 camera originals need 7,680 rows at 1,080
        // pixels wide. Keep that recovery image under 8.4 megapixels.
        let aspect = heights.reduce(0, +)
        let longEdge: CGFloat = trims.isEmpty ? 7680 : 4600
        let pixelBudget: CGFloat = trims.isEmpty ? 8_300_000 : 6_624_000
        let width = min(1440, longEdge / aspect, (pixelBudget / aspect).squareRoot()).rounded(.down)
        guard width >= 720 else { return nil }
        let lengths = heights.map { ($0 * width).rounded() }
        let size = CGSize(width: width, height: lengths.reduce(0, +))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        var failed = false
        let result = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            var y: CGFloat = 0
            for (i, id) in ids.enumerated() {
                autoreleasepool {
                    guard let cg = try? frameImage(id, edge: 2700).cgImage else {
                        failed = true
                        return
                    }
                    let top = trims.isEmpty ? 0 : Double(cg.height) * trims[i].top
                    let bottom = trims.isEmpty ? 0 : Double(cg.height) * trims[i].bottom
                    let rect = CGRect(x: 0, y: top, width: Double(cg.width), height: Double(cg.height) - top - bottom)
                    guard let piece = cg.cropping(to: rect.integral) else {
                        failed = true
                        return
                    }
                    UIImage(cgImage: piece).draw(in: CGRect(x: 0, y: y, width: width, height: lengths[i]))
                    y += lengths[i]
                }
                if failed { break }
            }
        }
        if failed { throw ScannerError.unreadable }
        return result
    }
}

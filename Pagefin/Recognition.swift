import CoreImage
import PDFKit
import Vision

struct ReadingOptions: Sendable, Equatable {
    var language = ""
    var correctWords = true
    static func name(_ code: String) -> String {
        code.isEmpty ? "Automatic" : Locale.current.localizedString(forIdentifier: code) ?? code
    }

    func request() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = language.isEmpty
        if !language.isEmpty { request.recognitionLanguages = [language] }
        request.usesLanguageCorrection = correctWords
        return request
    }
}

extension Processor {
    func supportedLanguages() -> [String] {
        let languages = (try? ReadingOptions().request().supportedRecognitionLanguages()) ?? []
        return Array(Set(languages)).sorted {
            ReadingOptions.name($0).localizedStandardCompare(ReadingOptions.name($1)) == .orderedAscending
        }
    }
    static func embeddedLines(_ page: PDFPage) -> [TextLine] {
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard page.numberOfCharacters > 0, let ref = page.pageRef,
            let selection = page.selection(for: NSRange(location: 0, length: page.numberOfCharacters))
        else { return [] }
        let transform = ref.getDrawingTransform(.cropBox, rect: unit, rotate: 0, preserveAspectRatio: false)
        return selection.selectionsByLine().compactMap { part in
            guard let value = part.string, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return nil
            }
            let box = part.bounds(for: page).applying(transform).intersection(unit)
            guard !box.isEmpty else { return nil }
            return TextLine(value: value.trimmingCharacters(in: .newlines), box: box)
        }
    }

    static func recognize(_ cg: CGImage, handwriting: Bool, thorough: Bool = false, options: ReadingOptions = .init())
        throws -> [TextLine]
    {
        let start = Trace.now
        let source = CIImage(cgImage: cg)
        let scale = TextRecovery.textHeightScale(width: cg.width, height: cg.height)
        let primary = try readLines(source, minimumHeight: (handwriting ? 0.005 : 0.008) * scale, options: options)
        var lines = primary
        let retry = thorough || handwriting || TextRecovery.needsRetry(primary)
        if retry {
            try Task.checkCancellation()
            // Keep the original pixels for export. The second pass only sees a
            // temporary luminance image with more separation between light inks.
            let enhanced = source.applyingFilter(
                "CIColorControls",
                parameters: [
                    kCIInputSaturationKey: 0, kCIInputContrastKey: handwriting ? 1.4 : 1.22,
                    kCIInputBrightnessKey: handwriting ? -0.12 : -0.08,
                ]
            ).applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.45])
            do {
                let additional = try readLines(enhanced, minimumHeight: 0.004 * scale, options: options)
                lines = TextRecovery.combine(primary, with: additional)
                if primary.isEmpty && lines.isEmpty { lines = additional }
            } catch {
                // A failed optional pass must never discard the first reading.
                if primary.isEmpty { throw error }
                Trace.log("ocr.enhancementFailed", ["code": (error as NSError).code])
            }
        }
        let regions = TextRecovery.windows(
            lines, in: source.extent.size, thorough: thorough, handwriting: handwriting)
        var regionalChanges = 0
        for region in regions {
            try Task.checkCancellation()
            do {
                let retryLines = try autoreleasepool {
                    try readWindow(region, from: source, handwriting: handwriting, options: options)
                }
                let old = lines[region.index]
                lines = TextRecovery.combine(lines, with: retryLines, targetIndex: region.index)
                if lines[region.index] != old { regionalChanges += 1 }
            } catch {
                // A partial failure only skips this crop. No transcript, images
                // or coordinates are included in diagnostics.
                try Task.checkCancellation()
                Trace.log("ocr.regionFailed", ["code": (error as NSError).code])
            }
        }
        let scores = lines.compactMap(\.confidence)
        let mean = scores.reduce(0, +) / Float(max(1, scores.count))
        Trace.log(
            "ocr.completed",
            [
                "ms": Trace.ms(start), "handwriting": handwriting ? 1 : 0,
                "passes": (retry ? 2 : 1) + regions.count, "added": lines.count - primary.count,
                "regions": regions.count, "regionChanges": regionalChanges,
                "lines": lines.count, "confidence": Int(mean * 100), "low": scores.filter { $0 < 0.65 }.count,
            ])
        return lines
    }

    // Enlarge only the line that needs another look. A serial number gets a
    // literal pass, while ordinary words retain the user's language settings.
    static func readWindow(
        _ region: TextRecovery.Window, from source: CIImage, handwriting: Bool, options: ReadingOptions
    ) throws -> [TextLine] {
        var fragment = source.cropped(to: region.pixels)
            .transformed(by: CGAffineTransform(translationX: -region.pixels.minX, y: -region.pixels.minY))
        if region.scale > 1 {
            fragment = fragment.applyingFilter(
                "CILanczosScaleTransform", parameters: [kCIInputScaleKey: region.scale, "inputAspectRatio": 1])
        }
        let isolated = fragment.applyingFilter(
            "CIColorControls",
            parameters: [
                kCIInputSaturationKey: 0, kCIInputContrastKey: handwriting ? 1.35 : 1.12,
            ])
        var local = options
        if region.literal { local.correctWords = false }
        return try readLines(isolated, minimumHeight: 0.015, options: local).compactMap(region.pageLine)
    }

    private static func readLines(_ source: CIImage, minimumHeight: Float, options: ReadingOptions) throws -> [TextLine]
    {
        let request = options.request()
        request.minimumTextHeight = minimumHeight
        try VNImageRequestHandler(ciImage: source, options: [:]).perform([request])
        let lines: [TextLine] = (request.results ?? []).compactMap { observation in
            let candidates = observation.topCandidates(3)
            guard let best = candidates.first, !best.string.isEmpty else { return nil }
            let alternatives = candidates.dropFirst().filter { best.confidence - $0.confidence < 0.14 }.map(\.string)
            let uncertain = TextRecovery.uncertainTokens(
                in: best.string[...], confidence: best.confidence, alternatives: alternatives
            ).map { String($0.word) }
            return TextLine(
                value: best.string, box: observation.boundingBox, confidence: best.confidence,
                alternatives: alternatives.isEmpty ? nil : alternatives,
                uncertainWords: uncertain.isEmpty ? nil : uncertain)
        }
        return lines
    }

    func retry(_ page: Sheet, handwriting: Bool, options: ReadingOptions = .init()) throws -> Sheet {
        Trace.log("ocr.retry", ["handwriting": handwriting ? 1 : 0])
        let data = try Data(contentsOf: archive.image(page.image))
        guard let cg = try Self.readingImage(data).cgImage else { throw ScannerError.unreadable }
        var result = page
        result.lines = try Self.recognize(cg, handwriting: handwriting, thorough: true, options: options)
        result.quality = Self.inspect(cg, lines: result.lines)
        guard !result.lines.isEmpty else { throw ScannerError.noText }
        result.correction = nil
        result.recognition = handwriting ? .handwriting : .automatic
        return result
    }
}

extension Processor {
    static func inspect(_ image: CGImage, lines: [TextLine]) -> [QualityIssue] {
        let (pixels, w, h) = grayscale(image)
        return QualityCheck.assess(pixels, width: w, height: h, lines: lines)
    }

    static func grayscale(_ image: CGImage) -> ([UInt8], Int, Int) {
        let scale = min(1, 384.0 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var pixels = [UInt8](repeating: 255, count: w * h)
        pixels.withUnsafeMutableBytes { buffer in
            guard
                let context = CGContext(
                    data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (pixels, w, h)
    }
}

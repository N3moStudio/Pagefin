import CoreImage
import PDFKit
import Vision

extension Processor {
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

    static func recognize(_ cg: CGImage, handwriting: Bool) throws -> [TextLine] {
        let start = Trace.now
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        if handwriting { request.minimumTextHeight = 0.005 }
        var source = CIImage(cgImage: cg)
        if handwriting {
            source = source.applyingFilter(
                "CIColorControls",
                parameters: [
                    kCIInputSaturationKey: 0, kCIInputContrastKey: 1.4,
                ]
            ).applyingFilter("CISharpenLuminance", parameters: [kCIInputSharpnessKey: 0.45])
        }
        try VNImageRequestHandler(ciImage: source, options: [:]).perform([request])
        let lines: [TextLine] = (request.results ?? []).compactMap { observation in
            let candidates = observation.topCandidates(3)
            guard let best = candidates.first, !best.string.isEmpty else { return nil }
            let alternatives = candidates.dropFirst().filter { best.confidence - $0.confidence < 0.14 }.map(\.string)
            let tokens = alternatives.map { $0.split(whereSeparator: \.isWhitespace) }
            let uncertain = best.string.split(whereSeparator: \.isWhitespace).enumerated().compactMap {
                i, word -> String? in
                let disputed = tokens.contains { !$0.indices.contains(i) || $0[i] != word }
                return best.confidence < 0.65 || disputed ? String(word) : nil
            }
            return TextLine(
                value: best.string, box: observation.boundingBox, confidence: best.confidence,
                alternatives: alternatives.isEmpty ? nil : alternatives,
                uncertainWords: uncertain.isEmpty ? nil : uncertain)
        }
        let scores = lines.compactMap(\.confidence)
        let mean = scores.reduce(0, +) / Float(max(1, scores.count))
        Trace.log(
            "ocr.completed",
            [
                "ms": Trace.ms(start), "handwriting": handwriting ? 1 : 0,
                "lines": lines.count, "confidence": Int(mean * 100), "low": scores.filter { $0 < 0.65 }.count,
            ])
        return lines
    }

    func retry(_ page: Sheet, handwriting: Bool) throws -> Sheet {
        Trace.log("ocr.retry", ["handwriting": handwriting ? 1 : 0])
        let data = try Data(contentsOf: archive.image(page.image))
        guard let cg = try Self.decoded(data).cgImage else { throw ScannerError.unreadable }
        var result = page
        result.lines = try Self.recognize(cg, handwriting: handwriting)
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

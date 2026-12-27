import CoreImage
import Vision

enum QRDecoder {
    static func decode(_ data: Data) throws -> String? {
        guard let page = try Processor.decoded(data).cgImage else { throw ScannerError.unreadable }
        // The current Vision barcode detector can miss a code on an otherwise
        // blank page. Retry with Core Image and an older supported Vision revision.
        func read(_ image: CGImage, revision: Int? = nil) -> String? {
            let request = VNDetectBarcodesRequest()
            if let revision { request.revision = revision }
            request.symbologies = [.qr]
            do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return nil }
            return request.results?.compactMap(\.payloadStringValue).first { !$0.isEmpty }
        }
        if let payload = read(page) { return payload }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        let image = CIImage(cgImage: page)
        if let payload = detector?.features(in: image).compactMap({ ($0 as? CIQRCodeFeature)?.messageString }).first(
            where: { !$0.isEmpty })
        {
            return payload
        }
        if let alternate = VNDetectBarcodesRequest.supportedRevisions.first,
            alternate != VNDetectBarcodesRequest.defaultRevision, let value = read(page, revision: alternate)
        {
            return value
        }
        // Give codes which touch the crop boundaries a white quiet zone.
        let border = max(image.extent.width, image.extent.height) * 0.18
        let bounds = image.extent.insetBy(dx: -border, dy: -border).integral
        let framed = image.composited(over: CIImage(color: .white).cropped(to: bounds))
        if let padded = CIContext().createCGImage(framed, from: bounds) { return read(padded) }
        return nil
    }
}

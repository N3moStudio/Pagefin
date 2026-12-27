import Vision

enum QRDecoder {
    static func decode(_ data: Data) throws -> String? {
        guard let page = try Processor.decoded(data).cgImage else { throw ScannerError.unreadable }
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: page, options: [:]).perform([request])
        return request.results?.compactMap(\.payloadStringValue).first
    }
}

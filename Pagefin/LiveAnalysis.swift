import Foundation

// This adapter is also compiled by the offline video replay. Never retain
// a pointer beyond the lifetime of the locked camera buffer.
struct LiveAnalysis {
    private var tracker = PFTracker()

    mutating func read(_ pixels: UnsafeRawBufferPointer, width: Int, height: Int, stride: Int) -> LiveFrame {
        var points = [Double](repeating: 0, count: 8)
        let raw = pf_observe(
            &tracker, pixels.bindMemory(to: UInt8.self).baseAddress, pixels.count,
            Int32(width), Int32(height), Int32(stride), &points)
        let corners: [CGPoint] =
            raw.mode == 0
            ? []
            : (0..<4).map {
                CGPoint(x: points[2 * $0], y: points[2 * $0 + 1])
            }
        return LiveFrame(
            corners: corners, mode: Int(raw.mode), edgeScore: Int(raw.edgeScore),
            light: Int(raw.light), sharpness: Int(raw.sharpness), highlights: Int(raw.highlights),
            glare: raw.glare != 0, detail: Int(raw.detail), skew: Int(raw.skew), ink: Int(raw.ink),
            confirmedCard: raw.confirmedCard != 0, verifiedBorder: raw.verifiedBorder != 0,
            quietMargin: raw.quietMargin != 0, extendedEdge: raw.extendedEdge != 0,
            isolatedSheet: raw.isolatedSheet != 0, marginSupport: Int(raw.marginSupport),
            seamSupport: Int(raw.seamSupport), interruptedMargin: raw.interruptedMargin != 0)
    }
}

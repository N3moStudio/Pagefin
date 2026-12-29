import Foundation

/// Decisions on normalized, upright image coordinates. A later still is
/// optional. It must recover the same document independently of the preview.
enum HybridCapturePolicy {
    enum VisionCheck: Equatable {
        case unchanged
        case extend([CGPoint])
        case conflict
    }

    static let maximumEdge = 4608
    static let maximumPixels = 16_000_000

    // A session interruption invalidates the partial turn, not the last
    // saved sheet. Keep only its in-memory comparison grid in book mode.
    static func interruptedTurn(_ turn: PageTurn, book: Bool) -> PageTurn {
        PageTurn(reference: book ? turn.reference : [])
    }

    /// A 4:3 still usually contains more background than the 9:16 preview.
    /// Use the overlapping center for comparison only. Re-detect in that
    /// center and map its own corners back onto the untouched full photo.
    static func viewport(photo: CGSize, video: CGSize) -> CGRect? {
        guard photo.width > 0, photo.width < photo.height, video.width > 0, video.width < video.height,
            photo.height.isFinite, video.height.isFinite
        else { return nil }
        let scale = min(photo.width / video.width, photo.height / video.height)
        guard scale >= 1 else { return nil }
        let width = scale * video.width / photo.width
        let height = scale * video.height / photo.height
        return CGRect(x: (1 - width) * 0.5, y: (1 - height) * 0.5, width: width, height: height)
    }

    static func project(_ corners: [CGPoint], into viewport: CGRect) -> [CGPoint] {
        corners.map { CGPoint(x: viewport.minX + $0.x * viewport.width, y: viewport.minY + $0.y * viewport.height) }
    }

    private static func displacement(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx: CGFloat = (a.x - b.x) * 432
        let dy: CGFloat = (a.y - b.y) * 768
        return hypot(dx, dy)
    }

    static func sameOutline(_ a: [CGPoint], _ b: [CGPoint]) -> Bool {
        guard a.count == 4, b.count == 4 else { return false }
        for (p, q) in zip(a, b) where displacement(p, q) > 10 { return false }
        return true
    }

    /// Vision is a veto or a small outward adjustment on weak fits. It
    /// cannot unlock the automatic shutter, reduce margins or invent an edge.
    static func compareVision(_ observed: [CGPoint], to frame: LiveFrame) -> VisionCheck {
        let page = frame.corners
        guard page.count == 4, observed.count == 4, frame.trusted else { return .unchanged }
        for i in 0..<4 {
            let a = observed[i]
            let b = observed[(i + 1) % 4]
            guard (0.005...0.995).contains(a.x), (0.005...0.995).contains(a.y) else { return .unchanged }
            for p in page {
                let cross = (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
                guard cross >= -0.000001 else { return .unchanged }
            }
        }
        var travel: CGFloat = 0
        for (a, b) in zip(page, observed) { travel = max(travel, displacement(a, b)) }
        var outer = frame
        outer.corners = observed
        guard outer.coverage > frame.coverage else { return .unchanged }
        if travel > 12 || outer.coverage * 100 > frame.coverage * 110 { return .conflict }
        guard outer.trusted, travel <= 5, outer.coverage * 100 <= frame.coverage * 103 else { return .unchanged }
        return .extend(observed)
    }

    static func acceptsPhoto(
        _ still: LiveFrame, over video: LiveFrame, photoPrint: [Int], videoPrint: [Int]
    ) -> Bool {
        guard video.problem == nil, still.problem == nil, still.mode != 3,
            still.highlights <= video.highlights + 5,
            still.edgeScore + 3 >= video.edgeScore, abs(still.light - video.light) <= 18,
            still.sharpness * 100 >= video.sharpness * 98,
            still.detail * 10 >= video.detail * 9,
            abs(still.coverage - video.coverage) * 100 <= video.coverage * 5
        else { return false }
        return sameOutline(video.corners, still.corners) && FrameChoice.matchesPrint(videoPrint, photoPrint)
    }
}

/// A timeout, interruption or error can finish before AVFoundation delivers
/// its final callback. Only the first result for this exposure may save.
struct HybridPending<Shot> {
    private var request: (id: Int64, shot: Shot)?
    var id: Int64? { request?.id }

    mutating func begin(_ shot: Shot, id: Int64) -> Bool {
        guard request == nil else { return false }
        request = (id, shot)
        return true
    }

    mutating func take(_ id: Int64) -> Shot? {
        guard id == request?.id else { return nil }
        defer { request = nil }
        return request?.shot
    }
}

/// The shutter tap is synchronous on the main actor. Handing off a tap to
/// a photo request and finishing a photo are separate, ordered events.
struct HybridCaptureActivity {
    private var tap: UUID?
    var photographing = false
    var busy: Bool { tap != nil || photographing }

    mutating func beginTap() -> UUID? {
        guard !busy else { return nil }
        let id = UUID()
        tap = id
        return id
    }

    mutating func endTap(_ id: UUID) {
        if tap == id { tap = nil }
    }
}

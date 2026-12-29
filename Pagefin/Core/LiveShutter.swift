import Foundation

// The camera and replay use the same 432 × 768 reference frame.
private func pixelDistance(_ a: CGPoint, _ b: CGPoint) -> CGFloat {
    let dx: CGFloat = (a.x - b.x) * 432
    let dy: CGFloat = (a.y - b.y) * 768
    return hypot(dx, dy)
}

struct LiveFrame: Sendable {
    var corners = [CGPoint]()
    var mode = 0
    var edgeScore = 0
    var light = 0
    var sharpness = 0
    var highlights = 0
    var glare = false
    var detail = 0
    var skew = 0
    var ink = 10
    var confirmedCard = false
    var verifiedBorder = false
    var quietMargin = false
    var extendedEdge = false
    var isolatedSheet = false
    var marginSupport = 0
    var seamSupport = 0
    var interruptedMargin = false

    var coverage: Int {
        guard corners.count == 4 else { return 0 }
        var sum: CGFloat = 0
        for i in 0..<4 {
            let p = corners[i]
            let q = corners[(i + 1) % 4]
            sum += p.x * q.y - p.y * q.x
        }
        return Int(sum * 500)
    }
    var margin: Int {
        Int(1000 * (corners.map { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) }.min() ?? 0))
    }

    // A card's printed box can look like an outer border. Weak edge fits
    // require dense interior print and a plausible sheet before we crop.
    private var needsCentering: Bool {
        guard coverage < 200, corners.count == 4 else { return false }
        let center = corners.reduce(CGPoint.zero) { CGPoint(x: $0.x + $1.x, y: $0.y + $1.y) }
        // A card can move up or down during framing. Only waive vertical
        // centering if it spans the preview horizontally. A tall offset
        // rectangle can be a picture printed inside a larger page.
        if mode == 1, verifiedBorder, coverage >= 140, detail >= 30, ink >= 10,
            abs(center.x / 4 - 0.5) <= 0.10,
            corners[1].x - corners[0].x >= 0.60, corners[2].x - corners[3].x >= 0.60,
            pixelDistance(corners[0], corners[1]) > pixelDistance(corners[0], corners[3]) * 1.25
        {
            return false
        }
        return hypot(center.x / 4 - 0.5, center.y / 4 - 0.5) > 0.15
    }

    var trusted: Bool {
        guard !extendedEdge, corners.count == 4, margin >= 12, coverage >= 70, skew <= 75 else { return false }
        func side(_ i: Int) -> CGFloat {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            return pixelDistance(a, b)
        }
        let width = side(0) + side(2)
        let height = side(1) + side(3)
        // A long receipt needs all four luminance boundaries, enough
        // printed detail, and the normal four-frame stability window.
        if width < 0.55 * height {
            return isolatedSheet && mode == 1 && width >= 0.24 * height && edgeScore >= 62
                && margin >= 18 && coverage >= 160 && ink >= 12 && detail >= 30 && skew <= 60
                && !needsCentering
        }
        guard min(width, height) >= 0.55 * max(width, height) else { return false }
        // A small off-axis box can be an illustration inside a page.
        if needsCentering { return false }
        // Print alignment can independently recover a sheet whose coarse
        // edge vote was weak. A propagated corner (mode 3) is not evidence.
        // Require real type, space around the page and a non-square outline.
        if mode == 2, edgeScore >= 40, detail >= 60, ink >= 12, coverage >= 100, margin >= 40,
            quietMargin || (detail >= 120 && detail >= ink),
            min(width, height) <= 0.8 * max(width, height)
        {
            return true
        }
        // A squat landscape rectangle near the edge can include the desk
        // around a sheet. Require a strong fit or dense print for that shape.
        if width > height, height > width * 0.72, edgeScore < 64,
            (margin <= 100 && detail < 180) || (mode == 1 && edgeScore < 60 && coverage < 200 && skew > 50)
        {
            return false
        }
        // The detector checks all four sides of a faint, centered card in
        // the unamplified frame. Keep the same focus and stability window.
        if confirmedCard && mode == 1 && edgeScore >= 60 && width > height && detail >= 24 && ink >= 6 {
            return true
        }
        // A weak edge vote may come from a document with different edge
        // polarities. Each side must pass both raw pixel checks first.
        if verifiedBorder, mode == 1, edgeScore >= 46, ink >= 10, detail >= 20, coverage >= 120 {
            return true
        }
        return edgeScore >= 64 || (edgeScore >= 54 && detail >= 180) || (edgeScore >= 60 && skew < 30 && detail >= 110)
    }

    // Dense print alone can survive a clipped corner. Small, weak print
    // fits need a clean interior or an independent outline. A visible
    // interruption on a disputed edge means this sample cannot confirm it.
    var confirmsMargin: Bool {
        if mode == 1 { return true }
        guard mode == 2 else { return false }
        if coverage >= 180 { return true }
        if interruptedMargin { return false }
        return quietMargin || edgeScore >= 50 || (skew <= 40 && (marginSupport > 16 || seamSupport >= 12))
    }

    // A single weak sample clears the stability window. Auto never saves a
    // frame on which detection failed, even if the preceding outline was good.
    var problem: LiveShutter.Guide? {
        if light < 70 { return .dark }
        guard mode > 0, corners.count == 4 else { return .searching }
        if extendedEdge || margin < 12 { return .back }
        if coverage < 70 { return .closer }
        if glare { return .reflection }
        if skew > 75 { return .angle }
        if sharpness < 95 || detail < 4 || ink < 3 { return .focus }
        if needsCentering { return .center }
        if !trusted { return .contrast }
        return nil
    }
    // An ID often fills the preview for only a short interval. The shorter
    // window is available only with independent evidence at all four edges.
    var clearCard: Bool {
        guard mode == 1, verifiedBorder, edgeScore >= 55, coverage >= 140, skew <= 50,
            detail >= 25, ink >= 10, highlights <= 12, corners.count == 4
        else { return false }
        let width = pixelDistance(corners[0], corners[1]) + pixelDistance(corners[2], corners[3])
        let height = pixelDistance(corners[1], corners[2]) + pixelDistance(corners[3], corners[0])
        return width >= 1.30 * height && width <= 1.80 * height
    }

    var metrics: [String: Int] {
        [
            "fit": mode, "edgeScore": edgeScore, "luma": light, "sharpness": sharpness,
            "clipped": highlights, "glare": glare ? 1 : 0, "ink": ink, "detail": detail, "skew": skew,
            "area": coverage, "margin": margin, "confirmedCard": confirmedCard ? 1 : 0,
            "verifiedBorder": verifiedBorder ? 1 : 0, "quietMargin": quietMargin ? 1 : 0,
            "extendedEdge": extendedEdge ? 1 : 0,
            "isolatedSheet": isolatedSheet ? 1 : 0, "marginSupport": marginSupport,
            "seamSupport": seamSupport, "interruptedMargin": interruptedMargin ? 1 : 0,
        ]
    }
    var vertices: [String: Int] {
        guard corners.count == 4 else { return [:] }
        var fields = [String: Int]()
        for (name, point) in zip(["tl", "tr", "br", "bl"], corners) {
            fields[name + "X"] = Int((point.x * 1000).rounded())
            fields[name + "Y"] = Int((point.y * 1000).rounded())
        }
        return fields
    }
}

struct LiveShutter {
    enum Guide: Int {
        case searching, closer, back, dark, reflection, angle, focus, steady, ready, turn, contrast, center
        var text: String {
            switch self {
            case .searching: "Fit the page inside the frame"
            case .closer: "Move closer"
            case .back: "Show all four corners"
            case .dark: "Add light or turn on the torch"
            case .reflection: "Tilt to reduce glare"
            case .angle: "Hold the phone parallel to the page"
            case .focus: "Check focus or tap to capture"
            case .steady: "Hold steady"
            case .ready: "Page detected"
            case .center: "Center the page in the frame"
            case .contrast: "Try a contrasting background"
            case .turn: "Move this page away or tap to capture"
            }
        }
    }
    private var history = [(time: TimeInterval, corners: [CGPoint], confirmsMargin: Bool)]()
    private var cardLights = [Int]()
    private var blocked = false
    private var misses = 0
    private(set) var guide = Guide.searching
    private(set) var jitter = 0
    private(set) var steadyMS = 0

    mutating func saved() {
        blocked = true
        misses = 0
        resetWindow()
        guide = .turn
    }

    private mutating func resetWindow() {
        history.removeAll(keepingCapacity: true)
        cardLights.removeAll(keepingCapacity: true)
        steadyMS = 0
        jitter = 0
    }

    // In book mode the print must remain different through the actual
    // exposure. A provisional turn is not a successful save.
    mutating func update(
        _ frame: LiveFrame, at now: TimeInterval, auto: Bool, turn: inout PageTurn, printGrid: [Int]?
    ) -> Bool {
        if !turn.reference.isEmpty {
            guard auto else {
                turn.cancelCandidate()
                saved()
                return false
            }
            let disrupted = frame.mode == 0 || frame.skew > 100
            let accepted = turn.update(frame.problem == nil ? printGrid : nil, disrupted: disrupted, at: now)
            guard turn.ready else {
                saved()
                return false
            }
            if accepted { self = LiveShutter() }
        }
        return update(frame, at: now, auto: auto, allowEarlyCard: turn.reference.isEmpty)
    }

    mutating func update(
        _ frame: LiveFrame, at now: TimeInterval, auto: Bool, waitForNewPrint: Bool = false,
        allowEarlyCard: Bool = true
    ) -> Bool {
        if blocked {
            if waitForNewPrint {
                misses = 0
                guide = .turn
                return false
            }
            // A missed outline alone can mean angled paper. Require a clear
            // view of low-detail background before another automatic shot.
            misses = frame.mode == 0 && frame.detail < 12 ? misses + 1 : 0
            if misses < 7 {
                guide = .turn
                return false
            }
            blocked = false
        }
        if let issue = frame.problem {
            resetWindow()
            guide = issue
            return false
        }
        if let last = history.last, now <= last.time || now - last.time > 0.4 { resetWindow() }
        // Measure shared motion separately from a jumping corner. Slow,
        // coherent drift is safe because we save this exact video frame.
        if let last = history.last {
            let shifts = zip(last.corners, frame.corners).map { a, b in
                CGPoint(x: (b.x - a.x) * 432, y: (b.y - a.y) * 768)
            }
            let dx = shifts.reduce(0.0) { $0 + $1.x } / 4
            let dy = shifts.reduce(0.0) { $0 + $1.y } / 4
            if shifts.contains(where: { hypot($0.x, $0.y) > 17 || hypot($0.x - dx, $0.y - dy) > 9 }) {
                resetWindow()
            }
        }
        history.append((now, frame.corners, frame.confirmsMargin))
        if history.count > 4 { history.removeFirst() }
        var travel: CGFloat = 0
        for (_, points, _) in history {
            for (p, q) in zip(points, frame.corners) {
                travel = max(travel, pixelDistance(p, q))
            }
        }
        jitter = Int(travel.rounded())
        steadyMS = Int(((now - history[0].time) * 1000).rounded())
        // Require three consecutive, independently verified borders, stable
        // exposure and the same minimum time as the ordinary four-frame path.
        // A brief flash, an interrupted book turn or a lost corner disarms it.
        if allowEarlyCard && frame.clearCard {
            cardLights.append(frame.light)
            if cardLights.count > 3 { cardLights.removeFirst() }
        } else {
            cardLights.removeAll(keepingCapacity: true)
        }
        let early =
            history.count == 3 && cardLights.count == 3 && travel <= 20
            && (cardLights.max() ?? 255) - (cardLights.min() ?? 0) <= 12
        guide = steadyMS >= 200 && (early || (history.count == 4 && travel <= 28)) ? .ready : .steady
        if guide == .ready && !history.contains(where: { $0.confirmsMargin }) {
            guide = .contrast
        }
        return auto && guide == .ready
    }
}

// Compare two eligible frames from the same steady window. The image and
// corners always travel together, including in the replay executable.
struct FrameChoice {
    /// A matching border cannot prove a matching page. Two successive ID
    /// sides or book pages can fill the exact same rectangle. Compare the
    /// printed contrast pattern too, rejecting blank or ambiguous evidence.
    static func matchesPrint(_ first: [Int], _ second: [Int]) -> Bool {
        guard first.count == BookPrint.columns * BookPrint.rows, first.count == second.count,
            !BookPrint.changed(from: first, to: second)
        else { return false }
        let n = Double(first.count)
        let meanX = Double(first.reduce(0, +)) / n
        let meanY = Double(second.reduce(0, +)) / n
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for (a, b) in zip(first, second) {
            let x = Double(a) - meanX
            let y = Double(b) - meanY
            xx += x * x
            yy += y * y
            xy += x * y
        }
        return min(xx, yy) > 4 * n && xy > 0.75 * sqrt(xx * yy)
    }

    static func preferPrior(_ prior: LiveFrame, over current: LiveFrame) -> Bool {
        guard prior.problem == nil, current.problem == nil, prior.sharpness * 10 > current.sharpness * 11,
            prior.edgeScore + 2 >= current.edgeScore, prior.highlights <= current.highlights + 5,
            abs(prior.light - current.light) < 12
        else { return false }
        return zip(prior.corners, current.corners).allSatisfy { a, b in
            pixelDistance(a, b) < 6
        }
    }
}

// Book mode requires a visible interruption and sustained new print. Never
// re-arm on an exposure change or an isolated missing outline.
struct PageTurn {
    let reference: [Int]
    private var settling = [Int]()
    private var interrupted = 0
    private var stable = 0
    private var lastSample: TimeInterval?

    init(reference: [Int] = []) { self.reference = reference }

    var needsPrint: Bool { !reference.isEmpty && interrupted >= 2 }
    var ready: Bool { stable >= 4 }

    mutating func cancelCandidate() {
        interrupted = 0
        stable = 0
        settling = []
        lastSample = nil
    }

    // A true result starts a new corner stability window. Keep checking
    // the candidate until the caller replaces the reference after saving.
    mutating func update(_ pattern: [Int]?, disrupted: Bool, at now: TimeInterval? = nil) -> Bool {
        guard !reference.isEmpty else { return false }
        if let now, let lastSample, now <= lastSample || now - lastSample > 0.4 {
            cancelCandidate()
        }
        lastSample = now
        if disrupted {
            if stable > 0 { interrupted = 0 }
            interrupted = min(2, interrupted + 1)
            stable = 0
            settling = []
            return false
        }
        guard interrupted >= 2 else {
            interrupted = 0
            return false
        }
        guard let pattern, pattern.count == reference.count else {
            stable = 0
            settling = []
            return false
        }
        guard BookPrint.changed(from: reference, to: pattern, forPageTurn: true) else {
            cancelCandidate()
            return false
        }
        if settling.count == pattern.count
            && zip(settling, pattern).filter({ abs($0 - $1) > 12 }).count * 16 < pattern.count
        {
            stable = min(5, stable + 1)
        } else {
            stable = 1
            settling = pattern
        }
        return stable == 4
    }
}

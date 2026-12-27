import Foundation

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
        return hypot(center.x / 4 - 0.5, center.y / 4 - 0.5) > 0.15
    }

    var trusted: Bool {
        guard corners.count == 4, margin >= 12, coverage >= 70, skew <= 75 else { return false }
        func side(_ i: Int) -> CGFloat {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            return hypot((a.x - b.x) * 432, (a.y - b.y) * 768)
        }
        let width = side(0) + side(2)
        let height = side(1) + side(3)
        guard min(width, height) >= 0.55 * max(width, height) else { return false }
        // A small off-axis box can be an illustration inside a page.
        if needsCentering { return false }
        // A squat landscape rectangle near the edge can include the desk
        // around a sheet. Require a strong fit or dense print for that shape.
        if margin <= 100 && width > height && height > width * 0.72 && edgeScore < 64 && detail < 180 { return false }
        // The detector checks all four sides of a faint, centered card in
        // the unamplified frame. Keep the same focus and stability window.
        if confirmedCard && mode == 1 && edgeScore >= 60 && width > height && detail >= 24 && ink >= 6 {
            return true
        }
        return edgeScore >= 64 || (edgeScore >= 54 && detail >= 180) || (edgeScore >= 60 && skew < 30 && detail >= 110)
    }

    // A single weak sample clears the stability window. Auto never saves a
    // frame on which detection failed, even if the preceding outline was good.
    var problem: LiveShutter.Guide? {
        if light < 70 { return .dark }
        guard mode > 0, corners.count == 4 else { return .searching }
        if margin < 12 { return .back }
        if coverage < 70 { return .closer }
        if glare { return .reflection }
        if skew > 75 { return .angle }
        if sharpness < 95 || detail < 4 || ink < 3 { return .focus }
        if needsCentering { return .center }
        if !trusted { return .contrast }
        return nil
    }
    var metrics: [String: Int] {
        [
            "fit": mode, "edgeScore": edgeScore, "luma": light, "sharpness": sharpness,
            "clipped": highlights, "glare": glare ? 1 : 0, "ink": ink, "detail": detail, "skew": skew,
            "area": coverage, "margin": margin, "confirmedCard": confirmedCard ? 1 : 0,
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
    private var history = [(TimeInterval, [CGPoint])]()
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
        steadyMS = 0
        jitter = 0
    }

    mutating func update(_ frame: LiveFrame, at now: TimeInterval, auto: Bool, waitForNewPrint: Bool = false) -> Bool {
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
        if let last = history.last, now <= last.0 || now - last.0 > 0.4 { resetWindow() }
        // Measure shared motion separately from a jumping corner. Slow,
        // coherent drift is safe because we save this exact video frame.
        if let last = history.last {
            let shifts = zip(last.1, frame.corners).map { a, b in
                CGPoint(x: (b.x - a.x) * 432, y: (b.y - a.y) * 768)
            }
            let dx = shifts.reduce(0.0) { $0 + $1.x } / 4
            let dy = shifts.reduce(0.0) { $0 + $1.y } / 4
            if shifts.contains(where: { hypot($0.x, $0.y) > 17 || hypot($0.x - dx, $0.y - dy) > 9 }) {
                resetWindow()
            }
        }
        history.append((now, frame.corners))
        if history.count > 4 { history.removeFirst() }
        var travel: CGFloat = 0
        for (_, points) in history {
            for (p, q) in zip(points, frame.corners) {
                travel = max(travel, hypot((p.x - q.x) * 432, (p.y - q.y) * 768))
            }
        }
        jitter = Int(travel.rounded())
        steadyMS = Int(((now - history[0].0) * 1000).rounded())
        guide = history.count == 4 && steadyMS >= 200 && travel <= 28 ? .ready : .steady
        return auto && guide == .ready
    }
}

// Compare two eligible frames from the same steady window. The image and
// corners always travel together, including in the replay executable.
struct FrameChoice {
    static func preferPrior(_ prior: LiveFrame, over current: LiveFrame) -> Bool {
        guard prior.problem == nil, current.problem == nil, prior.sharpness * 10 > current.sharpness * 11,
            prior.edgeScore + 2 >= current.edgeScore, prior.highlights <= current.highlights + 5,
            abs(prior.light - current.light) < 12
        else { return false }
        return zip(prior.corners, current.corners).allSatisfy { a, b in
            hypot((a.x - b.x) * 432, (a.y - b.y) * 768) < 6
        }
    }
}

// Book mode requires a visible interruption and sustained new print. Never
// re-arm on an exposure change or an isolated missing outline.
struct PageTurn {
    var reference = [Int]()
    var settling = [Int]()
    var interrupted = 0
    var stable = 0

    // Distinguish a new layout from a change in exposure or contrast. A
    // uniformly brighter page can move most cells by the same amount.
    private func changed(_ sample: [Int]) -> Bool {
        var different = 0
        var x = 0.0
        var y = 0.0
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for (old, new) in zip(reference, sample) {
            let a = Double(old)
            let b = Double(new)
            x += a
            y += b
            xx += a * a
            yy += b * b
            xy += a * b
            if abs(old - new) > 16 { different += 1 }
        }
        guard different * 100 >= reference.count * 13 else { return false }
        let n = Double(reference.count)
        let varianceA = n * xx - x * x
        let varianceB = n * yy - y * y
        guard varianceA > n * n * 4, varianceB > n * n * 4 else { return false }
        return (n * xy - x * y) < 0.9 * sqrt(varianceA * varianceB)
    }
    mutating func update(_ pattern: [Int]?, disrupted: Bool) -> Bool {
        guard !reference.isEmpty else { return false }
        if disrupted {
            interrupted = min(2, interrupted + 1)
            stable = 0
            settling = []
            return false
        }
        // Require consecutive interruptions. A single dropped outline must
        // not pair with another dropped outline minutes later.
        guard interrupted >= 2 else {
            interrupted = 0
            return false
        }
        guard let pattern, pattern.count == reference.count else {
            stable = 0
            settling = []
            return false
        }
        guard changed(pattern) else {
            interrupted = 0
            stable = 0
            settling = []
            return false
        }
        if settling.count == pattern.count
            && zip(settling, pattern).filter({ abs($0 - $1) > 12 }).count * 16 < pattern.count
        {
            stable += 1
        } else {
            stable = 1
            settling = pattern
        }
        if stable >= 4 {
            self = PageTurn()
            return true
        }
        return false
    }
}

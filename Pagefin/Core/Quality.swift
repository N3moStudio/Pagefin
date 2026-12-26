import Foundation

enum QualityCheck {
    // Percentiles limit the contribution of small lettering to the illumination map.
    static func assess(_ pixels: [UInt8], width w: Int, height h: Int, lines: [TextLine]) -> [QualityIssue] {
        guard w >= 48, h >= 48, w * h == pixels.count else { return [] }
        var issues: [QualityIssue] = []
        var strength = 0.0
        var detail = 0.0
        for y in 1..<(h - 1) {
            for x in 1..<(w - 1) {
                let i = y * w + x
                let center = Int(pixels[i])
                let top = Int(pixels[i - w])
                let bottom = Int(pixels[i + w])
                let left = Int(pixels[i - 1])
                let right = Int(pixels[i + 1])
                let edge = abs(top - bottom) + abs(left - right)
                guard edge >= 12 else { continue }
                strength += Double(edge)
                detail += Double(abs(4 * center - top - bottom - left - right))
            }
        }
        if strength > Double(w * h) * 0.3 && detail / strength < 0.22 { issues.append(.blur) }
        let range = Int(pixels.max() ?? 0) - Int(pixels.min() ?? 0)
        if lines.isEmpty && range < 18 { issues.append(.blank) } else if range < 50 { issues.append(.lowContrast) }
        let grid = 8
        var map = [Int]()
        for y in 0..<grid {
            for x in 0..<grid {
                var sample = [UInt8]()
                for j in stride(from: y * h / grid, to: (y + 1) * h / grid, by: 2) {
                    for i in stride(from: x * w / grid, to: (x + 1) * w / grid, by: 2) {
                        sample.append(pixels[j * w + i])
                    }
                }
                sample.sort()
                map.append(Int(sample[sample.count * 3 / 4]))
            }
        }
        let ranked = map.sorted()
        if ranked[55] - ranked[8] > 65 && ranked[8] < 161 { issues.append(.shadow) }
        for y in 1..<(grid - 1) {
            for x in 1..<(grid - 1) {
                let i = y * grid + x
                let surrounding = [map[i - 1], map[i + 1], map[i - grid], map[i + grid]]
                if map[i] >= 252 && surrounding.filter({ $0 < 222 }).count >= 3 {
                    if !issues.contains(.glare) { issues.append(.glare) }
                }
            }
        }
        if lines.contains(where: { line in
            let b = line.box
            return !b.isEmpty && (b.minX < 0.012 || b.minY < 0.012 || b.maxX > 0.988 || b.maxY > 0.988)
        }) {
            issues.append(.clipped)
        }
        return issues
    }
}

struct StabilityGate {
    private var anchor: [CGPoint] = []
    private var since: TimeInterval = 0
    private var lastCapture: [CGPoint] = []
    private var leftAt: TimeInterval?

    mutating func update(points: [CGPoint], at time: TimeInterval) -> Bool {
        guard points.count == 4 else {
            anchor = []
            if leftAt == nil { leftAt = time }
            if time - (leftAt ?? time) > 0.4 { lastCapture = [] }
            return false
        }
        leftAt = nil
        func distance(_ other: [CGPoint]) -> CGFloat {
            guard other.count == 4 else { return 1 }
            return zip(points, other).map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1
        }
        if distance(lastCapture) < 0.075 { return false }
        if distance(anchor) > 0.016 {
            anchor = points
            since = time
            return false
        }
        guard time - since >= 0.85 else { return false }
        lastCapture = points
        anchor = []
        return true
    }
}

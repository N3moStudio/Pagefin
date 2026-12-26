import Foundation

/// Find four long, straight transitions between paper and a darker desk.
/// Ambiguous lighting or weak edge support sends the frame back to Vision.
enum PaperEdges {
    private struct Line {
        let slope: Double
        let intercept: Double
    }

    static func detect(_ pixels: [UInt8], width w: Int, height h: Int) -> [CGPoint]? {
        guard w >= 80, h >= 80, pixels.count == w * h else { return nil }
        var edge = [Int]()
        var center = [Int]()
        for i in stride(from: 0, to: w, by: 3) {
            edge.append(Int(pixels[w + i]))
            edge.append(Int(pixels[(h - 2) * w + i]))
        }
        for j in stride(from: 0, to: h, by: 3) {
            edge.append(Int(pixels[j * w + 1]))
            edge.append(Int(pixels[j * w + w - 2]))
        }
        for y in stride(from: h / 4, to: 3 * h / 4, by: 4) {
            for x in stride(from: w / 4, to: 3 * w / 4, by: 4) { center.append(Int(pixels[y * w + x])) }
        }
        let dark = edge.sorted()[edge.count * 3 / 4]
        let light = center.sorted()[center.count * 2 / 3]
        guard light - dark > 44 else { return nil }
        let cutoff = UInt8((dark + light) / 2)
        func sides(_ vertical: Bool) -> (Line, Line)? {
            let length = vertical ? h : w
            let across = vertical ? w : h
            var start = [(Double, Double)]()
            var end = [(Double, Double)]()
            for i in 0..<length {
                let offset = vertical ? i * w : i
                let step = vertical ? 1 : w
                func bright(_ j: Int) -> Bool {
                    pixels[offset + j * step] >= cutoff && pixels[offset + (j + 1) * step] >= cutoff
                        && pixels[offset + (j + 2) * step] >= cutoff
                }
                guard let a = (0..<(across - 2)).first(where: bright),
                    let b = (0..<(across - 2)).reversed().first(where: bright),
                    b - a > across / 4
                else { continue }
                let t = (Double(i) + 0.5) / Double(length)
                start.append((t, Double(a) / Double(across)))
                end.append((t, Double(b + 3) / Double(across)))
            }
            guard start.count > length / 3, let first = fit(start), let last = fit(end) else { return nil }
            return (first, last)
        }
        guard let (left, right) = sides(true), let (top, bottom) = sides(false) else { return nil }
        func intersection(_ side: Line, _ base: Line) -> CGPoint {
            let x = (side.slope * base.intercept + side.intercept) / (1 - side.slope * base.slope)
            return CGPoint(x: x, y: base.slope * x + base.intercept)
        }
        let quad = [
            intersection(left, top), intersection(right, top), intersection(right, bottom), intersection(left, bottom),
        ]
        guard quad.allSatisfy({ (0.002...0.998).contains($0.x) && (0.002...0.998).contains($0.y) }) else { return nil }
        return quad
    }

    private static func fit(_ samples: [(Double, Double)]) -> Line? {
        // Trim the ends where a tilted page intersects the adjacent side.
        let band = samples[(samples.count / 5)..<(samples.count * 4 / 5)]
        let n = Double(band.count)
        let x = band.reduce(0) { $0 + $1.0 } / n
        let y = band.reduce(0) { $0 + $1.1 } / n
        var xy = 0.0
        var xx = 0.0
        for (i, j) in band {
            xy += (i - x) * (j - y)
            xx += (i - x) * (i - x)
        }
        guard xx > 0 else { return nil }
        let slope = xy / xx
        let intercept = y - slope * x
        let inliers = band.filter { abs($0.1 - slope * $0.0 - intercept) < 0.014 }.count
        guard inliers >= band.count * 9 / 10, abs(slope) < 0.72 else { return nil }
        return Line(slope: slope, intercept: intercept)
    }
}

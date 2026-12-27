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

extension PaperEdges {
    /// Count sides with a consistent brightness step across most of their length.
    /// A rectangle alone can be a shadow or an internal table on a document.
    static func supportedSides(_ points: [CGPoint], pixels: [UInt8], width: Int, height: Int, brightOnly: Bool = false)
        -> Int
    {
        guard points.count == 4, width >= 32, height >= 32, width * height == pixels.count else { return 0 }
        let w = CGFloat(width)
        let h = CGFloat(height)
        let corners = points.map { CGPoint(x: $0.x * w, y: $0.y * h) }
        var supported = 0
        for i in 0..<4 {
            let a = corners[i]
            let b = corners[(i + 1) % 4]
            let dx = b.x - a.x
            let dy = b.y - a.y
            let length = hypot(dx, dy)
            guard length > 1 else { continue }
            let offset = max(2, min(w, h) * 0.013) / length
            var brighter = 0
            var darker = 0
            for step in 2...18 {
                let t = CGFloat(step) / 20
                let x = a.x + t * dx
                let y = a.y + t * dy
                func light(_ distance: CGFloat) -> Int? {
                    let u = x - distance * offset * dy
                    let v = y + distance * offset * dx
                    guard u >= 0, v >= 0, u < w, v < h else { return nil }
                    return Int(pixels[Int(v) * width + Int(u)])
                }
                guard let inside = light(1), let outside = light(-1) else { continue }
                if inside - outside >= 9 { brighter += 1 }
                if outside - inside >= 9 { darker += 1 }
            }
            if (brightOnly ? brighter : max(brighter, darker)) >= 10 { supported += 1 }
        }
        return supported
    }
}

extension PaperEdges {
    // Detect a smaller sheet despite a gradual lighting change across the desk.
    // Trace connected local transitions, then check four straight spans against
    // the original image. Reject internal text, dark screens and broken edges.
    static func contour(_ pixels: [UInt8], width w: Int, height h: Int) -> [CGPoint]? {
        guard min(w, h) >= 80, max(w, h) <= 512, pixels.count == w * h else { return nil }
        var contrast = [Int](repeating: 0, count: w * h)
        for y in 2..<(h - 2) {
            for i in (y * w + 2)..<(y * w + w - 2) {
                let across = Int(pixels[i + 2]) + Int(pixels[i + 1]) - Int(pixels[i - 1]) - Int(pixels[i - 2])
                let down = Int(pixels[i + 2 * w]) + Int(pixels[i + w]) - Int(pixels[i - w]) - Int(pixels[i - 2 * w])
                contrast[i] = max(abs(across), abs(down))
            }
        }
        var buffer = [Int]()
        var best: [CGPoint]?
        var largest = 0.085
        for threshold in [56, 28, 14] {
            var visited = contrast.map { $0 < threshold }
            for i in visited.indices where !visited[i] {
                buffer.removeAll(keepingCapacity: true)
                buffer.append(i)
                visited[i] = true
                var a = i
                var b = i
                var c = i
                var d = i
                var minSum = Int.max
                var maxSum = Int.min
                var minDelta = Int.max
                var maxDelta = Int.min
                var cursor = 0
                while cursor < buffer.count {
                    let j = buffer[cursor]
                    cursor += 1
                    let y = j / w
                    let x = j % w
                    if x + y < minSum {
                        minSum = x + y
                        a = j
                    }
                    if x - y > maxDelta {
                        maxDelta = x - y
                        b = j
                    }
                    if x + y > maxSum {
                        maxSum = x + y
                        c = j
                    }
                    if x - y < minDelta {
                        minDelta = x - y
                        d = j
                    }
                    for row in [j - w, j, j + w] {
                        for k in (row - 1)...(row + 1) where !visited[k] {
                            visited[k] = true
                            buffer.append(k)
                        }
                    }
                }
                guard buffer.count > min(w, h) else { continue }
                let quad = [a, b, c, d].map {
                    CGPoint(x: (CGFloat($0 % w) + 0.5) / CGFloat(w), y: (CGFloat($0 / w) + 0.5) / CGFloat(h))
                }
                var area: CGFloat = 0
                for n in 0..<4 {
                    let u = quad[n]
                    let v = quad[(n + 1) % 4]
                    area += (u.x * v.y - u.y * v.x) / 2
                }
                guard area > largest, area < 0.96,
                    quad.allSatisfy({ $0.x > 0.01 && $0.x < 0.99 && $0.y > 0.01 && $0.y < 0.99 }),
                    supportedSides(quad, pixels: pixels, width: w, height: h, brightOnly: true) == 4
                else { continue }
                largest = area
                best = quad
            }
            if best != nil { break }
        }
        return best
    }
}

import Foundation

// A 16-by-24 grid of local contrast inside the detected page. This is
// transient camera state and never goes to a file or diagnostics.
enum BookPrint {
    static let columns = 16
    static let rows = 24

    static func sample(
        _ pixels: UnsafeRawBufferPointer, width: Int, height: Int, stride: Int, corners q: [CGPoint]
    ) -> [Int] {
        guard q.count == 4, q.allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }),
            (1...8192).contains(width), (1...8192).contains(height),
            stride >= width * 4, stride <= pixels.count / height,
            let p = pixels.bindMemory(to: UInt8.self).baseAddress
        else { return [] }
        // Use the same page-plane mapping as PaperDetector. With a tilted
        // sheet, a bilinear grid moves the print relative to the corners.
        let u1 = q[1].x - q[2].x
        let v1 = q[1].y - q[2].y
        let u3 = q[3].x - q[2].x
        let v3 = q[3].y - q[2].y
        let dx = q[0].x - q[1].x + q[2].x - q[3].x
        let dy = q[0].y - q[1].y + q[2].y - q[3].y
        let det = u1 * v3 - u3 * v1
        guard abs(det) > 1e-6 else { return [] }
        let g = (dx * v3 - u3 * dy) / det
        let h = (u1 * dy - v1 * dx) / det
        guard 1 + min(0, g) + min(0, h) > 1e-6 else { return [] }
        let origin = q[0]
        let right = CGPoint(x: q[1].x * (1 + g) - origin.x, y: q[1].y * (1 + g) - origin.y)
        let down = CGPoint(x: q[3].x * (1 + h) - origin.x, y: q[3].y * (1 + h) - origin.y)
        var result = [Int]()
        result.reserveCapacity(columns * rows)
        for row in 0..<rows {
            for column in 0..<columns {
                var low = 255
                var high = 0
                for i in 0..<25 {
                    let u = (CGFloat(column) + CGFloat(i % 5) * 0.2 + 0.1) / CGFloat(columns)
                    let v = (CGFloat(row) + CGFloat(i / 5) * 0.2 + 0.1) / CGFloat(rows)
                    let scale = 1 / (1 + g * u + h * v)
                    let x = Int((origin.x + right.x * u + down.x * v) * scale * CGFloat(width))
                    let y = Int((origin.y + right.y * u + down.y * v) * scale * CGFloat(height))
                    let l = Int(p[max(0, min(height - 1, y)) * stride + max(0, min(width - 1, x)) * 4 + 1])
                    low = min(low, l)
                    high = max(high, l)
                }
                result.append((high - low) / 3)
            }
        }
        return result
    }

    // Compare the common area only. Sliding a grid may uncover a strip
    // along one edge. Never compare the end of a row to the next row.
    private static func correlation(_ a: [Int], _ b: [Int], dx: Int, dy: Int) -> Double {
        var x = 0.0
        var y = 0.0
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        let n = Double((columns - abs(dx)) * (rows - abs(dy)))
        for row in max(0, -dy)..<min(rows, rows - dy) {
            for col in max(0, -dx)..<min(columns, columns - dx) {
                let u = Double(a[row * columns + col])
                let v = Double(b[(row + dy) * columns + col + dx])
                x += u
                y += v
                xx += u * u
                yy += v * v
                xy += u * v
            }
        }
        let varianceA = n * xx - x * x
        let varianceB = n * yy - y * y
        guard varianceA > n * n * 4, varianceB > n * n * 4 else { return 0 }
        return (n * xy - x * y) / sqrt(varianceA * varianceB)
    }

    private static func smoothed(_ grid: [Int]) -> [Int] {
        // Nearby strokes can move between cells with small corner errors.
        // A separable 1-2-1 filter keeps their wider layout comparable.
        var horizontal = grid
        var output = grid
        for i in grid.indices {
            let left = i % columns == 0 ? i : i - 1
            let right = i % columns == columns - 1 ? i : i + 1
            horizontal[i] = grid[left] + 2 * grid[i] + grid[right]
        }
        for i in grid.indices {
            let up = i < columns ? i : i - columns
            let down = i + columns >= grid.count ? i : i + columns
            output[i] = (horizontal[up] + 2 * horizontal[i] + horizontal[down] + 8) / 16
        }
        return output
    }

    static func changed(from reference: [Int], to sample: [Int], forPageTurn: Bool = false) -> Bool {
        guard reference.count == rows * columns, sample.count == reference.count else { return false }
        var different = 0
        var x = 0
        var y = 0
        var xx = 0
        var yy = 0
        for (a, b) in zip(reference, sample) {
            if abs(a - b) > 16 { different += 1 }
            x += a
            y += b
            xx += a * a
            yy += b * b
        }
        let n = reference.count
        // Allow sparse pages with roughly one changed column on each
        // side. Require both grids to contain real contrast.
        guard different * 100 >= n * 12, n * xx - x * x > n * n * 4, n * yy - y * y > n * n * 4 else {
            return false
        }
        let first = smoothed(reference)
        let second = smoothed(sample)
        let firstDetail = zip(reference, first).map(-)
        let secondDetail = zip(sample, second).map(-)
        for dy in -1...1 {
            for dx in -1...1 {
                // Shared margins can make different forms look alike, so
                // require a strong match for broad layout. Matching fine
                // features are more distinctive even at lower contrast.
                if correlation(reference, sample, dx: dx, dy: dy) >= 0.90 { return false }
                let layout = correlation(first, second, dx: dx, dy: dy)
                if layout >= 0.80 { return false }
                let detail = correlation(firstDetail, secondDetail, dx: dx, dy: dy)
                if detail >= 0.45 { return false }
                // Reframing can weaken both signals on the same sheet.
                // For page turns only, require both near matches at the
                // same offset. Never use this to substitute an older frame.
                if forPageTurn && layout >= 0.75 && detail >= 0.35 {
                    return false
                }
            }
        }
        return true
    }
}

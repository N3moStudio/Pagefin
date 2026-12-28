import Foundation

// A small, upright luminance image. The decisions below are independent of
// Vision and do not require recognizing any of the text in a camera frame.
struct ModeRaster {
    let pixels: [UInt8]
    let width: Int
    let height: Int

    init?(pixels: [UInt8], width: Int, height: Int) {
        guard (64...640).contains(width), (64...640).contains(height), pixels.count == width * height else {
            return nil
        }
        self.pixels = pixels
        self.width = width
        self.height = height
    }

    struct Join {
        let trimBottom: Double
        let trimTop: Double
    }

    // Compare the distribution of ink across each row at a common scale.
    // Local contrast keeps a difference in the paper shade from looking like
    // matching print. Distinct line endings and amounts help reject repeats.
    private func receiptRows(offsetX: Int = 0) -> [[Double]] {
        var result = [[Double]]()
        for y in 0..<height {
            let start = y * width
            var row = [Double](repeating: 0, count: 24)
            for x in (width / 20)..<(width - width / 20) {
                let offset = start + x
                let neighbors = max(pixels[offset - 3], pixels[offset + 3])
                let ink = max(0, Int(neighbors) - Int(pixels[offset]) - 10)
                let bin = (x + offsetX) * 24 / width
                row[bin] += Double(ink)
            }
            result.append(row)
        }
        return result
    }

    // A physical row rarely falls on exactly the same pixel boundary in
    // both shots. Smooth vertically for matching, but cut only on raw values.
    private static func smoothed(_ rows: [[Double]]) -> [[Double]] {
        var output = rows
        for y in 1..<(rows.count - 1) {
            for i in rows[y].indices {
                let north = rows[y - 1][i]
                let south = rows[y + 1][i]
                output[y][i] = (north + south + 3 * rows[y][i]) / 5
            }
        }
        return output
    }

    func overlap(with next: ModeRaster) -> Join? {
        guard width == next.width, height >= width, next.height >= width, pixels != next.pixels else { return nil }
        let shorter = min(height, next.height)
        let raw = receiptRows()
        let first = Self.smoothed(raw)
        let rightRows = next.receiptRows()
        let leftInk = raw.map { $0.reduce(0.0, +) }
        let rightInk = rightRows.map { $0.reduce(0.0, +) }
        var candidates = [(length: Int, score: Double)]()
        // Tiny horizontal shifts between shots are common with handheld
        // scanning. Compare all plausible alignments before rejecting repeats.
        let window = min(2, width / 64)
        for dx in -window...window {
            let second = Self.smoothed(dx == 0 ? rightRows : next.receiptRows(offsetX: dx))
            // A duplicate frame can have a coincidental short overlap at
            // its ends. Check the whole frame before accepting any seam.
            var lengths = Array(max(28, shorter / 6)...(shorter / 2))
            if height == next.height { lengths.append(height) }
            for length in lengths {
                var a = 0.0
                var b = 0.0
                var dot = 0.0
                var printed = 0
                for y in 0..<length {
                    let left = first[height - length + y]
                    let right = second[y]
                    if leftInk[height - length + y] > 140 && rightInk[y] > 140 { printed += 1 }
                    for i in left.indices {
                        a += left[i] * left[i]
                        b += right[i] * right[i]
                        dot += left[i] * right[i]
                    }
                }
                guard a > 0, b > 0, printed >= max(9, length / 7) else { continue }
                let score = dot / (a * b).squareRoot()
                if length == height {
                    if score > 0.90 { return nil }
                } else {
                    candidates.append((length, score))
                }
            }
        }
        guard let best = candidates.max(by: { $0.score < $1.score }), best.score >= 0.93,
            !candidates.contains(where: { abs($0.length - best.length) > 2 && $0.score > best.score - 0.075 })
        else { return nil }

        // Match on both sides of a white seam. Never cut through a text row
        // or rely on a shared logo with a blank remainder.
        let length = best.length
        var ink = [Double]()
        for y in 0..<length {
            ink.append(max(leftInk[height - length + y], rightInk[y]))
        }
        let middle = length / 2
        let safe = ((length / 3)...(length * 2 / 3)).filter { ink[$0 - 1] < 50 && ink[$0] < 50 }
        guard let seam = safe.min(by: { abs($0 - middle) < abs($1 - middle) }),
            ink[..<seam].filter({ $0 > 140 }).count >= 4,
            ink[seam...].filter({ $0 > 140 }).count >= 4
        else { return nil }
        return Join(trimBottom: Double(length - seam) / Double(height), trimTop: Double(seam) / Double(next.height))
    }

    // A book spread needs print on both sides and a quiet, wide gutter.
    // Counting vertical transitions tolerates both a dark spine and white paper.
    var gutter: Double? {
        guard (1.12...1.95).contains(Double(width) / Double(height)) else { return nil }
        let counts = (0..<width).map { x -> Int in
            var n = 0
            for y in (height / 10)..<(height * 9 / 10) {
                let p = y * width + x
                if abs(Int(pixels[p]) - Int(pixels[p - 2 * width])) > 30 { n += 1 }
            }
            return n
        }
        let threshold = max(4, height / 40)
        func printed(_ columns: Range<Int>) -> Bool { columns.filter { counts[$0] >= threshold }.count > width / 9 }
        guard printed((width / 12)..<(width * 2 / 5)), printed((width * 3 / 5)..<(width * 11 / 12)) else { return nil }
        var start = width * 3 / 10
        var best: Int?
        var bestWidth = 0
        let end = width * 7 / 10
        for x in start...end where x == end || counts[x] > 1 {
            let center = (start + x) / 2
            let gap = x - start
            if abs(center - width / 2) <= width / 12, gap >= max(4, width / 28), gap <= width / 4,
                gap > bestWidth
            {
                best = center
                bestWidth = gap
            }
            start = x + 1
        }
        return best.map { Double($0) / Double(width) }
    }

    // Search for the same parabolic displacement used by PageEdits. A good
    // correction concentrates ink into horizontal lines in BOTH halves of a
    // page. Ignore the edges, where shadows and binding marks dominate.
    var bow: Double {
        let cutoff = Int(pixels.max() ?? 0) - 54
        guard cutoff > 90, height >= width else { return 0 }
        let bins = 16
        var rows = [Int](repeating: 0, count: bins * height)
        for y in (height / 9)..<(height * 8 / 9) {
            for x in (width / 10)..<(width * 9 / 10) where pixels[y * width + x] < cutoff {
                rows[y * bins + x * bins / width] += 1
            }
        }
        let ink = rows.reduce(0, +)
        guard ink > pixels.count / 80 && ink < pixels.count / 5 else { return 0 }
        func energy(_ correction: Double) -> (Double, Double) {
            var sums = [Int](repeating: 0, count: height)
            for y in (height / 9)..<(height * 8 / 9) {
                let shift = correction * Double(min(y, height - y)) * 0.21
                for i in 0..<bins where rows[y * bins + i] > 0 {
                    let u = (Double(i) + 0.5) / Double(bins)
                    let dest = y + Int((shift * 4 * u * (1 - u)).rounded())
                    sums[dest] += rows[y * bins + i]
                }
            }
            let half = height / 2
            let upper = sums[..<half].reduce(0) { $0 + $1 * $1 }
            let lower = sums[half...].reduce(0) { $0 + $1 * $1 }
            return (Double(upper), Double(lower))
        }
        let baseline = energy(0)
        guard baseline.0 > 0, baseline.1 > 0 else { return 0 }
        var best = 0.0
        var gain = 1.18
        for i in -8...8 where i != 0 {
            let candidate = Double(i) / 20
            let score = energy(candidate)
            let improvement = min(score.0 / baseline.0, score.1 / baseline.1)
            if improvement > gain {
                gain = improvement
                best = candidate
            }
        }
        return best
    }
}

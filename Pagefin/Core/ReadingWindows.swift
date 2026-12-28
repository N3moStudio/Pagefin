import Foundation

extension TextRecovery {
    /// A 2,600-pixel thumbnail leaves a long receipt only a few hundred
    /// pixels across. Spend the extra height on narrow pages only. Reserve
    /// headroom for ImageIO to round the scaled short side up by one pixel.
    static func readingEdge(width: Int, height: Int) -> Int {
        guard width > 0, height > 0 else { return 2600 }
        let ratio = Double(max(width, height)) / Double(min(width, height))
        guard ratio >= 2.2 else { return 2600 }
        return Int(min(7680, (8_300_000 * ratio).squareRoot()))
    }

    /// Vision's minimum is a fraction of the entire image. Appending more
    /// receipt sections must not raise the minimum legible character size.
    static func textHeightScale(width: Int, height: Int) -> Float {
        guard width > 0, height > 0, Double(height) / Double(width) >= 2.2 else { return 1 }
        let reference = min(2600, max(1200, Float(width) * 1.7))
        return min(1, reference / Float(height))
    }

    private static func isOnPage(_ box: CGRect) -> Bool {
        box.size.width > 0 && box.size.height > 0
            && box.minX >= 0 && box.minY >= 0 && box.maxX <= 1 && box.maxY <= 1
    }

    /// Both Vision and Core Image measure from the bottom left. Map observations
    /// through the exact integral crop, even when the margin hits a page edge.
    struct Window {
        let index: Int
        let pixels: CGRect
        let normalized: CGRect
        let scale: CGFloat
        let literal: Bool

        func pageLine(_ local: TextLine) -> TextLine? {
            let box = local.box
            guard TextRecovery.isOnPage(box) else { return nil }
            var restored = local
            restored.box = CGRect(
                x: normalized.minX + box.minX * normalized.width,
                y: normalized.minY + box.minY * normalized.height,
                width: box.width * normalized.width, height: box.height * normalized.height)
            return restored
        }
    }

    /// Retry isolated weak observations even on an otherwise legible page. A
    /// bounded number of small crops keeps long stacks from turning into one
    /// Vision request per line. Typed and embedded text has no confidence.
    static func windows(_ lines: [TextLine], in size: CGSize, thorough: Bool, handwriting: Bool) -> [Window] {
        guard size.width.isFinite, size.height.isFinite, min(size.width, size.height) >= 48 else { return [] }
        let page = CGRect(origin: .zero, size: size)
        var candidates: [(priority: Float, window: Window)] = []
        for (index, line) in lines.enumerated() {
            guard let score = line.confidence, (0...1).contains(score), isOnPage(line.box),
                line.value.contains(where: { $0.isLetter || $0.isNumber })
            else { continue }
            let numeric = line.value.contains(where: \.isNumber)
            let ambiguous =
                numeric
                && (line.uncertainWords?.contains(where: { $0.contains(where: \.isNumber) }) == true
                    || line.value.range(of: #"\d[OoIl]\d"#, options: .regularExpression) != nil)
            let threshold: Float = numeric || handwriting || thorough ? 0.80 : 0.65
            guard score < threshold || ambiguous else { continue }
            let box = CGRect(
                x: line.box.minX * size.width, y: line.box.minY * size.height,
                width: line.box.width * size.width, height: line.box.height * size.height)
            let padding = max(12, box.height * 0.85)
            let crop = box.insetBy(dx: -padding, dy: -padding).integral.intersection(page)
            guard crop.width >= 32, crop.height >= 24, crop.height < size.height * 0.35 else { continue }
            let normalized = CGRect(
                x: crop.minX / size.width, y: crop.minY / size.height,
                width: crop.width / size.width, height: crop.height / size.height)
            let scale = min(3, max(1, 50 / box.height), max(1, 2400 / max(crop.width, crop.height)))
            let window = Window(index: index, pixels: crop, normalized: normalized, scale: scale, literal: numeric)
            candidates.append((numeric ? score - 1 : score, window))
        }
        return candidates.sorted {
            $0.priority == $1.priority ? $0.window.index < $1.window.index : $0.priority < $1.priority
        }.prefix(thorough || handwriting ? 4 : 2).map(\.window)
    }
}

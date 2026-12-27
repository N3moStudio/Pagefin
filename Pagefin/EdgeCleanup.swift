import CoreImage
import UIKit

enum EdgeCleanup {
    // Normalize against a smoothed paper envelope. Keep light pencil strokes
    // instead of applying a binary threshold to the entire image.
    static func liftShadows(_ image: CIImage) -> CIImage {
        let bounds = image.extent
        let edge = max(bounds.width, bounds.height)
        let scale = min(1, 700 / edge)
        let small = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let background = small.clampedToExtent()
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: 5])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 0, kCIInputBrightnessKey: 0.035])
            .transformed(by: CGAffineTransform(scaleX: 1 / scale, y: 1 / scale))
        return image.applyingFilter("CIDivideBlendMode", parameters: [kCIInputBackgroundImageKey: background]).cropped(
            to: bounds)
    }

    // Restrict automatic cleaning to small warm regions touching a margin.
    // Reject broad areas, text-sized specks and shapes reaching into the page.
    static func clearFingers(_ source: CGImage) throws -> CGImage {
        let w = source.width
        let h = source.height
        guard w > 0, h > 0, w <= 4800, h <= 4800,
            let canvas = CGContext(
                data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            let pixels = canvas.data?.assumingMemoryBound(to: UInt8.self)
        else { throw ScannerError.unreadable }
        canvas.draw(source, in: CGRect(x: 0, y: 0, width: w, height: h))
        let step = max(1, min(w, h) / 300)
        let cols = (w + step - 1) / step
        let rows = (h + step - 1) / step
        var mask = [Bool](repeating: false, count: cols * rows)
        for y in 0..<rows {
            for x in 0..<cols where min(x, cols - 1 - x) < cols / 4 || min(y, rows - 1 - y) < rows / 4 {
                let p = 4 * (min(w - 1, x * step + step / 2) + min(h - 1, y * step + step / 2) * w)
                let r = Int(pixels[p])
                let g = Int(pixels[p + 1])
                let b = Int(pixels[p + 2])
                mask[y * cols + x] = r > 42 && r > g + 10 && r > b + 15 && g >= b - 12 && g * 3 > r && r - b < 155
            }
        }
        for start in mask.indices where mask[start] {
            let sx = start % cols
            let sy = start / cols
            guard min(sx, cols - 1 - sx, sy, rows - 1 - sy) <= 1 else { continue }
            mask[start] = false
            var region = [start]
            var i = 0
            var left = sx
            var right = sx
            var top = sy
            var bottom = sy
            while i < region.count {
                let index = region[i]
                let x = index % cols
                let y = index / cols
                left = min(left, x)
                right = max(right, x)
                top = min(top, y)
                bottom = max(bottom, y)
                for next in [index - 1, index + 1, index - cols, index + cols]
                where mask.indices.contains(next) && mask[next] && abs(next % cols - x) <= 1 {
                    mask[next] = false
                    region.append(next)
                }
                i += 1
            }
            let width = right - left + 1
            let height = bottom - top + 1
            guard region.count > max(12, cols * rows / 1400), width < cols / 4, height < rows / 4,
                region.count * 3 > width * height, min(width, height) * 5 > max(width, height)
            else { continue }
            for pos in region {
                let x = (pos % cols) * step
                let y = (pos / cols) * step
                for v in y..<min(h, y + step) {
                    for u in x..<min(w, x + step) {
                        let base = (v * w + u) * 4
                        pixels[base] = 250
                        pixels[base + 1] = 250
                        pixels[base + 2] = 249
                    }
                }
            }
        }
        guard let result = canvas.makeImage() else { throw ScannerError.unreadable }
        return result
    }
}

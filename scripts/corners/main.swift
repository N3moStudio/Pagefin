import Foundation

// Compile alongside Pagefin/Core/PaperEdges.swift. No Apple frameworks required.
let w = 288
let h = 384
var found = 0
var cases = 0
var maxError = 0.0
for angle in stride(from: -0.16, through: 0.161, by: 0.016) {
    for zoom in [0.65, 0.82, 1.0] {
        for dark in [65, 110, 175] {
            let c = cos(angle)
            let s = sin(angle)
            let paperWidth = 240.0 * zoom
            let paperHeight = 324.0 * zoom
            var pixels = [UInt8](repeating: UInt8(dark), count: w * h)
            for y in 0..<h {
                for x in 0..<w {
                    let u = Double(x) - 144
                    let v = Double(y) - 192
                    let a = c * u + s * v
                    let b = c * v - s * u
                    if abs(a) < paperWidth / 2 && abs(b) < paperHeight / 2 {
                        let lettering = (Int(abs(b)) % 34) < 4 && abs(a) < paperWidth * 0.40
                        pixels[y * w + x] = lettering ? 10 : 248
                    }
                }
            }
            cases += 1
            let expected =
                c * paperWidth + abs(s) * paperHeight < Double(w) && c * paperHeight + abs(s) * paperWidth < Double(h)
            let detected = PaperEdges.detect(pixels, width: w, height: h)
            precondition(
                (detected != nil) == expected,
                "Unexpected detection at angle \(angle), scale \(zoom), background \(dark)")
            guard let points = detected else { continue }
            found += 1
            for i in 0...3 {
                let x = [0, 3].contains(i) ? -paperWidth / 2 : paperWidth / 2
                let y = i < 2 ? -paperHeight / 2 : paperHeight / 2
                maxError = max(
                    maxError,
                    hypot(points[i].x * 288 - 144 - (x * c - y * s), points[i].y * 384 - 192 - (x * s + y * c)))
            }
        }
    }
}
print("\(found) of \(cases) centered tilted pages found • largest corner error \(maxError) pixels at 288 × 384")
precondition(found == 183 && cases == 189 && maxError < 5)

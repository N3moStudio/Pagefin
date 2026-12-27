import Foundation

// One process per scene. Feed row-major 432 x 768 BGRA8 at eight samples
// per second. No labels, filenames or camera metadata enter the shutter.
var detector = LiveAnalysis()
var shutter = LiveShutter()
let input = FileHandle.standardInput
var index = 0
while let data = try input.read(upToCount: 432 * 768 * 4), !data.isEmpty {
    guard data.count == 432 * 768 * 4 else { fatalError("Incomplete frame") }
    let frame = data.withUnsafeBytes { detector.read($0, width: 432, height: 768, stride: 432 * 4) }
    let fired = shutter.update(frame, at: Double(index) / 8, auto: true)
    let result =
        [
            fired ? 1 : 0, shutter.guide.rawValue, frame.mode, frame.edgeScore, frame.sharpness,
            frame.detail, frame.light, frame.skew,
        ].map(String.init) + frame.corners.flatMap { ["\($0.x)", "\($0.y)"] }
    print(result.joined(separator: " "))
    fflush(stdout)
    if fired { shutter.saved() }
    index += 1
}

import Foundation

// One process per scene. Feed row-major 432 x 768 BGRA8 at eight samples
// per second. No labels, filenames or camera metadata enter the shutter.
var detector = LiveAnalysis()
var shutter = LiveShutter()
let input = FileHandle.standardInput
let book = CommandLine.arguments.contains("--book")
var turn = PageTurn()
var priorPrint = [Int]()
var prior: LiveFrame?
var index = 0
let byteCount = 432 * 768 * 4
while true {
    var data = Data()
    while data.count < byteCount, let block = try input.read(upToCount: byteCount - data.count), !block.isEmpty {
        data.append(block)
    }
    if data.isEmpty { break }
    guard data.count == 432 * 768 * 4 else { fatalError("Incomplete frame") }
    var frame = data.withUnsafeBytes { detector.read($0, width: 432, height: 768, stride: 432 * 4) }
    let printGrid =
        book && frame.problem == nil
        ? data.withUnsafeBytes {
            BookPrint.sample($0, width: 432, height: 768, stride: 432 * 4, corners: frame.corners)
        }
        : []
    let fired = shutter.update(frame, at: Double(index) / 8, auto: true, turn: &turn, printGrid: printGrid)
    let earlier = fired && prior.map { FrameChoice.preferPrior($0, over: frame) } == true
    if earlier, let prior { frame = prior }
    prior = shutter.guide == .steady ? frame : nil
    let result =
        [
            earlier ? 2 : (fired ? 1 : 0), shutter.guide.rawValue, frame.mode, frame.edgeScore, frame.sharpness,
            frame.detail, frame.light, frame.skew,
        ].map(String.init) + frame.corners.flatMap { ["\($0.x)", "\($0.y)"] }
    print(result.joined(separator: " "))
    fflush(stdout)
    if fired {
        turn = PageTurn(reference: earlier ? priorPrint : printGrid)
        if book { detector = LiveAnalysis() }
        shutter.saved()
    }
    priorPrint = printGrid
    index += 1
}

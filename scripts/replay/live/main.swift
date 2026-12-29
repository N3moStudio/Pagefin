import Foundation

// One process per scene at eight samples per second. The default is
// 432 x 768 BGRA8. --hd exercises the camera downsampler with a 1080 x 1920
// buffer and 32 padding bytes per row. Labels never enter the shutter.
var detector = LiveAnalysis()
var shutter = LiveShutter()
let input = FileHandle.standardInput
let book = CommandLine.arguments.contains("--book")
let hd = CommandLine.arguments.contains("--hd")
let width = hd ? 1080 : 432
let height = hd ? 1920 : 768
let rowBytes = hd ? 4352 : width * 4
var turn = PageTurn()
var priorPrint = [Int]()
var prior: LiveFrame?
var priorData = Data()
func pattern(_ data: Data, _ frame: LiveFrame) -> [Int] {
    data.withUnsafeBytes {
        BookPrint.sample($0, width: width, height: height, stride: rowBytes, corners: frame.corners)
    }
}
var index = 0
let byteCount = height * rowBytes
while true {
    var data = Data()
    while data.count < byteCount, let block = try input.read(upToCount: byteCount - data.count), !block.isEmpty {
        data.append(block)
    }
    if data.isEmpty { break }
    guard data.count == byteCount else { fatalError("Incomplete frame") }
    var frame = data.withUnsafeBytes { detector.read($0, width: width, height: height, stride: rowBytes) }
    let printGrid = book && frame.problem == nil ? pattern(data, frame) : []
    let fired = shutter.update(frame, at: Double(index) / 8, auto: true, turn: &turn, printGrid: printGrid)
    let earlier =
        fired
        && prior.map { previous in
            FrameChoice.preferPrior(previous, over: frame)
                && FrameChoice.matchesPrint(
                    book ? priorPrint : pattern(priorData, previous), book ? printGrid : pattern(data, frame))
        } == true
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
    priorData = !book && prior != nil ? data : Data()
    index += 1
}

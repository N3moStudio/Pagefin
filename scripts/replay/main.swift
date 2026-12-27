import Foundation

// One grayscale frame in, four normalized corner pairs (or a miss) out.
// Same luminance detector as the fast path in PageEdits. Vision is not run here.
let w = 384
let h = 216
let input = FileHandle.standardInput
while true {
    var bytes = Data()
    while bytes.count < w * h {
        let block = input.readData(ofLength: w * h - bytes.count)
        if block.isEmpty { break }
        bytes.append(block)
    }
    if bytes.isEmpty { break }
    precondition(bytes.count == w * h)
    let pixels = Array(bytes)
    let outline =
        CommandLine.arguments.contains("--contour")
        ? PaperEdges.contour(pixels, width: w, height: h) : PaperEdges.detect(pixels, width: w, height: h)
    guard let points = outline,
        PaperEdges.supportedSides(points, pixels: pixels, width: w, height: h) >= 3
    else {
        print("-")
        fflush(stdout)
        continue
    }
    print(points.map { "\($0.x) \($0.y)" }.joined(separator: " "))
    fflush(stdout)
}

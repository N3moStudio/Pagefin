import Foundation

// Run with swiftc -O Pagefin/Core/*.swift scripts/search-benchmark/main.swift -o build/search-check

let docs: [Scan] = (0..<75).map { i in
    let pages = (0..<6).map { n -> Sheet in
        var lines = (0..<15).map { row in
            TextLine(value: "Item \(i)-\(n)-\(row)   Plain paper and folders for the community event.", box: .zero)
        }
        if n == 3 && i % 3 == 0 { lines.append(TextLine(value: "Receipt marker 40968251", box: .zero)) }
        return Sheet(lines: lines)
    }
    return Scan(title: "Order \(i)", draft: i.isMultiple(of: 2), pages: pages)
}
let term = "40968251"
// Previous list evaluated the text predicate once for emptiness and again for each draft group.
func previous() -> Int {
    let empty = docs.filter { $0.matches(term) }.isEmpty
    let drafts = docs.filter { $0.matches(term) }.filter { $0.draft }
    let saved = docs.filter { $0.matches(term) }.filter { !$0.draft }
    return empty ? 0 : drafts.count + saved.count
}
func improved() throws -> Int {
    let query = ScanSearch(term, visible: docs)
    let matches = try query.find(in: docs)
    precondition(matches.values.allSatisfy { $0.page == 3 })
    let cards = docs.filter { matches[$0.id] != nil }
    return cards.filter { $0.draft }.count + cards.filter { !$0.draft }.count
}
func timed(_ run: () throws -> Int) rethrows -> Double {
    let start = DispatchTime.now().uptimeNanoseconds
    let count = try run()
    guard count == 25 else { fatalError("Expected 25 results, got \(count)") }
    return Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}

var before = [Double]()
var after = [Double]()
for run in 0..<7 {
    if run.isMultiple(of: 2) { before.append(timed(previous)) }
    after.append(try timed(improved))
    if !run.isMultiple(of: 2) { before.append(timed(previous)) }
}
print("75 synthetic scans, 450 pages, 25 results on page 4.")
print("Median of 7 runs, filtering only. Does not include debounce or rendering.")
print("Repeated filtering: \(before.sorted()[3]) ms")
print("Single pass: \(after.sorted()[3]) ms")

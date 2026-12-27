import Foundation

// Exercise the decision only. No folder is resolved and no scan leaves memory.
let tax = ExportFavorite(name: "Taxes", bookmark: Data([1]), keywords: "Tax, income statement", automatic: true)
let travel = ExportFavorite(name: "Travel", bookmark: Data([2]), keywords: "Train", automatic: true)

let rules = [tax, travel]

struct Sample {
    let line: TextLine
    let suggestion: ExportFavorite?
    let reliable: Bool

    init(_ text: String, _ suggestion: ExportFavorite?, score: Float = 0.95, other: String? = nil, reliable: Bool) {
        line = TextLine(value: text, box: .zero, confidence: score, alternatives: other.map { [$0] })
        self.suggestion = suggestion
        self.reliable = reliable
    }
}

let samples = [
    Sample("Unrelated personal letter", nil, reliable: false),
    Sample("Tax filing", tax, reliable: true),
    Sample("Income-statement", tax, reliable: true),
    Sample("Tax entry", tax, score: 0.35, reliable: false),
    Sample("Train receipt", travel, reliable: true),
    Sample("Train receipt", travel, other: "Training receipt", reliable: false),
]

// Six possible readings per page, with a file boundary or continuation at each gap.
var checked = 0
var allowed = 0
let pageCount = 4
let combinations = (0..<pageCount).reduce(1) { count, _ in count * samples.count }
for combination in 0..<combinations {
    var code = combination
    let pages = (0..<pageCount).map { _ in
        defer { code /= samples.count }
        return samples[code % samples.count]
    }
    let scan = Scan(pages: pages.map { Sheet(lines: [$0.line], recognition: .automatic) })
    let matches = ExportFavorite.matching(rules, pages: scan.pages)
    let candidates = rules.filter { rule in pages.contains { $0.suggestion == rule } }
    precondition(matches == candidates, "Wrong suggestions for combination \(combination)")
    for breaks in 0..<(1 << (pageCount - 1)) {
        var files = [[Sample]]()
        for (index, page) in pages.enumerated() {
            if index == 0 || breaks & (1 << (index - 1)) != 0 { files.append([]) }
            files[files.count - 1].append(page)
        }
        let counts = files.map(\.count)
        let qualifies = candidates.count == 1 && files.allSatisfy { file in file.contains(where: \.reliable) }
        let expected: ExportFavorite? = qualifies ? candidates.first : nil
        let result = ExportFavorite.automaticDestination(matches, scan: scan, sourcePageCounts: counts)
        precondition(
            result == expected,
            "Wrong destination for combination \(combination) with page counts \(counts)")
        if result != nil { allowed += 1 }
        checked += 1
    }
}
print(
    "\(checked) filing decisions passed. \(allowed) qualified for automatic filing and \(checked - allowed) stayed local."
)

import Foundation

struct TextLine: Codable, Equatable, Sendable {
    var value: String
    // Normalized Vision coordinates, measured from the lower left.
    var box: CGRect
}

struct Sheet: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var image = UUID()
    var lines: [TextLine]
    var correction: String?
    var text: String { correction ?? lines.map(\.value).joined(separator: "\n") }

    var printedPage: (number: Int, total: Int?)? {
        // Only consider explicit folios near the top or bottom of the page.
        let rows = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for row in (Array(rows.suffix(2).reversed()) + Array(rows.prefix(2))) {
            let words = row.lowercased().replacingOccurrences(of: "/", with: " of ")
                .split(whereSeparator: \.isWhitespace)
            let labeled = words.first == "page"
            let parts = Array(words.dropFirst(labeled ? 1 : 0))
            guard let first = parts.first, let number = Int(first), (1...999).contains(number) else { continue }
            if parts.count == 1 && labeled { return (number, nil) }
            if parts.count == 3, parts[1] == "of", let total = Int(parts[2]), (number...999).contains(total) {
                return (number, total)
            }
        }
        return nil
    }
}

struct PageGap: Equatable {
    let after: Int
    let missing: Int
    let key: String
}

struct Scan: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title = ""
    var modified = Date()
    var draft = true
    var pages: [Sheet] = []
    var ignoredGaps: Set<String> = []

    var gap: PageGap? {
        for (i, pair) in zip(pages, pages.dropFirst()).enumerated() {
            guard let left = pair.0.printedPage, let right = pair.1.printedPage,
                left.total == right.total, right.number == left.number + 2
            else { continue }
            let key = "\(pair.0.image)-\(pair.1.image)-\(left.number)"
            if !ignoredGaps.contains(key) {
                return PageGap(after: i, missing: left.number + 1, key: key)
            }
        }
        return nil
    }

    mutating func replace(at index: Int, with replacement: Sheet) -> Sheet {
        let old = pages[index]
        pages[index] = replacement
        pages[index].id = old.id
        return old
    }

    mutating func insert(_ page: Sheet, at index: Int) {
        if pages.isEmpty && title.isEmpty { title = Self.suggestTitle(from: page.text, fallback: modified) }
        pages.insert(page, at: index)
    }

    mutating func move(_ source: UUID, to destination: UUID) {
        guard let from = pages.firstIndex(where: { $0.id == source }),
            let to = pages.firstIndex(where: { $0.id == destination }), from != to
        else { return }
        let page = pages.remove(at: from)
        pages.insert(page, at: to)
    }

    static func suggestTitle(from text: String, fallback: Date) -> String {
        let rows = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        let heading =
            rows.prefix(8).first {
                $0.count >= 3 && $0.count <= 70 && $0.filter(\.isLetter).count >= 3
                    && !$0.lowercased().hasPrefix("page ") && !$0.contains("@") && !$0.hasPrefix("http")
            } ?? "Scan"
        let date =
            rows.prefix(20).compactMap { row -> String? in
                guard
                    let range = row.range(
                        of: #"\b(?:20\d{2}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]20\d{2})\b"#,
                        options: .regularExpression)
                else { return nil }
                return String(row[range]).replacingOccurrences(of: "/", with: "-")
            }.first ?? fallback.formatted(.iso8601.year().month().day())
        return heading.contains(date) ? heading : "\(heading) · \(date)"
    }

    var filename: String {
        let clean = title.components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters))
            .joined(separator: "-").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
        return clean.isEmpty ? "Scan" : String(clean.unicodeScalars.prefix(55))
    }
}

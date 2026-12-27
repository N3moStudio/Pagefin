import Foundation

struct TextLine: Codable, Equatable, Sendable {
    var value: String
    // Normalized Vision coordinates, measured from the lower left.
    var box: CGRect
    var confidence: Float?
    var alternatives: [String]?
    var uncertainWords: [String]?
}

struct PageNote: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var author: String
    var body: String
    var date = Date()
    var replyTo: String?
    var display: String { replyTo.map { "Reply to “" + $0 + "”\n" + body } ?? body }
}

struct Sheet: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var image = UUID()
    var lines: [TextLine]
    var comments: [PageNote]?
    var correction: String?
    // Optional additions keep catalogs from earlier builds readable.
    // Nil for older catalogs and completed pages. Only scanner handoffs use this flag.
    var awaitingOCR: Bool?
    var recognition: Recognition?
    var quality: [QualityIssue]?
    var original: UUID?
    var beforeEdits: PageReading?
    var signature: String?
    var tables: [TableData]?
    var text: String { correction ?? lines.map(\.value).joined(separator: "\n") }

    var printedPage: (number: Int, total: Int?)? {
        guard let folio else { return nil }
        return (folio.number, folio.total)
    }
}

struct Scan: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    var title = ""
    var modified = Date()
    var draft = true
    var pages: [Sheet] = []
    var ignoredGaps: Set<String> = []

    var tags: [String]?
    var deletedAt: Date?
    var awaitingTitle: Bool?
    var hasUnprocessedPages: Bool { pages.contains { $0.awaitingOCR == true } }

    mutating func finishReading(_ page: Sheet, at index: Int) {
        _ = replace(at: index, with: page)
        if index == 0 && awaitingTitle == true {
            title = Self.suggestTitle(from: page.text, fallback: modified)
            awaitingTitle = nil
        }
    }

    var categoryOverride: Category?
    var category: Category {
        categoryOverride ?? Category.guess(pages.prefix(2).map(\.text).joined(separator: "\n"))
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

struct PageReading: Codable, Sendable, Equatable {
    let lines: [TextLine]
    let correction: String?
    let recognition: Recognition?
    let quality: [QualityIssue]?
    let signature: String?
    let tables: [TableData]?

    init(_ page: Sheet) {
        lines = page.lines
        correction = page.correction
        recognition = page.recognition
        quality = page.quality
        signature = page.signature
        tables = page.tables
    }
}

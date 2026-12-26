import Foundation

enum Recognition: String, Codable, Sendable {
    case embedded, automatic, handwriting, failed, empty
}

enum QualityIssue: String, Codable, Sendable {
    case blank = "Possibly blank"
    case lowContrast = "Low contrast"
    case blur = "Possible blur"
    case glare = "Possible glare"
    case shadow = "Uneven lighting"
    case clipped = "Check the edges"
}

struct TableData: Equatable, Codable, Sendable {
    var rows: [[String]]
}

enum Category: String, Codable, CaseIterable, Sendable {
    case receipt = "Receipt"
    case invoice = "Invoice"
    case contract = "Contract"
    case other = "Document"

    static func guess(_ text: String) -> Category {
        let text = String(text.prefix(3000)).lowercased()
        let choices: [(Category, [String])] = [
            (.invoice, ["invoice", "bill to", "amount due", "payment terms", "due date", "balance due"]),
            (.contract, ["agreement", "contract", "terms and conditions", "hereby", "parties", "signature"]),
            (.receipt, ["receipt", "thank you", "subtotal", "sales tax", "cashier", "change due", "card ending"]),
        ]
        let scores = choices.map { kind, phrases in
            (
                kind,
                phrases.enumerated().reduce(0) { sum, pair in
                    sum + (text.contains(pair.element) ? (pair.offset == 0 || pair.element == "contract" ? 3 : 1) : 0)
                }
            )
        }
        guard let best = scores.max(by: { $0.1 < $1.1 }), best.1 >= 2 else { return .other }
        return best.0
    }
}

struct Folio {
    let number: Int
    let total: Int?
    let explicit: Bool
    let ambiguous: Bool

    init?(_ row: String) {
        let row = row.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = row.replacingOccurrences(of: "/", with: " of ").split(whereSeparator: \.isWhitespace)
        let labeled = ["page", "p.", "pg."].contains(String(words.first ?? ""))
        let parts = Array(words.dropFirst(labeled ? 1 : 0))
        guard let first = parts.first, let n = Int(first), (1...999).contains(n) else { return nil }
        number = n
        if parts.count == 1 {
            total = nil
        } else if parts.count == 3, parts[1] == "of", let count = Int(parts[2]), (number...999).contains(count) {
            total = count
        } else {
            return nil
        }
        explicit = labeled || row.contains(" of ")
        ambiguous = !explicit && total != nil && (total ?? 0) <= 31 && number <= 12
    }
}

extension Sheet {
    var folio: Folio? {
        let rows: [String]
        if let correction {
            rows = correction.components(separatedBy: .newlines)
        } else {
            rows = lines.filter { $0.box == .zero || $0.box.minY < 0.17 || $0.box.maxY > 0.83 }.flatMap {
                $0.value.components(separatedBy: .newlines)
            }
        }
        let clean = rows.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let candidates = (Array(clean.suffix(2).reversed()) + Array(clean.prefix(2))).compactMap(Folio.init)
        return candidates.first(where: \.explicit) ?? candidates.first
    }
}

struct PageGap: Equatable {
    let after: Int
    let missing: Int
    let end: Int
    let key: String
    var label: String { end == missing ? "Missing page \(missing)?" : "Missing pages \(missing)–\(end)?" }
}

struct PageIssue: Equatable {
    enum Kind: Equatable {
        case gap(PageGap)
        case duplicate(Int, Int)
        case order(Int, Int)
    }
    let kind: Kind
    let key: String
}

extension Scan {
    /// Never infer a missing page until every printed number in this stack has been checked.
    var pageIssue: PageIssue? {
        let folios = pages.map(\.folio)
        let markers = folios.compactMap { $0 }
        let totals = Set(markers.compactMap(\.total))
        let trusted = markers.contains(where: \.explicit)
        let reliable = totals.count <= 1 && (trusted || (markers.count >= 3 && !markers.contains(where: \.ambiguous)))
        var seen = [Int: Int]()
        var images = [String: Int]()
        var bodies = [String: Int]()
        var previous: (index: Int, number: Int)?
        var outOfOrder: PageIssue?
        for (index, page) in pages.enumerated() {
            let body = page.text.lowercased().filter { !$0.isWhitespace }
            let number = reliable ? folios[index]?.number : nil
            let repeatedImage = page.signature.flatMap { images[$0] }
            let repeatedText = body.count >= 70 ? bodies[body] : nil
            let repeatedNumber = number.flatMap { seen[$0] }
            if let other = repeatedImage ?? repeatedNumber ?? repeatedText {
                let key = "duplicate-\(pages[other].image)-\(page.image)"
                if !ignoredGaps.contains(key) { return PageIssue(kind: .duplicate(other, index), key: key) }
            }
            if let signature = page.signature { images[signature] = index }
            if body.count >= 70 { bodies[body] = index }
            if let number {
                if let previous, previous.number > number, outOfOrder == nil {
                    let destination = (0..<index).first { (folios[$0]?.number ?? 0) > number } ?? previous.index
                    let key = "order-\(page.image)-\(pages[destination].image)"
                    if !ignoredGaps.contains(key) {
                        outOfOrder = PageIssue(kind: .order(index, destination), key: key)
                    }
                }
                seen[number] = index
                previous = (index, number)
            }
        }
        if let outOfOrder { return outOfOrder }
        guard reliable, pages.count > 1 else { return nil }
        for i in 0..<(pages.count - 1) {
            guard let a = folios[i], let b = folios[i + 1], b.number > a.number + 1 else { continue }
            let range = (a.number + 1)..<b.number
            guard let first = range.first(where: { seen[$0] == nil }) else { continue }
            let last = (first..<b.number).first(where: { seen[$0] != nil }).map { $0 - 1 } ?? (b.number - 1)
            let key = "gap-\(pages[i].image)-\(pages[i+1].image)-\(first)-\(last)"
            let gap = PageGap(after: i, missing: first, end: last, key: key)
            if !ignoredGaps.contains(key) { return PageIssue(kind: .gap(gap), key: key) }
        }
        if markers.count == pages.count, let total = totals.first, markers.allSatisfy({ $0.total == total }),
            let first = markers.first, let last = markers.last, seen.count == pages.count
        {
            if first.number > 1 && !seen.keys.contains(where: { $0 < first.number }) {
                let key = "start-\(pages[0].image)-\(first.number)"
                let gap = PageGap(after: -1, missing: 1, end: first.number - 1, key: key)
                if !ignoredGaps.contains(key) { return PageIssue(kind: .gap(gap), key: key) }
            }
            if last.number < total && !seen.keys.contains(where: { $0 > last.number }) {
                let key = "end-\(pages[pages.count-1].image)-\(last.number)-\(total)"
                let gap = PageGap(after: pages.count - 1, missing: last.number + 1, end: total, key: key)
                if !ignoredGaps.contains(key) { return PageIssue(kind: .gap(gap), key: key) }
            }
        }
        return nil
    }

    var gap: PageGap? {
        if case .gap(let gap) = pageIssue?.kind { return gap }
        return nil
    }
}

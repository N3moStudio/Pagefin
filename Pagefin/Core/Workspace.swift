import Foundation

enum PageSelection {
    enum Invalid: LocalizedError {
        case invalid
        var errorDescription: String? { "Use page numbers from this document, like 1, 3-5. List each page once." }
    }

    static func indices(_ input: String, count: Int) throws -> [Int] {
        guard count > 0 else { throw Invalid.invalid }
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return Array(0..<count) }
        var seen = Set<Int>()
        var result = [Int]()
        for part in input.replacingOccurrences(of: "–", with: "-").split(
            separator: ",", omittingEmptySubsequences: false)
        {
            let nums = part.split(separator: "-", omittingEmptySubsequences: false).map {
                Int($0.trimmingCharacters(in: .whitespaces))
            }
            guard (1...2).contains(nums.count), let lo = nums[0], let hi = nums[nums.count - 1], lo > 0, hi >= lo,
                hi <= count
            else { throw Invalid.invalid }
            for i in lo...hi {
                guard seen.insert(i).inserted else { throw Invalid.invalid }
                result.append(i - 1)
            }
        }
        return result
    }
}

extension Scan {
    var labels: [String] { tags ?? [] }
    var needsReview: Bool {
        pageIssue != nil
            || pages.contains {
                $0.quality?.isEmpty == false || $0.recognition == .failed || $0.awaitingOCR == true
                    || $0.hasDisputedNumbers
            }
    }
    var canSync: Bool { deletedAt == nil && !draft && !pages.isEmpty && !hasUnprocessedPages }
    fileprivate func metadataContains(_ term: String) -> Bool {
        title.localizedCaseInsensitiveContains(term)
            || labels.contains { $0.localizedCaseInsensitiveContains(term) }
            || category.rawValue.localizedCaseInsensitiveContains(term)
    }

    func matches(_ input: String) -> Bool {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || metadataContains(term)
            || pages.contains { $0.text.localizedCaseInsensitiveContains(term) }
    }

    static func tags(from text: String) -> [String] {
        var seen = Set<String>()
        return text.split(separator: ",").compactMap {
            let value = String($0.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
            guard !value.isEmpty, seen.insert(value.lowercased()).inserted else { return nil }
            return value
        }
    }
    static func copy(_ pages: [Sheet], title: String) -> Scan {
        Scan(
            title: title, draft: false,
            pages: pages.map { page in
                var copy = page
                copy.id = UUID()
                return copy
            })
    }
    func extracted(_ input: String, separate: Bool) throws -> [Scan] {
        let indices = try PageSelection.indices(input, count: pages.count)
        if separate { return indices.map { Self.copy([pages[$0]], title: "\(title) · \($0+1)") } }
        return [Self.copy(indices.map { pages[$0] }, title: title + " · Selection")]
    }
}

// Search only the visible library snapshot. The request and its results keep
// IDs and offsets, never copies of page text or a second catalog of documents.
struct ScanSearch: Equatable, Sendable {
    struct Match: Equatable, Sendable {
        let term: String
        let page: Int?
    }

    private struct Revision: Equatable, Sendable {
        let id: UUID
        let modified: Date
    }

    let term: String
    private let revisions: [Revision]

    init(_ query: String, visible: [Scan]) {
        term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        revisions = term.isEmpty ? [] : visible.map { Revision(id: $0.id, modified: $0.modified) }
    }

    func find(in visible: [Scan]) throws -> [UUID: Match] {
        guard !term.isEmpty else { return [:] }
        var results = [UUID: Match]()
        for scan in visible {
            try Task.checkCancellation()
            // A suggested file name can contain the same words as a page.
            // Prefer that page so page-specific tools start in the right place.
            let index = try scan.pages.firstIndex { page in
                try Task.checkCancellation()
                return page.text.localizedCaseInsensitiveContains(term)
            }
            if index != nil || scan.metadataContains(term) {
                results[scan.id] = Match(term: term, page: index)
            }
        }
        return results
    }
}

enum SmartGroup: String, CaseIterable {
    case all = "All scans"
    case recent = "Last 7 days"
    case review = "Check pages"
    case receipts = "Receipts"
    case drafts = "Drafts"
    case duplicates = "Duplicates"
    case trash = "Recently Deleted"
    func matches(_ scan: Scan, duplicates: Set<UUID>, now: Date = Date()) -> Bool {
        switch self {
        case .all: true
        case .recent: scan.modified >= now.addingTimeInterval(-7 * 86400)
        case .review: scan.needsReview
        case .receipts: scan.category.rawValue.lowercased().contains("receipt")
        case .drafts: scan.draft
        case .duplicates: duplicates.contains(scan.id)
        case .trash: scan.deletedAt != nil
        }
    }
    static func duplicateIDs(_ scans: [Scan]) -> Set<UUID> {
        var groups = [[String]: [UUID]]()
        for scan in scans where !scan.pages.isEmpty {
            let keys = scan.pages.compactMap(\.signature)
            if keys.count == scan.pages.count && keys.allSatisfy({ !$0.isEmpty }) {
                groups[keys, default: []].append(scan.id)
            }
        }
        return Set(groups.values.filter { $0.count > 1 }.joined())
    }
}

struct ReceiptDetails {
    var merchant: String?
    var date: String?
    var subtotal: String?
    var tax: String?
    var tip: String?
    var total: String?

    // Match the complete printed amount, including accounting signs. Never
    // fall back to a plausible-looking suffix of a date or malformed number.
    private static let amountPattern: NSRegularExpression? = {
        let codes = TextRecovery.currencyCodes.sorted().map { NSRegularExpression.escapedPattern(for: $0) }
        let currency = #"(?:\p{Sc}|\#(codes.joined(separator: "|")))"#
        let number = #"\d+(?:[.,'’ \u00a0\u202f٬]\d{3})*(?:[.,٫]\d{1,2})?"#
        let amount = #"(?:[-+−]\s*)?(?:\#(currency)\s*(?:[-+−]\s*)?)?\#(number)(?:\s*\#(currency))?(?:\s*[-−])?"#
        let boundary = #"(?<![\p{L}\d.,'’/٫٬(−+\-])"#
        let pattern = #"\#(boundary)(?:\(\s*\#(amount)\s*\)|\#(amount))$"#
        return try? NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }()

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
        // OCR frequently emits the left and right columns as separate lines.
        // Only combine adjacent rows if the entire second row is an amount.
        func amount(_ line: String, entire: Bool = false) -> String? {
            guard line.count <= 200,
                let match = Self.amountPattern?.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
                let range = Range(match.range, in: line),
                !entire || range.lowerBound == line.startIndex
            else { return nil }
            let prefix = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            if let last = prefix.last, last.isNumber || "(−+-/".contains(last) { return nil }
            return String(line[range])
        }
        for (i, line) in lines.enumerated() {
            let lower = line.lowercased()
            if date == nil,
                let range = line.range(
                    of: #"\b(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4})\b"#,
                    options: .regularExpression)
            {
                date = String(line[range])
            }
            // Avoid mistaking loyalty, item counts, or tax registration
            // numbers for money, even when printed below a grand total.
            if lower.range(
                of:
                    #"\b(savings?|points?|items?|rewards?|registration|id|number|refunds?|tendered|discounts?|change)\b"#,
                options: .regularExpression) != nil
            {
                continue
            }
            let measure: WritableKeyPath<Self, String?>?
            if lower.range(of: #"^sub[\s-]*total\b"#, options: .regularExpression) != nil {
                measure = \.subtotal
            } else if lower.range(
                of: #"^(?:(?:sales|total|state|city)\s+)?(?:tax|vat|gst|hst)\b"#, options: .regularExpression) != nil
            {
                measure = \.tax
            } else if lower.range(of: #"^(?:tip|gratuity)\b"#, options: .regularExpression) != nil {
                measure = \.tip
            } else if lower.range(of: #"^(?:(?:grand\s+)?total|amount due|balance due)\b"#, options: .regularExpression)
                != nil
            {
                measure = \.total
            } else {
                measure = nil
            }
            if let measure {
                let next = lines.indices.contains(i + 1) ? amount(lines[i + 1], entire: true) : nil
                if let value = amount(line) ?? next { self[keyPath: measure] = value }
                continue
            }
            if merchant == nil && line.count <= 70 && line.contains(where: \.isLetter)
                && !["receipt", "invoice", "date", "tel", "sale", "order", "www."].contains(where: lower.hasPrefix)
            {
                merchant = line
            }
        }
    }

    var table: String {
        let cells = [merchant, date, subtotal, tax, tip, total].map { value -> String in
            let raw = (value ?? "").components(separatedBy: .controlCharacters).joined(separator: " ")
            // Prevent OCR text from becoming a formula when pasted into a sheet.
            if let first = raw.trimmingCharacters(in: .whitespaces).first, "=+-@".contains(first) { return "'" + raw }
            return raw
        }
        return "Merchant\tDate\tSubtotal\tTax\tTip\tTotal\n" + cells.joined(separator: "\t")
    }
}

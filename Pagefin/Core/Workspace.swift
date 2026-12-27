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
            || pages.contains { $0.quality?.isEmpty == false || $0.recognition == .failed || $0.awaitingOCR == true }
    }
    var canSync: Bool { deletedAt == nil && !draft && !pages.isEmpty && !hasUnprocessedPages }
    func matches(_ input: String) -> Bool {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || category.rawValue.localizedCaseInsensitiveContains(term)
            || title.localizedCaseInsensitiveContains(term)
            || labels.contains { $0.localizedCaseInsensitiveContains(term) }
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
    var total: String?

    init(_ text: String) {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter {
            !$0.isEmpty
        }
        func amount(_ line: String) -> String? {
            guard
                let range = line.range(
                    of: #"[-+]?(?:[$€£¥₹]\s*)?\d[\d., ]*(?:\s*[A-Z]{3})?\s*$"#, options: .regularExpression)
            else { return nil }
            return String(line[range]).trimmingCharacters(in: .whitespaces)
        }
        for line in lines {
            let lower = line.lowercased()
            if date == nil,
                let range = line.range(
                    of: #"\b(?:\d{4}[-/.]\d{1,2}[-/.]\d{1,2}|\d{1,2}[-/.]\d{1,2}[-/.]\d{2,4})\b"#,
                    options: .regularExpression)
            {
                date = String(line[range])
            }
            if let value = amount(line) {
                if lower.range(of: #"\bsub[\s-]*total\b"#, options: .regularExpression) != nil {
                    subtotal = value
                    continue
                }
                if lower.range(of: #"\b(tax|vat|gst|hst)\b"#, options: .regularExpression) != nil {
                    tax = value
                    continue
                }
                if lower.range(of: #"\b(total|amount due|balance due)\b"#, options: .regularExpression) != nil {
                    total = value
                    continue
                }
            }
            if merchant == nil && line.count <= 70 && line.contains(where: \.isLetter)
                && !["receipt", "invoice", "date", "tel", "sale", "order", "www."].contains(where: lower.hasPrefix)
            {
                merchant = line
            }
        }
    }
}

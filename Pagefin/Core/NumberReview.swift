import Foundation

extension TextRecovery {
    // Comparing digits alone equates "-1.20" with "120". Keep the literal
    // number-bearing tokens, their boundaries and detached signs/currencies.
    // Ordinary label improvements such as "TotaI 128" -> "Total 128" still work.
    static let currencyCodes = Set(Locale.Currency.isoCurrencies.map(\.identifier)).union(["RMB"])

    private static let modifiers: Set<String> = [
        "+", "-", "−", "–", "—", "±", "%", "٪", "‰", "(", ")", "/", ".", ",", ":", "#",
    ]

    private static func numericTokens(_ value: String) -> [Substring] {
        value.split(whereSeparator: \.isWhitespace).filter { word in
            word.contains(where: \.isNumber)
                || word.unicodeScalars.contains { $0.properties.generalCategory == .currencySymbol }
                || modifiers.contains(String(word))
                || (word.utf8.count == 3 && currencyCodes.contains(word.uppercased()))
        }
    }

    static func numbersDisagree(_ first: String, _ second: String) -> Bool {
        guard first != second, first.contains(where: \.isNumber) || second.contains(where: \.isNumber) else {
            return false
        }
        return numericTokens(first) != numericTokens(second)
    }
}

extension TextLine {
    var disputedReadings: [String] {
        guard let alternatives else { return [] }
        var seen = Set<String>()
        return alternatives.filter { candidate in
            !candidate.isEmpty && !candidate.contains(where: \.isNewline)
                && seen.insert(candidate).inserted && TextRecovery.numbersDisagree(value, candidate)
        }
    }
}

struct NumberConflict: Identifiable, Equatable {
    let id: Int
    let image: UUID
    let line: TextLine
    let alternatives: [String]

    // Vision uses a bottom-left origin. The decoded bitmap has a top-left origin.
    func previewRect(in size: CGSize) -> CGRect? {
        let box = line.box
        guard size.width > 0, size.height > 0, size.width.isFinite, size.height.isFinite,
            !box.isEmpty, !box.isInfinite, box.minX.isFinite, box.minY.isFinite,
            box.width.isFinite, box.height.isFinite
        else { return nil }
        let visible = box.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        guard !visible.isEmpty else { return nil }
        let pixels = CGRect(
            x: visible.minX * size.width, y: (1 - visible.maxY) * size.height,
            width: visible.width * size.width, height: visible.height * size.height)
        let margin = max(2, pixels.height * 0.25)
        return pixels.insetBy(dx: -margin, dy: -margin).integral.intersection(CGRect(origin: .zero, size: size))
    }
}

extension Sheet {
    var hasDisputedNumbers: Bool {
        guard lines.contains(where: { !$0.disputedReadings.isEmpty }) else { return false }
        return correction == nil || !numberConflicts.isEmpty
    }

    var numberConflicts: [NumberConflict] {
        let rows = correction?.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return lines.enumerated().compactMap { i, line in
            let alternatives = line.disputedReadings
            guard !alternatives.isEmpty else { return nil }
            if let rows, matchingRow(for: i, in: rows) == nil { return nil }
            return NumberConflict(id: i, image: image, line: line, alternatives: alternatives)
        }
    }

    // Never replace every occurrence of a repeated amount. When the user has
    // added or removed rows, only an unambiguous unchanged line can be targeted.
    private func matchingRow(for index: Int, in rows: [Substring]) -> Substring? {
        let value = lines[index].value
        if rows.count == lines.count {
            return rows[index] == value ? rows[index] : nil
        }
        guard let match = rows.firstIndex(where: { $0 == value }),
            !rows.dropFirst(match + 1).contains(where: { $0 == value }),
            !lines.indices.contains(where: { $0 != index && lines[$0].value == value })
        else { return nil }
        return rows[match]
    }

    func resolving(_ conflict: NumberConflict, with choice: String) -> Sheet? {
        let index = conflict.id
        guard image == conflict.image, lines.indices.contains(index), lines[index] == conflict.line,
            choice == conflict.line.value || conflict.line.disputedReadings.contains(choice)
        else { return nil }
        var edited = text
        let rows = edited.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let row = matchingRow(for: index, in: rows) else { return nil }
        edited.replaceSubrange(row.startIndex..<row.endIndex, with: choice)
        var reviewed = self
        if edited != text { reviewed.correction = edited }
        reviewed.lines[index].alternatives = nil
        reviewed.lines[index].uncertainWords = nil
        reviewed.lines[index].confidence = nil
        return reviewed
    }
}

extension Scan {
    func pageForNumberReview(prefer index: Int) -> Int? {
        if pages.indices.contains(index), pages[index].hasDisputedNumbers { return index }
        return pages.firstIndex(where: \.hasDisputedNumbers)
    }
}

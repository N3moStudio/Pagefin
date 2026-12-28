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

    func previewRect(in size: CGSize) -> CGRect? {
        TextRecovery.previewRect(for: line.box, in: size)
    }
}

extension TextRecovery {
    // Vision uses a bottom-left origin. The decoded bitmap has a top-left origin.
    static func previewRect(for box: CGRect, in size: CGSize) -> CGRect? {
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

/// Recreate the same per-token comparison that produced the saved warnings.
/// A repeated word can be confident in one location and disputed in another.
extension TextRecovery {
    static func uncertainTokens(in row: Substring, confidence: Float, alternatives: [String]) -> [(
        index: Int, word: Substring
    )] {
        let others = alternatives.map { $0.split(whereSeparator: \.isWhitespace) }
        return row.split(whereSeparator: \.isWhitespace).enumerated().compactMap { index, word in
            let disputed = others.contains { !$0.indices.contains(index) || $0[index] != word }
            return confidence < 0.65 || disputed ? (index, word) : nil
        }
    }
}

struct ReviewWord: Identifiable, Equatable {
    let id: String
    let line: Int
    let value: String
    let range: Range<String.Index>
    let image: UUID
    let box: CGRect
}

extension Sheet {
    func wordsForReview(in text: String) -> [ReviewWord] {
        guard lines.contains(where: { $0.uncertainWords != nil }) else { return [] }
        let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        var items: [ReviewWord] = []
        for (index, line) in lines.enumerated() {
            guard let words = line.uncertainWords, !words.isEmpty, line.disputedReadings.isEmpty,
                let rowIndex = matchingRowIndex(for: index, in: rows)
            else { continue }
            let row = rows[rowIndex]
            let flagged = Set(words)
            let tokens = TextRecovery.uncertainTokens(
                in: row, confidence: line.confidence ?? 1, alternatives: line.alternatives ?? [])
            for (position, word) in tokens where flagged.contains(String(word)) {
                items.append(
                    ReviewWord(
                        id: "\(index)-\(position)", line: rowIndex + 1, value: String(word),
                        range: word.startIndex..<word.endIndex, image: image, box: line.box))
            }
        }
        return items
    }

    var hasDisputedNumbers: Bool {
        guard lines.contains(where: { !$0.disputedReadings.isEmpty }) else { return false }
        return correction == nil || !numberConflicts.isEmpty
    }

    var numberConflicts: [NumberConflict] {
        let rows = correction?.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        return lines.enumerated().compactMap { i, line in
            let alternatives = line.disputedReadings
            guard !alternatives.isEmpty else { return nil }
            if let rows, matchingRowIndex(for: i, in: rows) == nil { return nil }
            return NumberConflict(id: i, image: image, line: line, alternatives: alternatives)
        }
    }

    // Never replace every occurrence of a repeated amount. When the user has
    // added or removed rows, only an unambiguous unchanged line can be targeted.
    private func matchingRowIndex(for index: Int, in rows: [Substring]) -> Int? {
        let value = lines[index].value
        if rows.count == lines.count {
            return rows[index] == value ? index : nil
        }
        guard let match = rows.firstIndex(where: { $0 == value }),
            !rows.dropFirst(match + 1).contains(where: { $0 == value }),
            !lines.indices.contains(where: { $0 != index && lines[$0].value == value })
        else { return nil }
        return match
    }

    func resolving(_ conflict: NumberConflict, with choice: String) -> Sheet? {
        let index = conflict.id
        guard image == conflict.image, lines.indices.contains(index), lines[index] == conflict.line,
            choice == conflict.line.value || conflict.line.disputedReadings.contains(choice)
        else { return nil }
        var edited = text
        let rows = edited.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        guard let rowIndex = matchingRowIndex(for: index, in: rows) else { return nil }
        let row = rows[rowIndex]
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

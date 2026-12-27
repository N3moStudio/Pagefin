import Foundation

struct ExportFavorite: Identifiable, Codable, Equatable, Sendable {
    enum Naming: String, Codable, CaseIterable {
        case title = "Scan title"
        case dated = "Date and title"
        case merchant = "Date and merchant"
        case label = "Favorite name and date"
    }
    var id = UUID()
    var name = ""
    var format = "PDF"
    var naming = Naming.dated
    var limitMB = 0
    var bookmark: Data?
    var folder = ""
    var keywords = ""
    var automatic = false
    var destination: String { bookmark == nil ? "Share sheet" : folder }
    var terms: [String] {
        keywords.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    func filename(for scan: Scan) -> String {
        let date = DateFormatter()
        date.locale = Locale(identifier: "en_US_POSIX")
        date.dateFormat = "yyyy-MM-dd"
        let day = date.string(from: scan.modified)
        var title = scan.filename
        switch naming {
        case .title: break
        case .dated: title = "\(day) \(title)"
        case .label: title = "\(name) \(day)"
        case .merchant:
            let lines = (scan.pages.first?.text ?? "").split(whereSeparator: \.isNewline)
            let first = lines.prefix(6).map { $0.trimmingCharacters(in: .whitespaces) }.first {
                (2...60).contains($0.count) && $0.contains(where: \.isLetter)
                    && !["invoice", "receipt", "tax invoice", "order", "subtotal"].contains($0.lowercased())
            }
            title = "\(day) \(first ?? title)"
        }
        return Scan(title: title).filename
    }

    private static func words(_ input: String) -> [Substring] {
        let folded = input.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        return folded.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
    }

    // Pad both sides to match whole words. "Tax" must not route "Taxi".
    private var phrases: [String] {
        terms.compactMap { term in
            let phrase = Self.words(term).joined(separator: " ")
            return phrase.isEmpty ? nil : " " + phrase + " "
        }
    }

    static func matching(_ list: [Self], pages: [Sheet]) -> [Self] {
        guard !list.isEmpty else { return [] }
        let texts = pages.map { " " + words($0.text).joined(separator: " ") + " " }
        return list.filter { option in
            option.phrases.contains { phrase in texts.contains { $0.contains(phrase) } }
        }
    }

    // Keep doubtful words in place as barriers. Dropping them can create a phrase
    // that was never on the page. The separator cannot occur in a normalized rule.
    private static func reliableWords(_ line: TextLine) -> String {
        if let confidence = line.confidence, !(0.65...1).contains(confidence) { return "|" }
        let best = words(line.value)
        let alternatives = (line.alternatives ?? []).map(words)
        guard alternatives.allSatisfy({ $0.count == best.count }) else { return "|" }
        let uncertain = Set((line.uncertainWords ?? []).flatMap(words))
        return best.enumerated().map { index, word in
            if uncertain.contains(word) || alternatives.contains(where: { $0[index] != word }) { return "|" }
            return String(word)
        }.joined(separator: " ")
    }

    private static func reliableText(_ page: Sheet) -> String {
        if let correction = page.correction { return words(correction).joined(separator: " ") }
        return page.lines.map(reliableWords).filter { !$0.isEmpty }.joined(separator: " ")
    }

    // Each selected file or photo needs its own evidence. A single scan or PDF
    // may have continuation pages with no repeated heading.
    static func automaticDestination(_ matches: [Self], scan: Scan, sourcePageCounts: [Int]? = nil) -> Self? {
        guard matches.count == 1, let item = matches.first, item.automatic, item.bookmark != nil,
            !scan.pages.isEmpty, scan.pageIssue == nil
        else { return nil }
        for page in scan.pages {
            guard page.awaitingOCR != true, !page.hasDisputedNumbers,
                let recognition = page.recognition, recognition != .failed, recognition != .empty,
                !page.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                page.quality?.isEmpty != false
            else { return nil }
        }
        let phrases = item.phrases
        var remaining = scan.pages[...]
        for count in sourcePageCounts ?? [scan.pages.count] {
            guard count > 0, count <= remaining.count,
                remaining.prefix(count).contains(where: { page in
                    let text = " " + reliableText(page) + " "
                    return phrases.contains { text.contains($0) }
                })
            else { return nil }
            remaining = remaining.dropFirst(count)
        }
        return remaining.isEmpty ? item : nil
    }

    /// Keep the original files if a provider fails partway through writing a batch.
    static func copy(_ files: [URL], into folder: URL) throws -> [URL] {
        let fm = FileManager.default
        var copied = [URL]()
        do {
            for source in files {
                let stem = source.deletingPathExtension().lastPathComponent
                let ext = source.pathExtension
                var suffix = 1
                while true {
                    let name = suffix == 1 ? stem : "\(stem) \(suffix)"
                    let target = folder.appendingPathComponent(name).appendingPathExtension(ext)
                    do {
                        try fm.copyItem(at: source, to: target)
                        copied.append(target)
                        break
                    } catch CocoaError.fileWriteFileExists where suffix < 10_000 {
                        suffix += 1
                    }
                }
            }
            return copied
        } catch {
            for item in copied { try? fm.removeItem(at: item) }
            throw error
        }
    }
}

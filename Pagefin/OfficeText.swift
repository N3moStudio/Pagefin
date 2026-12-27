import Compression
import Foundation

// Read text from Office Open XML packages without opening links or processing
// embedded objects. Never extract an archive entry to disk.
enum OfficeText {
    static func read(_ data: Data, kind: String) throws -> String {
        try sections(data, kind: kind).joined(separator: "\n\n")
    }

    static func sections(_ data: Data, kind: String) throws -> [String] {
        let parts = try parts(data, kind: kind)
        let shared = try parts["xl/sharedStrings.xml"].map { try Reader().read($0).strings } ?? []
        var content = [String]()
        var remaining = 1_000_000
        for path in parts.keys.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending })
        where path != "xl/sharedStrings.xml" {
            guard let bytes = parts[path] else { continue }
            let xml = Reader()
            xml.shared = shared
            let text = try xml.read(bytes).result
            remaining -= text.utf8.count
            guard remaining >= 0 else { throw ScannerError.tooLarge }
            for part in text.split(separator: "\u{c}") {
                let section = String(part).trimmingCharacters(in: .newlines)
                if !section.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { content.append(section) }
                guard content.count <= 250 else { throw ScannerError.tooLarge }
            }
        }
        guard !content.isEmpty else { throw ScannerError.unreadable }
        return content
    }

    private static func parts(_ bytes: Data, kind: String) throws -> [String: Data] {
        let input = [UInt8](bytes)
        let n = input.count
        guard n >= 22 else { throw ScannerError.unreadable }
        func short(_ i: Int) -> Int { Int(input[i]) | (Int(input[i + 1]) << 8) }
        func long(_ i: Int) -> Int { short(i) | (short(i + 2) << 16) }
        guard
            let end = stride(from: n - 22, through: max(0, n - 65557), by: -1).first(where: {
                long($0) == 0x0605_4b50 && $0 + 22 + short($0 + 20) == n
            })
        else { throw ScannerError.unreadable }
        var offset = long(end + 16)
        var parts = [String: Data]()
        var budget = 16_000_000
        var expandedBudget = 96_000_000
        for _ in 0..<short(end + 10) {
            guard offset + 46 <= end, long(offset) == 0x0201_4b50 else { throw ScannerError.unreadable }
            let start = offset + 46
            let stop = start + short(offset + 28)
            guard stop <= end else { throw ScannerError.unreadable }
            let path = String(decoding: input[start..<stop], as: UTF8.self)
            let local = long(offset + 42)
            let method = short(offset + 10)
            let packed = long(offset + 20)
            let length = long(offset + 24)
            expandedBudget -= length
            guard expandedBudget >= 0 else { throw ScannerError.tooLarge }
            let flags = short(offset + 8)
            offset = stop + short(offset + 30) + short(offset + 32)
            let selected: Bool
            switch kind {
            case "docx": selected = path == "word/document.xml"
            case "xlsx", "xlsm":
                selected =
                    path == "xl/sharedStrings.xml"
                    || path.range(of: #"^xl/worksheets/sheet[0-9]+\.xml$"#, options: .regularExpression) != nil
            default: selected = path.range(of: #"^ppt/slides/slide[0-9]+\.xml$"#, options: .regularExpression) != nil
            }
            guard selected else { continue }
            guard length > 0, length <= budget, parts.count < 512, packed > 0, flags & 1 == 0,
                local + 30 <= end, long(local) == 0x0403_4b50
            else { throw ScannerError.unreadable }
            let position = local + 30 + short(local + 26) + short(local + 28)
            guard position + packed <= end else { throw ScannerError.unreadable }
            budget -= length
            let source = Array(input[position..<(position + packed)])
            if method == 0, packed == length {
                parts[path] = Data(source)
            } else if method == 8 {
                var expanded = [UInt8](repeating: 0, count: length + 1)
                guard compression_decode_buffer(&expanded, length + 1, source, packed, nil, COMPRESSION_ZLIB) == length
                else {
                    throw ScannerError.unreadable
                }
                parts[path] = Data(expanded.prefix(length))
            } else {
                throw ScannerError.unreadable
            }
        }
        return parts
    }

    private final class Reader: NSObject, XMLParserDelegate {
        var shared = [String]()
        var strings = [String]()
        var result = ""
        private var column = 0
        private var inWordCell = false
        private var cell = ""
        private var sharedCell = false
        private var collecting = false
        private var segment = ""
        private var remaining = 1_000_000
        func read(_ data: Data) throws -> Reader {
            guard !data.contains(0), data.range(of: Data("<!DOCTYPE".utf8)) == nil else {
                throw ScannerError.unreadable
            }
            let parser = XMLParser(data: data)
            parser.delegate = self
            parser.shouldResolveExternalEntities = false
            guard parser.parse(), remaining >= 0 else { throw ScannerError.unreadable }
            return self
        }
        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes attributesByName: [String: String] = [:]
        ) {
            switch name {
            case "w:t", "a:t", "t", "v":
                collecting = true
                segment = ""
            case "si": cell = ""
            case "row", "w:tr": column = 0
            case "w:tc":
                if column > 0 { result += "\t" }
                column += 1
                inWordCell = true
            case "w:pageBreakBefore":
                if attributesByName["w:val"] != "0" { result += "\u{c}" }
            case "w:br": result += attributesByName["w:type"] == "page" ? "\u{c}" : "\n"
            case "c":
                // Excel omits empty cells. Preserve the original column offsets.
                var index = 0
                for char in (attributesByName["r"] ?? "").utf8.prefix(4) {
                    guard (65...90).contains(char) else { break }
                    index = index * 26 + Int(char) - 64
                }
                guard index <= 16384 else {
                    parser.abortParsing()
                    return
                }
                let gap = max(0, index - 1 - column)
                remaining -= gap
                if remaining < 0 {
                    parser.abortParsing()
                    return
                }
                result += String(repeating: "\t", count: gap)
                column += gap + 1
                cell = ""
                sharedCell = attributesByName["t"] == "s"
            case "w:tab": result += "\t"
            default: break
            }
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if collecting { segment += string }
        }
        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            switch name {
            case "w:t", "a:t":
                result += segment
                collecting = false
            case "w:p": result += inWordCell ? " " : "\n"
            case "w:tc": inWordCell = false
            case "w:tr", "a:p", "row": result += "\n"
            case "t", "v":
                cell += segment
                collecting = false
            case "si": strings.append(cell)
            case "c":
                if sharedCell, let i = Int(cell), shared.indices.contains(i) { cell = shared[i] }
                remaining -= cell.utf8.count + 1
                if remaining < 0 {
                    parser.abortParsing()
                    return
                }
                result +=
                    cell.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ") + "\t"
            default: break
            }
        }
    }
}

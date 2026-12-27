import PDFKit
import UIKit

extension DocumentConverter {
    /// Use a fresh print job for every sheet, slide and explicit Word page break.
    /// Text and cached values only. Documents can't supply markup or scripts.
    static func structured(_ sections: [String], kind: String) throws -> URL {
        let document = PDFDocument()
        var inputs = [URL]()
        defer { for url in inputs { try? FileManager.default.removeItem(at: url) } }
        for section in sections {
            let html = try markup(section, kind: kind)
            let url = try render(UIMarkupTextPrintFormatter(markupText: html))
            inputs.append(url)
            guard let part = PDFDocument(url: url), part.pageCount > 0, document.pageCount + part.pageCount <= 250
            else {
                throw ScannerError.tooLarge
            }
            for i in 0..<part.pageCount {
                guard let page = part.page(at: i) else { throw ScannerError.unreadable }
                document.insert(page, at: document.pageCount)
            }
        }
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf")
        guard document.pageCount > 0, document.write(to: url) else {
            try? FileManager.default.removeItem(at: url)
            throw ScannerError.unreadable
        }
        return url
    }

    static func markup(_ section: String, kind: String) throws -> String {
        var html = """
            <!doctype html><meta charset="utf-8"><style>
            body {font: 12pt -apple-system, sans-serif; color:#101820; background:white}
            h1 {font-size:20pt} p {margin:0 0 8pt 0; white-space:pre-wrap; overflow-wrap:break-word}
            table {width:100%; table-layout:fixed; border-collapse:collapse; margin-bottom:10pt}
            td {font-size:10pt; padding:4pt; border:1px solid #b9c5ce; overflow-wrap:break-word; vertical-align:top}
            tr:first-child {font-weight:bold; background:#e7eff4} tr {page-break-inside:avoid}
            </style><body>
            """
        var table = false
        var cells = 0
        let grid = kind.hasPrefix("xls")
        for (index, row) in section.components(separatedBy: "\n").enumerated() {
            guard index < 15000 else { throw ScannerError.tooLarge }
            let line = row.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            if grid || line.contains("\t") {
                if !table {
                    html += "<table>"
                    table = true
                }
                var values = line.components(separatedBy: "\t")
                if grid && values.last == "" { values.removeLast() }
                cells += values.count
                guard cells <= 50000 else { throw ScannerError.tooLarge }
                // Keep wide sheets readable by continuing in labeled bands.
                for start in stride(from: 0, to: values.count, by: 8) {
                    let end = min(start + 8, values.count)
                    if values.count > 8 {
                        html += "<tr><td colspan=\"8\">Row \(index+1) · columns \(start+1)–\(end)</td></tr>"
                    }
                    html += "<tr>"
                    for value in values[start..<end] { html += "<td>\(value)</td>" }
                    html += "</tr>"
                }
            } else {
                if table {
                    html += "</table>"
                    table = false
                }
                html += (index == 0 && kind.hasPrefix("ppt")) ? "<h1>\(line)</h1>" : "<p>\(line)</p>"
            }
        }
        return html + (table ? "</table>" : "") + "</body>"
    }
}

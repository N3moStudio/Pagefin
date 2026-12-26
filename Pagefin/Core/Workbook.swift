import Foundation

enum Workbook {
    static func make(tables: [TableData]) throws -> Data {
        guard !tables.isEmpty, tables.count < 1000 else { throw CocoaError(.fileWriteUnknown) }
        let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
        let spreadsheet = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        let package = "http://schemas.openxmlformats.org/package/2006"
        let mime = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        var types = """
            <Types xmlns="\(package)/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="\(mime).sheet.main+xml"/>
            """
        let root = """
            <Relationships xmlns="\(package)/relationships"><Relationship Id="rId1" Type="\(office)/officeDocument" Target="xl/workbook.xml"/></Relationships>
            """
        var rels = "<Relationships xmlns=\"\(package)/relationships\">"
        var book = "<workbook xmlns=\"\(spreadsheet)\" xmlns:r=\"\(office)\"><sheets>"
        var files = [("_rels/.rels", root)]
        for (i, table) in tables.enumerated() {
            let n = i + 1
            let path = "worksheets/sheet\(n).xml"
            types += "<Override PartName=\"/xl/\(path)\" ContentType=\"\(mime).worksheet+xml\"/>"
            rels += "<Relationship Id=\"rId\(n)\" Type=\"\(office)/worksheet\" Target=\"\(path)\"/>"
            book += "<sheet name=\"Table \(n)\" sheetId=\"\(n)\" r:id=\"rId\(n)\"/>"
            var xml =
                "<worksheet xmlns=\"\(spreadsheet)\"><sheetFormatPr defaultColWidth=\"22\" defaultRowHeight=\"17\"/><sheetData>"
            for (r, row) in table.rows.enumerated() {
                guard row.count <= 16384, r < 1_048_576 else { throw CocoaError(.fileWriteUnknown) }
                xml += "<row r=\"\(r+1)\">"
                for (c, cell) in row.enumerated() {
                    guard cell.utf16.count <= 32767 else { throw CocoaError(.fileWriteUnknown) }
                    let value = String(
                        cell.unicodeScalars.filter {
                            [9, 10, 13].contains($0.value)
                                || ($0.value >= 32 && $0.value != 0xfffe && $0.value != 0xffff)
                        }
                    ).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
                        .replacingOccurrences(of: ">", with: "&gt;")
                    // Literal cells retain invoice IDs and never execute strings as formulas.
                    xml +=
                        "<c r=\"\(column(c))\(r+1)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(value)</t></is></c>"
                }
                xml += "</row>"
            }
            files.append(("xl/" + path, xml + "</sheetData></worksheet>"))
        }
        files.append(("xl/workbook.xml", book + "</sheets></workbook>"))
        files.append(("xl/_rels/workbook.xml.rels", rels + "</Relationships>"))
        files.append(("[Content_Types].xml", types + "</Types>"))
        return try WordDocument.package(files)
    }

    static func column(_ index: Int) -> String {
        var number = index + 1
        var result = ""
        while number > 0 {
            number -= 1
            result = String(UnicodeScalar(UInt8(number % 26 + 65))) + result
            number /= 26
        }
        return result
    }
}

extension TableData {
    /// Conservative fallback for Vision lines in regularly spaced columns.
    static func aligned(_ lines: [TextLine]) -> TableData? {
        var groups = [[TextLine]]()
        for line in lines.filter({ !$0.box.isEmpty }).sorted(by: { $0.box.midY > $1.box.midY }) {
            if let last = groups.last?.first,
                abs(last.box.midY - line.box.midY) < 0.55 * max(last.box.height, line.box.height)
            {
                groups[groups.count - 1].append(line)
            } else {
                groups.append([line])
            }
        }
        let candidates = groups.filter { $0.count >= 2 }.map { $0.sorted { $0.box.minX < $1.box.minX } }
        let rows = candidates.map { first in
            candidates.filter { other in
                first.count == other.count && zip(first, other).allSatisfy { abs($0.box.minX - $1.box.minX) < 0.08 }
            }
        }.max { $0.count < $1.count }
        guard let rows, rows.count >= 2 else { return nil }
        return TableData(rows: rows.map { $0.map(\.value) })
    }
}

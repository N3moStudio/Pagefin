import Foundation

/// Minimal text-only WordprocessingML. Paragraphs reflow, with a hard break between scans.
enum WordDocument {
    static func make(pages: [String]) throws -> Data {
        let types = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
            <Default Extension="xml" ContentType="application/xml"/>
            <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
            </Types>
            """
        let relationships = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
            </Relationships>
            """
        var document = """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>
            """
        for (index, text) in pages.enumerated() {
            for (row, line) in text.components(separatedBy: "\n").enumerated() {
                let clean = String(
                    line.unicodeScalars.filter {
                        $0.value == 9 || ($0.value >= 32 && $0.value != 0xfffe && $0.value != 0xffff)
                    }
                )
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
                document += "<w:p>"
                if index > 0 && row == 0 { document += "<w:pPr><w:pageBreakBefore/></w:pPr>" }
                document += #"<w:r><w:t xml:space="preserve">"# + clean + "</w:t></w:r></w:p>"
            }
        }
        document += "<w:sectPr/></w:body></w:document>"
        return try package([
            ("[Content_Types].xml", types), ("_rels/.rels", relationships), ("word/document.xml", document),
        ])
    }

    // Use fixed ASCII entry names for DOCX and XLSX. ZIP method 0 stores UTF-8 XML verbatim.
    static func package(_ entries: [(String, String)]) throws -> Data {
        var data = Data()
        var directory = Data()
        for (name, content) in entries {
            let file = Data(content.utf8)
            let path = Data(name.utf8)
            guard file.count < 128 * 1024 * 1024, data.count + file.count < 256 * 1024 * 1024 else {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            var crc = UInt32.max
            for byte in file {
                crc ^= UInt32(byte)
                for _ in 0..<8 { crc = (crc >> 1) ^ (crc & 1 == 0 ? 0 : 0xedb8_8320) }
            }
            let offset = UInt32(data.count)
            var fields = Data()
            for word: UInt16 in [20, 0, 0, 0, 33] { fields.writeLE(word) }
            fields.writeLE(~crc)
            fields.writeLE(UInt32(file.count))
            fields.writeLE(UInt32(file.count))
            fields.writeLE(UInt16(path.count))
            fields.writeLE(UInt16(0))
            data.writeLE(UInt32(0x0403_4b50))
            data += fields + path + file
            directory.writeLE(UInt32(0x0201_4b50))
            directory.writeLE(UInt16(20))
            directory += fields
            directory += Data(repeating: 0, count: 10)
            directory.writeLE(offset)
            directory += path
        }
        let offset = UInt32(data.count)
        data += directory
        data.writeLE(UInt32(0x0605_4b50))
        data.writeLE(UInt32(0))
        data.writeLE(UInt16(entries.count))
        data.writeLE(UInt16(entries.count))
        data.writeLE(UInt32(directory.count))
        data.writeLE(offset)
        data.writeLE(UInt16(0))
        return data
    }
}

extension Data {
    fileprivate mutating func writeLE<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

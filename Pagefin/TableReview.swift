import SwiftUI
import Vision

extension Processor {
    func detectTables(_ sheet: Sheet) async throws -> [TableData] {
        let data = try Data(contentsOf: archive.image(sheet.image))
        do {
            let result = try await RecognizeDocumentsRequest().perform(on: data)
            let tables = result.flatMap { observation in
                observation.document.tables.map { table in
                    TableData(rows: table.rows.map { row in row.map { $0.content.text.transcript } })
                }
            }.filter { $0.rows.count > 1 && $0.rows.contains(where: { $0.count > 1 }) }
            if !tables.isEmpty { return tables }
        } catch {
            if let aligned = TableData.aligned(sheet.lines) { return [aligned] }
            throw error
        }
        return TableData.aligned(sheet.lines).map { [$0] } ?? []
    }

    func spreadsheet(_ tables: [TableData], name: String) throws -> URL {
        let directory = URL.temporaryDirectory.appendingPathComponent("PagefinExports").appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name).appendingPathExtension("xlsx")
        try Workbook.make(tables: tables).write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
}

struct TableReview: View {
    @Bindable var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var tables: [TableData] = []
    @State private var selected = 0
    @State private var loading = false
    @State private var message: String?
    @State private var output: URL?
    @State private var retry = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                if let page = session.current {
                    PageImage(url: session.archive.image(page.image)).frame(maxHeight: 190)
                }
                if session.document.pages.count > 1 { PageStrip(session: session).disabled(loading) }
                if loading {
                    ProgressView("Reading table…")
                } else if tables.indices.contains(selected) {
                    if tables.count > 1 {
                        Picker("Table", selection: $selected) {
                            ForEach(tables.indices, id: \.self) { i in Text("Table \(i+1)").tag(i) }
                        }
                    }
                    Text("Tap a cell to correct it. Each table on this page gets a separate sheet.").font(.footnote)
                        .foregroundStyle(.secondary)
                    grid
                    if let output {
                        ShareLink(item: output) { Label("Share Excel file", systemImage: "square.and.arrow.up") }
                            .buttonStyle(.glassProminent)
                    } else {
                        Button("Prepare Excel file") { export() }.buttonStyle(.glassProminent)
                    }
                } else {
                    ContentUnavailableView(
                        "No table detected", systemImage: "tablecells",
                        description: Text("Try a clearer page with aligned rows and columns."))
                    Button("Try again") { retry += 1 }
                }
                if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
            }.padding().navigationTitle("Tables · Page \(session.selected+1)").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }.task(id: "\(session.current?.image.uuidString ?? "")-\(retry)") {
            guard let page = session.current else { return }
            selected = 0
            tables = []
            output = nil
            message = nil
            loading = true
            defer { loading = false }
            do {
                if let saved = page.tables {
                    tables = saved
                } else {
                    tables = try await session.processor.detectTables(page)
                }
            } catch { message = error.localizedDescription }
        }
    }

    private var grid: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(tables[selected].rows.indices, id: \.self) { row in
                    HStack(spacing: 4) {
                        Text("\(row+1)").font(.caption.monospacedDigit()).frame(width: 25)
                        ForEach(tables[selected].rows[row].indices, id: \.self) { column in
                            let cell = Workbook.column(column) + "\(row+1)"
                            TextField(cell, text: binding(table: selected, row: row, column: column))
                                .accessibilityLabel(cell).frame(width: 124).textFieldStyle(.roundedBorder)
                        }
                    }
                }
            }
        }
    }

    private func binding(table: Int, row: Int, column: Int) -> Binding<String> {
        let available = {
            tables.indices.contains(table) && tables[table].rows.indices.contains(row)
                && tables[table].rows[row].indices.contains(column)
        }
        let id = session.current?.image
        return Binding(
            get: { available() ? tables[table].rows[row][column] : "" },
            set: { value in
                guard available(), session.current?.image == id else { return }
                output = nil
                tables[table].rows[row][column] = value
                let index = session.selected
                session.commit { $0.pages[index].tables = tables }
            })
    }

    private func export() {
        loading = true
        Task {
            defer { loading = false }
            do { output = try await session.processor.spreadsheet(tables, name: session.document.filename) } catch {
                message = error.localizedDescription
            }
        }
    }
}

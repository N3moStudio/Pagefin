import SwiftUI

struct Organizer: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @Environment(\.scenePhase) private var phase
    @State private var group = SmartGroup.all
    @State private var selected = [UUID]()
    @State private var query = ""
    @State private var tags = ""
    @State private var editTags = false
    @State private var name = ""
    @State private var merge = false
    @State private var confirm = false
    @State private var message: String?
    @State private var share: FavoriteShare?
    @State private var working = false
    @State private var progress = ""
    @State private var cancelled = false
    @State private var batch = false
    @State private var format = Format.pdf
    @State private var cap = 0
    @State private var sizes = [UUID: Int]()
    @State private var filterTag: String?
    @State private var cloud = false

    private var pool: [Scan] { group == .trash ? library.trash : library.scans }
    private var rows: [Scan] {
        let ids = group == .duplicates ? SmartGroup.duplicateIDs(pool) : []
        return pool.filter { scan in
            group.matches(scan, duplicates: ids) && scan.matches(query)
                && (filterTag.map { scan.labels.contains($0) } ?? true)
        }
    }
    private var chosen: [Scan] {
        let items = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        return selected.compactMap { items[$0] }
    }
    private var bytes: Int {
        var seen = Set<UUID>()
        return rows.flatMap(\.pages).flatMap { [$0.image, $0.original].compactMap { $0 } }.reduce(0) {
            $0 + (seen.insert($1).inserted ? sizes[$1, default: 0] : 0)
        }
    }
    var body: some View {
        List {
            Section {
                Picker("Smart folder", selection: $group) {
                    ForEach(SmartGroup.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                let labels = Set(pool.flatMap(\.labels)).sorted()
                if !labels.isEmpty {
                    Picker("Tag", selection: $filterTag) {
                        Text("All tags").tag(String?.none)
                        ForEach(labels, id: \.self) { Text($0).tag(Optional($0)) }
                    }
                }
                LabeledContent(
                    "Page images", value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                Button("Backup & sync", systemImage: "icloud") { cloud = true }
            } footer: {
                if group == .trash {
                    Text(
                        "Deleted scans stay on this device until you delete them here. Unlock protected scans in Folders first."
                    )
                } else if group == .duplicates {
                    Text(
                        "These scans have the same page images in the same order. Check notes and text corrections before deleting."
                    )
                } else {
                    Text("Select documents in the order you want to combine them. Size includes retained originals.")
                }
            }
            Section {
                ForEach(rows) { scan in
                    Button {
                        if selected.contains(scan.id) {
                            selected.removeAll { $0 == scan.id }
                        } else {
                            selected.append(scan.id)
                        }
                    } label: {
                        HStack {
                            if let i = selected.firstIndex(of: scan.id) {
                                Text("\(i+1)").font(.caption.bold()).foregroundStyle(look.onAccent).frame(
                                    width: 24, height: 24
                                ).background(look.accent, in: .circle)
                            } else {
                                Image(systemName: "circle").frame(width: 24)
                            }
                            if let page = scan.pages.first, let a = library.archive {
                                PageImage(url: a.image(page.image, thumbnail: true)).frame(width: 38, height: 50)
                            }
                            VStack(alignment: .leading) {
                                Text(scan.title).foregroundStyle(look.ink).lineLimit(2)
                                Text(
                                    ([scan.pages.count == 1 ? "1 page" : "\(scan.pages.count) pages"] + scan.labels)
                                        .joined(separator: " · ")
                                ).font(.caption).foregroundStyle(look.muted)
                            }
                        }.contentShape(.rect)
                    }.accessibilityIdentifier("selectScan")
                }
                if rows.isEmpty { Text("No matching scans").foregroundStyle(.secondary) }
            } header: {
                HStack {
                    Text("\(chosen.count) selected")
                    Spacer()
                    Button(selected.isEmpty ? "Select all" : "Clear") {
                        selected = selected.isEmpty ? rows.map(\.id) : []
                    }
                }
            }
        }.navigationTitle("Manage scans").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Title, text or tag")
            .scrollContentBackground(.hidden).background(look.background)
            .safeAreaInset(edge: .bottom) { if !chosen.isEmpty { actions } }
            .onChange(of: group) { _, _ in
                selected = []
                filterTag = nil
            }
            .onChange(of: filterTag) { _, _ in selected = [] }
            .onChange(of: query) { _, _ in selected = [] }
            .onChange(of: phase) { _, p in
                if p == .background {
                    selected = []
                    cancelled = true
                }
            }
            .task(id: pool.map(\.id)) { await loadSizes() }
            .disabled(working).overlay {
                if working {
                    VStack {
                        ProgressView(progress)
                        Button("Cancel") { cancelled = true }
                    }.padding().background(.regularMaterial, in: .rect(cornerRadius: 18))
                }
            }
            .sheet(item: $share) { FavoriteActivity(copy: $0) }
            .sheet(isPresented: $cloud) { CloudPanel() }
            .sheet(isPresented: $batch) { batchOptions }
            .alert("Tags", isPresented: $editTags) {
                TextField("Comma-separated tags", text: $tags)
                Button("Replace tags") { perform { try library.label(Set(chosen.map(\.id)), text: tags) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This replaces the tags on every selected scan.")
            }
            .alert("Merge in selection order", isPresented: $merge) {
                TextField("Name", text: $name)
                Button("Create copy") {
                    perform {
                        try library.insertCopies([
                            Scan.copy(chosen.flatMap(\.pages), title: name.isEmpty ? "Merged document" : name)
                        ])
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This creates a new, unlocked Library copy. Originals remain unchanged.")
            }
            .confirmationDialog(
                group == .trash ? "Permanently delete the selected scans?" : "Move selected scans to Recently Deleted?",
                isPresented: $confirm, titleVisibility: .visible
            ) {
                Button(group == .trash ? "Delete permanently" : "Move to Recently Deleted", role: .destructive) {
                    perform {
                        let ids = Set(chosen.map(\.id))
                        if group == .trash { try library.erase(ids) } else { try library.moveToTrash(ids) }
                    }
                }
            }
            .alert("Manage scans", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK") {}
            } message: {
                Text(message ?? "")
            }
    }

    private var actions: some View {
        HStack(spacing: 16) {
            if group == .trash {
                Button("Restore", systemImage: "arrow.uturn.backward") {
                    perform { try library.moveToTrash(Set(chosen.map(\.id)), restore: true) }
                }
            } else {
                Button("Tags", systemImage: "tag") {
                    tags = chosen.first?.labels.joined(separator: ", ") ?? ""
                    editTags = true
                }
                Button("Merge", systemImage: "rectangle.stack") {
                    name = ""
                    merge = true
                }.disabled(chosen.count < 2 || chosen.contains(where: \.hasUnprocessedPages))
                Button("Export", systemImage: "square.and.arrow.up") { batch = true }
                    .accessibilityIdentifier("batchExport").disabled(
                        chosen.contains(where: \.hasUnprocessedPages))
            }
            Button("Delete", systemImage: "trash", role: .destructive) { confirm = true }
        }.font(.subheadline.bold()).labelStyle(.titleOnly).padding().glassEffect().padding(.bottom, 6)
    }

    private var batchOptions: some View {
        NavigationStack {
            Form {
                Picker("Convert to", selection: $format) { ForEach(Format.allCases) { Text($0.rawValue).tag($0) } }
                if format == .pdf {
                    Picker("Limit per PDF", selection: $cap) {
                        Text("Original quality").tag(0)
                        ForEach([1, 2, 5, 10, 20], id: \.self) { Text("\($0) MB").tag($0) }
                    }
                }
                Text("Exports one document per scan, or one image per page. Copies have no password.")
                Button(chosen.count == 1 ? "Prepare 1 scan" : "Prepare \(chosen.count) scans") {
                    batch = false
                    export()
                }
            }.navigationTitle("Batch export").navigationBarTitleDisplayMode(.inline)
        }.presentationDetents([.medium, .large])
    }
    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            selected = []
        } catch { message = error.localizedDescription }
    }
    private func export() {
        guard let archive = library.archive else { return }
        let items = chosen
        let kind = format
        let limit = cap
        cancelled = false
        working = true
        Task {
            var urls = [URL]()
            defer { working = false }
            do {
                for (i, scan) in items.enumerated() {
                    guard !cancelled, !library.isLocked(scan.id) else { throw CancellationError() }
                    progress = "Preparing \(i+1) of \(items.count)"
                    let output = try await Task.detached {
                        try kind.export(
                            pages: scan.pages, archive: archive, name: "\(i+1) \(scan.filename)", quality: 0.94,
                            limit: kind == .pdf && limit > 0 ? limit * 1_000_000 : nil)
                    }.value
                    urls += output.files
                }
                try await Task.sleep(for: .milliseconds(400))
                guard !cancelled else { throw CancellationError() }
                share = FavoriteShare(files: urls)
            } catch {
                for url in urls { try? FileManager.default.removeItem(at: url) }
                if !cancelled { message = error.localizedDescription }
            }
        }
    }
    private func loadSizes() async {
        guard let archive = library.archive else { return }
        let list = pool
        sizes = await Task.detached {
            var table = [UUID: Int]()
            for page in list.flatMap(\.pages) {
                for id in [page.image, page.original].compactMap({ $0 }) {
                    let file = archive.image(id)
                    table[id] = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                }
            }
            return table
        }.value
    }
}

struct SplitView: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var range = ""
    @State private var separate = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("All pages", text: $range).autocorrectionDisabled()
                    Toggle("Separate scan per page", isOn: $separate)
                } header: {
                    Text("\(session.document.pages.count) pages")
                } footer: {
                    Text("Enter pages in order, like 1, 3–5. Leave blank for all pages.")
                }
                Button("Save copies to Library") {
                    do {
                        let copies = try session.document.extracted(range, separate: separate)
                        try session.store.insertCopies(copies)
                        dismiss()
                    } catch { self.error = error.localizedDescription }
                }
                Text("Copies are unlocked. The original stays unchanged.")
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Split & extract").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

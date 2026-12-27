import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable final class Favorites {
    static let shared = Favorites()
    struct Catalog: Codable {
        var items = [ExportFavorite]()
        var widget: UUID?
    }
    private var catalog = Catalog()
    private(set) var loadFailed = false
    var items: [ExportFavorite] { catalog.items }
    var preferred: ExportFavorite? { items.first { $0.id == catalog.widget } ?? items.first }
    private let file: URL
    init(directory: URL = .applicationSupportDirectory) {
        var url = directory.appendingPathComponent("PagefinFavorites.json")
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-UITesting") {
            url = directory.appendingPathComponent("TestingFavorites.json")
            if ProcessInfo.processInfo.arguments.contains("-ResetUITests") {
                try? FileManager.default.removeItem(at: url)
            }
        }
        #endif
        file = url
        if FileManager.default.fileExists(atPath: url.path) {
            do { catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url)) } catch {
                loadFailed = true
            }
        }
    }
    func update(_ change: (inout Catalog) -> Void) throws {
        guard !loadFailed else { throw ScannerError.storage }
        var next = catalog
        change(&next)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: [.atomic, .completeFileProtection])
        catalog = next
    }
}

extension ExportFavorite {
    mutating func selectFolder(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw ScannerError.storage }
        bookmark = try url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        folder = url.lastPathComponent
        automatic = false
    }

    func deliver(_ scan: Scan, archive: Archive) throws -> Output {
        guard let kind = Format(rawValue: format) else { throw ScannerError.unreadable }
        let output = try kind.export(
            pages: scan.pages, archive: archive, name: filename(for: scan),
            quality: 0.92, limit: kind == .pdf && limitMB > 0 ? limitMB * 1_000_000 : nil)
        guard let bookmark else { return output }
        defer {
            if let dir = output.files.first?.deletingLastPathComponent() {
                try? FileManager.default.removeItem(at: dir)
            }
        }
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale, folder.startAccessingSecurityScopedResource() else { throw FavoriteFailure.unavailable }
        defer { folder.stopAccessingSecurityScopedResource() }
        var error: NSError?
        var written: Result<[URL], Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: .forMerging, error: &error) { scoped in
            written = Result { try Self.copy(output.files, into: scoped) }
        }
        if let error { throw error }
        guard let written else { throw FavoriteFailure.unavailable }
        return Output(files: try written.get(), bytes: output.bytes)
    }
}

enum FavoriteFailure: LocalizedError {
    case unavailable
    var errorDescription: String? { "Choose the folder again in Settings → Export favorites." }
}

struct FavoritesView: View {
    @Environment(\.look) private var look
    private let store = Favorites.shared
    @State private var edit: ExportFavorite?
    @State private var remove: ExportFavorite?
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                if store.loadFailed {
                    Label(
                        "Favorites couldn’t be read. Reopen Pagefin after unlocking your iPhone.",
                        systemImage: "exclamationmark.triangle")
                } else {
                    ForEach(store.items) { item in
                        Button {
                            edit = item
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.bookmark == nil ? "square.and.arrow.up" : "folder.fill")
                                    .foregroundStyle(look.accent)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.name).font(.headline)
                                    Text("\(item.format) · \(item.destination)").font(.subheadline).foregroundStyle(
                                        look.muted)
                                    if !item.terms.isEmpty {
                                        Text(
                                            item.automatic
                                                ? "Auto-file · \(item.keywords)" : "Suggest · \(item.keywords)"
                                        )
                                        .font(.caption).foregroundStyle(look.muted)
                                    }
                                }
                                Spacer()
                                if store.preferred?.id == item.id {
                                    Image(systemName: "star.fill").foregroundStyle(look.accent).accessibilityLabel(
                                        "Widget favorite")
                                }
                                Image(systemName: "chevron.right").foregroundStyle(look.muted).font(.caption.bold())
                            }.contentShape(.rect).padding(.vertical, 4)
                        }.buttonStyle(.plain)
                            .swipeActions {
                                Button("Delete", role: .destructive) { remove = item }
                                Button("Use in widget") { change { $0.widget = item.id } }.tint(look.accent)
                            }
                    }
                    Button("New favorite", systemImage: "plus") { edit = ExportFavorite() }
                        .accessibilityIdentifier("addFavorite")
                }
            } header: {
                Text("Export favorites")
            } footer: {
                Text(
                    "Hold Scan to use a favorite or choose one in Review → Edit. The starred favorite opens from the Favorite widget."
                )
            }
            if !store.items.isEmpty {
                Section("Widget") {
                    Picker(
                        "Scan with",
                        selection: Binding(get: { store.preferred?.id }, set: { value in change { $0.widget = value } })
                    ) {
                        ForEach(store.items) { Text($0.name).tag(Optional($0.id)) }
                    }
                }
            }
            Section("Filing rules") {
                Label(
                    "Add keywords to a favorite. Pagefin checks the recognized text after you finish a new scan or import.",
                    systemImage: "text.viewfinder")
                Label(
                    "Each file or photo must clearly match the same favorite. If a match is uncertain or several rules apply, choose in Review.",
                    systemImage: "arrow.triangle.branch")
            }.font(.subheadline)
        }.scrollContentBackground(.hidden).background(look.background)
            .navigationTitle("Export favorites").navigationBarTitleDisplayMode(.inline)
            .sheet(item: $edit) { item in FavoriteEditor(item: item) }
            .confirmationDialog(
                "Delete this favorite and its rule?",
                isPresented: Binding(get: { remove != nil }, set: { if !$0 { remove = nil } }),
                titleVisibility: .visible, presenting: remove
            ) { item in
                Button("Delete favorite", role: .destructive) { change { $0.items.removeAll { $0.id == item.id } } }
            }
            .alert(
                "Couldn’t save favorites",
                isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
            ) {
                Button("OK") {}
            } message: {
                Text(problem ?? "")
            }
    }
    func change(_ action: (inout Favorites.Catalog) -> Void) {
        do { try store.update(action) } catch { problem = error.localizedDescription }
    }
}

private struct FavoriteEditor: View {
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State var item: ExportFavorite
    @State private var picking = false
    @State private var problem: String?
    @State private var confirm = false
    private var name: String { item.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, e.g. Receipts", text: $item.name).accessibilityIdentifier("favoriteName")
                    Picker("Format", selection: $item.format) {
                        ForEach(Format.allCases) { kind in Text(kind.rawValue).tag(kind.rawValue) }
                    }
                    if item.format == "PDF" {
                        Picker("Maximum size", selection: $item.limitMB) {
                            Text("No limit").tag(0)
                            ForEach([1, 2, 5, 10, 20], id: \.self) { Text("\($0) MB").tag($0) }
                        }
                    }
                    Picker("File name", selection: $item.naming) {
                        ForEach(ExportFavorite.Naming.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                } header: {
                    Text("Favorite")
                } footer: {
                    Text(
                        item.filename(
                            for: Scan(
                                title: "Studio invoice",
                                pages: [Sheet(lines: [TextLine(value: "Marina Studio", box: .zero)])])))
                }
                Section {
                    Button {
                        picking = true
                    } label: {
                        Label(item.bookmark == nil ? "Choose a Files folder" : item.folder, systemImage: "folder")
                    }
                    if item.bookmark != nil {
                        Button("Use share sheet instead") {
                            item.bookmark = nil
                            item.folder = ""
                            item.automatic = false
                        }
                    }
                } header: {
                    Text("Destination")
                } footer: {
                    Text(
                        item.bookmark == nil
                            ? "Opens the share sheet so you can pick an app."
                            : "Launching this favorite saves a copy here after Done. Existing files stay untouched.")
                }
                Section {
                    TextField("Invoice, receipt", text: $item.keywords).accessibilityIdentifier("favoriteKeywords")
                    if item.bookmark != nil && !item.terms.isEmpty {
                        Toggle("File matching scans automatically", isOn: $item.automatic)
                    }
                } header: {
                    Text("Match any keyword or phrase")
                } footer: {
                    Text(
                        "Separate with commas. Leave empty to use manually. Automatic filing pauses if a page needs review or a file lacks a clear match. Folder copies have no PDF password."
                    )
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }.scrollContentBackground(.hidden).background(look.background)
                .navigationTitle("Favorite").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            if item.automatic && !item.terms.isEmpty { confirm = true } else { save() }
                        }.disabled(name.isEmpty)
                    }
                }
                .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
                    do { try item.selectFolder(result.get()) } catch { problem = error.localizedDescription }
                }
                .confirmationDialog(
                    "Automatically send matching scans to \(item.folder)?", isPresented: $confirm,
                    titleVisibility: .visible
                ) {
                    Button("Enable automatic filing") { save() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text(
                        "This folder may sync to another service. A mistaken match could send a private document there. You can turn this off anytime."
                    )
                }
        }
    }
    private func save() {
        let store = Favorites.shared
        guard
            !store.items.contains(where: {
                $0.id != item.id && $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            })
        else {
            problem = "Choose a different favorite name."
            return
        }
        item.name = name
        item.automatic = item.automatic && item.bookmark != nil && !item.terms.isEmpty
        do {
            try store.update { catalog in
                if let i = catalog.items.firstIndex(where: { $0.id == item.id }) {
                    catalog.items[i] = item
                } else {
                    catalog.items.append(item)
                }
            }
            dismiss()
        } catch { problem = error.localizedDescription }
    }
}

struct FavoriteShare: Identifiable {
    let id = UUID()
    let files: [URL]
}

struct FavoriteActivity: UIViewControllerRepresentable {
    let copy: FavoriteShare
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: copy.files, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension Session {
    func reviewBatch(sourcePageCounts: [Int]) async {
        review()
        defer { canFileNewBatch = false }
        guard canFileNewBatch, !document.pages.isEmpty, !transient, !unsaved else { return }
        let options = favorites.items
        if let selected = selectedFavorite {
            selectedFavorite = nil
            guard let item = options.first(where: { $0.id == selected }) else {
                message = "This favorite is unavailable. The scan is still here."
                return
            }
            if document.pages.contains(where: \.hasDisputedNumbers) {
                suggestions = [item]
                return
            }
            await exportFavorite(item)
            return
        }
        let matches = ExportFavorite.matching(options, pages: document.pages)
        suggestions = matches
        if let item = ExportFavorite.automaticDestination(matches, scan: document, sourcePageCounts: sourcePageCounts) {
            await exportFavorite(item)
        }
    }

    func chooseFavorite(_ item: ExportFavorite) {
        guard progress == nil else { return }
        work { [self] in await exportFavorite(item) }
    }

    private func exportFavorite(_ item: ExportFavorite) async {
        let scan = document
        let source = archive
        progress = "Preparing \(item.name)…"
        do {
            let output = try await Task.detached(priority: .userInitiated) {
                try item.deliver(scan, archive: source)
            }.value
            suggestions = []
            if item.bookmark == nil {
                favoriteShare = FavoriteShare(files: output.files)
            } else {
                let label = output.files.count == 1 ? output.files[0].lastPathComponent : "\(output.files.count) files"
                filed = "Saved \(label) in \(item.folder)"
            }
            Trace.log("favorite.export", ["files": output.files.count, "folder": item.bookmark == nil ? 0 : 1])
        } catch {
            Trace.log("favorite.failed", ["code": (error as NSError).code])
            message = "Couldn’t export with \(item.name). Your scan is still here. " + error.localizedDescription
        }
    }
}

struct FilingNotice: View {
    @Bindable var session: Session
    @Environment(\.look) private var look
    @State private var folderChoice: ExportFavorite?

    private func select(_ item: ExportFavorite) {
        if item.bookmark != nil {
            folderChoice = item
        } else {
            session.chooseFavorite(item)
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            if let filed = session.filed {
                Label(filed, systemImage: "checkmark.circle.fill")
            } else if let first = session.suggestions.first {
                if session.suggestions.count > 1 {
                    Menu("Choose a matching favorite", systemImage: "star") {
                        ForEach(session.suggestions) { item in
                            Button("\(item.name) · \(item.destination)") { select(item) }
                        }
                    }
                } else {
                    Button {
                        select(first)
                    } label: {
                        if first.automatic {
                            Label("Review before filing · \(first.name)", systemImage: "folder")
                        } else {
                            Label("\(first.name) · \(first.format) → \(first.destination)", systemImage: "star.fill")
                        }
                    }.accessibilityIdentifier("fileSuggestion")
                }
            }
            Spacer(minLength: 0)
            Button {
                session.suggestions = []
                session.filed = nil
            } label: {
                Image(systemName: "xmark").frame(width: 36, height: 40)
            }.accessibilityLabel("Dismiss filing notice")
        }.font(.subheadline.weight(.medium)).padding(.leading, 12).padding(.trailing, 4)
            .background(look.paper, in: .rect(cornerRadius: 16))
            .confirmationDialog(
                "Save to \(folderChoice?.destination ?? "")?",
                isPresented: Binding(get: { folderChoice != nil }, set: { if !$0 { folderChoice = nil } }),
                titleVisibility: .visible, presenting: folderChoice
            ) { item in
                let count = session.document.pages.count
                Button(count == 1 ? "Save 1 page" : "Save all \(count) pages") {
                    session.chooseFavorite(item)
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                Text(
                    "Check that every page belongs here. Pagefin will save a \(item.format) copy without a password. This folder may sync to another service."
                )
            }
    }
}

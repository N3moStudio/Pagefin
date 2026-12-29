import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@main
struct PagefinApp: App {
    @UIApplicationDelegateAdaptor(PagefinDelegate.self) private var appDelegate
    @State private var library = Library()
    @AppStorage("mode") private var mode = 0

    private var preferredScheme: ColorScheme? {
        switch mode {
        case 1: .light
        case 2: .dark
        default: nil
        }
    }

    var body: some Scene {
        WindowGroup {
            PagefinWindow()
                .environment(library)
                .preferredColorScheme(preferredScheme)
        }
    }
}

// Resolve the palette inside the window, where SwiftUI has applied both the
// device appearance and any override. Native labels and glass use that same scheme.
private struct PagefinWindow: View {
    @State private var privateWeb = PrivateWebGate()
    @AppStorage("step") private var step = 0
    @AppStorage("theme") private var theme = "Porcelain"
    @AppStorage("solid") private var solid = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let look = Look(
            name: theme, scheme: scheme, solid: solid || reduceTransparency,
            step: Look.labels.indices.contains(step) ? step : 0)
        ZStack {
            Home()
                .id(privateWeb.libraryID)
                .environment(privateWeb)
                .allowsHitTesting(privateWeb.visit == nil)
                .accessibilityHidden(privateWeb.visit != nil)
            if let visit = privateWeb.visit, phase == .active || privateWeb.requestingFaceID {
                PrivateWebSurface(gate: privateWeb, visit: visit) {
                    PrivateWebSession(gate: privateWeb, visit: visit)
                        .modifier(InterfaceSize(step: look.step))
                        .environment(\.look, look)
                        .tint(look.accent)
                }
                .id(visit).ignoresSafeArea(.container).transition(.identity)
            }
        }
        .onChange(of: phase) { _, next in
            if next == .background { privateWeb.close() } else if next == .inactive { privateWeb.resignActive() }
        }
        .modifier(InterfaceSize(step: look.step))
        .environment(\.look, look)
        .tint(look.accent)
        .onChange(of: phase, initial: true) { _, value in logPhase(value) }
        .onChange(of: look, initial: true) { _, value in logAppearance(value) }
    }

    private func logPhase(_ value: ScenePhase) {
        let state = ProcessInfo.processInfo
        let fields: [String: Int] = [
            "active": value == .active ? 1 : 0,
            "background": value == .background ? 1 : 0,
            "thermal": state.thermalState.rawValue,
            "lowPower": state.isLowPowerModeEnabled ? 1 : 0,
        ]
        Trace.log("app.phase", fields)
    }

    private func logAppearance(_ value: Look) {
        let palette = Palette.all.firstIndex(where: { $0.name == value.name }) ?? 2
        let fields: [String: Int] = [
            "size": value.step, "palette": palette, "dark": value.scheme == .dark ? 1 : 0,
            "solid": value.solid ? 1 : 0,
        ]
        Trace.log("app.appearance", fields)
    }
}

struct Home: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @Environment(\.scenePhase) private var phase
    private let launcher = ScanLauncher.shared
    @State private var active: Session?
    @State private var batch: SharedBatch?
    @State private var query = ""
    @State private var pendingDelete: Scan?

    @State private var importTool: Tool?
    @State private var forms = false
    @State private var website = false
    @State private var files = false
    @State private var photos = false
    @State private var selection: [PhotosPickerItem] = []

    private func pick(_ source: ImportSource, for tool: Tool? = nil) {
        importTool = tool
        switch source {
        case .website: website = true
        case .files: files = true
        case .photos: photos = true
        #if targetEnvironment(simulator) && DEBUG
        case .fixtures: begin(Scan(), .choose, tool: tool)
        #endif
        }
    }

    @ViewBuilder private var importActions: some View {
        Button("Files", systemImage: "folder") { pick(.files) }
        Button("Photos", systemImage: "photo") { pick(.photos) }
        #if targetEnvironment(simulator) && DEBUG
        if ProcessInfo.processInfo.arguments.contains("-ImportFixtures") {
            Button("Test fixtures") { pick(.fixtures) }
        }
        #endif
    }

    private func begin(_ scan: Scan = Scan(), _ action: Session.Route = .camera, tool: Tool? = nil) {
        guard let storage = library.archive else {
            library.problem = ScannerError.storage.localizedDescription
            return
        }
        Trace.log(
            "session.open",
            [
                "camera": action == .camera ? 1 : 0, "pages": scan.pages.count,
                "tool": tool.flatMap { Tool.allCases.firstIndex(of: $0) } ?? -1,
            ])
        library.editingID = scan.id
        active = Session(scan: scan, store: library, archive: storage, route: action, tool: tool)
    }

    private func review(_ scan: Scan, match: ScanSearch.Match?, tool: Tool? = nil) {
        guard !library.isLocked(scan.id) else { return }
        begin(scan, .review, tool: tool)
        guard let match, let index = match.page, scan.pages.indices.contains(index) else { return }
        active?.findText = match.term
        active?.selected = index
    }

    private func handleLaunch() {
        guard phase == .active, let request = launcher.pending else { return }
        launcher.pending = nil
        guard active == nil, !files, !photos, !website, pendingDelete == nil else {
            if let active { active.message = "Finish the current document before starting another scan." }
            return
        }
        if request.needsFavorite && !Favorites.shared.items.contains(where: { $0.id == request.favorite }) {
            library.problem = "Choose a favorite in Settings → Export favorites first."
            return
        }
        begin()
        active?.selectedFavorite = request.favorite
    }

    private var scanButton: some View {
        HStack {
            Spacer()
            Button {
                begin()
            } label: {
                Image(systemName: "text.viewfinder").font(.system(size: 27, weight: .medium))
                    .frame(width: 60, height: 60).foregroundStyle(look.onAccent)
                    .modifier(ScanSurface(look: look))
            }
            .buttonStyle(.plain).accessibilityLabel("Scan").accessibilityIdentifier("quickScan")
            .contextMenu {
                if let last = library.scans.first {
                    Button {
                        begin(last)
                    } label: {
                        Label("Add to last scan", systemImage: "doc.badge.plus")
                    }
                }
                Button {
                    begin()
                } label: {
                    Label("New scan", systemImage: "text.viewfinder")
                }
                Menu("Scan mode", systemImage: "camera") {
                    ForEach(CaptureStyle.allCases) { style in
                        Button(style.rawValue, systemImage: style.symbol) {
                            begin(Scan(title: style.rawValue))
                            active?.captureStyle = style
                        }
                    }
                }
                ForEach(Favorites.shared.items) { item in
                    Button(item.name, systemImage: "star") {
                        begin()
                        active?.selectedFavorite = item.id
                    }
                }
                Menu("Import", systemImage: "square.and.arrow.down") { importActions }
            }
        }.padding(.trailing, 20).padding(.bottom, 14)
    }

    var body: some View {
        @Bindable var library = library
        TabView {
            Tab("Library", systemImage: "tray.full") {
                NavigationStack {
                    DocumentList(
                        query: $query, open: { review($0, match: $1) }, append: { begin($0) },
                        delete: { pendingDelete = $0 }
                    )
                    .navigationTitle("Library").onAppear { Trace.log("tab.library") }
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            NavigationLink {
                                FolderBrowser { begin($0, .review) }
                            } label: {
                                Label("Folders", systemImage: "folder")
                            }.accessibilityIdentifier("folders")
                        }
                        ToolbarItem(placement: .topBarLeading) {
                            NavigationLink {
                                Organizer()
                            } label: {
                                Label("Manage scans", systemImage: "checklist")
                            }
                            .accessibilityIdentifier("manageScans")
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                importActions
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.down")
                                    Text("Import")
                                }
                            }
                            .labelStyle(.titleAndIcon).accessibilityIdentifier("import")
                        }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { scanButton }
                }
            }
            Tab("Tools", systemImage: "square.grid.2x2") {
                NavigationStack {
                    ScrollView {
                        ScanModes { style in
                            begin(Scan(title: style.rawValue))
                            active?.captureStyle = style
                        }.padding(.horizontal).padding(.top, 10)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 9) {
                            ForEach(Tool.allCases) { tool in
                                NavigationLink {
                                    ToolSource(
                                        tool: tool, open: { review($0, match: $1, tool: tool) },
                                        pick: { pick($0, for: tool) })
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        Image(systemName: tool.symbol).font(.title3).frame(height: 23).padding(
                                            .bottom, 2)
                                        Text(tool.rawValue).font(.headline).foregroundStyle(look.ink)
                                        Text(tool.detail).font(.subheadline).foregroundStyle(look.muted)
                                            .fixedSize(horizontal: false, vertical: true).frame(
                                                minHeight: 32, alignment: .topLeading)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(
                                        .vertical, 11
                                    )
                                    .background(look.paper, in: .rect(cornerRadius: 18))
                                }.accessibilityIdentifier("tool-" + tool.id)
                            }
                        }.padding()
                        Button("Fill interactive PDF form", systemImage: "rectangle.and.pencil.and.ellipsis") {
                            forms = true
                        }
                        .buttonStyle(.glass).padding(.bottom, 12)
                    }.background(look.background).navigationTitle("Tools").onAppear { Trace.log("tab.tools") }
                        .safeAreaInset(edge: .bottom, spacing: 0) { scanButton }
                }
            }
            Tab("Settings", systemImage: "slider.horizontal.3") {
                NavigationStack {
                    SettingsView { scanButton }.onAppear { Trace.log("tab.settings") }
                }
            }
        }
        .onOpenURL { url in
            if url.isFileURL {
                guard active == nil else {
                    active?.message = "Finish this scan before opening another file."
                    return
                }
                begin(Scan(), .processing)
                active?.canFileNewBatch = false
                active?.importFiles([url])
            } else {
                launcher.open(url)
            }
        }
        .alert(
            "Import shared pages?", isPresented: Binding(get: { batch != nil }, set: { if !$0 { batch = nil } }),
            presenting: batch
        ) { item in
            Button("Import") {
                begin(Scan(), .processing)
                active?.importFiles(item.urls, inbox: item.folder)
            }
            Button("Later", role: .cancel) {}
            Button("Discard shared copy", role: .destructive) { try? FileManager.default.removeItem(at: item.folder) }
        } message: { item in
            Text("Pagefin received \(item.urls.count) files. Review them before saving.")
        }
        .task(id: phase) {
            guard phase == .active, active == nil else { return }
            if ProcessInfo.processInfo.arguments.contains("-UITesting") { return }
            if let item = SharedBatch.first(), launcher.pending == nil {
                batch = item
                return
            }
            if UserDefaults.standard.bool(forKey: "cloudAutomatic") { await CloudSync.shared.sync(library) }
        }
        .onChange(of: launcher.pending, initial: true) { _, _ in handleLaunch() }
        .onChange(of: phase) { _, next in
            if next == .active { handleLaunch() }
            if next == .background {
                library.lockAll()
                pendingDelete = nil
                if let active, library.isLocked(active.document.id) { self.active = nil }
            }
        }
        .sheet(isPresented: $forms) { FormFiller() }
        .sheet(isPresented: $website) {
            WebPDF { location in
                website = false
                begin(Scan(), .processing, tool: .create)
                active?.importFiles([location], removeAfterReading: true)
            }
        }
        .fileImporter(
            isPresented: $files,
            allowedContentTypes: importTool?.pdfOnly == true
                ? [.pdf] : (importTool == .create ? DocumentConverter.types : [.pdf, .image]),
            allowsMultipleSelection: importTool?.pdfOnly != true
        ) { result in
            switch result {
            case .success(let urls):
                guard !urls.isEmpty else { return }
                begin(Scan(), .processing, tool: importTool)
                active?.importFiles(urls)
            case .failure(let error):
                Trace.log("import.failed", ["code": (error as NSError).code])
                library.problem = error.localizedDescription
            }
        }
        .photosPicker(isPresented: $photos, selection: $selection, selectionBehavior: .ordered, matching: .images)
        .onChange(of: selection) { _, items in
            guard !items.isEmpty else { return }
            selection = []
            begin(Scan(), .processing, tool: importTool)
            active?.importPhotos(items)
        }
        .fullScreenCover(
            item: $active,
            onDismiss: {
                library.editingID = nil
                library.clean()
            }
        ) { session in Editor(session: session) }
        .alert(
            "Pagefin",
            isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(library.problem ?? "")
        }
        .confirmationDialog(
            "Move this scan to Recently Deleted?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { scan in
            Button("Delete scan", role: .destructive) { library.delete(scan) }
            Button("Cancel", role: .cancel) {}
        } message: { scan in
            Text("“\(scan.title)” can be restored in Manage scans → Recently Deleted.")
        }
    }
}

private struct ScanSurface: ViewModifier {
    let look: Look
    @ViewBuilder func body(content: Content) -> some View {
        if look.solid {
            content.background(look.accent, in: .circle)
        } else {
            content.glassEffect(.regular.tint(look.accent).interactive(), in: .circle)
        }
    }
}

struct DocumentList: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @State private var quick = QuickShare()
    @State private var result: (request: ScanSearch, hits: [UUID: ScanSearch.Match])?
    @Binding var query: String
    var open: (Scan, ScanSearch.Match?) -> Void
    var append: ((Scan) -> Void)?
    var delete: ((Scan) -> Void)?
    var source: ToolInput?

    var body: some View {
        let scans = library.scans
        let request = ScanSearch(query, visible: scans)
        Group {
            if source != nil && scans.isEmpty {
                rows(scans, request: request)
            } else {
                rows(scans, request: request).searchable(
                    text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search scans and text"
                )
            }
        }
        .task(id: request) {
            guard !Task.isCancelled, result?.request != request else { return }
            result = nil
            guard !request.term.isEmpty, !scans.isEmpty else { return }
            do {
                // Skip intermediate keystrokes and keep large OCR reads off the main actor.
                try await Task.sleep(for: .milliseconds(120))
                let worker = Task.detached(priority: .userInitiated) { try request.find(in: scans) }
                let hits = try await withTaskCancellationHandler {
                    try await worker.value
                } onCancel: {
                    worker.cancel()
                }
                try Task.checkCancellation()
                result = (request, hits)
            } catch {
                // A new query, a visibility change or leaving the list cancels this search.
            }
        }
    }

    @ViewBuilder private var importOptions: some View {
        if let source {
            Section {
                source.listRowSeparator(.hidden).listRowBackground(look.paper)
            }
        }
    }

    private func rows(_ scans: [Scan], request: ScanSearch) -> some View {
        // Never render a previous search after an edit, deletion or folder lock.
        let hits = result?.request == request ? result?.hits : nil
        let searching = !request.term.isEmpty && !scans.isEmpty
        let matches = searching ? scans.filter { hits?[$0.id] != nil } : scans
        return List {
            if !searching { importOptions }
            if searching && hits == nil {
                ProgressView("Searching…").listRowBackground(Color.clear)
            } else if matches.isEmpty {
                Section {
                    if request.term.isEmpty || (source != nil && scans.isEmpty) {
                        ContentUnavailableView {
                            Label(
                                source == nil ? "Ready to scan" : "No saved scans",
                                systemImage: source == nil ? "doc.viewfinder" : "tray"
                            )
                            .foregroundStyle(look.ink)
                        } description: {
                            Text(
                                source == nil
                                    ? (library.index.keys.isEmpty
                                        ? "Scan a page or import a PDF or photo. Documents stay on your iPhone."
                                        : "Open Folders to unlock your scans.")
                                    : "Saved scans will appear here. You can use a file above without adding it to Library."
                            )
                            .foregroundStyle(look.muted)
                        }
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                }.listRowBackground(Color.clear).listRowSeparator(.hidden)
            }
            ForEach([true, false], id: \.self) { draft in
                let group = matches.filter { $0.draft == draft }
                if !group.isEmpty {
                    Section(draft ? "Continue scanning" : (library.index.order.isEmpty ? "Recent" : "Scans")) {
                        ForEach(group) { scan in
                            let match = hits?[scan.id]
                            let index = match?.page ?? 0
                            Button {
                                open(scan, match)
                            } label: {
                                HStack(spacing: 14) {
                                    if scan.pages.indices.contains(index), let storage = library.archive {
                                        PageImage(url: storage.image(scan.pages[index].image, thumbnail: true))
                                            .frame(width: 48, height: 62).shadow(color: .black.opacity(0.14), radius: 3)
                                    }
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(scan.title).font(
                                            .system(size: 15 + CGFloat(look.step), weight: .semibold, design: .default)
                                        ).lineLimit(2)
                                        Text(
                                            "\(scan.category.rawValue) · \(scan.pages.count) \(scan.pages.count == 1 ? "page" : "pages") · \(scan.modified.formatted(date: .abbreviated, time: .omitted))"
                                        )
                                        .font(.footnote).foregroundStyle(look.muted)
                                        if let page = match?.page {
                                            Text("Match on page \(page + 1)")
                                                .font(.footnote.weight(.semibold)).foregroundStyle(look.accent)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, look.spacing / 2).contentShape(.rect)
                            }.buttonStyle(.plain)
                                .accessibilityIdentifier(draft ? "draft" : "document")
                                .contextMenu {
                                    if let storage = library.archive, !scan.hasUnprocessedPages {
                                        Button("Share PDF", systemImage: "square.and.arrow.up") {
                                            quick.start(scan, in: storage)
                                        }
                                        Button("Save PDF to Files", systemImage: "folder") {
                                            quick.start(scan, in: storage, saveOnly: true)
                                        }
                                    }
                                    if let append {
                                        Button {
                                            append(scan)
                                        } label: {
                                            Label("Add pages", systemImage: "doc.badge.plus")
                                        }
                                    }
                                    if source == nil { MoveMenu(id: scan.id) }
                                    if let delete {
                                        Button(role: .destructive) {
                                            delete(scan)
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                                }
                        }
                    }.listRowBackground(look.paper)
                }
            }
            // Keep Files and Photos accessible without pushing matches under the keyboard.
            if searching { importOptions }
        }.scrollContentBackground(.hidden).background(look.background)
            .modifier(QuickSharePresenter(share: quick))

    }
}

struct PageImage: View {
    let url: URL
    var matchPage: Sheet? = nil
    var term = ""
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().overlay {
                    if let matchPage { MatchOverlay(page: matchPage, term: term) }
                }
            } else {
                ProgressView()
            }
        }.task(id: url) {
            image = nil
            let bytes = await Task.detached(priority: .userInitiated) { [url] in try? Data(contentsOf: url) }.value
            if !Task.isCancelled, let bytes { image = UIImage(data: bytes) }
        }
    }
}

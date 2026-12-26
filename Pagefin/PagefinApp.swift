import SwiftUI

@main
struct PagefinApp: App {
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
    @AppStorage("step") private var step = 0
    @AppStorage("theme") private var theme = "Porcelain"
    @AppStorage("solid") private var solid = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let look = Look(
            name: theme, scheme: scheme, solid: solid || reduceTransparency,
            step: Look.labels.indices.contains(step) ? step : 0)
        Home()
            .modifier(InterfaceSize(step: look.step))
            .environment(\.look, look)
            .tint(look.accent)
    }
}

enum Tool: String, Identifiable, CaseIterable {
    case compress = "Compress PDF"
    case word = "Convert to Word"
    case text = "Extract text"
    case images = "Export images"
    case tables = "Tables to Excel"
    case handwriting = "Handwriting"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .compress: "arrow.down.right.and.arrow.up.left"
        case .word: "doc.richtext"
        case .text: "text.alignleft"
        case .images: "photo.on.rectangle"
        case .tables: "tablecells"
        case .handwriting: "pencil.and.scribble"
        }
    }
    var detail: String {
        switch self {
        case .compress: "Reduce file size"
        case .word: "Editable DOCX"
        case .text: "Read and copy"
        case .images: "JPEG or PNG"
        case .tables: "Review and save XLSX"
        case .handwriting: "Read handwritten notes"
        }
    }
}

struct Home: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @State private var active: Session?
    @State private var query = ""
    @State private var pendingDelete: Scan?

    private func begin(_ scan: Scan = Scan(), _ action: Session.Route = .camera, tool: Tool? = nil) {
        guard let storage = library.archive else {
            library.problem = ScannerError.storage.localizedDescription
            return
        }
        active = Session(scan: scan, store: library, archive: storage, route: action, tool: tool)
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
                Button {
                    begin(Scan(), .choose)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "square.and.arrow.down")
                        Text("Import")
                    }
                }
            }
        }.padding(.trailing, 20).padding(.bottom, 14)
    }

    var body: some View {
        @Bindable var library = library
        TabView {
            Tab("Library", systemImage: "tray.full") {
                NavigationStack {
                    DocumentList(
                        query: $query, open: { begin($0, .review) }, append: { begin($0) },
                        delete: { pendingDelete = $0 }
                    )
                    .navigationTitle("Library")
                    .toolbar {
                        Button {
                            begin(Scan(), .choose)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "square.and.arrow.down")
                                Text("Import")
                            }
                        }
                        .labelStyle(.titleAndIcon).accessibilityIdentifier("import")
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) { scanButton }
                }
            }
            Tab("Tools", systemImage: "square.grid.2x2") {
                NavigationStack {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 145))], spacing: 12) {
                            ForEach(Tool.allCases) { tool in
                                NavigationLink {
                                    ToolSource(tool: tool) { scan in
                                        begin(scan ?? Scan(), scan == nil ? .choose : .review, tool: tool)
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        Image(systemName: tool.symbol).font(.title2).padding(.bottom, 8)
                                        Text(tool.rawValue).font(.headline).foregroundStyle(look.ink)
                                        Text(tool.detail).font(.subheadline).foregroundStyle(look.muted)
                                    }.frame(maxWidth: .infinity, alignment: .leading).padding()
                                        .background(look.paper, in: .rect(cornerRadius: 18))
                                }.accessibilityIdentifier("tool-" + tool.id)
                            }
                        }.padding()
                    }.background(look.background).navigationTitle("Tools")
                        .safeAreaInset(edge: .bottom, spacing: 0) { scanButton }
                }
            }
            Tab("Settings", systemImage: "slider.horizontal.3") {
                NavigationStack {
                    SettingsView().safeAreaInset(edge: .bottom, spacing: 0) { scanButton }
                }
            }
        }
        .fullScreenCover(
            item: $active,
            onDismiss: {
                try? library.archive?.removeUnusedImages(in: library.scans)
            }
        ) { session in Editor(session: session) }
        .alert(
            "Library unavailable",
            isPresented: Binding(get: { library.problem != nil }, set: { if !$0 { library.problem = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(library.problem ?? "")
        }
        .confirmationDialog(
            "Permanently delete this scan?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { scan in
            Button("Delete scan", role: .destructive) { library.delete(scan) }
            Button("Cancel", role: .cancel) {}
        } message: { scan in
            Text("“\(scan.title)” and its pages will be removed from Pagefin. This can’t be undone.")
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

struct ToolSource: View {
    let tool: Tool
    let choose: (Scan?) -> Void
    @State private var query = ""
    var body: some View {
        DocumentList(query: $query, open: { choose($0) }, external: { choose(nil) })
            .navigationTitle(tool.rawValue).navigationBarTitleDisplayMode(.inline)
    }
}

struct DocumentList: View {
    @Environment(Library.self) private var library
    @Environment(\.look) private var look
    @State private var quick = QuickShare()
    @Binding var query: String
    var open: (Scan) -> Void
    var append: ((Scan) -> Void)?
    var delete: ((Scan) -> Void)?
    var external: (() -> Void)?

    private var matches: [Scan] {
        library.scans.filter { scan in
            query.isEmpty || scan.category.rawValue.localizedCaseInsensitiveContains(query)
                || scan.title.localizedCaseInsensitiveContains(query)
                || scan.pages.contains { $0.text.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        List {
            if let external {
                Button(action: external) { Label("Choose from Files or Photos", systemImage: "square.and.arrow.down") }
            }
            if matches.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView {
                        Label("Ready to scan", systemImage: "doc.viewfinder")
                            .foregroundStyle(look.ink)
                    } description: {
                        Text("Scan a page or import a PDF or photo. Documents stay on your iPhone.")
                            .foregroundStyle(look.muted)
                    }
                    .listRowBackground(Color.clear)
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
            ForEach([true, false], id: \.self) { draft in
                let group = matches.filter { $0.draft == draft }
                if !group.isEmpty {
                    Section(draft ? "Continue scanning" : "Recent") {
                        ForEach(group) { scan in
                            Button {
                                open(scan)
                            } label: {
                                HStack(spacing: 14) {
                                    if let first = scan.pages.first, let storage = library.archive {
                                        PageImage(url: storage.image(first.image, thumbnail: true))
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
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                }.padding(.vertical, look.spacing / 2).contentShape(.rect)
                            }.buttonStyle(.plain)
                                .accessibilityIdentifier(draft ? "draft" : "document")
                                .contextMenu {
                                    if let storage = library.archive {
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
        }.scrollContentBackground(.hidden).background(look.background)
            .modifier(QuickSharePresenter(share: quick))
            .searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search scans and text")
    }
}

struct PageImage: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() }
        }.task(id: url) {
            image = nil
            let bytes = await Task.detached(priority: .userInitiated) { [url] in try? Data(contentsOf: url) }.value
            if !Task.isCancelled, let bytes { image = UIImage(data: bytes) }
        }
    }
}

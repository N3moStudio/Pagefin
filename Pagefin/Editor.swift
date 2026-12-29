import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct Editor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look
    @AppStorage("detectGaps") private var detectGaps = true
    @Bindable var session: Session
    @State private var photos = [PhotosPickerItem]()
    @State private var quick = QuickShare()
    @State private var files = false
    @State private var confirmDelete = false
    @State private var rename = false
    @State private var showPage = false
    @State private var title = ""

    private var pdfOnly: Bool { session.initialTool?.pdfOnly == true && session.document.pages.isEmpty }
    private var document: Scan { session.document }
    private var reviewing: Bool { session.route == .review && !document.pages.isEmpty }

    var body: some View {
        if session.route == .camera {
            ScannerScreen(session: session) {
                if document.pages.isEmpty { dismiss() } else { session.review() }
            }
        } else {
            editor
        }
    }

    private var editor: some View {
        NavigationStack {
            ZStack {
                look.background.ignoresSafeArea()
                if session.route == .processing {
                    Color.clear.task { session.resumeIfNeeded() }
                } else if reviewing {
                    review
                } else {
                    sources
                }
            }
            .navigationTitle(
                reviewing
                    ? document.title
                    : session.route == .processing
                        ? "Processing pages"
                        : (session.retaking ? "Retake page" : document.pages.isEmpty ? "Import" : "Add pages")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        if !reviewing && !document.pages.isEmpty {
                            session.review()
                        } else if session.unsaved {
                            do {
                                try session.retrySaveDraft()
                                dismiss()
                            } catch { session.message = "Couldn’t save this draft. " + error.localizedDescription }
                        } else {
                            dismiss()
                        }
                    } label: {
                        Image(systemName: "xmark")
                    }.accessibilityLabel("Close")
                }
                if reviewing {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do {
                                try session.finish()
                                dismiss()
                            } catch { session.message = error.localizedDescription }
                        }.buttonStyle(.glassProminent)
                    }
                }
            }
        }
        .accessibilityHidden(session.panel != nil)
        .modifier(QuickSharePresenter(share: quick))
        .fullScreenCover(isPresented: $showPage) { ScanReader(session: session) }
        .disabled(session.progress != nil)
        .overlay {
            if let progress = session.progress {
                VStack(spacing: 12) {
                    if session.route == .processing, let page = session.current {
                        PageImage(url: session.archive.image(page.image, thumbnail: true)).frame(width: 90, height: 116)
                    }
                    ProgressView()
                    Text(progress).font(.headline)
                }.padding(22)
                    .background(.regularMaterial, in: .rect(cornerRadius: 20))
            }
        }
        .interactiveDismissDisabled()
        .onChange(of: session.route, initial: true) { _, _ in session.showToolIfNeeded() }
        .onChange(of: photos) { _, items in
            guard !items.isEmpty else { return }
            photos = []
            session.importPhotos(items)
        }
        .fileImporter(
            isPresented: $files, allowedContentTypes: pdfOnly ? [.pdf] : [.pdf, .image],
            allowsMultipleSelection: !session.retaking && !pdfOnly
        ) { result in
            do { session.importFiles(try result.get()) } catch { session.message = error.localizedDescription }
        }
        .sheet(item: $session.favoriteShare) { copy in FavoriteActivity(copy: copy).ignoresSafeArea() }
        .sheet(item: $session.panel, onDismiss: { session.pending = nil }) { panel in
            switch panel {
            case .compare: RetakeComparison(session: session)
            case .text: Transcript(session: session)
            case .handwriting: Transcript(session: session, handwriting: true)
            case .tables: TableReview(session: session)
            case .cleanup: CleanupView(session: session)
            case .sign: SignView(session: session)
            case .comments: CommentsView(session: session)
            case .expenses: ExpenseReview(session: session)
            case .markup: MarkupEditor(session: session)
            case .split: SplitView(session: session)
            case .export: ExportView(session: session)
            }
        }
        .alert("Rename scan", isPresented: $rename) {
            TextField("Title", text: $title)
            Button("Save") {
                let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { session.commit { $0.title = trimmed } }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove this page?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove page", role: .destructive) {
                session.removeCurrentPage()
            }
        }
        .alert(
            "Pagefin", isPresented: Binding(get: { session.message != nil }, set: { if !$0 { session.message = nil } })
        ) {
            Button("OK") {}
        } message: {
            Text(session.message ?? "")
        }
    }

    private var sources: some View {
        ScrollView {
            VStack(spacing: 20) {
                if !document.pages.isEmpty {
                    Text(document.title).font(.headline)
                    if session.retaking {
                        Text("Use a single page. Only the first page will be compared.")
                    } else if let index = session.insertion {
                        Text("Insert at position \(index + 1)")
                    } else {
                        Text("\(document.pages.count) pages captured")
                    }
                    PageStrip(session: session)
                    if session.filed != nil || !session.suggestions.isEmpty {
                        FilingNotice(session: session)
                    }
                }
                if session.transient {
                    Text("This is a temporary copy. Tap Save in Review to keep it in Library.").font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if !document.pages.isEmpty {
                    Button {
                        session.route = .camera
                    } label: {
                        Label("Scan pages", systemImage: "viewfinder").frame(maxWidth: .infinity)
                    }.buttonStyle(.glassProminent)
                }
                Button {
                    files = true
                } label: {
                    Label(pdfOnly ? "Choose PDF from Files" : "Files", systemImage: "folder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                if !pdfOnly {
                    PhotosPicker(
                        selection: $photos, maxSelectionCount: session.retaking ? 1 : nil, selectionBehavior: .ordered,
                        matching: .images
                    ) {
                        Label("Photos", systemImage: "photo").frame(maxWidth: .infinity)
                    }.buttonStyle(.glass)
                }
                #if targetEnvironment(simulator) && DEBUG
                HStack {
                    ForEach(1...3, id: \.self) { number in
                        Button("Page \(number)") {
                            session.work {
                                let result = try await session.processor.fixture(number)
                                session.accept(result)
                                if session.insertion != nil { session.review() }
                            }
                        }.accessibilityIdentifier("sample\(number)")
                    }
                }.controlSize(.regular).buttonStyle(.bordered)
                if ProcessInfo.processInfo.arguments.contains("-NumberConflictFixture") {
                    Button("Check sample reference") {
                        session.work {
                            session.accept(try await session.processor.disputedFixture())
                            session.review()
                        }
                    }.accessibilityIdentifier("sampleConflict")
                }
                if session.initialTool == .tables {
                    Button("Sample invoice") {
                        session.work {
                            session.accept(try await session.processor.fixture(0))
                            session.review()
                        }
                    }.buttonStyle(.glass)
                }
                Text("Simulator samples · Marina Studio").font(.caption).foregroundStyle(.secondary)
                #endif
                if !document.pages.isEmpty && !session.retaking {
                    Button("Review") { session.review() }.buttonStyle(.glassProminent)
                }
            }.controlSize(.large).padding()
        }
    }

    private var review: some View {
        VStack(spacing: 10) {
            if let page = session.current {
                PageImage(
                    url: session.archive.image(page.image), matchPage: page, term: session.findText, maxEdge: 2048
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .shadow(color: .black.opacity(0.13), radius: 6)
                .contentShape(.rect)
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.callout.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .glassEffect(.regular, in: .circle)
                        .padding(5).allowsHitTesting(false).accessibilityHidden(true)
                }
                .onTapGesture { showPage = true }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isButton)
                .accessibilityLabel("Enlarge page")
                .accessibilityIdentifier("enlargePage")
                .accessibilityAction { showPage = true }
                .gesture(
                    DragGesture(minimumDistance: 32).onEnded { gesture in
                        if abs(gesture.translation.width) > abs(gesture.translation.height) {
                            let index = session.selected + (gesture.translation.width < 0 ? 1 : -1)
                            if document.pages.indices.contains(index) { session.selected = index }
                        }
                    })
            }
            HStack {
                Button {
                    session.retaking = true
                    session.route = .choose
                } label: {
                    Label("Retake", systemImage: "camera")
                }
                Spacer()
                Text("Page \(session.selected + 1) of \(document.pages.count)").font(.subheadline.bold())
                Spacer()
                Button {
                    session.route = .choose
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }.font(.subheadline).frame(minHeight: 44)
            if !session.findText.isEmpty {
                HStack {
                    Text("Find “\(session.findText)”").lineLimit(1)
                    Spacer()
                    Button("Next match") {
                        let n = document.pages.count
                        for i in 1...max(1, n) where n > 0 {
                            let j = (session.selected + i) % n
                            if document.pages[j].text.localizedCaseInsensitiveContains(session.findText) {
                                session.selected = j
                                break
                            }
                        }
                    }.disabled(document.pages.isEmpty)
                    Button("Clear search", systemImage: "xmark.circle") { session.findText = "" }.labelStyle(.iconOnly)
                }.font(.footnote)
            }
            PageStrip(session: session)
            if session.filed != nil || !session.suggestions.isEmpty {
                FilingNotice(session: session)
            }
            if session.reviewOffice {
                HStack(spacing: 10) {
                    Label(
                        "Compare with the Office file. Page breaks, images and tables may differ.",
                        systemImage: "doc.text.magnifyingglass")
                    Spacer(minLength: 0)
                    Button {
                        session.reviewOffice = false
                    } label: {
                        Image(systemName: "xmark").frame(width: 40, height: 44)
                    }
                    .accessibilityLabel("Dismiss layout notice")
                }.font(.footnote).padding(.leading, 12).background(look.paper, in: .rect(cornerRadius: 16))
            }
            if let page = session.current, let quality = page.quality, !quality.isEmpty {
                HStack {
                    Label(quality.map(\.rawValue).joined(separator: " · "), systemImage: "exclamationmark.triangle")
                    Spacer()
                    Button("Keep") {
                        let index = session.selected
                        session.commit { $0.pages[index].quality = [] }
                    }
                }.font(.footnote.bold()).padding(12).background(.orange.opacity(0.17), in: .rect(cornerRadius: 16))
            }
            if let index = document.pageForNumberReview(prefer: session.selected) {
                Button("Check numbers · Page \(index + 1)", systemImage: "exclamationmark.triangle") {
                    session.selected = index
                    session.panel = .text
                }.font(.footnote.bold()).frame(minHeight: 44).accessibilityIdentifier("checkNumbers")
            }
            if session.current?.recognition == .failed {
                Button("Text recognition failed · Retry") { session.panel = .text }.font(.footnote.bold())
            }
            if detectGaps, let issue = document.pageIssue {
                SequenceWarning(session: session, issue: issue)
            }
            if let undo = session.undoRetake { RetakeButton(session: session, edit: undo) }
            HStack {
                Button {
                    session.panel = .text
                } label: {
                    Label("Text", systemImage: "text.alignleft")
                }.accessibilityIdentifier("reviewText")
                Spacer()
                Menu {
                    Button("Clean up page", systemImage: "crop") { session.panel = .cleanup }
                    Button("Sign page", systemImage: "signature") { session.panel = .sign }
                    Button("Markup & redact", systemImage: "pencil.and.outline") { session.panel = .markup }
                    Button("Split & extract", systemImage: "scissors") { session.panel = .split }
                    Button("Receipt details", systemImage: "receipt") { session.panel = .expenses }
                    Button("Comments", systemImage: "text.bubble") { session.panel = .comments }
                    Button("Print PDF", systemImage: "printer") {
                        quick.start(document, in: session.archive, printOnly: true)
                    }
                    Button("Save PDF to Files", systemImage: "folder") {
                        quick.start(document, in: session.archive, saveOnly: true)
                    }
                    if !Favorites.shared.items.isEmpty {
                        Menu("Export favorites", systemImage: "star") {
                            ForEach(Favorites.shared.items) { item in
                                Button("\(item.name) · \(item.destination)") { session.chooseFavorite(item) }
                            }
                        }
                    }
                    Menu("Category", systemImage: "tag") {
                        Button(
                            "Automatic · "
                                + Category.guess(document.pages.prefix(2).map(\.text).joined(separator: " ")).rawValue
                        ) {
                            session.commit { $0.categoryOverride = nil }
                        }
                        ForEach(Category.allCases, id: \.self) { item in
                            Button(item.rawValue) { session.commit { $0.categoryOverride = item } }
                        }
                    }
                    Menu("Document tools", systemImage: "square.grid.2x2") {
                        ForEach(Tool.allCases) { tool in
                            Button(tool.rawValue, systemImage: tool.symbol) {
                                session.initialTool = tool
                                session.showToolIfNeeded()
                            }
                        }
                    }
                    Button("Rename", systemImage: "pencil") {
                        title = document.title
                        rename = true
                    }
                    Button("Move earlier", systemImage: "arrow.left") { move(-1) }.disabled(session.selected == 0)
                    Button("Move later", systemImage: "arrow.right") { move(1) }.disabled(
                        session.selected == document.pages.count - 1)
                    Button("Remove page", systemImage: "trash", role: .destructive) { confirmDelete = true }.disabled(
                        document.pages.count < 2)
                } label: {
                    Label("Edit", systemImage: "slider.horizontal.3")
                }
                Spacer()
                Button {
                    session.format = .pdf
                    session.panel = .export
                } label: {
                    Label("Export", systemImage: "doc.badge.gearshape")
                }
                Spacer()
                Button {
                    quick.start(document, in: session.archive)
                } label: {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
            }.font(.subheadline.bold()).padding(.horizontal, 14).frame(minHeight: 56)
                .modifier(ControlSurface())
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    private func move(_ delta: Int) {
        guard let current = session.current, document.pages.indices.contains(session.selected + delta) else { return }
        session.move(from: current.id, to: document.pages[session.selected + delta].id)
    }
}

struct PageStrip: View {
    @Bindable var session: Session
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(session.document.pages.enumerated()), id: \.element.id) { index, item in
                        Button {
                            session.selected = index
                        } label: {
                            PageImage(url: session.archive.image(item.image, thumbnail: true))
                                .frame(width: 50, height: 65).background(.white)
                                .overlay(alignment: .bottomLeading) {
                                    Text("\(index+1)").font(.caption2.bold()).foregroundStyle(.white)
                                        .padding(4).background(.black.opacity(0.75), in: .rect(cornerRadius: 5))
                                }
                                .overlay(alignment: .topTrailing) {
                                    if item.quality?.isEmpty == false || item.recognition == .failed
                                        || item.hasDisputedNumbers
                                    {
                                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(
                                            .black, .yellow
                                        ).font(.caption)
                                    }
                                }
                                .clipShape(.rect(cornerRadius: 6))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 6).stroke(
                                        index == session.selected ? Color.accentColor : .clear, lineWidth: 2)
                                }
                        }
                        .buttonStyle(.plain).accessibilityLabel("Page \(index+1)")
                        .id(item.id)
                        .draggable(item.id.uuidString)
                        .dropDestination(for: String.self) { items, _ in
                            guard let raw = items.first, let id = UUID(uuidString: raw),
                                session.document.pages.contains(where: { $0.id == id })
                            else { return false }
                            session.move(from: id, to: item.id)
                            return true
                        }
                    }
                }.padding(3)
            }.frame(height: 72)
                .onChange(of: session.current?.id, initial: true) { _, id in
                    if let id { proxy.scrollTo(id, anchor: .center) }
                }
        }
    }
}

struct RetakeComparison: View {
    @Bindable var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var newer = true
    @State private var zoom = 1.0

    var body: some View {
        VStack(spacing: 18) {
            Text("Compare retake").font(.title2.bold())
            Picker("Compare", selection: $newer) {
                Text("Original").tag(false)
                Text("Retake").tag(true)
            }.pickerStyle(.segmented)
            if let page = newer ? session.pending?.incoming : session.pending?.current {
                GeometryReader { bounds in
                    ScrollView([.horizontal, .vertical]) {
                        PageImage(url: session.archive.image(page.image))
                            .frame(width: bounds.size.width * zoom, height: bounds.size.height * zoom)
                    }
                }
            }
            Slider(value: $zoom, in: 1...4).accessibilityLabel("Zoom")
            HStack {
                Button("Keep original") { dismiss() }.buttonStyle(.glass)
                if let edit = session.pending {
                    RetakeButton(session: session, edit: edit).buttonStyle(.glassProminent)
                }
            }
            if let edit = session.pending, !edit.needsConfirmation {
                Button("Keep both pages") {
                    if !session.applyRetake(edit, choice: .keepBoth) {
                        session.message = "This page changed. Review it and try again."
                    }
                    dismiss()
                }.font(.subheadline)
            }
        }.padding()
    }
}

private struct RetakeButton: View {
    let session: Session
    let edit: RetakeEdit
    @Environment(\.dismiss) private var dismiss
    @State private var confirming: RetakeEdit?

    var body: some View {
        Button(edit.isUndo ? "Undo retake" : "Use retake") {
            if edit.needsConfirmation {
                confirming = edit
            } else {
                apply(edit, choice: .automatic)
            }
        }
        .confirmationDialog(
            edit.isUndo ? "Restore the previous page?" : "Replace this page?",
            isPresented: Binding(get: { confirming != nil }, set: { if !$0 { confirming = nil } }),
            titleVisibility: .visible, presenting: confirming
        ) { change in
            Button("Keep both pages") { apply(change, choice: .keepBoth) }
            Button(change.isUndo ? "Discard retake" : "Replace page", role: .destructive) {
                apply(change, choice: .replace)
            }
            Button("Cancel", role: .cancel) {}
        } message: { change in
            if change.isUndo {
                Text(
                    "Discarding the retake removes its edits and any notes imported with it. Keep both to save the retake after the original."
                )
            } else {
                Text(
                    "Replacing this page removes its edits and any saved original image. Page comments stay. Keep both to add the retake as the next page."
                )
            }
        }
    }

    private func apply(_ change: RetakeEdit, choice: RetakeEdit.Choice) {
        if !session.applyRetake(change, choice: choice) {
            session.message = "This page changed. Review it and try again."
        }
        if !change.isUndo { dismiss() }
    }
}

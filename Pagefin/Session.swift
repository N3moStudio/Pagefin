import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Session: Identifiable {
    enum Route { case camera, choose, processing, review }
    enum Panel: String, Identifiable, CaseIterable {
        case text, export, compare, tables, handwriting, cleanup, sign, comments, markup, split, expenses
        var id: String { rawValue }
    }
    let id = UUID()
    let store: Library
    private let visit: EditorLifetime.Visit
    let archive: Archive
    let processor: Processor
    let favorites: Favorites
    var document: Scan
    var route: Route {
        didSet { Trace.log("session.route", ["camera": route == .camera ? 1 : 0, "review": route == .review ? 1 : 0]) }
    }
    var panel: Panel? {
        didSet { Trace.log("session.panel", ["index": panel.flatMap { Panel.allCases.firstIndex(of: $0) } ?? -1]) }
    }
    var findText = ""
    var selected = 0
    var message: String?
    var progress: String?
    var unsaved = false
    var pending: RetakeEdit?
    private var retakes = RetakeHistory()
    var undoRetake: RetakeEdit? { current.flatMap { retakes.undo(for: $0) } }
    var insertion: Int?
    var retaking = false
    var format = Format.pdf
    var captureStyle: CaptureStyle?
    var initialTool: Tool?
    var transient: Bool
    var canFileNewBatch: Bool
    var selectedFavorite: UUID?
    var suggestions = [ExportFavorite]()
    var filed: String?
    var reviewOffice = false
    var favoriteShare: FavoriteShare?

    init(scan: Scan, store: Library, archive: Archive, route: Route, tool: Tool?, favorites: Favorites? = nil) {
        self.favorites = favorites ?? .shared
        canFileNewBatch = scan.pages.isEmpty && tool == nil
        self.store = store
        self.visit = store.editor.visit(for: scan.id)
        self.archive = archive
        self.processor = Processor(archive: archive)
        self.document = scan
        self.route = route == .review && scan.hasUnprocessedPages ? .processing : route
        initialTool = tool
        transient = tool != nil && scan.pages.isEmpty
        selected = max(0, scan.pages.count - 1)
    }

    var current: Sheet? { document.pages.indices.contains(selected) ? document.pages[selected] : nil }

    private var isCurrent: Bool { document.id == visit.document && store.canEdit(visit) }

    func commit(_ change: (inout Scan) -> Void) {
        // Signing and cleanup can finish after a protected editor was closed.
        // Never even apply an old page index to a different document version.
        guard isCurrent else {
            store.clean()
            return
        }
        var updated = document
        change(&updated)
        updated.draft = true
        filed = nil
        suggestions = []
        document = updated
        if !transient {
            do {
                try store.save(document)
                unsaved = false
            } catch {
                Trace.log("draft.failed", ["code": (error as NSError).code])
                unsaved = true
                message = "Changes are in memory only. \(error.localizedDescription)"
            }
        }
    }

    func retrySaveDraft() throws {
        guard isCurrent, unsaved else { throw CancellationError() }
        try store.save(document)
        unsaved = false
    }

    func finish() throws {
        guard isCurrent else { throw CancellationError() }
        var copy = document
        copy.draft = false
        try store.save(copy)
        document = copy
        transient = false
    }

    func accept(_ page: Sheet) {
        guard isCurrent else { return }
        Trace.log(
            "page.add", ["retake": retaking ? 1 : 0, "insert": insertion ?? -1, "warnings": page.quality?.count ?? 0])
        if retaking, let current {
            pending = RetakeEdit(current: current, incoming: page)
            route = .review
            retaking = false
            panel = .compare
            return
        }
        let at = min(insertion ?? document.pages.count, document.pages.count)
        commit { scan in
            if scan.pages.isEmpty && UserDefaults.standard.object(forKey: "suggestName") as? Bool == false {
                scan.title = "Scan · " + Date().formatted(date: .abbreviated, time: .shortened)
            }
            if scan.pages.isEmpty && scan.title.isEmpty && page.awaitingOCR == true { scan.awaitingTitle = true }
            scan.insert(page, at: at)
        }
        selected = at
        if insertion != nil { insertion = at + 1 }
    }

    func applyRetake(_ edit: RetakeEdit, choice: RetakeEdit.Choice = .automatic) -> Bool {
        guard edit.isUndo ? current?.id == edit.current.id : pending == edit else { return false }
        var updated = document
        guard let index = retakes.apply(edit, to: &updated, choice: choice) else { return false }
        Trace.log(edit.isUndo ? "page.undoRetake" : "page.retake", ["both": choice == .keepBoth ? 1 : 0])
        commit { $0 = updated }
        selected = index
        pending = nil
        return true
    }

    func removeCurrentPage() {
        guard let current, document.pages.count > 1 else { return }
        let index = selected
        retakes.remove(current.id)
        selected = max(0, index - 1)
        commit { $0.pages.remove(at: index) }
    }

    func move(from id: UUID, to target: UUID) {
        Trace.log("page.reorder", ["pages": document.pages.count])
        let selection = current?.id
        commit { $0.move(id, to: target) }
        selected = document.pages.firstIndex { $0.id == selection } ?? 0
        insertion = nil
    }

    func showToolIfNeeded() {
        guard let initialTool, route == .review, panel == nil else { return }
        switch initialTool {
        case .tables, .handwriting:
            self.initialTool = nil
            panel = initialTool == .tables ? .tables : .handwriting
            return
        case .sign:
            self.initialTool = nil
            panel = .sign
            return
        case .compress, .create: format = .pdf
        case .word: format = .word
        case .text: format = .txt
        case .images: format = .jpeg
        }
        if initialTool == .text {
            self.initialTool = nil
            panel = .text
        } else {
            panel = .export
        }
    }

    func review() {
        Trace.log("session.review", ["pages": document.pages.count])
        insertion = nil
        retaking = false
        route = .review
    }

    func work(_ action: @escaping @MainActor () async throws -> Void) {
        guard progress == nil, let job = store.beginEditorWork(visit) else { return }
        progress = "Reading page…"
        Task {
            defer {
                store.endEditorWork(job)
                progress = nil
            }
            guard isCurrent else { return }
            do { try await action() } catch {
                guard isCurrent else { return }
                canFileNewBatch = false
                Trace.log("session.failed", ["code": (error as NSError).code])
                if !document.pages.isEmpty { review() } else { route = .choose }
                message = error.localizedDescription
            }
        }
    }

    func receiveScan(count: Int, originals: [URL?] = [], page: @escaping @MainActor (Int) throws -> UIImage) {
        guard route == .camera, progress == nil else { return }
        let mode = captureStyle
        let layout = mode?.usesLayout == true ? mode : nil
        captureStyle = nil
        let batch = layout?.batch ?? 1
        let total = retaking ? min(1, count) : (count + batch - 1) / batch
        Trace.log("scanner.finished", ["returned": count, "staging": total])
        route = .processing
        work { [self] in
            guard total > 0 else { throw ScannerError.unreadable }
            let first = document.pages.count
            do {
                for index in 0..<total {
                    guard isCurrent else { return }
                    progress = "Saving page \(index + 1) of \(total)…"
                    let image: UIImage
                    var originalLayout: UIImage?
                    if let layout {
                        let first = index * batch
                        let images = try (first..<min(first + batch, count)).map { try page($0) }
                        image = try layout.compose(images)
                        if originals.count == count
                            && originals[first..<min(first + batch, count)].contains(where: { $0 != nil })
                        {
                            // Recover both sides in their original order, including a side
                            // the user captured manually without a crop.
                            let frames = try images.enumerated().map { i, rendered in
                                guard let raw = originals[first + i] else { return rendered }
                                return try Processor.decoded(Data(contentsOf: raw), maxEdge: 1900)
                            }
                            originalLayout = try layout.compose(frames)
                        }
                    } else {
                        image = try page(index)
                    }
                    let original = layout == nil && originals.indices.contains(index) ? originals[index] : nil
                    var staged = try await processor.stage(image, original: original, originalLayout: originalLayout)
                    guard isCurrent else { return }
                    if mode == .handwriting { staged.recognition = .handwriting }
                    if retaking {
                        progress = "Reading replacement page…"
                        accept(try await processor.read(staged))
                        return
                    }
                    accept(staged)
                }
            } catch {
                if document.hasUnprocessedPages { await recognizePending() }
                throw error
            }
            await prepareCameraMode(mode, startingAt: first)
            await recognizePending()
            guard isCurrent else { return }
            await reviewBatch(sourcePageCounts: [document.pages.count - first])
            if mode == .receipt, message == nil, panel == nil, route == .review {
                panel = .expenses
            }
        }
    }

    func resumeIfNeeded() {
        guard route == .processing, progress == nil, document.hasUnprocessedPages else { return }
        Trace.log("ocr.resume")
        work { [self] in
            await recognizePending()
            guard isCurrent else { return }
            await reviewBatch(sourcePageCounts: [document.pages.count])
        }
    }

    private func recognizePending() async {
        guard isCurrent else { return }
        let indices = document.pages.indices.filter { document.pages[$0].awaitingOCR == true }
        let started = Trace.now
        let activity = ReadingActivity()
        activity.begin(indices.count)
        Trace.log("ocr.batch.start", ["pages": indices.count])
        for (offset, index) in indices.enumerated() {
            guard isCurrent else { break }
            progress = "Reading text · Page \(offset + 1) of \(indices.count)"
            var result = document.pages[index]
            do {
                result = try await processor.read(result)
            } catch {
                Trace.log("ocr.read.failed", ["page": index, "code": (error as NSError).code])
                result.recognition = .failed
                result.awaitingOCR = nil
            }
            guard isCurrent else { break }
            commit { $0.finishReading(result, at: index) }
            await activity.update(offset + 1)
        }
        await activity.end()
        Trace.log("ocr.batch.end", ["ms": Trace.ms(started), "pages": indices.count])
    }

    func importFiles(_ urls: [URL], removeAfterReading: Bool = false, inbox: URL? = nil) {
        work { [self] in
            if inbox != nil { canFileNewBatch = false }
            Trace.log("import.files", ["count": urls.count])
            var sourcePageCounts = [Int]()
            for url in urls {
                guard isCurrent else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let source = url
                defer { if removeAfterReading { try? FileManager.default.removeItem(at: source) } }
                let url = try await DocumentConverter.convertIfNeeded(source)
                if url != source, !["txt", "csv", "cvs"].contains(source.pathExtension.lowercased()) {
                    // Review the rendered pages before any export or filing.
                    reviewOffice = true
                    if initialTool == .create { initialTool = nil }
                    canFileNewBatch = false
                }
                defer { if url != source { try? FileManager.default.removeItem(at: url) } }
                if url.pathExtension.lowercased() == "pdf" {
                    let count = try await processor.pdfCount(url)
                    sourcePageCounts.append(count)
                    Trace.log("import.pdf", ["pages": count])
                    for i in 0..<(retaking ? 1 : count) {
                        guard isCurrent else { return }
                        progress = "Reading page \(i+1) of \(count)…"
                        accept(try await processor.pdfPage(url, index: i))
                    }
                } else {
                    sourcePageCounts.append(1)
                    let data = try await Task.detached { try Data(contentsOf: url, options: .mappedIfSafe) }.value
                    accept(try await processor.capture(data, autoCrop: true))
                }
            }
            // Only the editor that persisted the import may consume its inbox.
            guard isCurrent else { return }
            if let inbox, !unsaved { try? FileManager.default.removeItem(at: inbox) }
            await reviewBatch(sourcePageCounts: sourcePageCounts)
        }
    }

    func importPhotos(_ items: [PhotosPickerItem]) {
        work { [self] in
            Trace.log("import.photos", ["count": items.count])
            for (i, item) in items.enumerated() {
                guard isCurrent else { return }
                progress = "Reading image \(i+1) of \(items.count)…"
                guard let data = try await item.loadTransferable(type: Data.self) else { throw ScannerError.unreadable }
                accept(try await processor.capture(data, autoCrop: true))
            }
            guard isCurrent else { return }
            await reviewBatch(sourcePageCounts: Array(repeating: 1, count: items.count))
        }
    }
}

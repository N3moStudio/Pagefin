import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

@MainActor @Observable
final class Session: Identifiable {
    enum Route { case camera, choose, review }
    enum Panel: String, Identifiable {
        case text, export, compare, tables, handwriting, cleanup
        var id: String { rawValue }
    }
    let id = UUID()
    let store: Library
    let archive: Archive
    let processor: Processor
    var document: Scan
    var route: Route
    var panel: Panel?
    var selected = 0
    var message: String?
    var progress: String?
    var unsaved = false
    var pending: Sheet?
    var undo: Sheet?
    var insertion: Int?
    var retaking = false
    var format = Format.pdf
    var initialTool: Tool?
    var transient: Bool

    init(scan: Scan, store: Library, archive: Archive, route: Route, tool: Tool?) {
        self.store = store
        self.archive = archive
        self.processor = Processor(archive: archive)
        self.document = scan
        self.route = route
        initialTool = tool
        transient = tool != nil && scan.pages.isEmpty
        selected = max(0, scan.pages.count - 1)
    }

    var current: Sheet? { document.pages.indices.contains(selected) ? document.pages[selected] : nil }

    func commit(_ change: (inout Scan) -> Void) {
        var updated = document
        change(&updated)
        updated.draft = true
        document = updated
        if !transient {
            do {
                try store.save(document)
                unsaved = false
            } catch {
                unsaved = true
                message = "Changes are in memory only. \(error.localizedDescription)"
            }
        }
    }

    func finish() throws {
        var copy = document
        copy.draft = false
        try store.save(copy)
        document = copy
        transient = false
    }

    func accept(_ page: Sheet) {
        if retaking, current != nil {
            pending = page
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
            scan.insert(page, at: at)
        }
        selected = at
        if insertion != nil { insertion = at + 1 }
    }

    func useRetake() {
        guard let pending, current != nil else { return }
        let index = selected
        let previous = current
        commit { _ = $0.replace(at: index, with: pending) }
        undo = previous
        self.pending = nil
    }

    func undoRetake() {
        guard let undo, let index = document.pages.firstIndex(where: { $0.id == undo.id }) else { return }
        commit { _ = $0.replace(at: index, with: undo) }
        selected = index
        self.undo = nil
    }

    func move(from id: UUID, to target: UUID) {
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
        case .compress: format = .pdf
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
        insertion = nil
        retaking = false
        route = .review
    }

    func work(_ action: @escaping @MainActor () async throws -> Void) {
        guard progress == nil else { return }
        progress = "Reading page…"
        Task {
            defer { progress = nil }
            do { try await action() } catch {
                if !document.pages.isEmpty { review() }
                message = error.localizedDescription
            }
        }
    }

    func importFiles(_ urls: [URL]) {
        work { [self] in
            for url in urls {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                if url.pathExtension.lowercased() == "pdf" {
                    let count = try await processor.pdfCount(url)
                    for i in 0..<(retaking ? 1 : count) {
                        progress = "Reading page \(i+1) of \(count)…"
                        accept(try await processor.pdfPage(url, index: i))
                    }
                } else {
                    let data = try await Task.detached { try Data(contentsOf: url, options: .mappedIfSafe) }.value
                    accept(try await processor.capture(data, autoCrop: true))
                }
            }
            review()
        }
    }

    func importPhotos(_ items: [PhotosPickerItem]) {
        work { [self] in
            for (i, item) in items.enumerated() {
                progress = "Reading image \(i+1) of \(items.count)…"
                guard let data = try await item.loadTransferable(type: Data.self) else { throw ScannerError.unreadable }
                accept(try await processor.capture(data, autoCrop: true))
            }
            review()
        }
    }
}

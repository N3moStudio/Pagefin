import SwiftUI

@MainActor @Observable
final class Library {
    private var catalog: [Scan] = []
    private(set) var archive: Archive?
    var problem: String?

    private(set) var index = LibraryIndex()
    private var unlocked: Set<UUID> = []
    var scans: [Scan] {
        let visible = catalog.filter { $0.deletedAt == nil && !isLocked($0.id) }
        guard !index.order.isEmpty else { return visible }
        let ranks = Dictionary(index.order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return visible.sorted { ranks[$0.id, default: -1] < ranks[$1.id, default: -1] }
    }
    var trash: [Scan] { catalog.filter { $0.deletedAt != nil && !isLocked($0.id) } }
    // A scan may open while a coordinated provider read is waiting for iCloud.
    // Never let a late download replace the copy in the editor.
    private(set) var editor = EditorLifetime()
    var editingID: UUID? {
        get { editor.document }
        set { editor.present(newValue) }
    }

    func canEdit(_ visit: EditorLifetime.Visit) -> Bool {
        editor.isCurrent(visit) && !isLocked(visit.document)
    }

    func beginEditorWork(_ visit: EditorLifetime.Visit) -> UUID? {
        guard canEdit(visit) else { return nil }
        return editor.begin(visit)
    }

    func endEditorWork(_ job: UUID) {
        editor.end(job)
        if cleanupPending { clean() }
    }

    private var stagingBackup = false
    private var cleanupPending = false
    func beginBackup() { stagingBackup = true }
    func endBackup() {
        stagingBackup = false
        if cleanupPending { clean() }
    }
    var syncable: [Scan] {
        scans.filter {
            $0.id != editingID && $0.canSync && index.keys[$0.id] == nil
                && index.membership[$0.id].map { index.keys[$0] == nil } != false
        }
    }
    func lockedScans(in folder: UUID?) -> [UUID] {
        if let folder, isLocked(folder) { return [] }
        return catalog.filter { index.membership[$0.id] == folder && isLocked($0.id) }.map(\.id)
    }
    func isLocked(_ id: UUID) -> Bool {
        if index.keys[id] != nil && !unlocked.contains(id) { return true }
        if let folder = index.membership[id], index.keys[folder] != nil { return !unlocked.contains(folder) }
        return false
    }
    private func revokeProtectedEditor() {
        // Locking can precede the full-screen cover's dismissal callback.
        // A later unlock must never authorize that earlier editor again.
        if let editingID, isLocked(editingID) { editor.present(editingID) }
    }

    func lockAll() {
        generation += 1
        unlocked.removeAll()
        revokeProtectedEditor()
    }
    func clean() {
        guard !editor.blocksCleanup, !stagingBackup else {
            cleanupPending = true
            return
        }
        cleanupPending = false
        try? archive?.removeUnusedImages(in: catalog)
    }
    func edit(_ change: (inout LibraryIndex) -> Void) {
        var next = index
        change(&next)
        do { try persist(next) } catch { problem = error.localizedDescription }
    }
    private func persist(_ next: LibraryIndex) throws {
        guard let archive else { throw ScannerError.storage }
        try archive.storeIndex(next)
        index = next
    }
    func setPassword(_ password: String, for id: UUID) async throws {
        let key = try await Task.detached { try AccessKey(password) }.value
        guard index.keys[id] == nil, !isLocked(id) else { throw ScannerError.storage }
        var next = index
        next.keys[id] = key
        try persist(next)
        lock(id)
    }
    private var generation = 0
    func lock(_ id: UUID) {
        unlocked.remove(id)
        for (scan, folder) in index.membership where folder == id { unlocked.remove(scan) }
        revokeProtectedEditor()
    }
    func verify(_ password: String, for id: UUID, remove: Bool) async throws -> Bool {
        let start = generation
        guard let key = index.keys[id], try await Task.detached(operation: { try key.accepts(password) }).value,
            generation == start, index.keys[id] == key
        else { return false }
        if remove {
            var next = index
            next.keys[id] = nil
            try persist(next)
        }
        unlocked.insert(id)
        return true
    }

    init(folder: URL? = nil) {
        Format.expireOldCopies()
        do {
            var url = URL.applicationSupportDirectory.appendingPathComponent("Pagefin", isDirectory: true)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                url = url.deletingLastPathComponent().appendingPathComponent("PagefinUITests", isDirectory: true)
                if ProcessInfo.processInfo.arguments.contains("-ResetUITests") {
                    UserDefaults.standard.removeObject(forKey: "scannerEngine")
                    UserDefaults.standard.removeObject(forKey: "scannerTesting")
                    UserDefaults.standard.removeObject(forKey: "settingsSpacing")
                }
                if ProcessInfo.processInfo.arguments.contains("-ResetUITests"),
                    FileManager.default.fileExists(atPath: url.path)
                {
                    try FileManager.default.removeItem(at: url)
                }
            }
            #endif
            let storage = try Archive(folder: folder ?? url)
            let contents = try storage.open(defaultIndex: LibraryIndex())
            index = contents.index
            catalog = contents.scans
            archive = storage
            Trace.log("library.loaded", ["documents": catalog.count])
            try? storage.removeUnusedImages(in: catalog)
        } catch {
            Trace.log("library.failed", ["code": (error as NSError).code])
            problem =
                "Couldn’t open the library. Your existing files have been left in place. \(error.localizedDescription)"
        }
    }

    func save(_ scan: Scan) throws {
        guard let archive else { throw ScannerError.storage }
        let start = Trace.now
        var updated = scan
        updated.modified = Date()
        let next = [updated] + catalog.filter { $0.id != scan.id }
        try archive.save(next)
        catalog = next
        Trace.log("library.saved", ["draft": scan.draft ? 1 : 0, "ms": Trace.ms(start), "pages": scan.pages.count])
    }

    func delete(_ scan: Scan) {
        do { try moveToTrash([scan.id]) } catch { problem = error.localizedDescription }
    }

    private func replaceCatalog(_ items: [Scan]) throws {
        guard let archive else { throw ScannerError.storage }
        try archive.save(items)
        catalog = items
    }
    func insertCopies(_ copies: [Scan]) throws {
        guard !copies.isEmpty, copies.allSatisfy({ !$0.pages.isEmpty }),
            Set((catalog + copies).map(\.id)).count == catalog.count + copies.count
        else { throw ScannerError.storage }
        try replaceCatalog(copies + catalog)
    }
    // Include drafts, trash and locked scans. A deletion during a provider wait
    // must not turn an existing document into a candidate for restore.
    var documentIDs: Set<UUID> { Set(catalog.map(\.id)) }
    func contains(_ id: UUID) -> Bool { catalog.contains { $0.id == id } }
    func keepConflict(_ scan: Scan) throws {
        var copy = scan
        copy.id = UUID()
        copy.title += " · Conflict"
        copy.draft = true
        try insertCopies([copy])
    }
    func applySync(_ scan: Scan, replacing prior: Scan, keepLocal: Bool) throws {
        guard scan.id == prior.id, scan.canSync, syncable.contains(prior) else { throw ScannerError.storage }
        var next = catalog.filter { $0.id != scan.id }
        // Backups omit private originals. A remote replacement cannot be the
        // only surviving copy of the local image before cropping.
        if keepLocal || prior.pages.contains(where: { $0.original != nil }) {
            var conflict = prior
            conflict.id = UUID()
            conflict.title += " · Conflict"
            conflict.draft = true
            next.insert(conflict, at: 0)
        }
        try replaceCatalog([scan] + next)
    }
    func moveToTrash(_ ids: Set<UUID>, restore: Bool = false) throws {
        let available = Set((restore ? trash : scans).map(\.id))
        guard ids.isSubset(of: available) else { throw ScannerError.locked }
        var next = catalog
        for i in next.indices where ids.contains(next[i].id) { next[i].deletedAt = restore ? nil : Date() }
        try replaceCatalog(next)
    }
    func erase(_ ids: Set<UUID>) throws {
        guard ids.isSubset(of: Set(trash.map(\.id))) else { throw ScannerError.locked }
        try replaceCatalog(catalog.filter { !ids.contains($0.id) })
        edit { state in
            for id in ids {
                state.membership[id] = nil
                state.keys[id] = nil
            }
            state.order.removeAll { ids.contains($0) }
        }
        clean()
    }
    func label(_ ids: Set<UUID>, text: String) throws {
        guard ids.isSubset(of: Set(scans.map(\.id))) else { throw ScannerError.locked }
        var next = catalog
        for i in next.indices where ids.contains(next[i].id) {
            next[i].tags = Scan.tags(from: text)
            next[i].modified = Date()
        }
        try replaceCatalog(next)
    }

}

enum ScannerError: LocalizedError {
    case invalidPassword, storage, unreadable, noText, locked, noMatch, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalidPassword: "Couldn’t set the password. No copy was shared."
        case .storage: "Couldn’t open local storage. Check free space and unlock your iPhone."
        case .unreadable: "Couldn’t read a page. Try another PDF or image."
        case .noText: "No text found. Try a sharper image or enter text manually."
        case .locked: "Unlock the PDF in Files and import an unlocked copy."
        case .noMatch:
            "The PDF won’t fit at a readable quality. Choose a larger limit or export a smaller range of pages."
        case .tooLarge: "This document is too large to export in one file."
        }
    }
}

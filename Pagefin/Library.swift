import SwiftUI

@MainActor @Observable
final class Library {
    private var catalog: [Scan] = []
    private(set) var archive: Archive?
    var problem: String?

    private(set) var index = LibraryIndex()
    private var unlocked: Set<UUID> = []
    var scans: [Scan] {
        let visible = catalog.filter { !isLocked($0.id) }
        guard !index.order.isEmpty else { return visible }
        let ranks = Dictionary(index.order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return visible.sorted { ranks[$0.id, default: -1] < ranks[$1.id, default: -1] }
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
    func lockAll() {
        generation += 1
        unlocked.removeAll()
    }
    func clean() { try? archive?.removeUnusedImages(in: catalog) }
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
                }
                if ProcessInfo.processInfo.arguments.contains("-ResetUITests"),
                    FileManager.default.fileExists(atPath: url.path)
                {
                    try FileManager.default.removeItem(at: url)
                }
            }
            #endif
            let storage = try Archive(folder: folder ?? url)
            index = try storage.loadIndex()
            catalog = try storage.load()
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
        do {
            guard let archive else { throw ScannerError.storage }
            let next = catalog.filter { $0.id != scan.id }
            try archive.save(next)
            catalog = next
            edit {
                $0.membership[scan.id] = nil
                $0.keys[scan.id] = nil
                $0.order.removeAll { $0 == scan.id }
            }
            Trace.log("library.deleted")
            try archive.removeUnusedImages(in: next)
        } catch { problem = error.localizedDescription }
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

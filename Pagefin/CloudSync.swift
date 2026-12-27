import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

/// A portable snapshot has visible images only. Hidden originals, lock keys,
/// local paths and signature templates never enter this format.
struct ScanSnapshot: Codable, Sendable {
    let version: Int
    var scan: Scan
    var images: [Data]
    init(_ document: Scan, archive: Archive) throws {
        guard document.canSync else { throw ScannerError.storage }
        version = 1
        scan = document
        images = []
        var budget = 90_000_000
        for i in scan.pages.indices {
            let url = archive.image(scan.pages[i].image)
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= budget else {
                throw ScannerError.tooLarge
            }
            let bytes = try Data(contentsOf: url)
            guard bytes.count == size else { throw ScannerError.unreadable }
            budget -= bytes.count
            scan.pages[i].signature = SHA256.hash(data: bytes).description
            images.append(bytes)
            scan.pages[i].original = nil
            scan.pages[i].beforeEdits = nil
        }
    }
    func restore(into archive: Archive) throws -> Scan {
        guard version == 1, scan.canSync, scan.pages.count == images.count,
            Set(scan.pages.map(\.id)).count == images.count
        else { throw ScannerError.unreadable }
        var result = scan
        var created = [URL]()
        var success = false
        defer {
            if !success {
                for url in created { try? FileManager.default.removeItem(at: url) }
            }
        }
        var budget = 90_000_000
        for (i, bytes) in images.enumerated() {
            try autoreleasepool {
                guard bytes.count <= budget, bytes.starts(with: [0xff, 0xd8]),
                    SHA256.hash(data: bytes).description == scan.pages[i].signature
                else { throw ScannerError.unreadable }
                budget -= bytes.count
                let id = UUID()
                let thumb = try Processor.decoded(bytes, maxEdge: 220)
                result.pages[i].image = id
                result.pages[i].original = nil
                result.pages[i].beforeEdits = nil
                try bytes.write(to: archive.image(id), options: [.atomic, .completeFileProtection])
                created.append(archive.image(id))
                let preview = archive.image(id, thumbnail: true)
                guard let jpeg = thumb.jpegData(compressionQuality: 0.8) else { throw ScannerError.unreadable }
                try jpeg.write(to: preview, options: [.atomic, .completeFileProtection])
                created.append(preview)
            }
        }
        success = true
        return result
    }
}

actor SnapshotFolder {
    let root: URL
    let archive: Archive
    init(bookmark: Data, archive: Archive) throws {
        var stale = false
        let folder = try URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        guard !stale else { throw ScannerError.storage }
        self.root = folder
        self.archive = archive
    }
    struct Revision: Sendable {
        let id: UUID
        let time: Int64
        let url: URL
    }
    static func stamp(_ scan: Scan) -> Int64 {
        let milliseconds = (scan.modified.timeIntervalSince1970 * 1000).rounded()
        return Int64(exactly: milliseconds) ?? 0
    }
    func changes() throws -> [UUID: Revision] {
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        var latest = [UUID: Revision]()
        let entries = try FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isSymbolicLinkKey])
        for file in entries where file.pathExtension == "pagefin" {
            let pieces = file.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
            guard pieces.count == 2, let id = UUID(uuidString: pieces[0]), let time = Int64(pieces[1]), time > 0,
                try file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
                time > (latest[id]?.time ?? 0)
            else { continue }
            latest[id] = Revision(id: id, time: time, url: file)
        }
        return latest
    }

    func upload(_ scan: Scan) throws {
        let snapshot = try ScanSnapshot(scan, archive: archive)
        let data = try PropertyListEncoder().encode(snapshot)
        guard data.count <= 110_000_000 else { throw ScannerError.tooLarge }
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        let file = root.appendingPathComponent("\(scan.id.uuidString)_\(Self.stamp(scan)).pagefin")
        var failure: NSError?
        var result: Result<Void, Error>?
        let tmp = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try data.write(to: tmp, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: tmp) }
        NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &failure) { url in
            result = Result { try FileManager.default.copyItem(at: tmp, to: url) }
        }
        if let failure { throw failure }
        guard let result else { throw ScannerError.storage }
        try result.get()
    }

    func download(_ revision: Revision) throws -> Scan {
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        var failure: NSError?
        var result: Result<ScanSnapshot, Error>?
        NSFileCoordinator().coordinate(readingItemAt: revision.url, options: [], error: &failure) { url in
            result = Result {
                let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize,
                    size <= 110_000_000
                else { throw ScannerError.unreadable }
                return try PropertyListDecoder().decode(ScanSnapshot.self, from: Data(contentsOf: url))
            }
        }
        if let failure { throw failure }
        guard let result else { throw ScannerError.storage }
        let snapshot = try result.get()
        guard snapshot.scan.id == revision.id, Self.stamp(snapshot.scan) == revision.time else {
            throw ScannerError.unreadable
        }
        return try snapshot.restore(into: archive)
    }
}

@MainActor @Observable final class CloudSync {
    static let shared = CloudSync()
    var running = false
    var status = ""
    private var prefs: UserDefaults { .standard }
    func sync(_ library: Library, restore: Bool = false) async {
        guard !running, let storage = library.archive, let data = prefs.data(forKey: "cloudFolder") else { return }
        running = true
        library.beginBackup()
        defer {
            library.endBackup()
            running = false
        }
        var saved = 0
        var received = 0
        var failures = 0
        do {
            let directory = try SnapshotFolder(bookmark: data, archive: storage)
            let remote = try await directory.changes()
            var known = prefs.dictionary(forKey: "cloudRevisions") as? [String: NSNumber] ?? [:]
            let local = library.syncable
            let ids = Set(local.map(\.id)).union(remote.keys)
            for (i, id) in ids.enumerated() {
                guard !Task.isCancelled, prefs.data(forKey: "cloudFolder") == data,
                    UIApplication.shared.applicationState == .active
                else {
                    break
                }
                status = "Checking \(i+1) of \(ids.count)…"
                let key = id.uuidString
                let current = local.first { $0.id == id }
                let old = known[key]?.int64Value
                do {
                    if let current, library.syncable.contains(current) {
                        let stamp = SnapshotFolder.stamp(current)
                        if let item = remote[id], item.time > stamp {
                            let newer = try await directory.download(item)
                            guard !Task.isCancelled, library.syncable.contains(current) else {
                                library.clean()
                                continue
                            }
                            try library.applySync(newer, replacing: current, keepLocal: old != stamp)
                            received += 1
                            known[key] = NSNumber(value: item.time)
                        } else {
                            if remote[id]?.time != stamp {
                                if let item = remote[id], old != item.time {
                                    let conflict = try await directory.download(item)
                                    guard !Task.isCancelled, library.syncable.contains(current) else {
                                        library.clean()
                                        continue
                                    }
                                    try library.keepConflict(conflict)
                                }
                                guard library.syncable.contains(current) else { continue }
                                try await directory.upload(current)
                                saved += 1
                            }
                            known[key] = NSNumber(value: stamp)
                        }
                    } else if let item = remote[id], !library.contains(id), restore || old == nil {
                        let scan = try await directory.download(item)
                        guard !Task.isCancelled, !library.contains(id) else {
                            library.clean()
                            continue
                        }
                        try library.insertCopies([scan])
                        received += 1
                        known[key] = NSNumber(value: item.time)
                    }
                    prefs.set(known, forKey: "cloudRevisions")
                } catch {
                    failures += 1
                    library.clean()
                }
            }
            status = "\(saved) backed up · \(received) downloaded · \(failures) failed"
            if failures > 0 {
                status += ". Check folder access and file availability. Each scan can contain up to 90 MB of images."
            }
        } catch { status = "Folder unavailable. Check Files or choose the folder again." }
    }
}

struct CloudPanel: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @AppStorage("cloudFolder") private var bookmark: Data?
    @AppStorage("cloudFolderName") private var folderName = ""
    @AppStorage("cloudAutomatic") private var automatic = false
    @State private var picking = false
    @State private var confirm = false
    @State private var restoring = false
    @State private var allow = false
    @State private var error: String?
    private let sync = CloudSync.shared
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button(
                        folderName.isEmpty ? "Choose iCloud Drive or Files folder" : folderName, systemImage: "folder"
                    ) { picking = true }
                    if bookmark != nil {
                        Toggle(
                            "Sync when opening Pagefin",
                            isOn: Binding(
                                get: { automatic }, set: { if $0 { allow = true } else { automatic = false } }))
                        Button("Sync now", systemImage: "arrow.triangle.2.circlepath") { confirm = true }
                        Button("Restore missing backups") { restoring = true }
                        Button("Disconnect", role: .destructive) {
                            automatic = false
                            bookmark = nil
                            folderName = ""
                        }
                    }
                } header: {
                    Text("Backup & sync")
                } footer: {
                    Text(
                        "Pick a private folder on each device. Pagefin saves a new snapshot for every changed scan. Changes sync on open or when you tap Sync. Older snapshots remain in Files until you delete them. Deletions never propagate."
                    )
                }.disabled(sync.running)
                if sync.running { ProgressView() }
                if !sync.status.isEmpty { Text(sync.status) }
                if let error { Text(error).foregroundStyle(.red) }
                Section("Included data") {
                    Text(
                        "Saved, unlocked scans include visible pages, text, notes and tags. Anyone with access to the folder can read these copies. Locking a scan later won’t remove backups."
                    )
                    Text(
                        "Drafts, locked folders, password-protected scans, crop originals, templates and folder organization stay on this device. Conflicting edits are kept as separate scans."
                    )
                }
            }.navigationTitle("Backup & sync").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done") { dismiss() } }
        }.fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let value = try url.bookmarkData(
                    options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
                if value != bookmark { UserDefaults.standard.removeObject(forKey: "cloudRevisions") }
                automatic = false
                bookmark = value
                folderName = url.lastPathComponent
                error = nil
                sync.status = ""
            } catch { self.error = error.localizedDescription }
        }.confirmationDialog(
            "Save unprotected copies to \(folderName) and download updates?", isPresented: $confirm,
            titleVisibility: .visible
        ) {
            Button("Sync") { Task { await sync.sync(library) } }
        }.confirmationDialog(
            "Restore missing backups and sync unlocked scans?", isPresented: $restoring, titleVisibility: .visible
        ) {
            Button("Restore and sync") { Task { await sync.sync(library, restore: true) } }
        }.confirmationDialog(
            "Automatically sync unlocked scans with \(folderName)?", isPresented: $allow, titleVisibility: .visible
        ) {
            Button("Enable sync") {
                automatic = true
                Task { await sync.sync(library) }
            }
        }
    }
}

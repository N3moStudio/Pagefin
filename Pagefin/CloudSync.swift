import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

extension ScanSnapshot {
    init(_ document: Scan, archive: Archive) throws {
        guard document.canSync else { throw ScannerError.storage }
        version = 1
        scan = document
        images = []
        var budget = Self.imageLimit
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
        try validate()
        var result = scan
        var created = [URL]()
        var success = false
        defer {
            if !success {
                for url in created { try? FileManager.default.removeItem(at: url) }
            }
        }
        for (i, bytes) in images.enumerated() {
            try Task.checkCancellation()
            try autoreleasepool {
                guard SHA256.hash(data: bytes).description == scan.pages[i].signature else {
                    throw SnapshotError.damaged
                }
                let id = UUID()
                let thumb: UIImage
                do {
                    thumb = try Processor.decoded(bytes, maxEdge: 220)
                } catch ScannerError.unreadable {
                    throw SnapshotError.damaged
                }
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
    func changes() throws -> [UUID: SnapshotHistory] {
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        return try SnapshotHistory.list(in: root)
    }

    func upload(_ scan: Scan) throws {
        let snapshot = try ScanSnapshot(scan, archive: archive)
        try snapshot.validate()
        let data = try PropertyListEncoder().encode(snapshot)
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        let file = root.appendingPathComponent("\(scan.id.uuidString)_\(SnapshotRevision.stamp(scan)).pagefin")
        var failure: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: file, options: [], error: &failure) { url in
            result = Result { try SnapshotPublication.publish(data, to: url) }
        }
        if let failure { throw failure }
        guard let result else { throw ScannerError.storage }
        try result.get()
    }

    func download(_ revision: SnapshotRevision) throws -> Scan {
        guard root.startAccessingSecurityScopedResource() else { throw ScannerError.storage }
        defer { root.stopAccessingSecurityScopedResource() }
        var failure: NSError?
        var result: Result<ScanSnapshot, Error>?
        NSFileCoordinator().coordinate(readingItemAt: revision.url, options: [], error: &failure) { url in
            result = Result { try ScanSnapshot.read(url, matching: revision) }
        }
        if let failure { throw failure }
        guard let result else { throw ScannerError.storage }
        return try result.get().restore(into: archive)
    }

    func restoreMissing(_ history: SnapshotHistory, allowEarlier: Bool) throws -> SnapshotHistory.Restore {
        try history.restoreMissing(allowEarlier: allowEarlier) { revision in
            try autoreleasepool { try download(revision) }
        }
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
        let presentAtStart = library.documentIDs
        var saved = 0
        var received = 0
        var failures = 0
        var recovered = 0
        var damaged = 0
        var unsupported = 0
        var unavailable = 0
        var interrupted = false
        var canContinue: Bool {
            !Task.isCancelled && prefs.data(forKey: "cloudFolder") == data
                && UIApplication.shared.applicationState == .active
        }
        do {
            let directory = try SnapshotFolder(bookmark: data, archive: storage)
            let remote = try await directory.changes()
            var known = prefs.dictionary(forKey: "cloudRevisions") as? [String: NSNumber] ?? [:]
            let local = library.syncable
            let ids = Set(local.map(\.id)).union(remote.keys)
            for (i, id) in ids.enumerated() {
                guard canContinue else {
                    interrupted = true
                    break
                }
                status = "Checking \(i+1) of \(ids.count)…"
                let key = id.uuidString
                let current = local.first { $0.id == id }
                let old = known[key]?.int64Value
                let latest = remote[id]?.latest
                do {
                    if let current, library.syncable.contains(current) {
                        let stamp = SnapshotRevision.stamp(current)
                        if let item = latest, item.time > stamp {
                            let newer = try await directory.download(item)
                            guard canContinue, library.syncable.contains(current) else {
                                library.clean()
                                continue
                            }
                            try library.applySync(newer, replacing: current, keepLocal: old != stamp)
                            received += 1
                            known[key] = NSNumber(value: item.time)
                        } else {
                            if latest?.time != stamp {
                                if let item = latest, old != item.time {
                                    do {
                                        let conflict = try await directory.download(item)
                                        guard canContinue, library.syncable.contains(current) else {
                                            library.clean()
                                            continue
                                        }
                                        try library.keepConflict(conflict)
                                    } catch SnapshotError.damaged {
                                        // The local edit is newer. A broken previous file must
                                        // not block saving it under a new versioned filename.
                                        damaged += 1
                                    }
                                }
                                guard canContinue, library.syncable.contains(current) else { continue }
                                try await directory.upload(current)
                                saved += 1
                            }
                            known[key] = NSNumber(value: stamp)
                        }
                    } else if let history = remote[id], !presentAtStart.contains(id), !library.contains(id),
                        restore || old == nil
                    {
                        let result = try await directory.restoreMissing(history, allowEarlier: restore)
                        guard canContinue, !library.contains(id) else {
                            library.clean()
                            continue
                        }
                        try library.insertCopies([result.scan])
                        if result.recovered { recovered += 1 } else { received += 1 }
                        known[key] = NSNumber(value: SnapshotRevision.stamp(result.scan))
                    }
                    guard prefs.data(forKey: "cloudFolder") == data else {
                        interrupted = true
                        break
                    }
                    prefs.set(known, forKey: "cloudRevisions")
                } catch SnapshotError.damaged {
                    damaged += 1
                    failures += 1
                    library.clean()
                } catch SnapshotError.unsupportedVersion {
                    unsupported += 1
                    failures += 1
                    library.clean()
                } catch is CancellationError {
                    interrupted = true
                    library.clean()
                    break
                } catch {
                    unavailable += 1
                    failures += 1
                    library.clean()
                }
            }
            var report = ["\(saved) backed up · \(received) downloaded · \(failures) failed"]
            if interrupted || !canContinue { report.append("Sync stopped early. Try again with Pagefin open.") }
            if recovered > 0 {
                report.append(
                    "\(recovered) recovered from earlier backups. Review the drafts in Continue scanning before saving."
                )
            }
            if damaged > 0 {
                report.append(
                    "Some backups are damaged. If a scan is missing, tap Restore missing backups.")
            }
            if unsupported > 0 {
                report.append("This version of Pagefin can’t read some backups. Check for an app update.")
            }
            if unavailable > 0 {
                report.append("Check folder access and file availability. Each scan can contain up to 90 MB of images.")
            }
            status = report.joined(separator: "\n")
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
        } message: {
            Text(
                "If the newest backup of a missing scan is damaged, Pagefin will try earlier copies and keep the recovered version as a draft."
            )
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

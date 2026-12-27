import Foundation

struct Archive: Sendable {
    let folder: URL
    private var catalog: Metadata { Metadata(folder.appendingPathComponent("scans.json")) }
    private var index: Metadata { Metadata(folder.appendingPathComponent("folders.json")) }
    private var initialized: URL { folder.appendingPathComponent(".library-initialized") }

    init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func image(_ id: UUID, thumbnail: Bool = false) -> URL {
        folder.appendingPathComponent(id.uuidString + (thumbnail ? "-thumb.jpg" : ".jpg"))
    }

    // Earlier versions only created folders.json after the first organization change.
    // Once upgraded, losing it must never make protected documents visible or syncable.
    func open<Index: Codable>(defaultIndex: Index) throws -> (scans: [Scan], index: Index) {
        let established = try Self.readIfPresent(initialized) != nil
        let saved = try index.read(Index.self)
        guard saved != nil || !established else { throw MetadataError.unavailable }
        let scans = try load()
        if saved == nil { try index.write(defaultIndex, initializing: true) }
        if !established { try Data([1]).write(to: initialized, options: [.atomic, .completeFileProtection]) }
        return (scans, saved ?? defaultIndex)
    }

    func storeIndex<Index: Encodable>(_ value: Index) throws {
        try index.write(value)
    }

    func load() throws -> [Scan] {
        if let scans = try catalog.read([Scan].self) { return scans }
        guard try Self.readIfPresent(initialized) == nil,
            try !FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .contains(where: Self.isImageName)
        else { throw MetadataError.unavailable }
        // Initialize before the first capture so interrupted staging is distinguishable
        // from a lost catalog on the next launch.
        try catalog.write([Scan](), initializing: true)
        return []
    }

    // Publish the catalog only after the images it references exist.
    func save(_ scans: [Scan]) throws {
        try catalog.write(scans)
    }

    private enum MetadataError: LocalizedError {
        case unavailable
        var errorDescription: String? {
            "The library records are missing, damaged or inconsistent. Restore from a trusted backup."
        }
    }

    // File protection and I/O failures must propagate, even if a second copy exists.
    private static func readIfPresent(_ url: URL) throws -> Data? {
        do {
            return try Data(contentsOf: url)
        } catch CocoaError.fileReadNoSuchFile, CocoaError.fileNoSuchFile {
            return nil
        }
    }

    private struct Metadata {
        let primary: URL
        var recovery: URL { primary.appendingPathExtension("recovery") }
        init(_ primary: URL) { self.primary = primary }

        func read<Value: Decodable>(_ type: Value.Type) throws -> Value? {
            let data = try Archive.readIfPresent(primary)
            let copy = try Archive.readIfPresent(recovery)
            if data == nil && copy == nil { return nil }

            let decoder = JSONDecoder()
            if let data, let value = try? decoder.decode(type, from: data) {
                if data != copy {
                    // Two valid but different catalogs could disagree on deletions or locks.
                    if let copy, (try? decoder.decode(type, from: copy)) != nil { throw MetadataError.unavailable }
                    try data.write(to: recovery, options: [.atomic, .completeFileProtection])
                }
                return value
            }
            guard let copy, let value = try? decoder.decode(type, from: copy) else {
                throw MetadataError.unavailable
            }
            try copy.write(to: primary, options: [.atomic, .completeFileProtection])
            return value
        }

        func write<Value: Encodable>(_ value: Value, initializing: Bool = false) throws {
            let data = try JSONEncoder().encode(value)
            // Invalidate first. An interrupted save must never leave a usable older
            // revision that could resurrect a deletion or undo a newly applied lock.
            // On first open both files are absent. Don't leave an empty recovery
            // file behind if setup stops before creating the very first primary.
            if !initializing { try Data().write(to: recovery, options: [.atomic, .completeFileProtection]) }
            try data.write(to: primary, options: [.atomic, .completeFileProtection])
            // The primary has committed. If out of space, repair the mirror on next open.
            try? data.write(to: recovery, options: [.atomic, .completeFileProtection])
        }
    }

    private static func isImageName(_ file: URL) -> Bool {
        guard file.pathExtension == "jpg" else { return false }
        var name = file.deletingPathExtension().lastPathComponent
        if name.hasSuffix("-thumb") { name.removeLast("-thumb".count) }
        return UUID(uuidString: name)?.uuidString == name
    }

    func removeUnusedImages(in scans: [Scan]) throws {
        let keep = Set(
            scans.flatMap(\.pages).flatMap { page -> [URL] in
                var files = [image(page.image), image(page.image, thumbnail: true)]
                if let original = page.original {
                    files.append(image(original))
                    files.append(image(original, thumbnail: true))
                }
                return files
            }.map(
                \.lastPathComponent))
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))
        where Self.isImageName(file) && !keep.contains(file.lastPathComponent) {
            let info = try file.resourceValues(forKeys: keys)
            guard info.isRegularFile == true, info.isSymbolicLink != true else { continue }
            try FileManager.default.removeItem(at: file)
        }
    }
}

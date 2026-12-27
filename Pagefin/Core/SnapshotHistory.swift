import Foundation

enum SnapshotError: Error {
    case damaged, unsupportedVersion, tooLarge, unavailable
}

struct SnapshotRevision: Sendable {
    let id: UUID
    let time: Int64
    let url: URL

    static func stamp(_ scan: Scan) -> Int64 {
        let milliseconds = (scan.modified.timeIntervalSince1970 * 1000).rounded()
        return Int64(exactly: milliseconds) ?? 0
    }
}

struct SnapshotHistory: Sendable {
    private let versions: [SnapshotRevision]
    var latest: SnapshotRevision { versions[0] }

    // Keep paths only. Opening all versions up front would fetch entire provider histories.
    static func list(in root: URL) throws -> [UUID: SnapshotHistory] {
        var groups = [UUID: [SnapshotRevision]]()
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isSymbolicLinkKey]
        let entries = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
        for file in entries where file.pathExtension == "pagefin" {
            let pieces = file.deletingPathExtension().lastPathComponent.components(separatedBy: "_")
            guard pieces.count == 2, let id = UUID(uuidString: pieces[0]), let time = Int64(pieces[1]), time > 0
            else { continue }
            let attributes = try file.resourceValues(forKeys: keys)
            if attributes.isSymbolicLink == true { continue }
            guard let regular = attributes.isRegularFile else { throw SnapshotError.unavailable }
            guard regular else { continue }
            groups[id, default: []].append(SnapshotRevision(id: id, time: time, url: file))
        }
        return groups.mapValues { entries in
            SnapshotHistory(
                versions: entries.sorted { a, b in
                    if a.time != b.time { return a.time > b.time }
                    return a.url.lastPathComponent < b.url.lastPathComponent
                })
        }
    }

    struct Restore: Sendable {
        let scan: Scan
        let recovered: Bool
    }

    // Only an explicit restore of a missing document may look past corrupt data.
    // An offline provider, cancellation, storage failure or newer format must stop here.
    func restoreMissing(allowEarlier: Bool, load: (SnapshotRevision) throws -> Scan) throws -> Restore {
        for (offset, revision) in versions.enumerated() {
            try Task.checkCancellation()
            do {
                var scan = try load(revision)
                guard scan.id == revision.id, SnapshotRevision.stamp(scan) == revision.time, scan.canSync else {
                    throw SnapshotError.damaged
                }
                if offset > 0 {
                    scan.draft = true
                    scan.title += " · Recovered"
                }
                return Restore(scan: scan, recovered: offset > 0)
            } catch SnapshotError.damaged where allowEarlier {
                continue
            }
        }
        throw SnapshotError.damaged
    }
}

/// A snapshot carries visible images only. Original frames, lock keys,
/// local paths and signature templates never enter the backup.
struct ScanSnapshot: Codable, Sendable {
    static let imageLimit = 90_000_000
    static let fileLimit = 110_000_000
    let version: Int
    var scan: Scan
    var images: [Data]

    private struct Header: Decodable { let version: Int }

    static func read(_ url: URL, matching revision: SnapshotRevision) throws -> Self {
        let attrs = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize else {
            throw SnapshotError.unavailable
        }
        guard size <= fileLimit else { throw SnapshotError.tooLarge }
        let data = try Data(contentsOf: url)
        guard data.count == size else { throw SnapshotError.unavailable }
        let decoder = PropertyListDecoder()
        do {
            // Read the version first so a new schema is never mistaken for damaged data.
            guard try decoder.decode(Header.self, from: data).version == 1 else {
                throw SnapshotError.unsupportedVersion
            }
            let snapshot = try decoder.decode(Self.self, from: data)
            guard snapshot.scan.id == revision.id, SnapshotRevision.stamp(snapshot.scan) == revision.time else {
                throw SnapshotError.damaged
            }
            try snapshot.validate()
            return snapshot
        } catch is DecodingError {
            throw SnapshotError.damaged
        }
    }

    func validate() throws {
        guard version == 1 else { throw SnapshotError.unsupportedVersion }
        guard scan.canSync, scan.pages.count == images.count, Set(scan.pages.map(\.id)).count == images.count else {
            throw SnapshotError.damaged
        }
        var budget = Self.imageLimit
        for bytes in images {
            guard bytes.count <= budget else { throw SnapshotError.tooLarge }
            guard bytes.starts(with: [0xff, 0xd8]) else { throw SnapshotError.damaged }
            budget -= bytes.count
        }
    }
}

enum SnapshotPublication {
    // A provider may expose a partially copied file. Stage it beside its destination
    // under a name the history reader ignores, then move without replacing a revision.
    static func publish(_ bytes: Data, to destination: URL) throws {
        guard !bytes.isEmpty else { throw SnapshotError.damaged }
        guard bytes.count <= ScanSnapshot.fileLimit else { throw SnapshotError.tooLarge }
        try Task.checkCancellation()
        let stage = destination.deletingLastPathComponent().appendingPathComponent(
            "Pagefin-\(UUID().uuidString).partial")
        try bytes.write(to: stage, options: [.atomic, .completeFileProtection])
        defer { try? FileManager.default.removeItem(at: stage) }
        try verify(stage, against: bytes)
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: stage, to: destination)
    }

    static func verify(_ file: URL, against bytes: Data) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var cursor = bytes.startIndex
        while let block = try handle.read(upToCount: 256 * 1024), !block.isEmpty {
            try Task.checkCancellation()
            guard block.count <= bytes.endIndex - cursor,
                block.elementsEqual(bytes[cursor..<(cursor + block.count)])
            else { throw SnapshotError.unavailable }
            cursor += block.count
        }
        guard cursor == bytes.endIndex else { throw SnapshotError.unavailable }
    }
}

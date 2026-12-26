import Foundation

struct Archive: Sendable {
    let folder: URL
    private var catalog: URL { folder.appendingPathComponent("scans.json") }

    init(folder: URL) throws {
        self.folder = folder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func image(_ id: UUID, thumbnail: Bool = false) -> URL {
        folder.appendingPathComponent(id.uuidString + (thumbnail ? "-thumb.jpg" : ".jpg"))
    }

    func load() throws -> [Scan] {
        guard FileManager.default.fileExists(atPath: catalog.path) else { return [] }
        return try JSONDecoder().decode([Scan].self, from: Data(contentsOf: catalog))
    }

    // Publish the catalog only after the images it references exist.
    func save(_ scans: [Scan]) throws {
        let data = try JSONEncoder().encode(scans)
        try data.write(to: catalog, options: [.atomic, .completeFileProtection])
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
        for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        where file.pathExtension == "jpg" && !keep.contains(file.lastPathComponent) {
            try FileManager.default.removeItem(at: file)
        }
    }
}

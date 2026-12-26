import SwiftUI

@MainActor @Observable
final class Library {
    private(set) var scans: [Scan] = []
    private(set) var archive: Archive?
    var problem: String?

    init() {
        Format.expireOldCopies()
        do {
            var url = URL.applicationSupportDirectory.appendingPathComponent("Pagefin", isDirectory: true)
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                url = url.deletingLastPathComponent().appendingPathComponent("PagefinUITests", isDirectory: true)
                if ProcessInfo.processInfo.arguments.contains("-ResetUITests"),
                    FileManager.default.fileExists(atPath: url.path)
                {
                    try FileManager.default.removeItem(at: url)
                }
            }
            #endif
            let storage = try Archive(folder: url)
            scans = try storage.load()
            archive = storage
            try? storage.removeUnusedImages(in: scans)
        } catch {
            problem =
                "Couldn’t open the library. Your existing files have been left in place. \(error.localizedDescription)"
        }
    }

    func save(_ scan: Scan) throws {
        guard let archive else { throw ScannerError.storage }
        var updated = scan
        updated.modified = Date()
        let next = [updated] + scans.filter { $0.id != scan.id }
        try archive.save(next)
        scans = next
    }

    func delete(_ scan: Scan) {
        do {
            guard let archive else { throw ScannerError.storage }
            let next = scans.filter { $0.id != scan.id }
            try archive.save(next)
            scans = next
            try archive.removeUnusedImages(in: next)
        } catch { problem = error.localizedDescription }
    }
}

enum ScannerError: LocalizedError {
    case storage, unreadable, noText, locked, noMatch, tooLarge, camera
    var errorDescription: String? {
        switch self {
        case .storage: "Couldn’t open local storage. Check free space and unlock your iPhone."
        case .unreadable: "Couldn’t read a page. Try another PDF or image."
        case .noText: "No text found. Try a sharper image or enter text manually."
        case .locked: "Unlock the PDF in Files and import an unlocked copy."
        case .noMatch:
            "The PDF won’t fit at a readable quality. Choose a larger limit or export a smaller range of pages."
        case .tooLarge: "This document is too large to export in one file."
        case .camera: "Camera unavailable. Check camera access in Settings or import from Photos or Files."
        }
    }
}

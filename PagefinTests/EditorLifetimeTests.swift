import UIKit
import XCTest

@testable import Pagefin

#if DEBUG && targetEnvironment(simulator)
final class EditorLifetimeTests: XCTestCase {
    @MainActor private func waitUntil(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(15)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(condition())
    }

    @MainActor func testClosingAfterStagingAndReopeningCannotOverwriteNewerDraft() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(folder: folder)
        let archive = try XCTUnwrap(library.archive)
        let saved = try await Processor(archive: archive).stage(Processor.fixtureImage(1))
        let original = Scan(title: "Saved", pages: [saved])
        try library.save(original)
        library.editingID = original.id
        let old = Session(scan: original, store: library, archive: archive, route: .review, tool: nil)
        let gate = AsyncStream<Void>.makeStream()
        defer { gate.continuation.finish() }
        var staged: Sheet?
        old.work {
            let pending = try await old.processor.stage(Processor.fixtureImage(2))
            staged = pending
            for await _ in gate.stream { break }
            old.accept(pending)
            old.commit { $0.title = "Stale title" }
        }
        try await waitUntil { staged != nil || old.progress == nil }
        let pending = try XCTUnwrap(staged)
        let pendingFile = archive.image(pending.image)
        library.editingID = nil
        library.clean()
        XCTAssertTrue(FileManager.default.fileExists(atPath: pendingFile.path))
        library.editingID = original.id
        let current = Session(scan: original, store: library, archive: archive, route: .review, tool: nil)
        current.commit { $0.title = "Newer title" }
        gate.continuation.finish()
        try await waitUntil { old.progress == nil }
        XCTAssertThrowsError(try old.finish())
        old.unsaved = true
        XCTAssertThrowsError(try old.retrySaveDraft())
        XCTAssertEqual(old.document, original)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pendingFile.path))
        library.editingID = nil
        library.clean()
        XCTAssertFalse(FileManager.default.fileExists(atPath: pendingFile.path))
        let reopened = try XCTUnwrap(archive.load().first)
        XCTAssertEqual(reopened.title, "Newer title")
        XCTAssertEqual(reopened.pages, [saved])
        XCTAssertTrue(reopened.hasUnprocessedPages)
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(saved.image).path))
    }

    @MainActor func testLockRevokesInFlightEditEvenIfScanIsUnlockedAgainBeforeDismissal() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(folder: folder)
        let archive = try XCTUnwrap(library.archive)
        let staged = try await Processor(archive: archive).stage(Processor.fixtureImage(1))
        let scan = Scan(title: "Protected", pages: [staged])
        try library.save(scan)
        try await library.setPassword("synthetic-test", for: scan.id)
        let opened = try await library.verify("synthetic-test", for: scan.id, remove: false)
        XCTAssertTrue(opened)
        library.editingID = scan.id
        let session = Session(scan: scan, store: library, archive: archive, route: .review, tool: nil)
        library.lockAll()
        session.commit { _ in XCTFail("A locked editor applied a late change") }
        let reopened = try await library.verify("synthetic-test", for: scan.id, remove: false)
        XCTAssertTrue(reopened)
        session.commit { _ in XCTFail("Unlocking a scan revived its old editor") }
        XCTAssertThrowsError(try session.finish())
        XCTAssertEqual(try archive.load().first?.title, "Protected")
        XCTAssertTrue(library.syncable.isEmpty)
    }

    @MainActor func testClosedImportPreservesInboxAndDefersCleanupUntilBackupFinishes() async throws {
        let folder = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(folder: folder)
        let archive = try XCTUnwrap(library.archive)
        let incoming = folder.appendingPathComponent("sample.inbox", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        let file = incoming.appendingPathComponent("page.jpg")
        let bytes = try XCTUnwrap(Processor.fixtureImage(1).jpegData(compressionQuality: 0.9))
        try bytes.write(to: file)
        let scratch = archive.image(UUID())
        try bytes.write(to: scratch)
        let scan = Scan()
        library.editingID = scan.id
        let session = Session(scan: scan, store: library, archive: archive, route: .processing, tool: nil)
        library.beginBackup()
        session.importFiles([file], inbox: incoming)
        // Close before the import task can run on the main actor.
        library.editingID = nil
        library.clean()
        try await waitUntil { session.progress == nil }
        XCTAssertTrue(FileManager.default.fileExists(atPath: scratch.path))
        library.endBackup()
        XCTAssertFalse(FileManager.default.fileExists(atPath: scratch.path))
        XCTAssertEqual(try Data(contentsOf: file), bytes)
        XCTAssertTrue(try archive.load().isEmpty)
    }
}
#endif

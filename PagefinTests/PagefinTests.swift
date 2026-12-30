import XCTest

@testable import Pagefin

final class PagefinTests: XCTestCase {
    private func page(_ value: String) -> Sheet { Sheet(lines: [TextLine(value: value, box: .zero)]) }

    func testMissingPageInsertIgnoreAndMove() throws {
        var scan = Scan()
        let one = page("Receipt\nPage 1 of 3")
        let two = page("2 / 3")
        let three = page("3 of 3")
        scan.insert(one, at: 0)
        scan.insert(three, at: 1)
        XCTAssertEqual(scan.gap?.missing, 2)
        var ignored = scan
        ignored.ignoredGaps.insert(try XCTUnwrap(scan.gap).key)
        XCTAssertNil(ignored.gap)
        scan.insert(two, at: 1)
        XCTAssertNil(scan.gap)
        scan.move(two.id, to: three.id)
        XCTAssertEqual(scan.pages.map(\.id), [one.id, three.id, two.id])
        XCTAssertNil(scan.gap)
        XCTAssertEqual(scan.pageIssue?.kind, .order(2, 1))
        XCTAssertNil(Scan(pages: [page("3"), page("5")]).gap)
        XCTAssertNil(Scan(pages: [one, page("Page 3 of 4")]).gap)
    }

    func testRetakePreservesDiscussionAndUndoRespectsDeletedNotes() throws {
        let first = PageNote(author: "A", body: "Check subtotal")
        let added = PageNote(author: "B", body: "Check date")
        var original = page("Before")
        original.comments = [first]
        var scan = Scan(pages: [original])
        let candidate = page("After")
        var history = RetakeHistory()
        let change = RetakeEdit(current: original, incoming: candidate)
        XCTAssertEqual(history.apply(change, to: &scan), 0)
        XCTAssertEqual(scan.pages[0].comments, [first])
        scan.pages[0].comments = [added]
        let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertEqual(history.apply(undo, to: &scan), 0)
        XCTAssertEqual(scan.pages[0].image, original.image)
        XCTAssertEqual(scan.pages[0].comments, [added])
    }

    func testUndoRetakeCannotSilentlyDiscardLaterEdits() throws {
        let original = page("Before")
        var scan = Scan(pages: [original])
        var history = RetakeHistory()
        let change = RetakeEdit(current: original, incoming: page("After"))
        XCTAssertEqual(history.apply(change, to: &scan), 0)
        scan.pages[0].correction = "Reviewed text"
        scan.pages[0].tables = [TableData(rows: [["Total", "41.50"]])]
        let edited = scan
        let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertTrue(undo.needsConfirmation)
        XCTAssertNil(history.apply(undo, to: &scan))
        XCTAssertEqual(scan, edited)
        XCTAssertEqual(history.apply(undo, to: &scan, choice: .keepBoth), 0)
        XCTAssertEqual(scan.pages[0], original)
        XCTAssertEqual(scan.pages[1].text, edited.pages[0].text)
        XCTAssertEqual(scan.pages[1].tables, edited.pages[0].tables)
        XCTAssertNotEqual(scan.pages[0].id, scan.pages[1].id)
    }

    func testRetakeProtectsEditsAndSavedOriginalsBeforeReplacing() throws {
        let original = page("First reading")
        var candidate = page("Second reading")
        candidate.recognition = .automatic
        let edits: [(inout Sheet) -> Void] = [
            { $0.correction = "" },
            { $0.tables = [TableData(rows: [["1", "2"]])] },
            { $0.original = UUID() },
            { $0.beforeEdits = PageReading(original) },
            { $0.recognition = .handwriting },
        ]
        for edit in edits {
            var source = original
            edit(&source)
            var history = RetakeHistory()
            var scan = Scan(pages: [source])
            let change = RetakeEdit(current: source, incoming: candidate)
            XCTAssertTrue(change.needsConfirmation)
            XCTAssertNil(history.apply(change, to: &scan))
            XCTAssertEqual(scan.pages, [source])
            XCTAssertNil(history.undo(for: source))
            XCTAssertEqual(history.apply(change, to: &scan, choice: .replace), 0)
            XCTAssertEqual(scan.pages[0].text, candidate.text)
            XCTAssertNil(scan.pages[0].tables)
            XCTAssertNil(scan.pages[0].original)
            XCTAssertEqual(scan.pages[0].id, source.id)
            let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
            XCTAssertEqual(history.apply(undo, to: &scan), 0)
            XCTAssertEqual(scan.pages, [source])
            XCTAssertNil(history.apply(undo, to: &scan, choice: .replace))
        }
    }

    func testRetakeKeepsIndependentHistoryAcrossReorderingAndRepeatedShots() throws {
        let first = page("A")
        let second = page("B")
        var scan = Scan(pages: [first, second])
        var history = RetakeHistory()
        let a = RetakeEdit(current: first, incoming: page("A2"))
        let b = RetakeEdit(current: second, incoming: page("B2"))
        XCTAssertEqual(history.apply(a, to: &scan), 0)
        let a2 = scan.pages[0]
        let again = RetakeEdit(current: a2, incoming: page("A3"))
        XCTAssertEqual(history.apply(again, to: &scan), 0)
        let undoA = try XCTUnwrap(history.undo(for: scan.pages[0]))
        scan.move(first.id, to: second.id)
        XCTAssertEqual(history.apply(b, to: &scan), 0)
        XCTAssertEqual(history.apply(undoA, to: &scan), 1)
        XCTAssertEqual(scan.pages[1], a2)
        XCTAssertEqual(scan.pages[0].text, "B2")
        let undoB = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertEqual(history.apply(undoB, to: &scan), 0)
        let final = try XCTUnwrap(history.undo(for: scan.pages[1]))
        XCTAssertEqual(history.apply(final, to: &scan), 1)
        XCTAssertEqual(scan.pages, [second, first])
        XCTAssertNil(history.undo(for: first))
        XCTAssertNil(history.undo(for: second))
    }

    func testRetakeRefusesStaleConfirmationsAndRemovedTargets() throws {
        let source = page("A")
        var scan = Scan(pages: [source, page("B")])
        var history = RetakeHistory()
        let change = RetakeEdit(current: source, incoming: page("A2"))
        scan.pages[0].correction = "A corrected"
        for choice in [RetakeEdit.Choice.replace, .keepBoth, .automatic] {
            XCTAssertNil(history.apply(change, to: &scan, choice: choice))
        }
        XCTAssertEqual(scan.pages.map(\.text), ["A corrected", "B"])
        scan.pages[0] = source
        _ = history.apply(change, to: &scan)
        let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
        scan.pages[0].comments = [PageNote(author: "A", body: "Review")]
        XCTAssertNil(history.apply(undo, to: &scan, choice: .replace))
        let latest = try XCTUnwrap(history.undo(for: scan.pages[0]))
        scan.pages.removeFirst()
        XCTAssertNil(history.apply(latest, to: &scan, choice: .keepBoth))
        history.remove(source.id)
        XCTAssertNil(history.undo(for: latest.current))
        XCTAssertEqual(scan.pages.map(\.text), ["B"])
    }

    func testRetakeSeparatesImportedNotesAndKeepsNewRepliesOnEditedVersion() throws {
        let first = PageNote(author: "Reviewer", body: "Original note")
        let second = PageNote(author: "Other", body: "Imported note")
        let reply = PageNote(author: "Me", body: "Confirmed", replyTo: second.body)
        var original = page("Original")
        original.comments = [first]
        var next = page("Replacement")
        next.comments = [first, second]
        var scan = Scan(pages: [original])
        var history = RetakeHistory()
        let change = RetakeEdit(current: original, incoming: next)
        XCTAssertEqual(history.apply(change, to: &scan), 0)
        XCTAssertEqual(scan.pages[0].comments, [first, second])
        let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertTrue(undo.needsConfirmation)
        var discarded = scan
        var copy = history
        XCTAssertEqual(copy.apply(undo, to: &discarded, choice: .replace), 0)
        XCTAssertEqual(discarded.pages, [original])

        scan.pages[0].comments?.append(reply)
        let separate = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertEqual(history.apply(separate, to: &scan, choice: .keepBoth), 0)
        XCTAssertEqual(scan.pages[0], original)
        XCTAssertEqual(scan.pages[1].comments, [second, reply])
        XCTAssertEqual(scan.pages[1].image, next.image)
    }

    func testRetakeKeepsBothAcrossDraftRecoveryAndImageCleanup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        var original = page("Original")
        original.original = UUID()
        original.correction = "Corrected source"
        var retake = page("New image")
        retake.id = original.id
        var scan = Scan(pages: [original, page("End")])
        var history = RetakeHistory()
        let change = RetakeEdit(current: original, incoming: retake)
        XCTAssertEqual(history.apply(change, to: &scan, choice: .keepBoth), 1)
        XCTAssertEqual(scan.pages[0], original)
        XCTAssertEqual(scan.pages.map(\.text), ["Corrected source", "New image", "End"])
        XCTAssertNil(history.undo(for: scan.pages[1]))
        XCTAssertEqual(Set(scan.pages.map(\.id)).count, 3)
        let images = scan.pages.map(\.image) + [try XCTUnwrap(original.original)]
        for (i, id) in images.enumerated() { try Data([UInt8(i)]).write(to: archive.image(id)) }
        try archive.save([scan])
        let saved = try archive.load()
        XCTAssertEqual(saved, [scan])
        try archive.removeUnusedImages(in: saved)
        for (i, id) in images.enumerated() {
            XCTAssertEqual(try Data(contentsOf: archive.image(id)), Data([UInt8(i)]))
        }
    }

    func testUndoRetakeProtectsSignedImageAndAcceptsDismissedQualityWarnings() throws {
        let source = page("A")
        var retake = page("A2")
        retake.quality = [.shadow]
        var history = RetakeHistory()
        var scan = Scan(pages: [source])
        _ = history.apply(RetakeEdit(current: source, incoming: retake), to: &scan)
        scan.pages[0].quality = []
        XCTAssertFalse(try XCTUnwrap(history.undo(for: scan.pages[0])).needsConfirmation)
        let signedImage = UUID()
        scan.pages[0].image = signedImage
        scan.pages[0].original = retake.image
        let undo = try XCTUnwrap(history.undo(for: scan.pages[0]))
        XCTAssertNil(history.apply(undo, to: &scan))
        XCTAssertEqual(scan.pages[0].image, signedImage)
        XCTAssertEqual(history.apply(undo, to: &scan, choice: .keepBoth), 0)
        XCTAssertEqual(scan.pages[0], source)
        XCTAssertEqual(scan.pages[1].image, signedImage)
        XCTAssertEqual(scan.pages[1].original, retake.image)
    }

    func testRetakeUndoAndDraftRecovery() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = try Archive(folder: url)
        var scan = Scan()
        scan.insert(page("Marina Studio\n2026-06-18"), at: 0)
        XCTAssertEqual(scan.title, "Marina Studio · 2026-06-18")
        scan.pages[0].correction = "Fixed"
        let original = scan.pages[0]
        let previous = scan.replace(at: 0, with: page("New scan"))
        XCTAssertEqual(scan.pages[0].id, original.id)
        XCTAssertNotEqual(scan.pages[0].image, original.image)
        XCTAssertEqual(scan.pages[0].text, "New scan")
        _ = scan.replace(at: 0, with: previous)
        XCTAssertEqual(scan.pages[0], original)
        try store.save([scan])
        var restored = try XCTUnwrap(Archive(folder: url).load().first)
        XCTAssertTrue(restored.draft)
        XCTAssertEqual(scan, restored)
        restored.insert(page("Append"), at: 1)
        XCTAssertEqual(restored.id, scan.id)
        XCTAssertEqual(restored.title, scan.title)
        XCTAssertEqual(restored.pages.first?.text, "Fixed")
    }

    func testTiltedPaperBoundary() throws {
        let w = 240
        let h = 320
        var image = [UInt8](repeating: 65, count: w * h)
        XCTAssertNil(PaperEdges.detect(image, width: w, height: h))
        for y in 0..<h {
            for x in 0..<w {
                let u = Double(x) - 120
                let v = Double(y) - 160
                if abs(u - 0.048 * v) < 100 && abs(v + 0.048 * u) < 135 {
                    image[y * w + x] = ((y % 25) < 3 && x > 50 && x < 190) ? 0 : 250
                }
            }
        }
        let p = try XCTUnwrap(PaperEdges.detect(image, width: w, height: h))
        XCTAssertEqual(p[0].x, 0.057, accuracy: 0.012)
        XCTAssertEqual(p[0].y, 0.094, accuracy: 0.012)
        XCTAssertEqual(p[2].x, 0.944, accuracy: 0.012)
        XCTAssertEqual(p[2].y, 0.906, accuracy: 0.012)
    }

    func testQualityWarnings() {
        let white = [UInt8](repeating: 255, count: 64 * 64)
        XCTAssertEqual(QualityCheck.assess(white, width: 64, height: 64, lines: []), [.blank])
        var faded = white
        faded[100] = 220
        XCTAssertEqual(QualityCheck.assess(faded, width: 64, height: 64, lines: []), [.lowContrast])
        var dark = white
        for i in 0..<64 * 32 { dark[i] = 90 }
        let clipped = TextLine(value: "Cut off", box: CGRect(x: 0.001, y: 0.1, width: 0.4, height: 0.08))
        let issues = QualityCheck.assess(dark, width: 64, height: 64, lines: [clipped])
        XCTAssertTrue(issues.contains(.shadow))
        XCTAssertTrue(issues.contains(.clipped))
        var glare = [UInt8](repeating: 182, count: 4096)
        for y in 16..<24 { for x in 16..<24 { glare[64 * y + x] = 255 } }
        XCTAssertTrue(QualityCheck.assess(glare, width: 64, height: 64, lines: []).contains(.glare))
        let blur = (0..<4096).map { UInt8(abs($0 % 32 - 16) * 12) }
        XCTAssertTrue(QualityCheck.assess(blur, width: 64, height: 64, lines: []).contains(.blur))
    }

    func testTablesAndXLSX() throws {
        let lines = ["Item", "Cost", "Camera", "$50"].enumerated().map { i, value in
            TextLine(
                value: value, box: CGRect(x: i % 2 == 0 ? 0.1 : 0.6, y: i < 2 ? 0.7 : 0.5, width: 0.2, height: 0.05))
        }
        let table = try XCTUnwrap(TableData.aligned(lines.reversed()))
        XCTAssertEqual(table.rows, [["Item", "Cost"], ["Camera", "$50"]])
        XCTAssertEqual(Workbook.column(26), "AA")
        XCTAssertEqual(Workbook.column(16383), "XFD")
        let file = try Workbook.make(tables: [table, TableData(rows: [["=1+1", "x&y"]])])
        for text in ["xl/worksheets/sheet2.xml", "=1+1", "x&amp;y", "inlineStr"] {
            XCTAssertNotNil(file.range(of: Data(text.utf8)))
        }
        XCTAssertNil(file.range(of: Data("<f>".utf8)))
    }

    func testTitleSafetyAndNoIncidentalGaps() throws {
        XCTAssertTrue(Scan.suggestTitle(from: "", fallback: Date()).hasPrefix("Scan · "))
        XCTAssertEqual(Scan(title: "../Memo:ABC").filename, "-Memo-ABC")
        XCTAssertNil(Scan(pages: [page("12/03/2026"), page("14/03/2026")]).gap)
        XCTAssertNil(Scan(pages: [page("Page 1 of 3"), page("Page 5 of 6")]).gap)
        let xml = try WordDocument.make(pages: ["One & two", "Three"])
        XCTAssertNotNil(xml.range(of: Data("One &amp; two".utf8)))
        XCTAssertNotNil(xml.range(of: Data("<w:pageBreakBefore/>".utf8)))
    }

    func testArchiveMissingCatalogCannotTriggerEmptyCleanup() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let image = archive.image(UUID())
        try Data([42]).write(to: image)
        XCTAssertThrowsError(try archive.removeUnusedImages(in: archive.load()))
        XCTAssertEqual(try Data(contentsOf: image), Data([42]))
    }

    func testArchiveRestoresLatestCatalogAfterLossOrTruncation() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let catalog = root.appendingPathComponent("scans.json")
        var scan = Scan(pages: [page("Draft")])
        try archive.save([scan])
        scan.pages[0].correction = "Reviewed"
        try archive.save([scan])
        try FileManager.default.removeItem(at: catalog)
        XCTAssertEqual(try archive.load(), [scan])
        XCTAssertEqual(try JSONDecoder().decode([Scan].self, from: Data(contentsOf: catalog)), [scan])
        try Data("[".utf8).write(to: catalog)
        XCTAssertEqual(try archive.load(), [scan])
        try archive.save([])
        try FileManager.default.removeItem(at: catalog)
        XCTAssertEqual(try archive.load(), [])
    }

    func testArchiveCleanupOnlyDeletesOwnedImageFiles() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let foreign = root.appendingPathComponent("cover.jpg")
        let directory = archive.image(UUID())
        try Data([1]).write(to: foreign)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        try archive.removeUnusedImages(in: [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: foreign.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.path))
    }

    func testArchiveUpgradesLegacyCatalogAndRecoversCurrentFolderMembership() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let document = Scan(draft: false, pages: [page("Retain")])
        try JSONEncoder().encode([document]).write(to: root.appendingPathComponent("scans.json"))
        try Data([42]).write(to: archive.image(document.pages[0].image))
        let empty = [UUID: UUID]()
        let legacy = try archive.open(defaultIndex: empty)
        XCTAssertEqual(legacy.scans, [document])
        XCTAssertEqual(legacy.index, empty)

        let membership = [document.id: UUID()]
        try archive.storeIndex(membership)
        let index = root.appendingPathComponent("folders.json")
        try FileManager.default.removeItem(at: index)
        let restored = try archive.open(defaultIndex: empty)
        XCTAssertEqual(restored.index, membership)
        XCTAssertEqual(try JSONDecoder().decode([UUID: UUID].self, from: Data(contentsOf: index)), membership)

        try FileManager.default.removeItem(at: index)
        try FileManager.default.removeItem(at: index.appendingPathExtension("recovery"))
        XCTAssertThrowsError(try archive.open(defaultIndex: empty))
        XCTAssertFalse(FileManager.default.fileExists(atPath: index.path))
        XCTAssertEqual(try archive.load(), [document])
    }

    func testArchiveInterruptionsRepairCurrentRevisionAndRejectConflicts() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let catalog = root.appendingPathComponent("scans.json")
        let recovery = catalog.appendingPathExtension("recovery")
        let doc = Scan(pages: [page("Current")])
        try archive.save([doc])
        let current = try Data(contentsOf: catalog)
        // The app was killed between invalidating the old mirror and refreshing it.
        try Data().write(to: recovery)
        XCTAssertEqual(try archive.load(), [doc])
        XCTAssertEqual(try Data(contentsOf: recovery), current)
        // Valid JSON in both places but an ambiguous deletion. Neither should be overwritten.
        let empty = Data("[]".utf8)
        try empty.write(to: catalog)
        XCTAssertThrowsError(try archive.load())
        XCTAssertEqual(try Data(contentsOf: catalog), empty)
        XCTAssertEqual(try Data(contentsOf: recovery), current)
        try Data([0]).write(to: catalog)
        try Data([1]).write(to: recovery)
        XCTAssertThrowsError(try archive.load())
        XCTAssertEqual(try Data(contentsOf: catalog), Data([0]))
        XCTAssertEqual(try Data(contentsOf: recovery), Data([1]))
    }

    func testArchiveNewLibraryHandlesInterruptedStagingAndMissingRecords() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let empty = [String]()
        XCTAssertTrue(try archive.open(defaultIndex: empty).scans.isEmpty)
        let staged = archive.image(UUID(), thumbnail: true)
        try Data([42]).write(to: staged)
        try archive.removeUnusedImages(in: archive.open(defaultIndex: empty).scans)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staged.path))
        let catalog = root.appendingPathComponent("scans.json")
        try FileManager.default.removeItem(at: catalog)
        try FileManager.default.removeItem(at: catalog.appendingPathExtension("recovery"))
        XCTAssertThrowsError(try archive.open(defaultIndex: empty))
        XCTAssertFalse(FileManager.default.fileExists(atPath: catalog.path))
    }

    func testArchiveFailedCommitCannotRestoreAnObsoleteRevision() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let primary = root.appendingPathComponent("folders.json")
        let recovery = primary.appendingPathExtension("recovery")
        let empty = [String]()
        _ = try archive.open(defaultIndex: empty)
        try archive.storeIndex(["locked"])
        let original = try Data(contentsOf: primary)
        // An I/O error on the primary must not be mistaken for a missing record.
        try FileManager.default.removeItem(at: primary)
        try FileManager.default.createDirectory(at: primary, withIntermediateDirectories: false)
        XCTAssertThrowsError(try archive.open(defaultIndex: empty))
        XCTAssertEqual(try Data(contentsOf: recovery), original)
        XCTAssertThrowsError(try archive.storeIndex(empty))
        try FileManager.default.removeItem(at: primary)
        XCTAssertThrowsError(try archive.open(defaultIndex: empty))
        try original.write(to: primary)
        XCTAssertEqual(try archive.open(defaultIndex: empty).index, ["locked"])
        XCTAssertEqual(try Data(contentsOf: recovery), original)
    }

    func testArchiveStartupWithEveryPairOfDamagedOrMissingRecords() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = UUID()
        var sheet = page("Edited")
        sheet.original = original
        let doc = Scan(pages: [sheet], deletedAt: Date())
        let membership = [doc.id: UUID()]
        let empty = [UUID: UUID]()
        let names = ["scans.json", "scans.json.recovery", "folders.json", "folders.json.recovery"]
        // Each of four files is intact, missing or truncated. One intact copy of each pair is required.
        for scenario in 0..<81 {
            let folder = root.appendingPathComponent(String(scenario))
            let archive = try Archive(folder: folder)
            _ = try archive.open(defaultIndex: empty)
            try archive.save([doc])
            try archive.storeIndex(membership)
            let files = [
                archive.image(original), archive.image(sheet.image), archive.image(sheet.image, thumbnail: true),
            ]
            for file in files { try Data([42]).write(to: file) }
            let unreferenced = archive.image(UUID())
            try Data([7]).write(to: unreferenced)
            let states = [1, 3, 9, 27].map { (scenario / $0) % 3 }
            for (name, state) in zip(names, states) {
                let url = folder.appendingPathComponent(name)
                if state == 1 { try FileManager.default.removeItem(at: url) }
                if state == 2 { try Data("[".utf8).write(to: url) }
            }
            func restart() throws {
                let contents = try archive.open(defaultIndex: empty)
                XCTAssertEqual(contents.scans, [doc], "State \(states)")
                XCTAssertEqual(contents.index, membership, "State \(states)")
                try archive.removeUnusedImages(in: contents.scans)
            }
            let recoverable = states.prefix(2).contains(0) && states.suffix(2).contains(0)
            if recoverable {
                try restart()
                XCTAssertFalse(FileManager.default.fileExists(atPath: unreferenced.path))
            } else {
                XCTAssertThrowsError(try restart(), "State \(states)")
                XCTAssertEqual(try Data(contentsOf: unreferenced), Data([7]))
            }
            for file in files { XCTAssertEqual(try Data(contentsOf: file), Data([42]), "State \(states)") }
        }
    }

    func testArchiveCleanupAndDamagedCatalog() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let archive = try Archive(folder: url)
        let current = page("Source")
        let obsolete = page("Obsolete")
        for item in [current, obsolete] {
            for thumb in [true, false] { try Data([1]).write(to: archive.image(item.image, thumbnail: thumb)) }
        }
        try archive.removeUnusedImages(in: [Scan(pages: [current])])
        for thumb in [true, false] {
            XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(current.image, thumbnail: thumb).path))
            XCTAssertFalse(FileManager.default.fileExists(atPath: archive.image(obsolete.image, thumbnail: thumb).path))
        }
        try Data("not JSON".utf8).write(to: url.appendingPathComponent("scans.json"))
        XCTAssertThrowsError(try archive.load())
    }

    func testStackAuditAndCatalogMigration() throws {
        let stack = { (names: [String]) in Scan(pages: names.map(self.page)) }
        XCTAssertEqual(stack(["Page 2 of 3", "Page 3 of 3"]).gap?.after, -1)
        XCTAssertEqual(stack(["Page 1 of 4", "Page 2 of 4"]).gap?.end, 4)
        let range = stack(["Page 1 of 4", "Page 4 of 4"])
        XCTAssertEqual(range.gap?.missing, 2)
        XCTAssertEqual(range.gap?.end, 3)
        XCTAssertEqual(stack(["Page 1", "Page 2", "Page 2", "Page 3"]).pageIssue?.kind, .duplicate(1, 2))
        XCTAssertEqual(stack(["1", "3", "2"]).pageIssue?.kind, .order(2, 1))
        XCTAssertNil(stack(["3/12", "5/12"]).pageIssue)
        XCTAssertNil(stack(["Page 1", "Unnumbered", "Page 3"]).gap)
        XCTAssertNil(stack(["Page 1", "Page 2", "Page 3"]).pageIssue)
        XCTAssertEqual(stack(["INVOICE"]).category, .invoice)
        XCTAssertEqual(stack(["Sales tax and subtotal"]).category, .receipt)
        XCTAssertEqual(stack(["Rental Agreement"]).category, .contract)
        let previous = """
            {"id":"886C5CEE-D037-4D1C-8C99-ABB9F4585A55","title":"Old","modified":10,"draft":true,
            "pages":[{"id":"38C55822-AC47-491F-AC2A-75A72E2DC544","image":"E52458FB-E3D5-4C2F-B540-4713954B6B80","lines":[]}],"ignoredGaps":[]}
            """
        XCTAssertEqual(try JSONDecoder().decode(Scan.self, from: Data(previous.utf8)).pages.count, 1)
    }
}

extension PagefinTests {
    func testPaperAgainstUnevenLight() throws {
        let w = 384
        let h = 216
        var pixels = (0..<(w * h)).map { UInt8(60 + ($0 % w) / 3) }
        XCTAssertNil(PaperEdges.contour(pixels, width: w, height: h))
        for y in 35..<175 {
            for x in 140..<243 { pixels[y * w + x] = 15 }
        }
        XCTAssertNil(PaperEdges.contour(pixels, width: w, height: h), "A dark screen is not paper")
        for y in 35..<175 {
            for x in 140..<243 { pixels[y * w + x] = UInt8(204 + y / 7) }
        }
        let corners = try XCTUnwrap(PaperEdges.contour(pixels, width: w, height: h))
        XCTAssertEqual(corners[0].x, 140.0 / 384, accuracy: 0.02)
        XCTAssertEqual(corners[2].y, 175.0 / 216, accuracy: 0.02)
    }

    func testImportedPhotoEdgeSupport() {
        let corners = [
            CGPoint(x: 0.2, y: 0.15), CGPoint(x: 0.8, y: 0.15), CGPoint(x: 0.8, y: 0.85), CGPoint(x: 0.2, y: 0.85),
        ]
        var pixels = [UInt8](repeating: 218, count: 10000)
        func sides() -> Int { PaperEdges.supportedSides(corners, pixels: pixels, width: 100, height: 100) }
        XCTAssertEqual(sides(), 0)
        for y in 15..<85 {
            for x in 20..<80 { pixels[y * 100 + x] = 235 }
        }
        XCTAssertEqual(sides(), 4)
        for i in pixels.indices { pixels[i] = UInt8(130 + (i / 100) / 2 + (i % 100) / 3) }
        XCTAssertEqual(sides(), 0)
        XCTAssertNil(PaperEdges.detect(pixels, width: 100, height: 100))
    }

    func testDiagnosticsOptInRotationAndErasure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let log = Trace(folder: folder, limit: 180)
        log.record("private.off")
        var snapshot = await log.snapshot()
        XCTAssertTrue(snapshot.text.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        log.setEnabled(true)
        for i in 1...25 { log.record("test.metrics", ["sample": i]) }
        log.setEnabled(false)
        log.record("ignored")
        snapshot = await log.snapshot()
        XCTAssertFalse(snapshot.failed)
        XCTAssertLessThanOrEqual(snapshot.text.utf8.count, 360)
        XCTAssertTrue(snapshot.text.contains("sample=25"))
        XCTAssertFalse(snapshot.text.contains("sample=1\n"))
        XCTAssertFalse(snapshot.text.contains("ignored"))
        let next = Trace(folder: folder)
        let restored = await next.snapshot()
        XCTAssertEqual(restored.text, snapshot.text)
        let cleared = await next.snapshot(clear: true)
        XCTAssertFalse(cleared.failed)
        XCTAssertTrue(cleared.text.isEmpty)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }
}

extension PagefinTests {
    func testCropLoupeStaysOnScreenAndOutOfTheWay() {
        for size in [
            CGSize(width: 310, height: 400), CGSize(width: 342, height: 552),
            CGSize(width: 298, height: 270), CGSize(width: 330, height: 185),
        ] {
            for u in 0...10 {
                for v in 0...10 {
                    let touch = CGPoint(x: CGFloat(u) * size.width / 10, y: CGFloat(v) * size.height / 10)
                    let lens = Loupe(touch: touch, bounds: size)
                    let radius = lens.diameter / 2
                    XCTAssertGreaterThanOrEqual(lens.center.x, radius)
                    XCTAssertLessThanOrEqual(lens.center.x + radius, size.width)
                    XCTAssertGreaterThanOrEqual(lens.center.y, radius)
                    XCTAssertLessThanOrEqual(lens.center.y + radius, size.height)
                    XCTAssertGreaterThanOrEqual(hypot(lens.center.x - touch.x, lens.center.y - touch.y) - radius, 40)
                }
            }
        }
    }
}

extension PagefinTests {
    func testToolDescriptionsAndSources() {
        let tools = Tool.allCases
        XCTAssertEqual(Set(tools.map(\.id)).count, tools.count)
        XCTAssertEqual(Set(tools.map(\.heading)).count, tools.count)
        for tool in tools {
            XCTAssertFalse(tool.detail.isEmpty)
            XCTAssertFalse(tool.purpose.isEmpty)
            XCTAssertEqual(tool.pdfOnly, tool == .compress || tool == .images)
        }
        XCTAssertTrue(Tool.images.purpose.contains("JPEG"))
        XCTAssertTrue(Tool.images.purpose.contains("PNG"))
        XCTAssertTrue(Tool.handwriting.purpose.contains("ink"))
    }
}

extension PagefinTests {
    private var outline: LiveFrame {
        LiveFrame(
            corners: [
                CGPoint(x: 0.12, y: 0.2), CGPoint(x: 0.88, y: 0.2),
                CGPoint(x: 0.88, y: 0.8), CGPoint(x: 0.12, y: 0.8),
            ],
            mode: 1, edgeScore: 73, light: 180, sharpness: 330, detail: 65)
    }

    func testClearCardNeedsThreeIndependentChecksAndStableLightForTwoTenths() {
        var card = LiveFrame(
            corners: [
                CGPoint(x: 0.1, y: 0.36), CGPoint(x: 0.9, y: 0.36),
                CGPoint(x: 0.9, y: 0.64), CGPoint(x: 0.1, y: 0.64),
            ],
            mode: 1, edgeScore: 65, light: 180, sharpness: 400, detail: 90, ink: 40, verifiedBorder: true)
        XCTAssertTrue(card.clearCard)
        func captures(middle: LiveFrame, step: Double = 0.125, enabled: Bool = true) -> Bool {
            var shutter = LiveShutter()
            XCTAssertFalse(shutter.update(card, at: 0, auto: true, allowEarlyCard: enabled))
            XCTAssertFalse(shutter.update(middle, at: step, auto: true, allowEarlyCard: enabled))
            return shutter.update(card, at: step * 2, auto: true, allowEarlyCard: enabled)
        }
        XCTAssertTrue(captures(middle: card))
        XCTAssertFalse(captures(middle: card, step: 0.075))
        XCTAssertFalse(captures(middle: card, enabled: false))
        var changed = card
        changed.light += 25
        XCTAssertFalse(captures(middle: changed))
        changed = card
        changed.verifiedBorder = false
        XCTAssertFalse(captures(middle: changed))
        changed = card
        changed.glare = true
        XCTAssertFalse(captures(middle: changed))
        card.highlights = 60
        XCTAssertFalse(captures(middle: card))
    }

    func testOccludedCardNeverCropsAtAnInnerPortrait() {
        var card = LiveFrame(
            corners: [
                CGPoint(x: 0.18, y: 0.33), CGPoint(x: 0.95, y: 0.33),
                CGPoint(x: 0.92, y: 0.62), CGPoint(x: 0.18, y: 0.62),
            ],
            mode: 1, edgeScore: 65, light: 165, sharpness: 817, detail: 102, ink: 88)
        XCTAssertTrue(card.trusted)
        var shutter = LiveShutter()
        for i in 0..<3 { XCTAssertFalse(shutter.update(card, at: Double(i) / 8, auto: true)) }
        card.extendedEdge = true
        XCTAssertFalse(card.trusted)
        XCTAssertEqual(card.problem, .back)
        for i in 3..<9 { XCTAssertFalse(shutter.update(card, at: Double(i) / 8, auto: true)) }
        card.extendedEdge = false
        for i in 9..<12 { XCTAssertFalse(shutter.update(card, at: Double(i) / 8, auto: true)) }
        XCTAssertTrue(shutter.update(card, at: 1.5, auto: true))
    }

    func testRecheckedSheetBordersStillRequirePrintAndFourStableObservations() {
        var frame = outline
        frame.edgeScore = 48
        frame.ink = 30
        XCTAssertEqual(frame.problem, .contrast)
        for source in [1, 2] {
            frame.mode = source
            XCTAssertEqual(frame.problem, .contrast)
            frame.verifiedBorder = source == 1
            frame.quietMargin = source == 2
            var shutter = LiveShutter()
            XCTAssertNil(frame.problem)
            for i in 0..<3 {
                XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true))
            }
            var weak = frame
            weak.ink = 5
            XCTAssertEqual(weak.problem, .contrast)
            XCTAssertFalse(shutter.update(weak, at: 0.375, auto: true))
            for i in 4..<8 {
                XCTAssertEqual(shutter.update(frame, at: Double(i) / 8, auto: true), i == 7)
            }
            weak = frame
            weak.mode = 3
            XCTAssertEqual(weak.problem, .contrast)
            weak = frame
            weak.glare = true
            XCTAssertEqual(weak.problem, .reflection)
            weak = frame
            weak.corners[0].x = 0.001
            XCTAssertEqual(weak.problem, .back)
        }
        frame.corners[2].y = 0.64
        frame.corners[3].y = 0.64
        XCTAssertEqual(frame.problem, .contrast)
    }

    func testShutterRequiresStablePageAndRemoval() {
        var shutter = LiveShutter()
        for i in 0..<4 {
            XCTAssertEqual(shutter.update(outline, at: Double(i) / 8, auto: true), i == 3)
        }
        XCTAssertEqual(shutter.steadyMS, 375)
        shutter.saved()
        for i in 4..<20 {
            // A momentary loss of detection must not duplicate the page.
            let frame = (6...10).contains(i) ? LiveFrame() : outline
            XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true))
        }
        for i in 0..<16 {
            XCTAssertFalse(shutter.update(LiveFrame(light: 150, detail: 22), at: 2.5 + Double(i) / 100, auto: true))
        }
        XCTAssertEqual(shutter.guide, .turn)
        for i in 20..<28 { XCTAssertFalse(shutter.update(LiveFrame(), at: Double(i) / 8, auto: true)) }
        for i in 28..<32 {
            XCTAssertEqual(shutter.update(outline, at: Double(i) / 8, auto: true), i == 31)
        }
    }

    func testShutterRejectsGlareBlurWeakEdgesAndJumps() {
        var shutter = LiveShutter()
        for i in 0..<16 {
            var frame = outline
            if i.isMultiple(of: 2) { frame.corners[1].x -= 0.055 }
            XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true))
        }
        for reason in [LiveShutter.Guide.dark, .focus, .reflection, .angle, .contrast, .back, .searching] {
            var frame = outline
            switch reason {
            case .dark: frame.light = 24
            case .focus: frame.sharpness = 60
            case .reflection: frame.glare = true
            case .angle: frame.skew = 155
            case .contrast: frame.edgeScore = 44
            case .back: frame.corners[0].x = 0.002
            default: frame.mode = 0
            }
            for i in 0..<6 { XCTAssertFalse(shutter.update(frame, at: 3 + Double(i) / 8, auto: true)) }
            XCTAssertEqual(shutter.guide, reason)
        }
        XCTAssertEqual(outline.vertices["trX"], 880)
        XCTAssertEqual(outline.vertices.count, 8)
        for i in 0..<10 { XCTAssertFalse(shutter.update(outline, at: 5 + Double(i) / 8, auto: false)) }
        XCTAssertEqual(shutter.guide, .ready)
        XCTAssertFalse(shutter.update(outline, at: 12, auto: true))
    }
}

extension PagefinTests {
    func testAutomaticFilingNeedsReliableKeywordEvidence() {
        let favorite = ExportFavorite(name: "Tax", bookmark: Data([1]), keywords: "Tax", automatic: true)
        var invoice = page("Tax receipt")
        invoice.recognition = .automatic
        func route() -> ExportFavorite? {
            let matches = ExportFavorite.matching([favorite], pages: [invoice])
            XCTAssertEqual(matches, [favorite], "Weak matches should remain available for manual review")
            return ExportFavorite.automaticDestination(matches, scan: Scan(pages: [invoice]))
        }
        invoice.lines[0].confidence = 0.49
        XCTAssertNil(route())
        invoice.lines[0].confidence = 0.92
        invoice.lines[0].uncertainWords = ["Tax"]
        XCTAssertNil(route())
        invoice.lines[0].uncertainWords = nil
        invoice.lines[0].alternatives = ["Fax receipt"]
        XCTAssertNil(route())
        invoice.lines[0].alternatives = ["Tax report"]
        XCTAssertEqual(route(), favorite)
    }

    func testAutomaticFilingSeparatesIndependentlyImportedFiles() {
        let favorite = ExportFavorite(name: "Tax", bookmark: Data([1]), keywords: "Tax", automatic: true)
        var invoice = page("Tax receipt")
        invoice.recognition = .automatic
        var letter = page("Private letter")
        letter.recognition = .automatic
        let scan = Scan(pages: [invoice, letter])
        let matches = ExportFavorite.matching([favorite], pages: scan.pages)
        XCTAssertEqual(matches, [favorite])
        XCTAssertNil(ExportFavorite.automaticDestination(matches, scan: scan, sourcePageCounts: [1, 1]))
        XCTAssertEqual(ExportFavorite.automaticDestination(matches, scan: scan, sourcePageCounts: [2]), favorite)
    }

    func testAutomaticFilingChecksEverySourceWithoutSplittingPDFs() {
        let favorite = ExportFavorite(
            name: "Business", bookmark: Data([1]), keywords: "Café, income statement", automatic: true)
        let pages = ["CAFE", "Details", "Appendix", "Income\nStatement", "Private letter"].map {
            Sheet(lines: [TextLine(value: $0, box: .zero)], recognition: .embedded)
        }
        var scan = Scan(pages: pages)
        func route(_ counts: [Int]) -> ExportFavorite? {
            ExportFavorite.automaticDestination([favorite], scan: scan, sourcePageCounts: counts)
        }
        XCTAssertEqual(route([2, 3]), favorite)
        XCTAssertNil(route([2, 2, 1]))
        XCTAssertNil(route([2, 1, 2]))
        XCTAssertNil(route([1, 1, 1, 1, 1]))
        scan.pages[2].lines[0].value = "Café"
        XCTAssertEqual(route([2, 1, 2]), favorite)
        scan.pages[2].lines[0].confidence = 0.5
        XCTAssertNil(route([2, 1, 2]))
        // A clear occurrence elsewhere in the same PDF still counts.
        XCTAssertEqual(route([2, 3]), favorite)
        for invalid in [[], [0, 5], [-1, 6], [4], [5, 1], [1, Int.max]] {
            XCTAssertNil(route(invalid))
        }
    }

    func testAutomaticFilingNeverBuildsPhrasesAcrossDoubtfulWordsOrPages() {
        let favorite = ExportFavorite(
            name: "Reports", bookmark: Data([1]), keywords: "Income statement, !!!", automatic: true)
        var scan = Scan(pages: [
            Sheet(
                lines: [
                    TextLine(value: "Income", box: .zero, confidence: 0.65),
                    TextLine(value: "estimate", box: .zero, confidence: 0.3),
                    TextLine(value: "Statement", box: .zero, confidence: 1),
                ], recognition: .automatic)
        ])
        func route() -> ExportFavorite? { ExportFavorite.automaticDestination([favorite], scan: scan) }
        XCTAssertNil(route())
        scan.pages[0].lines.remove(at: 1)
        XCTAssertEqual(route(), favorite)
        scan.pages[0].lines[1].uncertainWords = ["statement."]
        XCTAssertNil(route())
        scan.pages[0].lines[1].uncertainWords = nil
        scan.pages[0].lines[1].alternatives = ["Annual statement"]
        XCTAssertNil(route())
        scan.pages[0].correction = "INCOME — Statement"
        XCTAssertEqual(route(), favorite)
        scan.pages[0].correction = "Income"
        scan.pages.append(Sheet(lines: [TextLine(value: "Statement", box: .zero)], recognition: .embedded))
        XCTAssertNil(route())
        scan.pages[0].correction = "Income statements"
        XCTAssertNil(route())
    }

    func testFavoritesMatchCompletePhrasesAndKeepAmbiguousMatches() throws {
        let tax = ExportFavorite(name: "Taxes", keywords: "tax, income statement", automatic: true)
        let travel = ExportFavorite(name: "Travel", keywords: "cafe, train", automatic: true)
        let list = [tax, travel]
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("Taxi, training")]), [])
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("INCOME\nStatement")]), [tax])
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("Café"), page("Tax")]), list)
        XCTAssertEqual(ExportFavorite.matching(list, pages: [page("income"), page("statement")]), [])
        let preset = ExportFavorite(name: "Studio", naming: .merchant)
        let filename = preset.filename(for: Scan(pages: [page("Receipt\nMarina/Studio")]))
        XCTAssertTrue(filename.contains("Marina"))
        XCTAssertFalse(filename.contains("/"))
        XCTAssertEqual(try JSONDecoder().decode(ExportFavorite.self, from: JSONEncoder().encode(preset)), preset)
    }

    func testAutomaticFilingRequiresOneApprovedFolderAndReadablePages() {
        var favorite = ExportFavorite(name: "Tax", bookmark: Data([1]), keywords: "Tax", automatic: true)
        var invoice = page("Tax receipt")
        invoice.recognition = .automatic
        var scan = Scan(pages: [invoice])
        func route() -> ExportFavorite? { ExportFavorite.automaticDestination([favorite], scan: scan) }
        XCTAssertEqual(route(), favorite)
        XCTAssertNil(ExportFavorite.automaticDestination([favorite, favorite], scan: scan))
        favorite.automatic = false
        XCTAssertNil(route())
        favorite.automatic = true
        favorite.bookmark = nil
        XCTAssertNil(route())
        favorite.bookmark = Data([2])
        var second = page("Account summary")
        second.recognition = .failed
        scan.pages.append(second)
        XCTAssertNil(route())
        scan.pages[1].recognition = .automatic
        scan.pages[1].awaitingOCR = true
        XCTAssertNil(route())
        scan.pages[1].awaitingOCR = nil
        scan.pages[1].quality = [.clipped]
        XCTAssertNil(route())
        scan.pages[1].quality = []
        XCTAssertEqual(route(), favorite)
        scan.pages[1].recognition = .empty
        XCTAssertNil(route())
    }

    func testFilingRollsBackFailedBatchesAndKeepsExistingFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = dir.appendingPathComponent("Filed")
        let file = dir.appendingPathComponent("Invoice.pdf")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data([1]).write(to: file)
        let saved = try XCTUnwrap(ExportFavorite.copy([file], into: folder).first)
        try Data([2]).write(to: file)
        XCTAssertThrowsError(try ExportFavorite.copy([file, dir.appendingPathComponent("Missing")], into: folder))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["Invoice.pdf"])
        let copy = try XCTUnwrap(ExportFavorite.copy([file], into: folder).first)
        XCTAssertEqual(copy.lastPathComponent, "Invoice 2.pdf")
        XCTAssertEqual(try Data(contentsOf: saved), Data([1]))
        XCTAssertEqual(try Data(contentsOf: copy), Data([2]))
    }
}

extension PagefinTests {
    func testSplitKeepsSelectionOrderAndRejectsMistakes() throws {
        let doc = Scan(title: "Mixed", pages: [page("one"), page("two"), page("three"), page("four")])
        let selection = try XCTUnwrap(doc.extracted("4, 1–2", separate: false).first)
        XCTAssertEqual(selection.pages.map(\.text), ["four", "one", "two"])
        XCTAssertNotEqual(selection.pages[0].id, doc.pages[3].id)
        XCTAssertEqual(try doc.extracted("", separate: true).count, 4)
        for invalid in ["0", "1-9", "1,1", "2,,3", "-1", "1-2,2", "3-1", "1-2-3"] {
            XCTAssertThrowsError(try doc.extracted(invalid, separate: true))
        }
    }
    func testScanSearchPrefersFirstCurrentPageAndFallsBackToMetadata() throws {
        var corrected = page("Obsolete OCR")
        corrected.correction = "West Pier 42"
        let document = Scan(title: "West Pier", pages: [page("Notes"), corrected, page("West Pier")])
        var tagged = Scan(title: "Other", pages: [page("Details")])
        tagged.tags = ["West Pier"]
        let unrelated = Scan(title: "Unrelated", pages: [page("East dock")])
        let visible = [document, tagged, unrelated]
        let search = ScanSearch("  WEST pier\n", visible: visible)
        let matches = try search.find(in: visible)
        XCTAssertEqual(matches[document.id], ScanSearch.Match(term: "WEST pier", page: 1))
        XCTAssertEqual(matches[tagged.id], ScanSearch.Match(term: "WEST pier", page: nil))
        XCTAssertNil(matches[unrelated.id])
        XCTAssertTrue(try ScanSearch("obsolete", visible: visible).find(in: visible).isEmpty)
        XCTAssertTrue(try ScanSearch("   ", visible: visible).find(in: visible).isEmpty)
    }

    func testScanSearchInvalidatesWhenVisibilityOrPageContentChanges() throws {
        var document = Scan(title: "Signed", pages: [page("West Pier")])
        let search = ScanSearch("west", visible: [document])
        XCTAssertNotNil(try search.find(in: [document])[document.id])
        let locked = ScanSearch("west", visible: [])
        XCTAssertNotEqual(search, locked)
        XCTAssertTrue(try locked.find(in: []).isEmpty)
        document.pages[0].correction = "East dock"
        document.modified.addTimeInterval(1)
        let updated = ScanSearch("west", visible: [document])
        XCTAssertNotEqual(search, updated)
        XCTAssertTrue(try updated.find(in: [document]).isEmpty)
    }

    func testSmartFoldersAndTags() {
        var a = page("Union Station")
        a.signature = "image1"
        var b = page("Invoice")
        b.signature = "image2"
        var first = Scan(pages: [a, b])
        first.tags = Scan.tags(from: " Auto ,auto, 2026, ")
        let second = Scan(pages: [a, b])
        let third = Scan(pages: [b, a])
        XCTAssertEqual(first.tags, ["Auto", "2026"])
        XCTAssertTrue(first.matches("AUTO"))
        XCTAssertTrue(first.matches("station"))
        XCTAssertEqual(SmartGroup.duplicateIDs([first, second, third]), [first.id, second.id])
    }
    func testReceiptPreservesPrintedAmounts() {
        let details = ReceiptDetails(
            "Marina Cafe\nReceipt\n2026-09-11\nSubtotal  $12.00\nSales Tax  $1.20\nTotal $13.20")
        XCTAssertEqual(details.merchant, "Marina Cafe")
        XCTAssertEqual(details.date, "2026-09-11")
        XCTAssertEqual(details.subtotal, "$12.00")
        XCTAssertEqual(details.tax, "$1.20")
        XCTAssertEqual(details.total, "$13.20")
        XCTAssertNil(ReceiptDetails("Subtotal 42.00").total)
    }
    func testSeparatedReceiptLabelsAndFalseTotals() {
        let receipt = ReceiptDetails(
            "West Pier\nSubtotal\n1.020,00 €\nVAT 20%\n204,00 €\nGratuity 6,00 €\nGrand total:\nEUR 1.230,00\nTotal savings 3,00\nTotal items 18"
        )
        XCTAssertEqual(receipt.subtotal, "1.020,00 €")
        XCTAssertEqual(receipt.tax, "204,00 €")
        XCTAssertEqual(receipt.tip, "6,00 €")
        XCTAssertEqual(receipt.total, "EUR 1.230,00")
        XCTAssertNil(ReceiptDetails("Tax ID 1234567\nTotal discounts 200").tax)
        XCTAssertNil(ReceiptDetails("Total points 200\nTotal items 4").total)
        let copied = ReceiptDetails("=SUM(1,2)\nTotal $14.00").table
        XCTAssertTrue(copied.contains("\n'=SUM(1,2)\t"))
    }
    func testBookModeKeepsTheSavedPrintUntilTheNextSuccessfulShot() {
        let original = (0..<384).map { $0.isMultiple(of: 3) ? 6 : 56 }
        let other = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: original)
        var shutter = LiveShutter()
        shutter.saved()
        var time = 0.0
        func step(_ page: [Int]?, auto: Bool = true) -> Bool {
            time += 0.125
            return shutter.update(
                page == nil ? LiveFrame() : outline, at: time, auto: auto, turn: &turn, printGrid: page)
        }
        for frames in 4...6 {
            for _ in 0..<2 { XCTAssertFalse(step(nil)) }
            for _ in 0..<frames { XCTAssertFalse(step(other)) }
            XCTAssertTrue(turn.ready)
            XCTAssertEqual(shutter.guide, .steady)
            for _ in 0..<9 { XCTAssertFalse(step(original)) }
            XCTAssertEqual(shutter.guide, .turn)
            XCTAssertFalse(turn.ready)
            XCTAssertEqual(turn.reference, original)
        }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        XCTAssertFalse(step(other, auto: false))
        for _ in 0..<8 { XCTAssertFalse(step(other)) }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        time += 2
        for _ in 0..<8 { XCTAssertFalse(step(other)) }
        for _ in 0..<2 { XCTAssertFalse(step(nil)) }
        for _ in 0..<6 { XCTAssertFalse(step(other)) }
        XCTAssertTrue(step(other))
        XCTAssertEqual(turn.reference, original)
        // No saved() call. Simulate a failed write followed by the old page.
        for _ in 0..<6 { XCTAssertFalse(step(original)) }
        XCTAssertEqual(shutter.guide, .turn)
    }

    func testBookPrintHandlesPaddedCameraRowsAndInvalidInput() {
        let width = 160
        let height = 240
        let stride = width * 4 + 64
        var padded = [UInt8](repeating: 220, count: height * stride)
        var packed = [UInt8](repeating: 220, count: height * width * 4)
        for y in Swift.stride(from: 0, to: height, by: 20) {
            for x in 0..<width {
                padded[(y + 1) * stride + x * 4 + 1] = 40
                packed[((y + 1) * width + x) * 4 + 1] = 40
            }
        }
        let corners = [CGPoint.zero, CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1)]
        func sample(_ pixels: [UInt8], _ rowBytes: Int, _ q: [CGPoint]) -> [Int] {
            pixels.withUnsafeBytes { BookPrint.sample($0, width: width, height: height, stride: rowBytes, corners: q) }
        }
        let grid = sample(packed, width * 4, corners)
        XCTAssertEqual(grid.count, 384)
        XCTAssertEqual(grid.max(), 60)
        XCTAssertEqual(grid.min(), 0)
        XCTAssertEqual(sample(padded, stride, corners), grid)
        XCTAssertTrue(sample(Array(padded.dropLast()), stride, corners).isEmpty)
        XCTAssertTrue(sample(packed, width * 4 - 1, corners).isEmpty)
        XCTAssertTrue(sample(packed, width * 4, []).isEmpty)
        var bad = corners
        bad[1].x = .nan
        XCTAssertTrue(sample(packed, width * 4, bad).isEmpty)
    }

    func testBookPrintKeepsRowsAlignedWhenTheTopEdgeIsFartherAway() {
        let width = 160
        let height = 960
        let corners = [
            CGPoint(x: 0.25, y: 0), CGPoint(x: 0.75, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0, y: 1),
        ]
        // The far edge is half as wide as the near edge. Horizontal rules
        // equally spaced on paper appear at v / (2 - v) on the camera.
        var pixels = [UInt8](repeating: 220, count: height * width * 4)
        for row in Swift.stride(from: 0, to: 24, by: 2) {
            let v = (Double(row) + 0.5) / 24
            let center = Int(v / (2 - v) * Double(height))
            for y in (center - 1)...(center + 1) {
                for x in 0..<width { pixels[(y * width + x) * 4 + 1] = 40 }
            }
        }
        func sample(_ q: [CGPoint]) -> [Int] {
            pixels.withUnsafeBytes {
                BookPrint.sample($0, width: width, height: height, stride: width * 4, corners: q)
            }
        }
        let grid = sample(corners)
        XCTAssertEqual(grid.count, 384)
        XCTAssertTrue(
            grid.enumerated().allSatisfy { i, value in
                value == ((i / 16).isMultiple(of: 2) ? 60 : 0)
            })
        XCTAssertTrue(sample(Array(repeating: .zero, count: 4)).isEmpty)
        XCTAssertTrue(sample([corners[0], corners[2], corners[1], corners[3]]).isEmpty)
    }

    func testBookModeAcceptsDistinctSparsePagesAfterACompleteTurn() {
        // Two lightly printed pages, each occupying one sixteenth of the
        // grid, with no overlapping text. A few changed cells alone still
        // cannot arm the shutter.
        let left = (0..<384).map { $0 % 16 == 2 ? 55 : 4 }
        let right = (0..<384).map { $0 % 16 == 13 ? 55 : 4 }
        var turn = PageTurn(reference: left)
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(right, disrupted: false)) }
        XCTAssertTrue(turn.update(right, disrupted: false))

        var edited = left
        for i in 0..<16 { edited[i] = 55 }
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<8 { XCTAssertFalse(turn.update(edited, disrupted: false)) }
        XCTAssertFalse(turn.ready)
    }

    func testBookModeRejectsReframedPrintAfterLosingTheOutline() {
        func pattern(_ dx: Int, _ dy: Int) -> [Int] {
            var cells = [Int](repeating: 2, count: 16 * 24)
            for y in 2...21 {
                for x in 1...14 where (x * 7 + y * 11 + x * y) % 13 < 5 {
                    cells[(y + dy) * 16 + x + dx] = dx == 0 && dy == 0 ? 60 : 48
                }
            }
            return cells
        }
        for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, -1), (-1, 1)] {
            var turn = PageTurn(reference: pattern(0, 0))
            for _ in 0..<3 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
            for _ in 0..<8 { XCTAssertFalse(turn.update(pattern(dx, dy), disrupted: false)) }
        }
    }

    func testSamePrintWithShiftAndExposureVariationCannotTriggerATurn() {
        var original = [Int]()
        var shifted = [Int](repeating: 0, count: 16 * 24)
        for y in 0..<24 {
            for x in 0..<16 {
                let block = (2...12).contains(x) && y % 8 < 6 ? 29 : 3
                let first = (7 * x + 11 * y + x * y) % 19 - 9
                let second = (11 * x + 7 * y + x * y) % 19 - 9
                original.append(max(0, block + 3 * first))
                shifted[((y + 1) % 24) * 16 + x] = max(0, block + first + 3 * second)
            }
        }
        XCTAssertFalse(BookPrint.changed(from: original, to: shifted, forPageTurn: true))
        XCTAssertFalse(FrameChoice.matchesPrint(original, shifted))
        var turn = PageTurn(reference: original)
        for _ in 0..<3 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<8 { XCTAssertFalse(turn.update(shifted, disrupted: false)) }
        XCTAssertFalse(turn.ready)
    }

    func testBookModeRejectsTransientDisruptionsAndSamePrint() {
        let a = (0..<384).map { $0.isMultiple(of: 3) ? 6 : 56 }
        let b = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: a)
        for _ in 0..<5 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<7 { XCTAssertFalse(turn.update(a, disrupted: false)) }
        // The old page returned, so a new interruption is required.
        for _ in 0..<5 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        for _ in 0..<2 { XCTAssertFalse(turn.update(nil, disrupted: true)) }
        for _ in 0..<3 { XCTAssertFalse(turn.update(b, disrupted: false)) }
        XCTAssertTrue(turn.update(b, disrupted: false))
        XCTAssertFalse(turn.update(b, disrupted: false))
    }
    func testBookModeGuardsAgainstExposureAndLongBlankInterruptions() {
        let page = (0..<384).map { $0.isMultiple(of: 4) ? 6 : 56 }
        let darker = page.map { $0 / 2 }
        let next = (0..<384).map { $0.isMultiple(of: 7) ? 54 : 3 }
        var turn = PageTurn(reference: page)
        var shutter = LiveShutter()
        shutter.saved()
        for i in 1...20 {
            XCTAssertFalse(shutter.update(LiveFrame(), at: Double(i) / 10, auto: true, waitForNewPrint: true))
            XCTAssertEqual(shutter.guide, .turn)
            XCTAssertFalse(turn.update(nil, disrupted: true))
        }
        for _ in 1...7 { XCTAssertFalse(turn.update(darker, disrupted: false)) }
        for _ in 1...4 {
            XCTAssertFalse(turn.update(nil, disrupted: true))
            XCTAssertFalse(turn.update(next, disrupted: false))
        }
        for _ in 1...5 { XCTAssertFalse(turn.update(next, disrupted: false)) }
    }
    func testAutoCaptureDefersSmallOffAxisAndAmbiguousLandscapeRegions() {
        func frame(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> LiveFrame {
            LiveFrame(
                corners: [
                    CGPoint(x: x, y: y), CGPoint(x: x + w, y: y), CGPoint(x: x + w, y: y + h), CGPoint(x: x, y: y + h),
                ],
                mode: 1, edgeScore: 65, light: 160, sharpness: 140, detail: 120)
        }
        let offAxis = frame(0.07, 0.30, 0.46, 0.4)
        XCTAssertFalse(offAxis.trusted)
        XCTAssertEqual(offAxis.problem, .center)
        var printedPanel = offAxis
        printedPanel.verifiedBorder = true
        XCTAssertEqual(printedPanel.problem, .center)
        var cardAboveCenter = frame(0.12, 0.10, 0.76, 0.24)
        XCTAssertEqual(cardAboveCenter.problem, .center)
        cardAboveCenter.verifiedBorder = true
        XCTAssertNil(cardAboveCenter.problem)
        XCTAssertTrue(frame(0.27, 0.30, 0.46, 0.4).trusted)
        var landscape = frame(0.07, 0.32, 0.86, 0.36)
        landscape.edgeScore = 62
        XCTAssertFalse(landscape.trusted)
        landscape.edgeScore = 70
        XCTAssertTrue(landscape.trusted)
        var card = frame(0.10, 0.36, 0.80, 0.28)
        card.edgeScore = 62
        XCTAssertTrue(card.trusted)
    }
    func testPrintAlignmentNeedsMarginEvidenceInTheCurrentWindow() {
        var frame = LiveFrame(
            corners: [
                CGPoint(x: 0.2, y: 0.38), CGPoint(x: 0.8, y: 0.38),
                CGPoint(x: 0.8, y: 0.62), CGPoint(x: 0.2, y: 0.62),
            ], mode: 2, edgeScore: 48, light: 160, sharpness: 145, detail: 190, skew: 22, ink: 120,
            marginSupport: 16)
        XCTAssertNil(frame.problem)
        XCTAssertFalse(frame.confirmsMargin)
        var shutter = LiveShutter()
        for i in 0..<8 { XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true)) }
        XCTAssertEqual(shutter.guide, .contrast)
        var clearer = frame
        clearer.marginSupport = 20
        XCTAssertTrue(shutter.update(clearer, at: 1, auto: true))
        // A confirmed margin can support modest movement. Losing the outline
        // or waiting too long clears that evidence.
        shutter = LiveShutter()
        XCTAssertFalse(shutter.update(clearer, at: 0, auto: true))
        for i in 1...3 { XCTAssertEqual(shutter.update(frame, at: Double(i) / 8, auto: true), i == 3) }
        XCTAssertFalse(shutter.update(frame, at: 0.5, auto: true))
        XCTAssertFalse(shutter.update(clearer, at: 1, auto: true))
        XCTAssertFalse(shutter.update(LiveFrame(), at: 1.1, auto: true))
        for i in 10...14 { XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true)) }
        frame.marginSupport = 20
        frame.skew = 50
        XCTAssertFalse(frame.confirmsMargin)
        frame.mode = 3
        frame.edgeScore = 56
        XCTAssertFalse(frame.confirmsMargin)
    }

    func testSmallSkewedLandscapeNeedsStrongEdgesEvenWithDensePrint() {
        var frame = LiveFrame(
            corners: [
                CGPoint(x: 0.22, y: 0.375), CGPoint(x: 0.78, y: 0.375),
                CGPoint(x: 0.78, y: 0.625), CGPoint(x: 0.22, y: 0.625),
            ], mode: 1, edgeScore: 57, light: 160, sharpness: 170, detail: 210, skew: 60,
            ink: 90, verifiedBorder: true)
        XCTAssertFalse(frame.trusted)
        frame.edgeScore = 65
        XCTAssertTrue(frame.trusted)
    }

    func testInterruptedMarginCannotConfirmALowConfidencePrintFit() {
        var frame = LiveFrame(
            corners: [
                CGPoint(x: 0.2, y: 0.38), CGPoint(x: 0.8, y: 0.38),
                CGPoint(x: 0.8, y: 0.62), CGPoint(x: 0.2, y: 0.62),
            ], mode: 2, edgeScore: 48, light: 160, sharpness: 145, detail: 190, skew: 22, ink: 120,
            seamSupport: 11)
        XCTAssertFalse(frame.confirmsMargin)
        frame.seamSupport = 12
        XCTAssertTrue(frame.confirmsMargin)
        frame.skew = 41
        XCTAssertFalse(frame.confirmsMargin)
        frame.quietMargin = true
        frame.edgeScore = 53
        frame.interruptedMargin = true
        XCTAssertFalse(frame.confirmsMargin)
        var shutter = LiveShutter()
        for i in 0..<6 { XCTAssertFalse(shutter.update(frame, at: Double(i) / 8, auto: true)) }
        XCTAssertEqual(shutter.guide, .contrast)
        frame.interruptedMargin = false
        XCTAssertTrue(shutter.update(frame, at: 0.75, auto: true))
    }

    func testReceiptNeedsIndependentEdgesPrintAndFourSteadyFrames() {
        var receipt = LiveFrame(
            corners: [
                CGPoint(x: 0.30, y: 0.12), CGPoint(x: 0.70, y: 0.12),
                CGPoint(x: 0.70, y: 0.88), CGPoint(x: 0.30, y: 0.88),
            ], mode: 1, edgeScore: 75, light: 198, sharpness: 130, detail: 45, skew: 22, ink: 18,
            verifiedBorder: true)
        XCTAssertFalse(receipt.trusted)
        receipt.isolatedSheet = true
        XCTAssertNil(receipt.problem)
        XCTAssertFalse(receipt.clearCard)
        XCTAssertEqual(receipt.metrics["isolatedSheet"], 1)
        var shutter = LiveShutter()
        for i in 0..<3 { XCTAssertFalse(shutter.update(receipt, at: Double(i) / 8, auto: true)) }
        var weak = receipt
        weak.isolatedSheet = false
        XCTAssertFalse(shutter.update(weak, at: 0.375, auto: true))
        XCTAssertEqual(shutter.guide, .contrast)
        for i in 4..<8 { XCTAssertEqual(shutter.update(receipt, at: Double(i) / 8, auto: true), i == 7) }
        shutter.saved()
        for i in 8..<18 { XCTAssertFalse(shutter.update(receipt, at: Double(i) / 8, auto: true)) }
        XCTAssertEqual(shutter.guide, .turn)

        func rejected(_ change: (inout LiveFrame) -> Void) {
            var frame = receipt
            change(&frame)
            XCTAssertFalse(frame.trusted)
            XCTAssertNotNil(frame.problem)
        }
        rejected { $0.mode = 2 }
        rejected { $0.mode = 3 }
        rejected { $0.edgeScore = 61 }
        rejected { $0.detail = 29 }
        rejected { $0.ink = 11 }
        rejected { $0.skew = 61 }
        rejected { $0.extendedEdge = true }
        rejected { $0.corners = $0.corners.map { CGPoint(x: $0.x, y: $0.y - 0.105) } }
        rejected { $0.corners = $0.corners.map { CGPoint(x: 0.5 + ($0.x - 0.5) * 0.72, y: $0.y) } }
        rejected { $0.corners = $0.corners.map { CGPoint(x: $0.y, y: 0.5 + ($0.x - 0.5) * 0.40) } }
        weak = receipt
        weak.glare = true
        XCTAssertEqual(weak.problem, .reflection)
        weak = receipt
        weak.light = 69
        XCTAssertEqual(weak.problem, .dark)
        weak = receipt
        weak.sharpness = 94
        XCTAssertEqual(weak.problem, .focus)
    }

    func testFaintCardNeedsIndependentEdgesPrintAndFourSteadyFrames() {
        var card = LiveFrame(
            corners: [
                CGPoint(x: 0.15, y: 0.38), CGPoint(x: 0.85, y: 0.38),
                CGPoint(x: 0.85, y: 0.62), CGPoint(x: 0.15, y: 0.62),
            ], mode: 1, edgeScore: 62, light: 209, sharpness: 190, detail: 45, skew: 26, ink: 18)
        XCTAssertFalse(card.trusted)
        XCTAssertEqual(card.problem, .contrast)
        card.confirmedCard = true
        XCTAssertTrue(card.trusted)
        XCTAssertEqual(card.metrics["confirmedCard"], 1)
        XCTAssertEqual(card.metrics["edgeScore"], 62)
        var shutter = LiveShutter()
        for i in 0..<3 { XCTAssertFalse(shutter.update(card, at: Double(i) / 8, auto: true)) }
        var weak = card
        weak.confirmedCard = false
        XCTAssertFalse(shutter.update(weak, at: 0.375, auto: true))
        XCTAssertEqual(shutter.guide, .contrast)
        for i in 4..<8 { XCTAssertEqual(shutter.update(card, at: Double(i) / 8, auto: true), i == 7) }
        shutter.saved()
        for i in 8..<18 { XCTAssertFalse(shutter.update(card, at: Double(i) / 8, auto: true)) }
        XCTAssertEqual(shutter.guide, .turn)
        weak = card
        weak.ink = 0
        XCTAssertFalse(weak.trusted)
        XCTAssertEqual(weak.problem, .focus)
        weak = card
        weak.detail = 10
        XCTAssertFalse(weak.trusted)
        weak = card
        weak.mode = 3
        XCTAssertFalse(weak.trusted)
        weak = card
        weak.edgeScore = 59
        XCTAssertFalse(weak.trusted)
        weak = card
        weak.glare = true
        XCTAssertEqual(weak.problem, .reflection)
    }

    func testSharperFrameNeedsMatchingStableCorners() {
        var frame = LiveFrame(
            corners: [
                CGPoint(x: 0.15, y: 0.2), CGPoint(x: 0.85, y: 0.2), CGPoint(x: 0.85, y: 0.8), CGPoint(x: 0.15, y: 0.8),
            ], mode: 1, edgeScore: 80, light: 170, sharpness: 130, detail: 75)
        var prior = frame
        prior.sharpness = 200
        XCTAssertTrue(FrameChoice.preferPrior(prior, over: frame))
        prior.glare = true
        XCTAssertFalse(FrameChoice.preferPrior(prior, over: frame))
        prior.glare = false
        frame.corners[0].y = prior.corners[0].y + 5.5 / 768
        XCTAssertTrue(FrameChoice.preferPrior(prior, over: frame))
        frame.corners[0].y = prior.corners[0].y + 6.0 / 768
        XCTAssertFalse(FrameChoice.preferPrior(prior, over: frame))
        frame.corners[0] = prior.corners[0]
        frame.corners[0].x += 0.12
        XCTAssertFalse(FrameChoice.preferPrior(prior, over: frame))
    }
}

final class SnapshotHistoryTests: XCTestCase {
    func testExplicitRestoreCanRecoverTheNewestIntactBackupAsADraft() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = UUID()
        for time in [2, 4, 1, 3] {
            let file = root.appendingPathComponent("\(id)_\(time * 1000).pagefin")
            try Data([UInt8(time)]).write(to: file)
        }
        let history = try XCTUnwrap(SnapshotHistory.list(in: root)[id])
        var attempted = [Int64]()
        func load(_ item: SnapshotRevision) throws -> Scan {
            attempted.append(item.time)
            let bytes = try Data(contentsOf: item.url)
            guard bytes[0] <= 2 else { throw SnapshotError.damaged }
            return Scan(
                id: id, title: "Example", modified: Date(timeIntervalSince1970: Double(bytes[0])),
                draft: false, pages: [Sheet(lines: [])])
        }
        XCTAssertThrowsError(try history.restoreMissing(allowEarlier: false, load: load))
        XCTAssertEqual(attempted, [4000])
        attempted.removeAll()
        let result = try history.restoreMissing(allowEarlier: true, load: load)
        XCTAssertTrue(result.recovered)
        XCTAssertEqual(attempted, [4000, 3000, 2000])
        XCTAssertEqual(result.scan.id, id)
        XCTAssertEqual(SnapshotRevision.stamp(result.scan), 2000)
        XCTAssertTrue(result.scan.draft)
        XCTAssertFalse(result.scan.canSync)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 4)
    }

    private func fixture(_ id: UUID, seconds: Int, in root: URL) throws -> SnapshotRevision {
        let scan = Scan(
            id: id, title: "Example", modified: Date(timeIntervalSince1970: Double(seconds)),
            draft: false, pages: [Sheet(lines: [])])
        let item = SnapshotRevision(
            id: id, time: Int64(seconds * 1000),
            url: root.appendingPathComponent("\(id)_\(seconds * 1000).pagefin"))
        // The portable checks cover the container and selection logic. The simulator
        // checks image decoding and hashes with actual JPEGs.
        let snapshot = ScanSnapshot(version: 1, scan: scan, images: [Data([0xff, 0xd8, 0xff, 0xd9])])
        try PropertyListEncoder().encode(snapshot).write(to: item.url)
        return item
    }

    func testTruncatedPlistAndMismatchedIdentityRecoverOnlyTheirOwnDocument() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = UUID()
        let first = try fixture(id, seconds: 2, in: root)
        let wrong = try fixture(UUID(), seconds: 3, in: root)
        let mismatched = root.appendingPathComponent("\(id)_3000.pagefin")
        try FileManager.default.copyItem(at: wrong.url, to: mismatched)
        let truncated = try fixture(id, seconds: 12, in: root)
        try Data("bplist00".utf8).write(to: truncated.url)
        let groups = try SnapshotHistory.list(in: root)
        XCTAssertEqual(groups.count, 2)
        let history = try XCTUnwrap(groups[id])
        XCTAssertEqual(history.latest.time, 12000)
        func load(_ item: SnapshotRevision) throws -> Scan { try ScanSnapshot.read(item.url, matching: item).scan }
        XCTAssertThrowsError(try history.restoreMissing(allowEarlier: false, load: load))
        let recovered = try history.restoreMissing(allowEarlier: true, load: load)
        XCTAssertTrue(recovered.recovered)
        XCTAssertEqual(recovered.scan.modified, try load(first).modified)
        XCTAssertEqual(recovered.scan.id, id)
        XCTAssertTrue(recovered.scan.title.contains("Recovered"))
        let intact = try XCTUnwrap(groups[wrong.id]).restoreMissing(allowEarlier: true, load: load)
        XCTAssertFalse(intact.recovered)
        XCTAssertEqual(intact.scan, try load(wrong))
        XCTAssertTrue(intact.scan.canSync)
        try Data().write(to: first.url)
        XCTAssertThrowsError(try history.restoreMissing(allowEarlier: true, load: load))
    }

    func testNoRollbackOnUnsupportedFormatOfflineProviderOrCancellation() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = UUID()
        _ = try fixture(id, seconds: 1, in: root)
        let latest = try fixture(id, seconds: 2, in: root)
        try PropertyListEncoder().encode(["version": 9]).write(to: latest.url)
        let history = try XCTUnwrap(SnapshotHistory.list(in: root)[id])
        XCTAssertThrowsError(
            try history.restoreMissing(allowEarlier: true) { item in
                try ScanSnapshot.read(item.url, matching: item).scan
            }
        ) { error in
            guard case SnapshotError.unsupportedVersion = error else { return XCTFail("Expected version error") }
        }
        let failures: [Error] = [
            CocoaError(.fileReadNoPermission), CocoaError(.fileWriteOutOfSpace),
            SnapshotError.unavailable, SnapshotError.tooLarge, CancellationError(),
        ]
        for failure in failures {
            var count = 0
            XCTAssertThrowsError(
                try history.restoreMissing(allowEarlier: true) { _ in
                    count += 1
                    throw failure
                })
            XCTAssertEqual(count, 1)
        }
    }

    func testBackupHistoryIgnoresDirectoriesLinksAndIncompleteWrites() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let id = UUID()
        let latest = try fixture(id, seconds: 1, in: root)
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("\(id)_2000.pagefin"),
            withDestinationURL: latest.url)
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent("\(id)_3000.pagefin"),
            withIntermediateDirectories: false)
        for name in ["\(id)_4000.pagefin.partial", "\(id)_no.pagefin", "other.pagefin", "\(id)_0.pagefin"] {
            try Data([1]).write(to: root.appendingPathComponent(name))
        }
        let groups = try SnapshotHistory.list(in: root)
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[id]?.latest.time, latest.time)
    }

    func testPublishingDoesNotReplaceAnExistingBackupOrLeaveStagingFiles() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let item = try fixture(UUID(), seconds: 3, in: root)
        let data = try Data(contentsOf: item.url)
        try FileManager.default.removeItem(at: item.url)
        try SnapshotPublication.publish(data, to: item.url)
        XCTAssertEqual(try ScanSnapshot.read(item.url, matching: item).scan.id, item.id)
        XCTAssertThrowsError(try SnapshotPublication.publish(Data([3]), to: item.url))
        XCTAssertEqual(try Data(contentsOf: item.url), data)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path), [item.url.lastPathComponent])
    }

    func testVerifyStagedBackupDetectsTruncationBitChangesAndExtraBytes() throws {
        let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let data = Data(repeating: 0x4b, count: 600_000)
        try data.write(to: file)
        XCTAssertNoThrow(try SnapshotPublication.verify(file, against: data))
        for offset in [0, 262143, 262144, data.count - 1] {
            var changed = data
            changed[offset] = 0
            XCTAssertThrowsError(try SnapshotPublication.verify(file, against: changed))
        }
        XCTAssertThrowsError(try SnapshotPublication.verify(file, against: data.dropLast()))
        XCTAssertThrowsError(try SnapshotPublication.verify(file, against: data + Data([1])))
    }
}

final class PrivateWebPolicyTests: XCTestCase {
    func testViewerPreservesTheExactSelectedDMPost() throws {
        let focus = InstagramFocus()
        for host in ["www.instagram.com", "m.instagram.com", "instagram.com"] {
            let root = "https://" + host
            let chat = URL(string: root + "/direct/t/101/?focus=latest")
            for path in ["/reel/One_A/", "/reels/Two-b", "/p/AB12/?img_index=3#post"] {
                let post = try XCTUnwrap(URL(string: root + path))
                let result = focus.sharedPost(from: chat, to: post, method: "GET")
                XCTAssertEqual(result?.absoluteString, root + path)
            }
        }
    }

    func testViewerDoesNotOpenForOtherRoutesOrRequests() throws {
        let focus = InstagramFocus()
        let root = "https://www.instagram.com"
        let chat = URL(string: root + "/direct/t/101/")
        let post = URL(string: root + "/p/123/")
        for path in ["/", "/direct/inbox/", "/direct/t/", "/direct/t/101/extra", "/direct/t/a%2Fb/",
                     "/accounts/login/", "/stories/user/2", "/reel/abc/"] {
            XCTAssertNil(focus.sharedPost(from: URL(string: root + path), to: post, method: "GET"))
        }
        for path in ["/p/", "/reels/", "/p/abc/comments/", "/p/a%2Fb/", "/direct/t/test/", "/explore/",
                     "/reel/a//", "/stories/name/42/"] {
            XCTAssertNil(focus.sharedPost(from: chat, to: URL(string: root + path), method: "GET"))
        }
        for url in ["http://www.instagram.com/reel/a", "https://m.instagram.com/p/a/",
                    "https://www.instagram.com.example.org/p/a", "https://www.facebook.com/p/1/",
                    "https://www.instagram.com:8443/p/1/", "https://user@www.instagram.com/p/a"] {
            XCTAssertNil(focus.sharedPost(from: chat, to: URL(string: url), method: "GET"))
        }
        XCTAssertNil(focus.sharedPost(from: chat, to: post, method: "POST"))
        XCTAssertNil(focus.sharedPost(from: chat, to: post, method: nil))
        XCTAssertNil(focus.sharedPost(from: nil, to: post, method: "GET"))
        XCTAssertNil(focus.sharedPost(from: chat, to: nil, method: "GET"))
    }

    func testViewerHonorsProfilesAndMigratesExistingSettings() throws {
        let chat = URL(string: "https://www.instagram.com/direct/t/201/")
        let reel = URL(string: "https://www.instagram.com/reel/first/")
        let post = URL(string: "https://www.instagram.com/p/second/")
        let old = Data(#"{"hidden":[],"grayscale":true,"messagesOnly":false,"startInInbox":true}"#.utf8)
        var focus = try JSONDecoder().decode(InstagramFocus.self, from: old)
        XCTAssertTrue(focus.usesViewer)
        XCTAssertTrue(focus.grayscale && focus.opensInbox)
        focus.usesViewer = false
        let copy = try PropertyListDecoder().decode(InstagramFocus.self, from: PropertyListEncoder().encode(focus))
        XCTAssertNil(copy.sharedPost(from: chat, to: post, method: "GET"))
        focus.usesViewer = true
        focus.hidden = [.reels]
        XCTAssertNil(focus.sharedPost(from: chat, to: reel, method: "GET"))
        XCTAssertEqual(focus.sharedPost(from: chat, to: post, method: "GET"), post)
        focus.messagesOnly = true
        XCTAssertNil(focus.sharedPost(from: chat, to: post, method: "GET"))
        XCTAssertNil(focus.sharedPost(from: chat, to: reel, method: "GET"))
    }

    func testLongPressAndDragAreExclusiveEvenAfterReturningToStart() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var press = PrivateMenuPress(start: start)
        XCTAssertEqual(press.result(at: start.addingTimeInterval(0.2)), .tap)
        press.track(CGSize(width: 2, height: 3))
        XCTAssertEqual(press.result(at: start.addingTimeInterval(0.55)), .hold)
        press.track(CGSize(width: -6, height: 0))
        press.track(.zero)
        XCTAssertEqual(press.result(at: start.addingTimeInterval(0.9)), .drag)
    }

    func testSharedSpeedIsLocalAndOnlyChangesTheCurrentVideo() {
        for speed in SharedPostSpeed.allCases {
            XCTAssertTrue(speed.script.contains("playbackRate"))
            for forbidden in ["querySelector", "postMessage", "currentSrc", "localStorage", "fetch(", "setInterval"] {
                XCTAssertFalse(speed.script.contains(forbidden))
            }
        }
    }

    func testPrivateMenuPositionSurvivesRotationKeyboardAndOverscroll() {
        for size in [CGSize(width: 390, height: 750), CGSize(width: 320, height: 148),
                     CGSize(width: 720, height: 240)] {
            let layout = PrivateToolbarLayout(viewport: size)
            let origin = CGPoint(x: 1, y: 0.89)
            for x in [-999, -110, 0, 500] {
                for y in [-999, -85, -44, -34, -26, 0, 500] {
                    let delta = CGSize(width: x, height: y)
                    let fraction = layout.moved(origin, by: delta)
                    let center = layout.center(fraction)
                    XCTAssertEqual(center.x, layout.center(origin, offset: delta).x, accuracy: 0.001)
                    XCTAssertEqual(center.y, layout.center(origin, offset: delta).y, accuracy: 0.001)
                    XCTAssertTrue((30...size.width - 30).contains(center.x))
                    XCTAssertTrue((30...size.height - 30).contains(center.y))
                    let bar = layout.bar(at: center)
                    XCTAssertGreaterThanOrEqual(bar.x - layout.barWidth / 2, 6)
                    XCTAssertLessThanOrEqual(bar.x + layout.barWidth / 2, size.width - 6)
                    XCTAssertTrue((25...size.height - 25).contains(bar.y))
                    XCTAssertGreaterThanOrEqual(abs(bar.y - center.y), 48)
                }
            }
        }
    }

    func testToolbarHomeRespectsInboxOnlyAndHiddenHome() {
        var focus = InstagramFocus(startInInbox: true)
        XCTAssertEqual(focus.homeDestination, InstagramFocus.homeURL)
        focus.hidden = [.home]
        XCTAssertEqual(focus.homeDestination, InstagramFocus.inboxURL)
        focus.hidden = []
        focus.messagesOnly = true
        XCTAssertEqual(focus.homeDestination, InstagramFocus.inboxURL)
        XCTAssertTrue(focus.permitsPage(focus.homeDestination))
    }

    func testMediaHandlerDoesNotReadContentOrFetchAnything() {
        for script in [InstagramFocus().directMediaScript, InstagramFocus(messagesOnly: true).directMediaScript] {
            for item in ["fetch(", "postMessage(", "innerHTML", "textContent", "currentSrc", "querySelector", "cookie",
                         "localStorage", "XMLHttpRequest", "sessionStorage"] {
                XCTAssertFalse(script.contains(item))
            }
        }
    }

    func testFocusStartsWithoutChangesAndRestoresChoicesAfterDMsOnly() throws {
        var focus = InstagramFocus()
        XCTAssertNil(focus.presentationScript)
        XCTAssertEqual(focus.startURL.absoluteString, "https://www.instagram.com/")
        focus.hidden = try XCTUnwrap(InstagramFocus.Preset.calm.hidden)
        XCTAssertTrue(focus.permitsPage(URL(string: "https://www.instagram.com/explore/")!))
        XCTAssertFalse(focus.permitsPage(URL(string: "https://www.instagram.com/reel/abc/")!))
        focus.messagesOnly = true
        XCTAssertEqual(focus.startURL.absoluteString, "https://www.instagram.com/direct/inbox/")
        XCTAssertTrue(focus.effective.contains(.stories))
        for path in ["/direct/inbox/", "/direct/t/123/", "/challenge/", "/accounts/login/?next=/direct/"] {
            XCTAssertTrue(focus.permitsPage(URL(string: "https://www.instagram.com" + path)!))
        }
        for path in ["/", "/p/123", "/someprofile/", "/stories/a/", "/explore/", "/directed/", "/reels/"] {
            XCTAssertFalse(focus.permitsPage(URL(string: "https://www.instagram.com" + path)!))
        }
        XCTAssertFalse(focus.permitsPage(URL(string: "https://instagram.com.example.org/direct/")!))
        let encoded = try PropertyListEncoder().encode(focus)
        var restored = try PropertyListDecoder().decode(InstagramFocus.self, from: encoded)
        XCTAssertEqual(restored, focus)
        restored.messagesOnly = false
        XCTAssertEqual(restored.effective, [.suggestions, .reels, .explore])
        XCTAssertFalse(restored.opensInbox)
        restored.startInInbox = true
        XCTAssertTrue(restored.opensInbox)
        XCTAssertTrue(restored.permitsPage(URL(string: "https://www.instagram.com/")!))
    }

    func testEveryFilterCanBeEnabledIndependently() throws {
        for feature in InstagramFocus.Feature.allCases {
            let state = InstagramFocus(hidden: [feature])
            XCTAssertEqual(state.opensInbox, feature == .home)
            XCTAssertEqual(state.effective, [feature])
            let script = try XCTUnwrap(state.presentationScript)
            for forbidden in ["fetch(", "localStorage", "XMLHttpRequest", "document.cookie", "postMessage("] {
                XCTAssertFalse(script.contains(forbidden))
            }
        }
        XCTAssertNotNil(InstagramFocus(grayscale: true).presentationScript)
        XCTAssertNil(InstagramFocus(startInInbox: true).presentationScript)
    }

    func testPINLengthIsChosenAtSetupWithoutTruncation() {
        for pin in ["0", "0012", "123456", "01234567", String(repeating: "3", count: 300)] {
            XCTAssertTrue(PrivateWebPolicy.validPIN(pin))
            XCTAssertTrue(PrivateWebPolicy.validPIN(pin, length: pin.count))
            XCTAssertFalse(PrivateWebPolicy.validPIN(pin, length: pin.count + 1))
        }
        for invalid in ["", "12 3", "abc", "٠٠١٢", "-1"] {
            XCTAssertFalse(PrivateWebPolicy.validPIN(invalid))
        }
    }

    func testOnlySecureInstagramAndSignInHostsCanNavigate() throws {
        for address in [
            "https://instagram.com/", "https://www.instagram.com/accounts/login/",
            "https://accountscenter.instagram.com/", "https://www.facebook.com:443/login",
        ] {
            XCTAssertTrue(PrivateWebPolicy.allows(try XCTUnwrap(URL(string: address))))
        }
        for address in [
            "http://www.instagram.com/", "https://instagram.com.example.org/", "https://fakeinstagram.com/",
            "https://instagram.com@example.org/", "https://example.org@instagram.com/",
            "https://instagram.com:8443/", "file:///private/test", "instagram://profile", "javascript:void(0)",
        ] {
            XCTAssertFalse(PrivateWebPolicy.allows(try XCTUnwrap(URL(string: address))))
        }
    }

    func testLegacyPINRequiresEightASCIIDigitsAndFailedAttemptsSurviveRestart() throws {
        XCTAssertTrue(PrivateWebPolicy.validPIN("01234567"))
        for pin in ["", "1234567", "123456789", "١٢٣٤٥٦٧٨", " 1234567", "1234567a"] {
            XCTAssertFalse(PrivateWebPolicy.validPIN(pin, length: PrivateWebPolicy.legacyLength))
        }
        let start = Date(timeIntervalSince1970: 100)
        var attempts = PINAttempts()
        for _ in 0..<4 { attempts.recordFailure(at: start) }
        XCTAssertEqual(attempts.remaining(at: start), 0)
        attempts.recordFailure(at: start)
        let saved = try JSONEncoder().encode(attempts)
        attempts = try JSONDecoder().decode(PINAttempts.self, from: saved)
        XCTAssertEqual(attempts.remaining(at: start.addingTimeInterval(59.9)), 1)
        let later = start.addingTimeInterval(60)
        XCTAssertEqual(attempts.remaining(at: later), 0)
        attempts.recordFailure(at: later)
        XCTAssertEqual(attempts.remaining(at: later), 120)
    }
}

final class PINPauseTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testDurationEndsAtExactMinuteAndRejectsBackwardTime() throws {
        let timer = try XCTUnwrap(PINPause.Request.duration(minutes: 95).starting(at: start))
        XCTAssertFalse(timer.active(at: start.addingTimeInterval(-1)))
        XCTAssertTrue(timer.active(at: start))
        XCTAssertTrue(timer.active(at: start.addingTimeInterval(5_699)))
        XCTAssertFalse(timer.active(at: start.addingTimeInterval(5_700)))
        XCTAssertNil(PINPause.Request.duration(minutes: 0).starting(at: start))
        XCTAssertNil(PINPause.Request.duration(minutes: -1).starting(at: start))
    }

    func testSpecificDateAndManualAreDistinctAfterReload() throws {
        let end = start.addingTimeInterval(1_000_000)
        let timed = try XCTUnwrap(PINPause.Request.deadline(end).starting(at: start))
        let manual = try XCTUnwrap(PINPause.Request.manual.starting(at: start))
        for pause in [timed, manual] {
            let data = try PropertyListEncoder().encode(pause)
            let saved = try PropertyListDecoder().decode(PINPause.self, from: data)
            XCTAssertEqual(pause, saved)
            XCTAssertEqual(saved.active(at: end), pause == .manual)
            XCTAssertEqual(saved.active(at: .distantFuture), pause == .manual)
        }
        XCTAssertNil(PINPause.Request.deadline(start).starting(at: start))
        XCTAssertNil(PINPause.Request.deadline(start).starting(at: end))
    }
}

final class FaceIDPreferenceTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let state = Data([1, 7, 9])

    func testTimedPreferenceHasExclusiveEndAndRejectsClockRollback() throws {
        let window = try XCTUnwrap(PINPause.Request.duration(minutes: 15).starting(at: start))
        let grant = FaceIDPreference(window: window, domain: state)
        XCTAssertFalse(grant.active(at: start.addingTimeInterval(-1)))
        XCTAssertTrue(grant.active(at: start))
        XCTAssertTrue(grant.active(at: start.addingTimeInterval(899)))
        XCTAssertFalse(grant.active(at: start.addingTimeInterval(900)))
        let checked = start.addingTimeInterval(150)
        XCTAssertTrue(grant.active(at: checked, lastCheck: checked))
        XCTAssertFalse(grant.active(at: start.addingTimeInterval(100), lastCheck: checked))
    }

    func testReenablingSameWindowDoesNotReviveEarlierPrompt() throws {
        for window in [PINPause.manual, .timed(start: start, end: start.addingTimeInterval(90))] {
            let original = FaceIDPreference(window: window, domain: state)
            let data = try PropertyListEncoder().encode(original)
            let saved = try PropertyListDecoder().decode(FaceIDPreference.self, from: data)
            XCTAssertEqual(saved, original)
            XCTAssertEqual(saved.window, window)
            XCTAssertEqual(saved.domain, state)
            XCTAssertNotEqual(saved, FaceIDPreference(window: window, domain: state))
            XCTAssertFalse(FaceIDPreference(window: window, domain: Data()).active(at: start))
        }
        let invalid = PINPause.timed(start: start, end: Date(timeIntervalSince1970: .infinity))
        XCTAssertFalse(FaceIDPreference(window: invalid, domain: state).active(at: start))
        XCTAssertFalse(FaceIDPreference(window: .manual, domain: state).active(at: Date(timeIntervalSince1970: .nan)))
    }
}

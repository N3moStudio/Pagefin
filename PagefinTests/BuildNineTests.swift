import PDFKit
import Vision
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
final class BuildNineTests: XCTestCase {
    @MainActor func testMissingLibraryMetadataCannotExposeOrDeleteProtectedPages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: archive).fixture(1)
        let scan = Scan(title: "Sample", draft: false, pages: [page])
        try library.save(scan)
        let folder = Folder(id: UUID(), name: "Personal")
        library.edit {
            $0.folders = [folder]
            $0.membership[scan.id] = folder.id
        }
        XCTAssertEqual(library.syncable.map(\.id), [scan.id])
        try await library.setPassword("test-only", for: folder.id)
        let folders = root.appendingPathComponent("folders.json")
        try FileManager.default.removeItem(at: folders)
        try FileManager.default.removeItem(at: root.appendingPathComponent("scans.json"))
        let recovered = Library(folder: root)
        XCTAssertNil(recovered.problem)
        XCTAssertTrue(recovered.contains(scan.id))
        XCTAssertTrue(recovered.isLocked(scan.id))
        XCTAssertTrue(recovered.scans.isEmpty)
        XCTAssertTrue(recovered.syncable.isEmpty)
        let opened = try await recovered.verify("test-only", for: folder.id, remove: false)
        XCTAssertTrue(opened)
        XCTAssertEqual(recovered.scans.first?.id, scan.id)
        XCTAssertTrue(recovered.syncable.isEmpty)

        try FileManager.default.removeItem(at: folders)
        try FileManager.default.removeItem(at: folders.appendingPathExtension("recovery"))
        let blocked = Library(folder: root)
        XCTAssertNotNil(blocked.problem)
        XCTAssertNil(blocked.archive)
        XCTAssertTrue(blocked.scans.isEmpty)
        XCTAssertTrue(blocked.syncable.isEmpty)
        XCTAssertThrowsError(try blocked.save(scan))
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(page.image).path))
    }

    @MainActor func testTrashSurvivesRestartAndOnlyPurgesUnreferencedPages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: archive).fixture(1)
        let doc = Scan(title: "Example", draft: false, pages: [page])
        try library.save(doc)
        library.delete(doc)
        let other = Library(folder: root)
        XCTAssertTrue(other.scans.isEmpty)
        XCTAssertEqual(other.trash.first?.id, doc.id)
        try other.moveToTrash([doc.id], restore: true)
        try other.label([doc.id], text: "Tax,2019")
        XCTAssertEqual(other.scans.first?.labels, ["Tax", "2019"])
        let second = Scan.copy(doc.pages, title: "Duplicate")
        try other.insertCopies([second])
        other.delete(doc)
        try other.erase([doc.id])
        XCTAssertTrue(FileManager.default.fileExists(atPath: archive.image(page.image).path))
        other.delete(second)
        try other.erase([second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.image(page.image).path))
    }
    @MainActor func testRedactedPDFHasNoTextCommentsOrOriginalPixels() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        var page = try await Processor(archive: archive).fixture(1)
        page.comments = [PageNote(author: "Private", body: "Hidden note")]
        page.correction = "123-SECRET"
        let scan = Scan(title: "Secret name", pages: [page])
        var plan = MarkupPlan(for: scan)
        plan.watermark = "SAMPLE"
        plan.numbers = true
        plan.marks[0] = [PageMark(kind: .redact, points: [.zero, CGPoint(x: 1, y: 1)])]
        let url = try plan.export(scan, archive: archive)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let data = try Data(contentsOf: url)
        XCTAssertNil(data.range(of: Data("123-SECRET".utf8)))
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        let out = try XCTUnwrap(pdf.page(at: 0))
        XCTAssertEqual(out.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "", "")
        XCTAssertEqual(out.annotations.count, 0)
        let image = try XCTUnwrap(out.thumbnail(of: CGSize(width: 100, height: 140), for: .mediaBox).cgImage)
        let (pixels, w, h) = Processor.grayscale(image)
        XCTAssertLessThan(pixels[(h / 2) * w + w / 2], 10)
        XCTAssertEqual(page.text, "123-SECRET")
    }
    @MainActor func testPartialRedactionsStayOnTheirOwnPagesAndRejectStaleExport() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let size = CGSize(width: 400, height: 400)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let white = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            UIColor.white.setFill()
            renderer.fill(CGRect(origin: .zero, size: size))
        }
        let source = try XCTUnwrap(white.jpegData(compressionQuality: 1))
        let scan = Scan(pages: [Sheet(lines: []), Sheet(lines: [])])
        for page in scan.pages { try source.write(to: archive.image(page.image)) }
        var plan = MarkupPlan(for: scan)
        for i in 0..<2 {
            let x = CGFloat(100 + 200 * i)
            let mark = try XCTUnwrap(
                PageMark.redactionDrag(
                    from: CGPoint(x: x + 60, y: 250), to: CGPoint(x: x - 60, y: 150), in: size))
            plan.marks[i] = [mark]
        }
        var reordered = scan
        reordered.pages.reverse()
        XCTAssertThrowsError(try plan.export(reordered, archive: archive))
        let url = try plan.export(scan, archive: archive)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertEqual(pdf.pageCount, 2)
        for i in 0..<2 {
            let page = try XCTUnwrap(pdf.page(at: i))
            let image = try XCTUnwrap(page.thumbnail(of: size, for: .mediaBox).cgImage)
            let (pixels, width, height) = Processor.grayscale(image)
            let center = (height / 2) * width
            XCTAssertLessThan(pixels[center + (i == 0 ? width / 4 : 3 * width / 4)], 10)
            XCTAssertGreaterThan(pixels[center + (i == 0 ? 3 * width / 4 : width / 4)], 240)
            XCTAssertEqual(try Data(contentsOf: archive.image(scan.pages[i].image)), source)
        }
    }

    @MainActor func testBackupRestoreAndConflictPreserveLocalEdits() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        var page = try await Processor(archive: archive).fixture(1)
        page.original = UUID()
        page.beforeEdits = PageReading(page)
        let scan = Scan(title: "Letters", draft: false, pages: [page])
        try library.save(scan)
        let local = try XCTUnwrap(library.scans.first)
        let snapshot = try ScanSnapshot(local, archive: archive)
        let data = try PropertyListEncoder().encode(snapshot)
        let copy = try PropertyListDecoder().decode(ScanSnapshot.self, from: data)
        var restored = try copy.restore(into: archive)
        XCTAssertNil(restored.pages[0].original)
        XCTAssertNil(restored.pages[0].beforeEdits)
        XCTAssertNotEqual(restored.pages[0].image, page.image)
        restored.title = "Other device"
        try library.applySync(restored, replacing: local, keepLocal: true)
        XCTAssertEqual(library.scans.count, 2)
        XCTAssertEqual(library.syncable.count, 1)
        try await library.setPassword("skip-protected", for: local.id)
        XCTAssertTrue(library.syncable.isEmpty)
        XCTAssertThrowsError(try ScanSnapshot(Scan(pages: [page]), archive: archive))
    }
    @MainActor func testInterruptedBackupNeverOverwritesAnOpenScanOrKeepsPartialImages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: archive).fixture(2)
        try library.save(Scan.copy([page, page], title: "Local"))
        let local = try XCTUnwrap(library.syncable.first)
        var snapshot = try ScanSnapshot(local, archive: archive)
        let before = try FileManager.default.contentsOfDirectory(atPath: root.path).sorted()
        // A JPEG can be readable but differ from the one originally backed up.
        snapshot.images[1].append(0)
        XCTAssertThrowsError(try snapshot.restore(into: archive))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(), before)
        snapshot.images[1].removeLast()
        library.beginBackup()
        let remote = try snapshot.restore(into: archive)
        let freshURL = archive.image(remote.pages[0].image)
        library.editingID = local.id
        XCTAssertTrue(library.syncable.isEmpty)
        XCTAssertThrowsError(try library.applySync(remote, replacing: local, keepLocal: false))
        library.clean()
        library.endBackup()
        XCTAssertTrue(FileManager.default.fileExists(atPath: freshURL.path))
        library.editingID = nil
        library.clean()
        XCTAssertFalse(FileManager.default.fileExists(atPath: freshURL.path))
        XCTAssertEqual(try archive.load(), [local])
    }
    @MainActor func testBrokenLatestImageCanRecoverEarlierDraftWithoutLeakingStagedPages() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try Archive(folder: root.appendingPathComponent("source"))
        let folder = root.appendingPathComponent("versions")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let library = Library(folder: root.appendingPathComponent("target"))
        let target = try XCTUnwrap(library.archive)
        let page = try await Processor(archive: source).fixture(1)
        var scan = Scan.copy([page, page], title: "Sample")
        for time in [1000, 2000] {
            scan.modified = Date(timeIntervalSince1970: Double(time) / 1000)
            var snapshot = try ScanSnapshot(scan, archive: source)
            if time == 2000 { snapshot.images[1].append(0) }
            let url = folder.appendingPathComponent("\(scan.id)_\(time).pagefin")
            try SnapshotPublication.publish(PropertyListEncoder().encode(snapshot), to: url)
        }
        let history = try XCTUnwrap(SnapshotHistory.list(in: folder)[scan.id])
        func load(_ revision: SnapshotRevision) throws -> Scan {
            try ScanSnapshot.read(revision.url, matching: revision).restore(into: target)
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: target.folder.path).sorted()
        XCTAssertThrowsError(try history.restoreMissing(allowEarlier: false, load: load))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: target.folder.path).sorted(), files)
        let recovered = try history.restoreMissing(allowEarlier: true, load: load)
        XCTAssertTrue(recovered.recovered)
        XCTAssertEqual(SnapshotRevision.stamp(recovered.scan), 1000)
        XCTAssertEqual(recovered.scan.pages.map(\.id), scan.pages.map(\.id))
        let images = try FileManager.default.contentsOfDirectory(atPath: target.folder.path).filter {
            $0.hasSuffix(".jpg")
        }
        XCTAssertEqual(images.count, 4)
        try library.insertCopies([recovered.scan])
        XCTAssertEqual(library.scans.first?.id, scan.id)
        XCTAssertTrue(library.syncable.isEmpty)
        XCTAssertThrowsError(try library.insertCopies([recovered.scan]))
        library.delete(recovered.scan)
        let presentAtStart = library.documentIDs
        try library.erase([scan.id])
        XCTAssertTrue(presentAtStart.contains(scan.id))
        XCTAssertFalse(library.contains(scan.id))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 2)
    }

    @MainActor func testCombinedCardRestoresFrontAndBackTogether() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        func swatch(_ value: CGFloat) -> UIImage {
            let rect = CGRect(x: 0, y: 0, width: 160, height: 100)
            return UIGraphicsImageRenderer(size: rect.size).image { c in
                UIColor(white: value, alpha: 1).setFill()
                c.fill(rect)
            }
        }
        let original = try CaptureStyle.idCard.compose([swatch(0.1), swatch(0.7)])
        let captured = try CaptureStyle.idCard.compose([swatch(1), swatch(1)])
        let page = try await processor.stage(captured, originalLayout: original)
        let restored = try await processor.restore(page)
        let frame = try await processor.preview(restored)
        let (pixels, w, h) = Processor.grayscale(try XCTUnwrap(frame.cgImage))
        XCTAssertLessThan(pixels[h / 4 * w + w / 2], 60)
        XCTAssertGreaterThan(pixels[h * 3 / 4 * w + w / 2], 130)
        XCTAssertLessThan(pixels[h * 3 / 4 * w + w / 2], 230)
        XCTAssertNil(restored.original)
    }
    func testOCRLanguageAndLiteralRetryKeepTheOriginalImage() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let processor = Processor(archive: archive)
        let languages = await processor.supportedLanguages()
        let english = try XCTUnwrap(languages.first(where: { $0.hasPrefix("en") }))
        let options = ReadingOptions(language: english, correctWords: false)
        let request = options.request()
        XCTAssertFalse(request.automaticallyDetectsLanguage)
        XCTAssertFalse(request.usesLanguageCorrection)
        XCTAssertEqual(request.recognitionLanguages, [english])
        let original = try await processor.fixture(1)
        let sourceURL = archive.image(original.image)
        let before = try Data(contentsOf: sourceURL)
        let result = try await processor.retry(original, handwriting: false, options: options)
        XCTAssertFalse(result.lines.isEmpty)
        XCTAssertEqual(result.image, original.image)
        XCTAssertEqual(try Data(contentsOf: sourceURL), before)
        XCTAssertTrue(ReadingOptions().request().automaticallyDetectsLanguage)
        XCTAssertTrue(ReadingOptions().request().usesLanguageCorrection)
    }
    @MainActor func testKeepBothAfterSigningRetakeSurvivesLibraryReopen() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root)
        let archive = try XCTUnwrap(library.archive)
        let processor = Processor(archive: archive)
        let note = PageNote(author: "A", body: "Compare this line")
        var original = try await processor.fixture(1)
        original.comments = [note]
        original.correction = "Reviewed original"
        let doc = Scan(title: "Retake test", draft: false, pages: [original])
        try library.save(doc)
        library.editingID = doc.id
        let session = Session(scan: doc, store: library, archive: archive, route: .review, tool: nil)
        session.retaking = true
        let replacement = try await processor.fixture(2)
        session.accept(replacement)
        let change = try XCTUnwrap(session.pending)
        XCTAssertFalse(session.applyRetake(change))
        XCTAssertEqual(session.document.pages, [original])
        XCTAssertTrue(session.applyRetake(change, choice: .replace))
        let current = try XCTUnwrap(session.current)
        XCTAssertEqual(current.comments, [note])
        let ink = Ink(strokes: [[CGPoint(x: 0.1, y: 0.7), CGPoint(x: 0.8, y: 0.2)]])
        let signed = try await processor.sign(current, with: ink)
        session.commit { _ = $0.replace(at: 0, with: signed) }
        let undo = try XCTUnwrap(session.undoRetake)
        XCTAssertFalse(session.applyRetake(undo))
        XCTAssertEqual(session.current?.image, signed.image)
        XCTAssertTrue(session.applyRetake(undo, choice: .keepBoth))
        XCTAssertEqual(session.selected, 0)
        XCTAssertNil(session.undoRetake)
        try session.finish()
        library.editingID = nil
        library.clean()
        let saved = try XCTUnwrap(Library(folder: root).scans.first)
        XCTAssertEqual(saved.pages.map(\.image), [original.image, signed.image])
        XCTAssertEqual(saved.pages.first?.text, original.text)
        XCTAssertEqual(saved.pages.first?.comments, [note])
        XCTAssertEqual(saved.pages.last?.original, replacement.image)
        for image in [original.image, signed.image, replacement.image] {
            XCTAssertNoThrow(try Processor.decoded(Data(contentsOf: archive.image(image))))
        }
    }

    func testDetectionUsesExplicitActions() {
        let actions = TextAction.find("Email hello@example.com or phone +1 (415) 555-0123 on June 5, 2027.")
        XCTAssertTrue(actions.contains { $0.url?.scheme == "tel" })
        XCTAssertTrue(actions.contains { $0.url?.scheme == "mailto" })
        XCTAssertTrue(actions.contains { $0.date != nil })
    }
    func testRecoverOriginalExperimentalFrame() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let processor = Processor(archive: try Archive(folder: root))
        let source = try await processor.cameraSample(1)
        let pending = try PendingCapture(Processor.fixtureImage(2), original: source)
        let staged = try await processor.stage(pending.load(), original: pending.original)
        XCTAssertTrue(staged.awaitingOCR == true)
        let restored = try await processor.restore(staged)
        XCTAssertNil(restored.original)
        XCTAssertFalse(restored.lines.isEmpty)
        let frame = try await processor.preview(restored)
        XCTAssertEqual(frame.size.width / frame.size.height, 0.75, accuracy: 0.01)
    }
    func testEdgeCleaningKeepsCenterAndLiftsShadows() throws {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: 360, height: 480), format: f).image { c in
            UIColor(white: 0.64, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 0, width: 360, height: 480))
            UIColor(red: 0.66, green: 0.40, blue: 0.33, alpha: 1).setFill()
            c.fill(CGRect(x: 0, y: 100, width: 32, height: 60))
            c.fill(CGRect(x: 150, y: 200, width: 60, height: 80))
        }
        let edited = try PageEdits(removeFingers: true).render(image)
        let (gray, w, h) = Processor.grayscale(try XCTUnwrap(edited.cgImage))
        XCTAssertGreaterThan(gray[Int(0.27 * Double(h)) * w + w / 30], 220)
        XCTAssertLessThan(gray[h / 2 * w + w / 2], 165)
        let even = try PageEdits(liftShadows: true).render(image)
        let (fixed, _, _) = Processor.grayscale(try XCTUnwrap(even.cgImage))
        XCTAssertGreaterThan(fixed[w * 15 + 10], 170)
    }
}
#endif

import AppIntents
import PDFKit
import UIKit
import XCTest

@testable import Pagefin

#if targetEnvironment(simulator)
final class AutomationTests: XCTestCase {
    @MainActor func testFavoriteAndExport() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = Favorites(directory: root)
        let first = ExportFavorite(name: "Business", format: "Word")
        let chosen = ExportFavorite(name: "Studio", naming: .title)
        try store.update { catalog in
            catalog.items = [first, chosen]
            catalog.widget = chosen.id
        }
        XCTAssertEqual(Favorites(directory: root).preferred, chosen)
        let archive = try XCTUnwrap(Library(folder: root.appendingPathComponent("Library")).archive)
        let page = try await Processor(archive: archive).fixture(1)
        let output = try chosen.deliver(Scan(title: "Contract", pages: [page]), archive: archive)
        let url = try XCTUnwrap(output.files.first)
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        XCTAssertEqual(url.lastPathComponent, "Contract.pdf")
        XCTAssertEqual(PDFDocument(url: url)?.pageCount, 1)
        try store.update { $0.items.removeLast() }
        XCTAssertEqual(store.preferred, first)
    }

    @MainActor func testMixedPDFImportKeepsAllPagesLocalForReview() async throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let library = Library(folder: root.appendingPathComponent("Library"))
        let archive = try XCTUnwrap(library.archive)
        let favorites = Favorites(directory: root)
        // An attempted export would surface an error. Never resolve a real provider bookmark.
        let rule = ExportFavorite(name: "Taxes", bookmark: Data([1]), keywords: "Tax", automatic: true)
        try favorites.update { $0.items = [rule] }
        let invoice = root.appendingPathComponent("invoice.pdf")
        let letter = root.appendingPathComponent("letter.pdf")
        for (url, lines) in [(invoice, ["Tax receipt", "Charges"]), (letter, ["Private letter"])] {
            // Finish each document independently and check both fixtures before the import.
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 360, height: 480))
            let data = renderer.pdfData { context in
                for line in lines {
                    context.beginPage()
                    (line as NSString).draw(
                        at: CGPoint(x: 30, y: 200), withAttributes: [.font: UIFont.systemFont(ofSize: 22)])
                }
            }
            try data.write(to: url, options: .atomic)
            let pdf = try XCTUnwrap(PDFDocument(url: url))
            XCTAssertEqual(pdf.pageCount, lines.count)
        }
        let session = Session(
            scan: Scan(), store: library, archive: archive, route: .choose, tool: nil, favorites: favorites)
        session.importFiles([invoice, letter])
        let deadline = ContinuousClock.now + .seconds(30)
        while session.progress != nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertNil(session.progress)
        XCTAssertNil(session.message)
        XCTAssertNil(session.filed)
        XCTAssertNil(session.favoriteShare)
        XCTAssertEqual(session.suggestions, [rule])
        XCTAssertFalse(session.canFileNewBatch)
        XCTAssertEqual(session.document.pages.count, 3)
        XCTAssertEqual(
            session.document.pages.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) },
            ["Tax receipt", "Charges", "Private letter"])
        XCTAssertEqual(try archive.load().first?.pages, session.document.pages)
        // The same pages in one PDF would qualify. Only the file boundary should stop this export.
        XCTAssertEqual(ExportFavorite.automaticDestination([rule], scan: session.document), rule)
    }

    @MainActor func testLaunchers() async throws {
        let launcher = ScanLauncher.shared
        defer { launcher.pending = nil }
        launcher.pending = nil
        launcher.open(try XCTUnwrap(URL(string: "pagefin://favorite?folder=untrusted")))
        XCTAssertNil(launcher.pending)
        launcher.open(try XCTUnwrap(URL(string: "pagefin://favorite")))
        XCTAssertEqual(launcher.pending?.needsFavorite, true)
        launcher.open(try XCTUnwrap(URL(string: "pagefin://scan")))
        XCTAssertEqual(launcher.pending?.needsFavorite, false)
        launcher.pending = nil
        _ = try await StartPagefinScan().perform()
        XCTAssertEqual(launcher.pending?.needsFavorite, false)
        let action = ScanToFavorite()
        let id = UUID()
        action.favorite = FavoriteEntity(id: id, name: "Tax")
        _ = try await action.perform()
        XCTAssertEqual(launcher.pending?.favorite, id)
        XCTAssertEqual(launcher.pending?.needsFavorite, true)
    }

    @MainActor func testStampAndTemplate() throws {
        let stamp = Stamp(text: "RECEIVED", shade: .blue, date: true)
        let ink = Ink(stamp: stamp)
        let photo = Processor.fixtureImage(1)
        let rendered = ink.render(on: photo)
        XCTAssertEqual(photo.size, rendered.size)
        XCTAssertNotEqual(photo.pngData(), rendered.pngData())
        let record = SavedSignature(name: "Local", strokes: [[.zero, CGPoint(x: 1, y: 0.4)]])
        let data = try PropertyListEncoder().encode([record])
        let loaded = try PropertyListDecoder().decode([SavedSignature].self, from: data)
        XCTAssertEqual(loaded.first?.strokes, record.strokes)
        XCTAssertEqual(loaded.first?.id, record.id)
    }

    @MainActor func testPreservingPageAndGridLayout() throws {
        let bytes = try WordDocument.make(pages: ["Terms", "Signature"])
        let pages = try OfficeText.sections(bytes, kind: "docx")
        XCTAssertEqual(pages, ["Terms", "Signature"])
        let xml = """
            <worksheet><sheetData><row><c r="A1"><v>12</v></c><c r="C1"><v>13</v></c></row></sheetData></worksheet>
            """
        let book = try WordDocument.package([("xl/worksheets/sheet2.xml", xml), ("xl/worksheets/sheet1.xml", xml)])
        let sheets = try OfficeText.sections(book, kind: "xlsx")
        XCTAssertEqual(sheets, ["12\t\t13\t", "12\t\t13\t"])
        let html = try DocumentConverter.markup(sheets[0] + "\n<img src=x>", kind: "xlsx")
        XCTAssertTrue(html.contains("<td>12</td><td></td><td>13</td>"))
        XCTAssertFalse(html.contains("<img"))
        let file = try DocumentConverter.structured(sheets, kind: "xlsx")
        defer { try? FileManager.default.removeItem(at: file) }
        let pdf = try XCTUnwrap(PDFDocument(url: file))
        XCTAssertEqual(pdf.pageCount, 2)
        XCTAssertTrue(pdf.string?.contains("13") == true)
    }
}
#endif

#if targetEnvironment(simulator) && DEBUG
import WebKit

final class PrivateWebTests: XCTestCase {
    @MainActor func testIsolatedCookiesAndImmediateScreenRemoval() async throws {
        let first = WKWebsiteDataStore(forIdentifier: UUID())
        let second = WKWebsiteDataStore(forIdentifier: UUID())
        let cookie = try XCTUnwrap(
            HTTPCookie(properties: [
                .domain: "example.invalid", .path: "/", .name: "PagefinTest", .value: "first",
            ]))
        await first.httpCookieStore.setCookie(cookie)
        let originals = await first.httpCookieStore.allCookies()
        let others = await second.httpCookieStore.allCookies()
        XCTAssertTrue(originals.contains { $0.name == "PagefinTest" })
        XCTAssertFalse(others.contains { $0.name == "PagefinTest" })
        await first.httpCookieStore.deleteCookie(cookie)

        let notifications = NotificationCenter()
        let gate = PrivateWebGate(notifications: notifications)
        let initial = gate.libraryID
        gate.open()
        let visit = try XCTUnwrap(gate.visit)
        XCTAssertNotEqual(initial, gate.libraryID)
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        let surface = UIView()
        gate.surface = surface
        gate.browser = webView
        let viewer = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        gate.viewer = viewer
        notifications.post(name: UIScene.willDeactivateNotification, object: nil)
        XCTAssertTrue(surface.isHidden)
        XCTAssertTrue(webView.isHidden)
        XCTAssertTrue(viewer.isHidden)
        XCTAssertNil(gate.viewer)
        XCTAssertNil(gate.surface)
        XCTAssertNil(gate.visit)
        XCTAssertNil(gate.browser)
        gate.open()
        XCTAssertNotEqual(gate.visit, visit)
        let keypad = UIView()
        gate.surface = keypad
        notifications.post(name: UIApplication.willResignActiveNotification, object: nil)
        XCTAssertTrue(keypad.isHidden)
        XCTAssertNil(gate.visit)
    }

    func testProfileViewChoicesAndLastAccountPersistIndependently() async throws {
        let service = "studio.n3mo.Pagefin.vaultTests." + UUID().uuidString
        let vault = PrivateWebVault(service: service)
        let first = try await vault.setUp("01937")
        let profiles = try await vault.addProfile(to: first)
        let focus = InstagramFocus(hidden: [.stories], grayscale: true, messagesOnly: true)
        _ = try await vault.select(profiles[1], view: focus, in: profiles)
        let reopened = PrivateWebVault(service: service)
        let restored = try await reopened.preferences(for: profiles)
        XCTAssertEqual(restored.lastProfile, profiles[1])
        XCTAssertEqual(restored.view(for: profiles[0]), InstagramFocus())
        XCTAssertEqual(restored.view(for: profiles[1]), focus)
        do {
            _ = try await vault.select(UUID(), in: profiles)
            XCTFail("Selected an unknown account")
        } catch PrivateWebVault.Failure.unavailable {}
        let changed = try await vault.select(profiles[0], in: profiles)
        XCTAssertEqual(changed.view(for: profiles[1]), focus)
        await vault.eraseTestRecord()
    }

    func testTimedAndManualPINPausesRequireVerificationAndPreserveThePIN() async throws {
        let service = "studio.n3mo.Pagefin.vaultTests." + UUID().uuidString
        let vault = PrivateWebVault(service: service)
        let profiles = try await vault.setUp("0012")
        let reopened = PrivateWebVault(service: service)
        do {
            _ = try await vault.beginPause(.manual, pin: "8888")
            XCTFail("Paused with the wrong PIN")
        } catch PrivateWebVault.Failure.wrong {}
        let locked = try await reopened.entry()
        XCTAssertEqual(locked, .locked(length: 4))
        let end = Date().addingTimeInterval(3_600)
        let timed = try await vault.beginPause(.deadline(end), pin: "0012")
        let active = try await reopened.entry()
        XCTAssertEqual(active, .paused(timed, profiles))
        let expired = try await reopened.entry(at: end)
        XCTAssertEqual(expired, .locked(length: 4))
        let afterRollback = try await reopened.entry()
        XCTAssertEqual(afterRollback, .locked(length: 4))
        _ = try await vault.beginPause(.manual, pin: "0012")
        let manual = try await reopened.entry(at: .distantFuture)
        XCTAssertEqual(manual, .paused(.manual, profiles))
        do {
            try await reopened.changePIN("55555", for: profiles)
            XCTFail("An open profile replaced the PIN during a pause")
        } catch PrivateWebVault.Failure.unavailable {}
        try await reopened.resumePIN()
        let original = try await vault.unlock("0012")
        XCTAssertEqual(original, profiles)
        let long = String(repeating: "7", count: 300)
        try await vault.changePIN(long, for: profiles)
        let updated = try await reopened.entry()
        XCTAssertEqual(updated, .locked(length: long.count))
        let unlocked = try await reopened.unlock(long)
        XCTAssertEqual(unlocked, profiles)
        XCTAssertThrowsError(try AccessKey("0012"), "The folder password policy must stay unchanged")
        await vault.eraseTestRecord()
    }

    func testPINIsPersistentAndSecondSetupCannotReplaceIt() async throws {
        let service = "studio.n3mo.Pagefin.vaultTests." + UUID().uuidString
        let vault = PrivateWebVault(service: service)
        let first = try await vault.setUp("12345678")
        let profiles = try await vault.addProfile(to: first)
        XCTAssertEqual(Set(profiles).count, 2)
        let reopened = PrivateWebVault(service: service)
        do {
            _ = try await reopened.setUp("23456789")
            XCTFail("A second setup replaced the verifier")
        } catch PrivateWebVault.Failure.unavailable {}
        do {
            _ = try await reopened.unlock("23456789")
            XCTFail("Unlocked with a different PIN")
        } catch PrivateWebVault.Failure.wrong {}
        let restored = try await reopened.unlock("12345678")
        XCTAssertEqual(restored, profiles)
        try await reopened.changePIN("87654321", for: restored)
        let unlocked = try await vault.unlock("87654321")
        XCTAssertEqual(unlocked, profiles)
        await reopened.eraseTestRecord()
    }
}
#endif

#if targetEnvironment(simulator) && DEBUG
// These cases exercise the post-authentication checks with made-up domain
// values. No actual biometric enrollment or web accounts are needed.
final class PrivateWebFaceIDTests: XCTestCase {
    private let proof = PrivateFaceID.Verification.simulated(Data([0x10, 0x20, 0x30]))

    private func isolatedVaults() -> (PrivateWebVault, PrivateWebVault) {
        let service = "studio.n3mo.Pagefin.vaultTests." + UUID().uuidString
        let vault = PrivateWebVault(service: service)
        addTeardownBlock { await vault.eraseTestRecord() }
        return (vault, PrivateWebVault(service: service))
    }

    private func expectUnavailable(
        file: StaticString = #filePath, line: UInt = #line, _ action: () async throws -> Void
    ) async throws {
        do {
            try await action()
            XCTFail("A stale or unverified Face ID request was accepted", file: file, line: line)
        } catch PrivateWebVault.Failure.unavailable {}
    }

    func testEnablingFaceIDRequiresPINAndCurrentProfilesAndNeverPausesPIN() async throws {
        let (vault, reopened) = isolatedVaults()
        let initial = try await vault.setUp("0013")
        let profiles = try await vault.addProfile(to: initial)
        let absent = try await reopened.faceIDPreference()
        XCTAssertNil(absent)
        do {
            _ = try await vault.enableFaceID(.manual, pin: "7722", verification: proof, for: profiles)
            XCTFail("Face ID enabled with incorrect PIN")
        } catch PrivateWebVault.Failure.wrong {}
        try await expectUnavailable {
            _ = try await vault.enableFaceID(.manual, pin: "0013", verification: proof, for: initial)
        }
        try await expectUnavailable {
            _ = try await vault.enableFaceID(.manual, pin: "0013", verification: .simulated(Data()), for: profiles)
        }
        do {
            _ = try await vault.enableFaceID(.deadline(.distantPast), pin: "0013", verification: proof, for: profiles)
            XCTFail("Enabled an already expired window")
        } catch PrivateWebVault.Failure.expired {}
        let saved = try await vault.enableFaceID(.manual, pin: "0013", verification: proof, for: profiles)
        let prompt = try await reopened.faceIDPreference()
        let opening = try await reopened.opening()
        let entry = opening.entry
        XCTAssertEqual(opening.faceID, saved)
        XCTAssertEqual(prompt, saved)
        XCTAssertEqual(entry, .locked(length: 4))
        let unlocked = try await reopened.unlockWithFaceID(saved, verification: proof)
        XCTAssertEqual(unlocked, profiles)
        try await expectUnavailable { try await vault.disableFaceID(for: initial) }
        try await vault.disableFaceID(for: profiles)
        try await expectUnavailable { _ = try await reopened.unlockWithFaceID(saved, verification: proof) }
        let fallback = try await reopened.unlock("0013")
        XCTAssertEqual(fallback, profiles)
    }

    func testPromptCompletionChecksExpiryAndRollbackAcrossReopen() async throws {
        let (vault, reopened) = isolatedVaults()
        let profiles = try await vault.setUp("019")
        let end = Date().addingTimeInterval(3600)
        let timed = try await vault.enableFaceID(.deadline(end), pin: "019", verification: proof, for: profiles)
        let before = try await reopened.faceIDPreference(at: end.addingTimeInterval(-1))
        XCTAssertEqual(before, timed)
        try await expectUnavailable { _ = try await vault.unlockWithFaceID(timed, verification: proof, at: end) }
        let consumed = try await reopened.faceIDPreference(at: end.addingTimeInterval(-1))
        XCTAssertNil(consumed)
        let second = try await reopened.enableFaceID(
            .duration(minutes: 30), pin: "019", verification: proof, for: profiles)
        guard case .timed(let start, _) = second.window else { return XCTFail("Timed grant became manual") }
        let seen = try await vault.faceIDPreference(at: start.addingTimeInterval(120))
        XCTAssertEqual(seen, second)
        let rollback = try await reopened.entry(at: start.addingTimeInterval(90))
        XCTAssertEqual(rollback, .locked(length: 3))
        let later = try await vault.faceIDPreference(at: start.addingTimeInterval(180))
        XCTAssertNil(later)
    }

    func testEnrollmentChangePINChangeAndPauseInvalidatePendingPrompts() async throws {
        let (vault, reopened) = isolatedVaults()
        let profiles = try await vault.setUp("1234")
        let initial = try await vault.enableFaceID(.manual, pin: "1234", verification: proof, for: profiles)
        try await expectUnavailable {
            _ = try await reopened.unlockWithFaceID(initial, verification: .simulated(Data([0x40])))
        }
        let afterChange = try await vault.faceIDPreference()
        XCTAssertNil(afterChange)
        let pending = try await reopened.enableFaceID(.manual, pin: "1234", verification: proof, for: profiles)
        try await vault.changePIN("001122", for: profiles)
        let afterPIN = try await reopened.faceIDPreference()
        XCTAssertNil(afterPIN)
        let fresh = try await reopened.enableFaceID(.manual, pin: "001122", verification: proof, for: profiles)
        try await expectUnavailable { _ = try await vault.unlockWithFaceID(pending, verification: proof) }
        let accepted = try await vault.unlockWithFaceID(fresh, verification: proof)
        XCTAssertEqual(accepted, profiles)
        _ = try await vault.beginPause(.manual, pin: "001122")
        try await expectUnavailable { _ = try await reopened.unlockWithFaceID(fresh, verification: proof) }
        try await expectUnavailable {
            _ = try await reopened.enableFaceID(.manual, pin: "001122", verification: proof, for: profiles)
        }
        try await reopened.resumePIN()
        let resumed = try await vault.faceIDPreference()
        XCTAssertNil(resumed)
        let entry = try await vault.entry()
        XCTAssertEqual(entry, .locked(length: 6))
    }

    func testFaceIDCannotResetPINFailuresOrBypassCooldown() async throws {
        let (vault, reopened) = isolatedVaults()
        let profiles = try await vault.setUp("0031")
        let saved = try await vault.enableFaceID(.manual, pin: "0031", verification: proof, for: profiles)
        for _ in 0..<4 {
            do {
                _ = try await vault.unlock("5")
                XCTFail("Accepted an incorrect PIN")
            } catch PrivateWebVault.Failure.wrong {}
        }
        let accepted = try await reopened.unlockWithFaceID(saved, verification: proof)
        XCTAssertEqual(accepted, profiles)
        do {
            _ = try await vault.enableFaceID(.manual, pin: "5", verification: proof, for: profiles)
            XCTFail("Face ID reset the PIN failure counter")
        } catch PrivateWebVault.Failure.wait(let seconds) {
            XCTAssertGreaterThan(seconds, 0)
        }
        let suppressed = try await reopened.faceIDPreference()
        XCTAssertNil(suppressed)
        do {
            _ = try await reopened.unlockWithFaceID(saved, verification: proof)
            XCTFail("Face ID bypassed an active PIN cooldown")
        } catch PrivateWebVault.Failure.wait(let seconds) {
            XCTAssertGreaterThan(seconds, 0)
        }
    }
}
#endif

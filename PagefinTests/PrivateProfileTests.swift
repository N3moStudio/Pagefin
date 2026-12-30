import XCTest

@testable import Pagefin

#if DEBUG && targetEnvironment(simulator)
final class PrivateProfileTests: XCTestCase {
    private func makeVault() -> PrivateWebVault {
        let vault = PrivateWebVault(service: "studio.n3mo.Pagefin.vaultTests." + UUID().uuidString)
        addTeardownBlock { await vault.eraseTestRecord() }
        return vault
    }

    func testNewAccountIsSelectedInOneWriteAndCannotReuseAnOldList() async throws {
        let vault = makeVault()
        let first = try await vault.setUp("1132")
        let created = try await vault.addAndSelectProfile(to: first)
        XCTAssertEqual(created.ids, first + [created.added])
        XCTAssertEqual(created.preferences.lastProfile, created.added)
        do {
            _ = try await vault.addAndSelectProfile(to: first)
            XCTFail("A stale add duplicated the new profile")
        } catch PrivateWebVault.Failure.unavailable {}
        let stored = try await vault.preferences(for: created.ids)
        XCTAssertEqual(stored, created.preferences)
    }

    func testClearingAnAccountImmediatelyDetachesOldWebsiteStore() async throws {
        let vault = makeVault()
        let first = try await vault.setUp("1024")
        let ids = try await vault.addProfile(to: first)
        let view = InstagramFocus(messagesOnly: true)
        _ = try await vault.select(ids[1], view: view, in: ids)
        _ = try await vault.rename(ids[1], to: " Work  profile  ", in: ids)
        try await vault.retire(ids[1], remove: false, in: ids)
        // Reenter before WebKit gets a chance to erase anything.
        let reopened = try await vault.unlock("1024")
        XCTAssertEqual(reopened.count, 2)
        XCTAssertEqual(reopened[0], ids[0])
        XCTAssertNotEqual(reopened[1], ids[1])
        let settings = try await vault.preferences(for: reopened)
        XCTAssertEqual(settings.lastProfile, reopened[1])
        XCTAssertEqual(settings.name(for: reopened[1], in: reopened), "Work profile")
        XCTAssertEqual(settings.view(for: reopened[1]), view)
        XCTAssertNil(settings.names?[ids[1]])
        XCTAssertNil(settings.views[ids[1]])
        let pending = try await vault.pendingRemoval()
        XCTAssertEqual(pending, [ids[1]])
        do {
            _ = try await vault.select(ids[1], in: ids)
            XCTFail("A stale menu revived a retired profile")
        } catch PrivateWebVault.Failure.unavailable {}
        try await vault.removed(ids[1])
        let finished = try await vault.pendingRemoval()
        XCTAssertTrue(finished.isEmpty)
    }

    func testRemovingOneAccountKeepsOthersAndProtectsLastProfile() async throws {
        let vault = makeVault()
        let first = try await vault.setUp("1223")
        let ids = try await vault.addProfile(to: first)
        _ = try await vault.rename(ids[0], to: "Personal", in: ids)
        do {
            _ = try await vault.rename(ids[1], to: "personal", in: ids)
            XCTFail("Ambiguous profile accepted")
        } catch PrivateWebVault.NameFailure.duplicate {}
        _ = try await vault.select(ids[1], in: ids)
        _ = try await vault.beginPause(.manual, pin: "1223")
        do {
            try await vault.retire(ids[0], remove: true, in: ids)
            XCTFail("Removed a profile without authentication")
        } catch PrivateWebVault.Failure.unavailable {}
        try await vault.resumePIN()
        try await vault.retire(ids[1], remove: true, in: ids)
        let reopened = try await vault.unlock("1223")
        XCTAssertEqual(reopened, first)
        let settings = try await vault.preferences(for: first)
        XCTAssertEqual(settings.lastProfile, first[0])
        XCTAssertEqual(settings.name(for: first[0], in: first), "Personal")
        do {
            try await vault.retire(first[0], remove: true, in: first)
            XCTFail("Removed the only profile")
        } catch PrivateWebVault.Failure.unavailable {}
        let reset = try await vault.rename(first[0], to: "   ", in: first)
        XCTAssertEqual(reset.name(for: first[0], in: first), "Account 1")
    }
}
#endif

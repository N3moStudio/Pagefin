import XCTest

final class PrivateWebUITests: XCTestCase {
    @MainActor func testLockedWebProfilesAndBackgroundReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-PrivateWebFixture"]
        app.launchEnvironment["PagefinTestKey"] = UUID().uuidString
        app.launch()

        func tap(_ button: XCUIElement) {
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 30))
            button.tap()
        }
        func capture(_ title: String) {
            let snapshot = XCTAttachment(screenshot: app.screenshot())
            snapshot.name = title
            snapshot.lifetime = .keepAlways
            add(snapshot)
        }
        func openPrivate(holdIcon: Bool = false) {
            tap(app.tabBars.buttons["Settings"])
            let about = app.buttons["about"]
            if !about.wait(for: \.isHittable, toEqual: true, timeout: 5) { app.swipeUp() }
            tap(about)
            if holdIcon {
                let icon = app.descendants(matching: .any)["privateIcon"].firstMatch
                XCTAssertTrue(icon.wait(for: \.isHittable, toEqual: true, timeout: 20))
                icon.press(forDuration: 1.2)
            } else {
                tap(app.buttons["openPrivate"])
            }
            XCTAssertTrue(app.buttons["privateKey1"].waitForExistence(timeout: 20))
            XCTAssertFalse(app.webViews.firstMatch.exists)
        }
        func enter(_ code: String) {
            for digit in code { app.buttons["privateKey" + String(digit)].tap() }
        }
        func checkLibrary() {
            XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 30))
            XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
            XCTAssertFalse(app.webViews.firstMatch.exists)
            XCTAssertFalse(app.buttons["privateKey1"].exists)
        }
        let account = app.staticTexts["privateAccount"]
        openPrivate()
        capture("Private PIN setup")
        let two = app.buttons["privateKey2"]
        let zero = app.buttons["privateKey0"]
        XCTAssertTrue(zero.isHittable)
        XCTAssertEqual(two.frame.width, two.frame.height, accuracy: 1)
        XCTAssertEqual(two.frame.midX, zero.frame.midX, accuracy: 1)
        XCTAssertGreaterThanOrEqual(two.frame.width, 56)
        let edit = app.buttons["privateEdit"]
        XCTAssertEqual(edit.label, "Cancel")
        tap(two)
        XCTAssertEqual(edit.label, "Delete")
        tap(edit)
        XCTAssertEqual(edit.label, "Cancel")
        let pin = "18640273"
        enter(pin)
        XCTAssertTrue(app.staticTexts["privatePrompt"].wait(for: \.label, toEqual: "Confirm Pagefin PIN", timeout: 10))
        enter(pin)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(
            app.webViews.staticTexts["Local private browser fixture"].firstMatch.waitForExistence(timeout: 30))
        capture("Local test profile")
        tap(app.buttons["privateAccounts"])
        tap(app.buttons["Add account"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 2", timeout: 20))
        tap(app.buttons["privateAccounts"])
        tap(app.buttons["Account 1"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 1", timeout: 20))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        app.activate()
        checkLibrary()
        capture("Library after Home")
        openPrivate(holdIcon: true)
        enter("00000000")
        XCTAssertTrue(app.staticTexts["privateError"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.webViews.firstMatch.exists)
        enter(pin)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        tap(app.buttons["closePrivate"])
        checkLibrary()
        openPrivate()
        XCTAssertEqual(app.staticTexts["privatePrompt"].label, "Enter Pagefin PIN")
        capture("Pagefin PIN keypad")
        tap(edit)
        checkLibrary()
    }
}

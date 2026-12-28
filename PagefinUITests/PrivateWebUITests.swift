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
        func openPrivate(holdIcon: Bool = false, paused: Bool = false) {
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
            if paused {
                XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
                XCTAssertFalse(app.buttons["privateKey1"].exists)
            } else {
                XCTAssertTrue(app.buttons["privateKey1"].waitForExistence(timeout: 20))
                XCTAssertFalse(app.webViews.firstMatch.exists)
            }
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
        let account = app.buttons["privateAccounts"]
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
        let pin = "016402"
        enter(pin)
        tap(app.buttons["privateNext"])
        XCTAssertTrue(app.staticTexts["privatePrompt"].wait(for: \.label, toEqual: "Confirm Pagefin PIN", timeout: 10))
        enter(pin)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(
            app.webViews.staticTexts["Local private browser fixture"].firstMatch.waitForExistence(timeout: 30))
        XCTAssertFalse(app.staticTexts["Local test"].exists)
        XCTAssertFalse(app.staticTexts["privateAccount"].exists)
        capture("Local test profile")
        tap(app.buttons["privateAccounts"])
        tap(app.buttons["Add account"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 2", timeout: 20))
        tap(account)
        tap(app.buttons["Instagram view"])
        let calm = app.segmentedControls.buttons["Calm"].firstMatch
        tap(calm)
        capture("Instagram view Calm")
        let messages = app.switches["messagesOnly"].firstMatch
        XCTAssertTrue(messages.waitForExistence(timeout: 15))
        messages.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        // Individual segments can report enabled while their parent is disabled.
        // Verify the visible state and the resulting route instead.
        XCTAssertTrue(
            messages.value as? String == "1"
                || app.staticTexts["Open the inbox directly. Turn this off to restore your previous choices."]
                    .firstMatch.waitForExistence(timeout: 10)
        )
        capture("Instagram view DMs Only")
        tap(app.buttons["saveInstagramView"])
        XCTAssertTrue(app.webViews.staticTexts["Inbox fixture"].firstMatch.waitForExistence(timeout: 30))
        tap(account)
        tap(app.buttons["Account 1"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 1", timeout: 20))

        XCTAssertTrue(app.webViews.staticTexts["Home fixture"].firstMatch.waitForExistence(timeout: 30))
        tap(account)
        tap(app.buttons["Account 2"])
        XCTAssertTrue(app.webViews.staticTexts["Inbox fixture"].firstMatch.waitForExistence(timeout: 30))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        app.activate()
        checkLibrary()
        capture("Library after Home")
        openPrivate(holdIcon: true)
        enter("000000")
        XCTAssertTrue(app.staticTexts["privateError"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.webViews.firstMatch.exists)
        enter(pin)
        XCTAssertTrue(app.webViews.firstMatch.waitForExistence(timeout: 30))
        XCTAssertTrue(app.webViews.staticTexts["Inbox fixture"].firstMatch.waitForExistence(timeout: 30))
        tap(account)
        tap(app.buttons["Close private web"])
        checkLibrary()
        openPrivate()
        XCTAssertEqual(app.staticTexts["privatePrompt"].label, "Enter Pagefin PIN")
        capture("Pagefin PIN keypad")
        tap(edit)
        checkLibrary()
        openPrivate()
        enter(pin)
        tap(account)
        tap(app.buttons["Pause PIN"])
        let manual = app.segmentedControls.buttons["Manual"].firstMatch
        XCTAssertTrue(manual.waitForExistence(timeout: 15))
        capture("PIN duration")
        tap(app.segmentedControls.buttons["Date & time"].firstMatch)
        capture("PIN end date")
        tap(manual)
        capture("Manual PIN pause")
        tap(app.buttons["confirmPause"])
        XCTAssertTrue(app.buttons["privateKey1"].waitForExistence(timeout: 15))
        enter(pin)
        XCTAssertTrue(account.wait(for: \.isHittable, toEqual: true, timeout: 30))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        app.activate()
        checkLibrary()
        openPrivate(paused: true)
        tap(account)
        XCTAssertFalse(app.buttons["Change PIN"].exists)
        tap(app.buttons["Turn PIN On"])
        checkLibrary()
        openPrivate()
        XCTAssertEqual(app.staticTexts["privatePrompt"].label, "Enter Pagefin PIN")
    }
}

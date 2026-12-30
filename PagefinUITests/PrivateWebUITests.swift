import XCTest

final class PrivateWebUITests: XCTestCase {
    @MainActor func testLockedWebProfilesAndBackgroundReturn() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-PrivateWebFixture", "-privateWebHold", "Open inbox"]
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
        let start = account.frame
        let targetX = start.midX > app.frame.midX ? 0.25 : 0.75
        let destination = app.webViews.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: targetX, dy: 0.46))
        account.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: destination)
        XCTAssertGreaterThan(hypot(account.frame.midX - start.midX, account.frame.midY - start.midY), 40)
        XCTAssertFalse(app.buttons["privateProfiles"].exists)
        tap(account)
        XCTAssertTrue(app.buttons["privateSettings"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Report a bug"].exists)
        capture("Movable web toolbar")
        tap(account)
        XCTAssertTrue(app.buttons["privateProfiles"].waitForNonExistence(timeout: 5))
        account.press(forDuration: 0.8)
        XCTAssertFalse(app.buttons["privateSettings"].exists)
        XCTAssertTrue(app.webViews.staticTexts["Inbox fixture"].firstMatch.waitForExistence(timeout: 20))
        tap(account)
        tap(app.buttons["privateHome"])
        XCTAssertTrue(app.webViews.staticTexts["Home fixture"].firstMatch.waitForExistence(timeout: 20))
        tap(account)
        tap(app.buttons["privateProfiles"])
        capture("Instagram accounts")
        tap(app.buttons["Add account"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 2", timeout: 20))
        tap(account)
        tap(app.buttons["privateSettings"])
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
        tap(app.buttons["privateProfiles"])
        tap(app.buttons["Account 1"])
        XCTAssertTrue(account.wait(for: \.label, toEqual: "Account 1", timeout: 20))

        XCTAssertTrue(app.webViews.staticTexts["Home fixture"].firstMatch.waitForExistence(timeout: 30))
        tap(account)
        tap(app.buttons["privateProfiles"])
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
        tap(app.buttons["privateSettings"])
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
        tap(app.buttons["privateSettings"])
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
        tap(app.buttons["privateSettings"])
        XCTAssertFalse(app.buttons["Change PIN"].exists)
        tap(app.buttons["Turn PIN On"])
        checkLibrary()
        openPrivate()
        XCTAssertEqual(app.staticTexts["privatePrompt"].label, "Enter Pagefin PIN")
    }

    @MainActor func testTimedFaceIDCancellationRetryAndPINOnly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-PrivateWebFixture", "-PrivateFaceIDFixture"]
        app.launchEnvironment["PagefinTestKey"] = UUID().uuidString
        app.launch()

        let accounts = app.buttons["privateAccounts"]
        let keypad = app.buttons["privateKey1"]
        let retry = app.buttons["privateUseFaceID"]
        let prompt = app.staticTexts["privatePrompt"]
        let fixture = app.webViews.staticTexts["Local private browser fixture"].firstMatch

        func tap(_ button: XCUIElement) {
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 20))
            button.tap()
        }
        func capture(_ title: String) {
            let image = XCTAttachment(screenshot: app.screenshot())
            image.name = title
            image.lifetime = .keepAlways
            add(image)
        }
        func enterFixturePIN() {
            for digit in [4, 0, 8, 1] { tap(app.buttons["privateKey\(digit)"]) }
        }
        func openLockedWeb() {
            tap(app.tabBars.buttons["Settings"])
            let about = app.buttons["about"]
            if !about.wait(for: \.isHittable, toEqual: true, timeout: 5) { app.swipeUp() }
            tap(about)
            tap(app.buttons["openPrivate"])
            XCTAssertTrue(keypad.wait(for: \.isHittable, toEqual: true, timeout: 20))
            XCTAssertFalse(app.webViews.firstMatch.exists)
        }
        func checkBrowser() {
            XCTAssertTrue(fixture.waitForExistence(timeout: 30))
            XCTAssertTrue(accounts.wait(for: \.isHittable, toEqual: true, timeout: 20))
            XCTAssertFalse(keypad.exists)
        }
        func closeBrowser() {
            tap(accounts)
            tap(app.buttons["privateSettings"])
            tap(app.buttons["Close private web"])
            XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 30))
            XCTAssertTrue(app.tabBars.buttons["Library"].isSelected)
            XCTAssertFalse(app.webViews.firstMatch.exists)
        }

        openLockedWeb()
        XCTAssertEqual(prompt.label, "Create Pagefin PIN")
        XCTAssertFalse(retry.exists)
        enterFixturePIN()
        tap(app.buttons["privateNext"])
        XCTAssertTrue(prompt.wait(for: \.label, toEqual: "Confirm Pagefin PIN", timeout: 10))
        enterFixturePIN()
        checkBrowser()

        tap(accounts)
        tap(app.buttons["privateSettings"])
        tap(app.buttons["Face ID & PIN"])
        // The Hours picker is rendered only for Duration.
        let hours = app.descendants(matching: .any)["faceIDHours"].firstMatch
        XCTAssertTrue(hours.waitForExistence(timeout: 15))
        capture("Face ID duration before enabling")
        let enable = app.buttons["enablePrivateFaceID"]
        if !enable.wait(for: \.isHittable, toEqual: true, timeout: 5) { app.swipeUp() }
        tap(enable)
        XCTAssertTrue(prompt.wait(for: \.label, toEqual: "Confirm Pagefin PIN", timeout: 15))
        XCTAssertFalse(retry.exists)
        enterFixturePIN()
        checkBrowser()
        closeBrowser()

        // The simulator cancels the first automatic prompt after enrollment.
        // Neither the browser nor the account menu can appear before retry.
        openLockedWeb()
        XCTAssertTrue(
            app.staticTexts["privateError"].wait(
                for: \.label, toEqual: "Enter your PIN or try Face ID again.", timeout: 20))
        XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 20))
        XCTAssertTrue(retry.isEnabled)
        XCTAssertFalse(accounts.exists)
        XCTAssertFalse(app.webViews.firstMatch.exists)
        capture("Canceled Face ID with PIN and retry")
        tap(retry)
        checkBrowser()

        tap(accounts)
        tap(app.buttons["privateSettings"])
        tap(app.buttons["Face ID & PIN"])
        tap(app.buttons["disablePrivateFaceID"])
        checkBrowser()
        closeBrowser()

        openLockedWeb()
        XCTAssertEqual(prompt.label, "Enter Pagefin PIN")
        XCTAssertFalse(retry.exists)
        capture("PIN only after disabling Face ID")
        enterFixturePIN()
        checkBrowser()
        closeBrowser()
    }
}

extension PrivateWebUITests {
    @MainActor func testFilterEditPreservesDraftAndNamedProfile() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-PrivateWebFixture"]
        app.launchEnvironment["PagefinTestKey"] = UUID().uuidString
        app.launch()
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 20))
            element.tap()
        }
        tap(app.tabBars.buttons["Settings"])
        let about = app.buttons["about"]
        if !about.wait(for: \.isHittable, toEqual: true, timeout: 5) { app.swipeUp() }
        tap(about)
        tap(app.buttons["openPrivate"])
        for i in 0...1 {
            for n in [2, 3, 4, 5] { tap(app.buttons["privateKey" + String(n)]) }
            if i == 0 { tap(app.buttons["privateNext"]) }
        }
        let accounts = app.buttons["privateAccounts"]
        let draft = app.webViews.buttons["Unsaved sample"].firstMatch
        tap(app.webViews.buttons["Prepare draft"].firstMatch)
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        tap(accounts)
        tap(app.buttons["privateProfiles"])
        tap(app.buttons["Edit account"])
        let field = app.textFields["privateAccountName"].firstMatch
        tap(field)
        field.typeText("Work")
        tap(app.buttons["savePrivateName"])
        XCTAssertTrue(accounts.wait(for: \.label, toEqual: "Work", timeout: 20))
        tap(accounts)
        tap(app.buttons["privateSettings"])
        tap(app.buttons["Instagram view"])
        let grayscale = app.switches["privateGrayscale"].firstMatch
        XCTAssertTrue(grayscale.waitForExistence(timeout: 20))
        grayscale.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertEqual(grayscale.value as? String, "1")
        tap(app.buttons["saveInstagramView"])
        XCTAssertTrue(accounts.wait(for: \.isHittable, toEqual: true, timeout: 20))
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["webNotice"].exists)
        tap(accounts)
        tap(app.buttons["privateProfiles"])
        tap(app.buttons["Edit account"])
        XCTAssertTrue(field.waitForExistence(timeout: 15))
        XCTAssertEqual(field.value as? String, "Work")
        let screen = XCTAttachment(screenshot: app.screenshot())
        screen.name = "Private account settings"
        screen.lifetime = .keepAlways
        add(screen)
    }
}

extension PrivateWebUITests {
    @MainActor func testSharedPostReturnsToDraftAndBackgroundRetiresBothPages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-PrivateWebFixture", "-PrivateChatFixture"]
        app.launchEnvironment["PagefinTestKey"] = UUID().uuidString
        app.launch()
        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 20))
            element.tap()
        }
        tap(app.tabBars.buttons["Settings"])
        let about = app.buttons["about"]
        if !about.wait(for: \.isHittable, toEqual: true, timeout: 5) { app.swipeUp() }
        tap(about)
        tap(app.buttons["openPrivate"])
        for i in 0...1 {
            for n in [1, 3, 5, 8] { tap(app.buttons["privateKey" + String(n)]) }
            if i == 0 { tap(app.buttons["privateNext"]) }
        }
        let draft = app.webViews.buttons["Unsent draft"].firstMatch
        tap(app.webViews.buttons["Prepare draft"].firstMatch)
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        tap(app.webViews.links["First clip"].firstMatch)
        let first = app.webViews.staticTexts["Post one"].firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 20))
        XCTAssertFalse(draft.exists && draft.isHittable)
        XCTAssertTrue(app.buttons["privatePostSpeed"].exists)
        let snapshot = XCTAttachment(screenshot: app.screenshot())
        snapshot.name = "Shared post over local chat"
        snapshot.lifetime = .keepAlways
        add(snapshot)
        tap(app.buttons["privatePostOriginal"])
        tap(app.buttons["returnToChat"])
        XCTAssertTrue(draft.wait(for: \.isHittable, toEqual: true, timeout: 20))
        XCTAssertFalse(first.exists)
        tap(app.webViews.links["Second clip"].firstMatch)
        XCTAssertTrue(app.webViews.staticTexts["Post two"].firstMatch.waitForExistence(timeout: 20))
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 15) || app.state == .runningBackgroundSuspended)
        app.activate()
        XCTAssertTrue(app.navigationBars["Library"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.webViews.firstMatch.exists)
        XCTAssertFalse(app.buttons["returnToChat"].exists)
    }
}

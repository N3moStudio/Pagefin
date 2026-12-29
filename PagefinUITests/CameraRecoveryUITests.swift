import XCTest

final class CameraRecoveryUITests: XCTestCase {
    @MainActor func testRetryAppleAndKeepExperimentalBatchAfterCameraFailure() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-CameraRecoveryFixture"]
        app.launch()

        func tap(_ element: XCUIElement) {
            XCTAssertTrue(element.wait(for: \.isHittable, toEqual: true, timeout: 20))
            element.tap()
        }

        // A recoverable failure should re-enter the same Apple workflow
        // without changing the default or sending the user to Settings.
        let retry = app.buttons["retryCamera"]
        tap(app.buttons["quickScan"])
        tap(app.buttons["Simulate camera error"])
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Open Settings"].exists)
        tap(retry)
        XCTAssertTrue(app.buttons["Return one page"].waitForExistence(timeout: 10))
        tap(app.buttons["Cancel scan"])

        tap(app.tabBars.buttons["Settings"])
        tap(app.buttons["scannerSettings"])
        let apple = app.buttons["scanner-apple"]
        XCTAssertTrue(apple.wait(for: \.isSelected, toEqual: true, timeout: 10))
        tap(app.buttons["scanner-pagefin"])
        tap(app.navigationBars.buttons.firstMatch)
        tap(app.buttons["quickScan"])

        // The fixture stops the live feed immediately after staging page one.
        let done = app.buttons["liveDone"]
        let shutter = app.buttons["liveShutter"]
        XCTAssertTrue(retry.waitForExistence(timeout: 30))
        XCTAssertTrue(done.wait(for: \.label, toEqual: "Done (1)", timeout: 10))
        XCTAssertTrue(done.isEnabled)
        XCTAssertFalse(shutter.isEnabled)
        tap(retry)
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 20))
        XCTAssertEqual(done.label, "Done (1)")
        tap(shutter)
        XCTAssertTrue(done.wait(for: \.label, toEqual: "Done (2)", timeout: 20))
        XCTAssertTrue(done.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        XCTAssertFalse(retry.exists)
        tap(app.buttons["Close camera"])
        tap(app.buttons["Discard scans"])
        let settings = app.tabBars.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        if !settings.isSelected { tap(settings) }
        tap(app.buttons["scannerSettings"])
        tap(apple)
        XCTAssertTrue(apple.wait(for: \.isSelected, toEqual: true, timeout: 10))
    }
}

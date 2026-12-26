import XCTest

final class PagefinUITests: XCTestCase {
    @MainActor
    func testNavigationAndResume() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        for label in ["Library", "Tools", "Settings"] {
            app.tabBars.buttons[label].tap()
            let scan = app.buttons["quickScan"]
            XCTAssertTrue(scan.waitForExistence(timeout: 8))
            XCTAssertTrue(scan.isHittable)
        }
        attach("Settings")
        app.buttons["quickScan"].tap()
        let first = app.buttons["sample1"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        XCTAssertTrue(app.buttons["Review"].waitForExistence(timeout: 60))
        app.terminate()
        app.launchArguments = ["-UITesting"]
        app.launch()
        let draft = app.buttons["draft"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 12))
        draft.tap()
        XCTAssertTrue(app.buttons["Save"].waitForExistence(timeout: 8))
        attach("Recovered scan")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["document"].firstMatch.waitForExistence(timeout: 8))
    }

    @MainActor
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

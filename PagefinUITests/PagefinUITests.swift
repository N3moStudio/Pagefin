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
            if label == "Tools" { attach("Tools") }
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
        attach("Library")
        app.buttons["quickScan"].press(forDuration: 1)
        let append = app.buttons["Add to last scan"]
        XCTAssertTrue(append.waitForExistence(timeout: 8))
        append.tap()
        let second = app.buttons["sample2"]
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        second.tap()
        XCTAssertTrue(app.staticTexts["2 pages captured"].waitForExistence(timeout: 60))
        app.buttons["Review"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 8))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["document"].firstMatch.waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons.matching(identifier: "document").count, 1)
    }

    @MainActor
    func testInsertCompareAndExport() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        let quick = app.buttons["quickScan"]
        XCTAssertTrue(quick.waitForExistence(timeout: 10))
        quick.tap()
        let sample = app.buttons["sample1"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        sample.tap()
        XCTAssertTrue(app.buttons["Review"].waitForExistence(timeout: 60))
        app.buttons["sample3"].tap()
        XCTAssertTrue(app.staticTexts["2 pages captured"].waitForExistence(timeout: 60))
        app.buttons["Review"].tap()
        let insert = app.buttons["Insert here"]
        XCTAssertTrue(insert.waitForExistence(timeout: 10))
        attach("Missing page")
        insert.tap()
        app.buttons["sample2"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 3"].waitForExistence(timeout: 60))
        XCTAssertFalse(insert.exists)
        app.buttons["Retake"].tap()
        app.buttons["sample1"].tap()
        XCTAssertTrue(app.buttons["Use retake"].waitForExistence(timeout: 60))
        attach("Compare retake")
        app.buttons["Use retake"].tap()
        app.buttons["Undo retake"].tap()
        app.buttons["Export"].tap()
        let prepare = app.buttons["prepare"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 10))
        prepare.tap()
        XCTAssertTrue(app.buttons["Inspect PDF"].waitForExistence(timeout: 40))
        attach("Measured export")
    }

    @MainActor
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

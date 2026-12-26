import XCTest

final class PagefinUITests: XCTestCase {
    @MainActor
    func testGuidedCaptureAndCleanup() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        app.buttons["Camera sample"].tap()
        let shutter = app.buttons["Capture page"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 10))
        XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 20))
        for number in 1...2 {
            shutter.tap()
            let keep = app.buttons["Keep page"]
            let total = app.staticTexts["\(number) captured"]
            let end = Date().addingTimeInterval(45)
            while !total.exists && !keep.exists && Date() < end { Thread.sleep(forTimeInterval: 0.25) }
            if keep.exists { keep.tap() }
            XCTAssertTrue(total.waitForExistence(timeout: 10))
            XCTAssertTrue(shutter.wait(for: \.isEnabled, toEqual: true, timeout: 20))
        }
        attach("Guided capture")
        app.buttons["cameraReview"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 10))
        app.buttons["Edit"].tap()
        app.buttons["Clean up page"].tap()
        let book = app.buttons["Book"]
        XCTAssertTrue(book.waitForExistence(timeout: 12))
        attach("Crop")
        book.tap()
        app.sliders["Page curve"].adjust(toNormalizedSliderPosition: 0.58)
        let apply = app.buttons["Apply"]
        XCTAssertTrue(apply.wait(for: \.isEnabled, toEqual: true, timeout: 25))
        attach("Book")
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 45))
        let reviewText = app.buttons["reviewText"]
        XCTAssertTrue(reviewText.wait(for: \.isHittable, toEqual: true, timeout: 12))
        reviewText.tap()
        let retry = app.buttons["retryOCR"]
        XCTAssertTrue(retry.waitForExistence(timeout: 10))
        retry.tap()
        XCTAssertTrue(app.buttons["undoOCR"].waitForExistence(timeout: 40))
        attach("Read text")
        app.buttons["Done"].tap()
        XCTAssertTrue(retry.waitForNonExistence(timeout: 10))
        let save = app.buttons["Save"]
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 10))
        save.tap()
        let document = app.buttons["document"].firstMatch
        XCTAssertTrue(document.wait(for: \.isHittable, toEqual: true, timeout: 12))
        document.press(forDuration: 1)
        XCTAssertTrue(app.buttons["Share PDF"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Save PDF to Files"].exists)
        attach("Quick actions")
    }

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
        let about = app.buttons["about"]
        XCTAssertTrue(about.waitForExistence(timeout: 8))
        XCTAssertFalse(about.frame.intersects(app.buttons["quickScan"].frame), "Scan covers About Pagefin")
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
        app.tabBars.buttons["Tools"].tap()
        app.buttons["tool-Convert to Word"].tap()
        app.buttons["document"].firstMatch.tap()
        let prepare = app.buttons["prepare"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 10))
        XCTAssertEqual(prepare.label, "Prepare Word")
        prepare.tap()
        XCTAssertTrue(app.buttons["Share or save to Files"].waitForExistence(timeout: 15))
        attach("Word export")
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
    func testAppearanceAndAbout() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["appearance"].tap()
        let increase = app.buttons["Increase interface size"]
        XCTAssertTrue(increase.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["quickScan"].exists)
        XCTAssertFalse(app.buttons["Decrease interface size"].isEnabled)
        attach("Appearance")
        increase.tap()
        XCTAssertTrue(app.staticTexts["Extra compact"].waitForExistence(timeout: 5))
        app.buttons["Reset to Ultra compact"].tap()
        XCTAssertTrue(app.staticTexts["Ultra compact"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["about"].tap()
        let copy = app.buttons["Copy diagnostics"]
        XCTAssertTrue(copy.waitForExistence(timeout: 10))
        copy.tap()
        XCTAssertTrue(app.buttons["Diagnostics copied"].waitForExistence(timeout: 5))
        attach("About")
    }

    @MainActor
    func testExcel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Tools"].tap()
        app.buttons["tool-Tables to Excel"].tap()
        app.buttons["Choose from Files or Photos"].tap()
        app.buttons["Sample invoice"].tap()
        let prepare = app.buttons["Prepare Excel file"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 60))
        prepare.tap()
        XCTAssertTrue(app.buttons["Share Excel file"].waitForExistence(timeout: 12))
        attach("Excel")
    }

    @MainActor
    func testSharePDF() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        app.buttons["sample1"].tap()
        XCTAssertTrue(app.buttons["Review"].waitForExistence(timeout: 60))
        app.buttons["Review"].tap()
        app.buttons["Share"].tap()
        let copy = app.descendants(matching: .any)["Copy"].firstMatch
        XCTAssertTrue(copy.waitForExistence(timeout: 18))
        attach("Share sheet")
    }

    @MainActor
    private func attach(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}

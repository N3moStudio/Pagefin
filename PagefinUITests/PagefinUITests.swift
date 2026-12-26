import XCTest

final class PagefinUITests: XCTestCase {
    @MainActor
    func testScannerHandoffAndCleanup() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        let finish = app.buttons["Return two pages"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Files"].exists)
        finish.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 60))
        attach("Batch review")
        app.buttons["Edit"].tap()
        app.buttons["Clean up page"].tap()
        let book = app.buttons["Book"]
        XCTAssertTrue(book.waitForExistence(timeout: 12))
        let corner = app.descendants(matching: .any)["corner0"].firstMatch
        XCTAssertTrue(corner.waitForExistence(timeout: 10))
        attach("Crop")
        let start = corner.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.55))
        start.press(forDuration: 0.45, thenDragTo: start.withOffset(CGVector(dx: 25, dy: 40)))
        XCTAssertTrue(app.buttons["Apply"].wait(for: \.isEnabled, toEqual: true, timeout: 5))
        app.buttons["Full page"].tap()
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
        let first = app.buttons["Return one page"]
        XCTAssertTrue(first.waitForExistence(timeout: 8))
        first.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: 60))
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
        let second = app.buttons["Return one page"]
        XCTAssertTrue(second.waitForExistence(timeout: 10))
        second.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: 60))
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
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ImportFixtures"]
        app.launch()
        let quick = app.buttons["import"]
        XCTAssertTrue(quick.waitForExistence(timeout: 10))
        quick.tap()
        app.buttons["Test fixtures"].tap()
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
        app.buttons["Choose theme"].tap()
        let theme = app.buttons["Afterhours"]
        XCTAssertTrue(theme.waitForExistence(timeout: 8))
        attach("Themes")
        theme.tap()
        XCTAssertTrue(theme.waitForNonExistence(timeout: 8))
        increase.tap()
        XCTAssertTrue(app.staticTexts["Extra compact"].waitForExistence(timeout: 5))
        app.buttons["Reset to Ultra compact"].tap()
        XCTAssertTrue(app.staticTexts["Ultra compact"].waitForExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["about"].tap()
        XCTAssertTrue(app.navigationBars["About Pagefin"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["Copy diagnostics"].exists)
        attach("About")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["diagnostics"].tap()
        let toggle = app.switches["logging"].firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        let control = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5))
        if (toggle.value as? String) == "0" { control.tap() }
        let copy = app.buttons["Copy diagnostics"]
        XCTAssertTrue(copy.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        app.tabBars.buttons["Library"].tap()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["diagnostics"].tap()
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        attach("Diagnostics")
        copy.tap()
        XCTAssertTrue(app.buttons["Diagnostics copied"].waitForExistence(timeout: 5))
        control.tap()
        app.buttons["Clear log"].tap()
        app.buttons["Erase events"].tap()
        XCTAssertTrue(app.buttons["Share diagnostics"].waitForNonExistence(timeout: 5))
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["appearance"].tap()
        app.buttons["Choose theme"].tap()
        app.buttons["Porcelain"].tap()
    }

    @MainActor
    private func dismissImportMenu(_ app: XCUIApplication) {
        // iOS can present a popover with an outside-tap dismissal instead
        // of a sheet with a visible cancel action.
        if app.buttons["Cancel"].exists {
            app.buttons["Cancel"].tap()
        } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.07, dy: 0.72)).tap()
        }
        XCTAssertTrue(app.buttons["Files"].waitForNonExistence(timeout: 6))
    }

    @MainActor
    func testImportAndToolSources() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        app.buttons["Cancel scan"].tap()
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 8))
        app.buttons["import"].tap()
        XCTAssertTrue(app.buttons["Files"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Photos"].exists)
        for button in ["Apple scanner", "Guided scan", "Scan pages", "Return two pages"] {
            XCTAssertFalse(app.buttons[button].exists)
        }
        attach("Import")
        dismissImportMenu(app)
        app.tabBars.buttons["Tools"].tap()
        for name in [
            "Extract text", "Convert to Word", "Export images", "Handwriting", "Tables to Excel", "Compress PDF",
        ] {
            app.buttons["tool-" + name].tap()
            let source = app.buttons["Choose from Files or Photos"]
            XCTAssertTrue(source.waitForExistence(timeout: 8))
            let empty = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "No saved scans")
            ).firstMatch
            XCTAssertTrue(empty.waitForExistence(timeout: 8))
            XCTAssertLessThanOrEqual(source.frame.maxY, empty.frame.minY)
            XCTAssertGreaterThan(source.frame.height, 44)
            if name == "Extract text" {
                attach("Tool source")
                source.tap()
                XCTAssertTrue(app.buttons["Files"].waitForExistence(timeout: 8))
                XCTAssertTrue(app.buttons["Photos"].exists)
                XCTAssertFalse(app.buttons["Scan pages"].exists)
                dismissImportMenu(app)
            }
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testExcel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ImportFixtures"]
        app.launch()
        app.tabBars.buttons["Tools"].tap()
        app.buttons["tool-Tables to Excel"].tap()
        app.buttons["Choose from Files or Photos"].tap()
        app.buttons["Test fixtures"].tap()
        let invoice = app.buttons["Sample invoice"]
        XCTAssertTrue(invoice.waitForExistence(timeout: 10))
        XCTAssertTrue(invoice.wait(for: \.isHittable, toEqual: true, timeout: 8))
        invoice.tap()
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
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ImportFixtures"]
        app.launch()
        app.buttons["import"].tap()
        app.buttons["Test fixtures"].tap()
        let sample = app.buttons["sample1"]
        XCTAssertTrue(sample.waitForExistence(timeout: 10))
        XCTAssertTrue(sample.wait(for: \.isHittable, toEqual: true, timeout: 8))
        sample.tap()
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

import XCTest

final class PagefinUITests: XCTestCase {
    // Intel's CPU-backed Vision can still be reading the second generated
    // page at 60 seconds. Wait on actual UI state, with a longer ceiling
    // on the fallback runner only. The ARM test budget stays unchanged.
    #if arch(x86_64)
    private let processingTimeout: TimeInterval = 180
    #else
    private let processingTimeout: TimeInterval = 60
    #endif

    @MainActor func testManageAndMarkup() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        let scan = app.buttons["Return one page"]
        XCTAssertTrue(scan.waitForExistence(timeout: 10))
        scan.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: processingTimeout))
        app.buttons["Edit"].tap()
        app.buttons["Markup & redact"].tap()
        let close = app.buttons["closeMarkup"]
        XCTAssertTrue(close.wait(for: \.isHittable, toEqual: true, timeout: 10))
        attach("Markup")
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
        let save = app.navigationBars.buttons["Save"]
        XCTAssertTrue(save.wait(for: \.isHittable, toEqual: true, timeout: 10))
        save.tap()
        let manage = app.buttons["manageScans"]
        XCTAssertTrue(manage.wait(for: \.isHittable, toEqual: true, timeout: 10))
        manage.tap()
        let row = app.buttons["selectScan"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 8))
        row.tap()
        let batch = app.buttons["batchExport"]
        XCTAssertTrue(batch.wait(for: \.isHittable, toEqual: true, timeout: 10))
        attach("Manage scans")
        batch.tap()
        XCTAssertTrue(app.navigationBars["Batch export"].waitForExistence(timeout: 10))
        attach("Batch export")
    }

    @MainActor func testRedactionPreviewAndDiscardProtection() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        let scan = app.buttons["Return one page"]
        XCTAssertTrue(scan.waitForExistence(timeout: 10))
        scan.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: processingTimeout))
        app.buttons["Edit"].tap()
        app.buttons["Markup & redact"].tap()
        let page = app.descendants(matching: .any)["markupPage"]
        XCTAssertTrue(page.wait(for: \.isHittable, toEqual: true, timeout: 10))
        let preview = app.buttons["previewMarkup"]
        XCTAssertFalse(preview.isEnabled)
        page.tap()
        let ok = app.alerts.buttons["OK"]
        XCTAssertTrue(ok.waitForExistence(timeout: 5))
        ok.tap()
        XCTAssertFalse(preview.isEnabled)
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.76, dy: 0.36))
        let end = page.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.12))
        start.press(forDuration: 0.15, thenDragTo: end)
        XCTAssertTrue(preview.wait(for: \.isEnabled, toEqual: true, timeout: 5))
        preview.tap()
        XCTAssertTrue(app.buttons["Share edited PDF"].waitForExistence(timeout: 20))
        attach("Redacted copy")
        let close = app.buttons["closeMarkup"]
        close.tap()
        let discard = app.buttons["Discard edits"]
        XCTAssertTrue(discard.waitForExistence(timeout: 5))
        discard.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 10))
    }

    @MainActor func testCardAndSignature() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["folders"].tap()
        app.buttons["New folder"].tap()
        let name = app.textFields["Folder name"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("Receipts")
        app.alerts.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Receipts"].waitForExistence(timeout: 8))
        attach("Folders")
        app.tabBars.buttons["Tools"].tap()
        app.buttons["mode-ID card"].tap()
        app.buttons["Start scan"].tap()
        let finish = app.buttons["Return two pages"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        finish.tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: processingTimeout))
        attach("ID card")
        app.buttons["Edit"].tap()
        app.buttons["Sign page"].tap()
        XCTAssertTrue(app.buttons["Place"].waitForExistence(timeout: 10))
        attach("Sign page")
        app.segmentedControls.buttons["Stamp"].tap()
        app.buttons["Received"].tap()
        attach("Received stamp")
        let place = app.buttons["Place"]
        XCTAssertTrue(place.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        place.tap()
        let apply = app.buttons["Apply"]
        XCTAssertTrue(apply.waitForExistence(timeout: 8))
        apply.tap()
        XCTAssertTrue(apply.waitForNonExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].exists)
    }

    @MainActor func testReviewConflictingNumberAndUndo() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ImportFixtures", "-NumberConflictFixture"]
        app.launch()
        app.buttons["import"].tap()
        app.buttons["Test fixtures"].tap()
        let fixture = app.buttons["sampleConflict"]
        XCTAssertTrue(fixture.wait(for: \.isHittable, toEqual: true, timeout: 10))
        fixture.tap()
        let check = app.buttons["checkNumbers"]
        XCTAssertTrue(check.wait(for: \.isHittable, toEqual: true, timeout: processingTimeout))
        check.tap()
        let compare = app.buttons["compareNumbers"]
        let transcript = app.textViews["Page text"]
        @MainActor func chooseAlternative(capture: Bool = false) {
            XCTAssertTrue(compare.wait(for: \.isHittable, toEqual: true, timeout: 10))
            compare.tap()
            let alternative = app.buttons["alternateNumber"].firstMatch
            XCTAssertTrue(alternative.wait(for: \.isHittable, toEqual: true, timeout: 10))
            if capture { attach("Compare numbers") }
            alternative.tap()
            let apply = app.navigationBars["Compare numbers"].buttons["Apply"]
            XCTAssertTrue(apply.wait(for: \.isEnabled, toEqual: true, timeout: 8))
            apply.tap()
            XCTAssertTrue(alternative.waitForNonExistence(timeout: 8))
            XCTAssertEqual(transcript.value as? String, "Booking reference MS-2604")
        }
        chooseAlternative(capture: true)
        app.buttons["undoOCR"].tap()
        XCTAssertTrue(compare.waitForExistence(timeout: 8))
        XCTAssertEqual(transcript.value as? String, "Booking reference MS-2601")
        chooseAlternative()
        app.navigationBars.buttons["Done"].tap()
        let text = app.buttons["reviewText"]
        XCTAssertTrue(text.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertFalse(check.exists)
        text.tap()
        XCTAssertTrue(transcript.waitForExistence(timeout: 10))
        XCTAssertEqual(transcript.value as? String, "Booking reference MS-2604")
        XCTAssertFalse(compare.exists)
    }

    @MainActor func testFilingSuggestionAfterOCR() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        app.buttons["favorites"].tap()
        app.buttons["addFavorite"].tap()
        let name = app.textFields["favoriteName"]
        XCTAssertTrue(name.waitForExistence(timeout: 8))
        name.tap()
        name.typeText("Contracts")
        let keywords = app.textFields["favoriteKeywords"]
        if !keywords.isHittable { app.swipeUp() }
        keywords.tap()
        keywords.typeText("Marina")
        app.navigationBars.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["addFavorite"].wait(for: \.isHittable, toEqual: true, timeout: 8))
        attach("Export favorites")
        app.tabBars.buttons["Library"].tap()
        app.buttons["quickScan"].tap()
        let finish = app.buttons["Return two pages"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["fileSuggestion"].exists)
        finish.tap()
        XCTAssertTrue(app.buttons["fileSuggestion"].waitForExistence(timeout: processingTimeout))
        attach("Filing suggestion")
        app.buttons["Dismiss filing notice"].tap()
        XCTAssertTrue(app.buttons["fileSuggestion"].waitForNonExistence(timeout: 8))
    }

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
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: processingTimeout))
        attach("Batch review")
        let enlarge = app.descendants(matching: .any)["enlargePage"].firstMatch
        XCTAssertTrue(enlarge.wait(for: \.isHittable, toEqual: true, timeout: 15))
        enlarge.tap()
        let reader = app.descendants(matching: .any)["readerPage"].firstMatch
        XCTAssertTrue(reader.wait(for: \.isHittable, toEqual: true, timeout: 15))
        reader.doubleTap()
        let zoomed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value != %@ AND value != nil", "100%"), object: reader)
        wait(for: [zoomed], timeout: 10)
        attach("Enlarged page")
        app.buttons["readerPrevious"].tap()
        XCTAssertTrue(app.navigationBars["Page 1 of 2"].waitForExistence(timeout: 10))
        app.buttons["readerNext"].tap()
        XCTAssertTrue(app.navigationBars["Page 2 of 2"].waitForExistence(timeout: 10))
        app.buttons["readerDone"].tap()
        XCTAssertTrue(app.buttons["Edit"].wait(for: \.isHittable, toEqual: true, timeout: 10))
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
        app.buttons["readingOptions"].tap()
        let options = app.navigationBars["OCR options"]
        XCTAssertTrue(options.waitForExistence(timeout: 8))
        attach("OCR options")
        options.buttons["Close"].tap()
        XCTAssertTrue(retry.wait(for: \.isHittable, toEqual: true, timeout: 8))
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
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: processingTimeout))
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
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: processingTimeout))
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
    func testUndoRetakeOffersToKeepTheCorrectedVersion() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        func tap(_ button: String, timeout: TimeInterval = 10) {
            let item = app.buttons[button]
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: timeout))
            item.tap()
        }
        tap("quickScan")
        tap("Return one page")
        tap("Retake", timeout: 60)
        tap("sample2")
        tap("Use retake", timeout: 60)
        tap("reviewText")
        let text = app.textViews.firstMatch
        XCTAssertTrue(text.wait(for: \.isHittable, toEqual: true, timeout: 10))
        text.tap()
        text.typeText("742016")
        let done = app.navigationBars.buttons["Done"]
        XCTAssertTrue(done.wait(for: \.isHittable, toEqual: true, timeout: 10))
        done.tap()
        tap("Undo retake")
        XCTAssertTrue(app.buttons["Discard retake"].waitForExistence(timeout: 10))
        attach("Protect edited retake")
        tap("Keep both pages")
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 10))
        tap("Page 2")
        tap("reviewText")
        XCTAssertTrue(text.waitForExistence(timeout: 10))
        let corrected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", "742016"), object: text)
        wait(for: [corrected], timeout: 10)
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
        XCTAssertTrue(app.staticTexts["Page 2 of 3"].waitForExistence(timeout: processingTimeout))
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
        let inspect = app.buttons["Inspect PDF"]
        XCTAssertTrue(inspect.wait(for: \.isHittable, toEqual: true, timeout: 40))
        XCTAssertTrue(app.buttons["Share or save to Files"].isHittable)
        attach("Measured export")
        inspect.tap()
        XCTAssertTrue(app.navigationBars["Preview"].waitForExistence(timeout: 10))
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
        // The toolbar menu dismisses when tapped outside its content.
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
            "Extract text", "Convert to Word", "PDF to images", "Handwriting", "Tables to Excel", "Compress PDF",
        ] {
            app.buttons["tool-" + name].tap()
            let pdfOnly = name == "PDF to images" || name == "Compress PDF"
            let file = app.buttons["toolFiles"]
            let photo = app.buttons["toolPhotos"]
            XCTAssertTrue(file.waitForExistence(timeout: 8))
            XCTAssertTrue(file.isHittable)
            XCTAssertEqual(file.label, pdfOnly ? "Choose PDF from Files" : "Files")
            XCTAssertEqual(photo.exists, !pdfOnly)
            XCTAssertFalse(app.buttons["Choose from Files or Photos"].exists)
            XCTAssertFalse(app.buttons["Scan pages"].exists)
            let purpose = app.staticTexts["toolPurpose"]
            XCTAssertTrue(purpose.waitForExistence(timeout: 8))
            XCTAssertGreaterThan(purpose.label.count, 30)
            let empty = app.descendants(matching: .any).matching(
                NSPredicate(format: "label CONTAINS %@", "No saved scans")
            ).firstMatch
            XCTAssertTrue(empty.waitForExistence(timeout: 8))
            XCTAssertLessThanOrEqual(purpose.frame.maxY, file.frame.minY)
            XCTAssertLessThanOrEqual(file.frame.maxY, empty.frame.minY)
            XCTAssertLessThan(file.frame.maxY, app.frame.midY)
            XCTAssertGreaterThanOrEqual(file.frame.height, 44)
            XCTAssertFalse(file.frame.intersects(app.tabBars.firstMatch.frame))
            if !pdfOnly {
                XCTAssertTrue(photo.isHittable)
                XCTAssertFalse(file.frame.intersects(photo.frame))
                XCTAssertEqual(photo.frame.minY, file.frame.minY, accuracy: 1)
                XCTAssertFalse(photo.frame.intersects(app.tabBars.firstMatch.frame))
            }
            attach(name + " input")
            app.navigationBars.buttons.firstMatch.tap()
        }
    }

    @MainActor
    func testNativeToolPickers() {
        continueAfterFailure = false
        for (name, action) in [("PDF to images", "toolFiles"), ("Handwriting", "toolPhotos")] {
            let app = XCUIApplication()
            app.launchArguments = ["-UITesting", "-ResetUITests"]
            app.launch()
            app.tabBars.buttons["Tools"].tap()
            app.buttons["tool-" + name].tap()
            let button = app.buttons[action]
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 15))
            button.tap()
            // The first launch of a system picker can present a blank sheet for
            // over 15 seconds before its controls join the accessibility tree.
            let pickerTimeout = processingTimeout
            let cancel = app.buttons["Cancel"].firstMatch
            if action == "toolPhotos" {
                // Photos replaces the loading sheet, including its Cancel button,
                // when the remote picker connects. Wait for the real toolbar.
                let ready = app.navigationBars["Photos"].buttons["Collections"].firstMatch
                XCTAssertTrue(ready.waitForExistence(timeout: pickerTimeout))
                XCTAssertTrue(ready.wait(for: \.isHittable, toEqual: true, timeout: 10))
            }
            XCTAssertTrue(cancel.waitForExistence(timeout: pickerTimeout))
            XCTAssertTrue(cancel.wait(for: \.isHittable, toEqual: true, timeout: 10))
            XCTAssertFalse(button.isHittable, "The system picker must cover the source screen")
            attach(name + " picker")
            cancel.tap()
            XCTAssertTrue(cancel.waitForNonExistence(timeout: 12))
            XCTAssertTrue(button.wait(for: \.isHittable, toEqual: true, timeout: 10))
            app.terminate()
        }
    }

    @MainActor
    func testToolSearchOpensThePageContainingCorrectedText() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        func tap(_ item: XCUIElement) {
            XCTAssertTrue(item.wait(for: \.isHittable, toEqual: true, timeout: 15))
            item.tap()
        }
        tap(app.buttons["quickScan"])
        tap(app.buttons["Return two pages"])
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: processingTimeout))
        tap(app.buttons["Page 1"])
        tap(app.buttons["reviewText"])
        let token = "87320165"
        let text = app.textViews.firstMatch
        tap(text)
        text.typeText(token)
        tap(app.navigationBars.buttons["Done"])
        tap(app.navigationBars.buttons["Save"])
        tap(app.tabBars.buttons["Tools"])
        tap(app.buttons["tool-Extract text"])
        let field = app.searchFields.firstMatch
        tap(field)
        field.typeText(token + "\n")
        let document = app.buttons["document"].firstMatch
        XCTAssertTrue(document.wait(for: \.isHittable, toEqual: true, timeout: 15))
        attach("Search inside a saved scan")
        document.tap()
        XCTAssertTrue(app.navigationBars["Text · Page 1"].waitForExistence(timeout: 15))
        let corrected = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS %@", token), object: text)
        wait(for: [corrected], timeout: 10)
        tap(app.navigationBars.buttons["Done"])
        XCTAssertTrue(app.staticTexts["Page 1 of 2"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Next match"].exists)
    }

    @MainActor
    func testSavedScanToImages() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.buttons["quickScan"].tap()
        app.buttons["Return two pages"].tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: processingTimeout))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["document"].firstMatch.waitForExistence(timeout: 8))
        app.tabBars.buttons["Tools"].tap()
        app.buttons["tool-PDF to images"].tap()
        let saved = app.buttons["document"].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8))
        attach("Image source library")
        saved.tap()
        let prepare = app.buttons["prepare"]
        XCTAssertTrue(prepare.waitForExistence(timeout: 12))
        XCTAssertEqual(prepare.label, "Prepare JPEG")
        attach("JPEG export")
        app.segmentedControls.buttons["PNG"].firstMatch.tap()
        XCTAssertEqual(prepare.label, "Prepare PNG")
        prepare.tap()
        XCTAssertTrue(app.buttons["Share or save to Files"].waitForExistence(timeout: 15))
        attach("PNG export")
    }

    @MainActor
    func testExcel() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ImportFixtures"]
        app.launch()
        app.tabBars.buttons["Tools"].tap()
        app.buttons["tool-Tables to Excel"].tap()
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

extension PagefinUITests {
    @MainActor
    func testReceiptModeOpensExpenseReviewAfterScanning() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests", "-ExpenseEntryFixture"]
        app.launch()
        app.tabBars.buttons["Tools"].tap()
        let more = app.buttons["mode-More"]
        XCTAssertTrue(more.waitForExistence(timeout: 10))
        more.tap()
        let receipt = app.buttons.matching(
            NSPredicate(format: "identifier == 'mode-Receipt' OR label == 'Receipt'")
        ).firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: 8))
        attach("Additional scan modes")
        receipt.tap()
        let start = app.buttons["Start scan"]
        XCTAssertTrue(start.wait(for: \.isHittable, toEqual: true, timeout: 8))
        start.tap()
        let finish = app.buttons["Return one page"]
        XCTAssertTrue(finish.waitForExistence(timeout: 10))
        XCTAssertFalse(app.navigationBars["Expenses"].exists)
        finish.tap()
        let expenses = app.navigationBars["Expenses"]
        XCTAssertTrue(expenses.waitForExistence(timeout: processingTimeout))
        let total = app.textFields["expense-Total"]
        let copy = app.buttons["expenseCopy"]
        XCTAssertTrue(total.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertTrue(copy.waitForExistence(timeout: 8))
        XCTAssertFalse(copy.isEnabled)
        total.tap()
        total.typeText("1234\n")
        XCTAssertTrue(copy.wait(for: \.isEnabled, toEqual: true, timeout: 8))
        let view = app.descendants(matching: .any)["expenseViewPage"].firstMatch
        XCTAssertTrue(view.wait(for: \.isHittable, toEqual: true, timeout: 10))
        view.tap()
        let preview = app.navigationBars["Receipt page 1"]
        XCTAssertTrue(preview.waitForExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["expensePreview"].firstMatch.waitForExistence(timeout: 10))
        preview.buttons.firstMatch.tap()
        XCTAssertTrue(expenses.waitForExistence(timeout: 10))
        XCTAssertTrue(total.wait(for: \.isHittable, toEqual: true, timeout: 10))
        XCTAssertEqual(total.value as? String, "1234")
        XCTAssertTrue(copy.isEnabled)
        attach("Receipt review")
        expenses.buttons["Done"].tap()
        XCTAssertTrue(app.staticTexts["Page 1 of 1"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testExperimentalCameraChoiceAndBatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let settings = app.buttons["scannerSettings"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10))
        settings.tap()
        let apple = app.buttons["scanner-apple"]
        let pagefin = app.buttons["scanner-pagefin"]
        XCTAssertTrue(apple.waitForExistence(timeout: 8))
        XCTAssertTrue(apple.isSelected)
        pagefin.tap()
        XCTAssertTrue(pagefin.wait(for: \.isSelected, toEqual: true, timeout: 5))
        attach("Scanner choice")
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["diagnostics"].tap()
        let log = app.switches["logging"].firstMatch
        XCTAssertTrue(log.waitForExistence(timeout: 8))
        if (log.value as? String) == "0" {
            log.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        }
        let testing = app.switches["cameraMeasurements"].firstMatch
        XCTAssertTrue(testing.waitForExistence(timeout: 8))
        testing.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        app.terminate()
        app.launchArguments = ["-UITesting"]
        app.launch()
        app.buttons["quickScan"].tap()
        let shutter = app.buttons["liveShutter"]
        let done = app.buttons["liveDone"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 12))
        XCTAssertTrue(done.wait(for: \.isEnabled, toEqual: true, timeout: 18))
        XCTAssertEqual(done.label, "Done (1)")
        XCTAssertFalse(app.buttons["Return two pages"].exists)
        attach("Experimental auto capture")
        app.buttons["liveMode"].tap()
        shutter.tap()
        XCTAssertTrue(done.wait(for: \.label, toEqual: "Done (2)", timeout: 12))
        let undo = app.buttons["Undo last capture"]
        XCTAssertTrue(undo.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        XCTAssertTrue(undo.isHittable)
        undo.tap()
        XCTAssertTrue(done.wait(for: \.label, toEqual: "Done (1)", timeout: 8))
        shutter.tap()
        XCTAssertTrue(done.wait(for: \.label, toEqual: "Done (2)", timeout: 12))
        XCTAssertTrue(done.wait(for: \.isEnabled, toEqual: true, timeout: 12))
        attach("Experimental manual capture")
        done.tap()
        XCTAssertTrue(app.staticTexts["Page 2 of 2"].waitForExistence(timeout: processingTimeout))
        app.buttons["Save"].tap()
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10))
        app.tabBars.buttons["Settings"].tap()
        app.buttons["diagnostics"].tap()
        let events = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS 'live.crop' AND label CONTAINS 'ocr.batch.end'"))
        XCTAssertTrue(events.firstMatch.waitForExistence(timeout: 10))
        log.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(testing.waitForNonExistence(timeout: 6))
        app.navigationBars.buttons.firstMatch.tap()
        settings.tap()
        apple.tap()
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["quickScan"].tap()
        XCTAssertTrue(app.buttons["Return two pages"].waitForExistence(timeout: 10))
        app.buttons["Cancel scan"].tap()
    }
}

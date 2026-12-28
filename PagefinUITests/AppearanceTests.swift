import UIKit
import XCTest

final class AppearanceTests: XCTestCase {
    // CI launches this test twice, once per simulator appearance. The app stays on System.
    @MainActor
    func testSystemContrast() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        XCTAssertTrue(app.buttons["quickScan"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.searchFields.firstMatch.waitForExistence(timeout: 8))
        let dark = try capture("Library")
        app.tabBars.buttons["Tools"].tap()
        XCTAssertTrue(app.buttons["tool-Convert to Word"].waitForExistence(timeout: 8))
        XCTAssertEqual(try capture("Tools"), dark)
        app.tabBars.buttons["Settings"].tap()
        let card = app.buttons["appearance"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertEqual(try capture("Settings", card: card, windowWidth: app.frame.width), dark)
        app.terminate()
    }

    @MainActor
    func testAppearanceOverrides() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let card = app.buttons["appearance"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        for choice in ["Dark", "Light", "System"] {
            card.tap()
            let option = app.segmentedControls.buttons[choice].firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 8))
            option.tap()
            app.navigationBars.buttons.firstMatch.tap()
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 8))
            let dark = try capture("Override \(choice)", card: card, windowWidth: app.frame.width)
            if choice != "System" { XCTAssertEqual(dark, choice == "Dark") }
        }
    }

    @MainActor
    func testSettingsSpacingChoices() throws {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-UITesting", "-ResetUITests"]
        app.launch()
        app.tabBars.buttons["Settings"].tap()
        let card = app.buttons["appearance"]
        let scanner = app.buttons["scannerSettings"]
        var previousHeight: CGFloat = 0
        for name in ["Compact", "Balanced", "Roomy"] {
            XCTAssertTrue(card.wait(for: \.isHittable, toEqual: true, timeout: 15))
            if name != "Compact" {
                card.tap()
                let choice = app.segmentedControls.buttons[name].firstMatch
                XCTAssertTrue(choice.waitForExistence(timeout: 12))
                if !choice.isHittable { app.scrollViews.firstMatch.swipeUp() }
                XCTAssertTrue(choice.wait(for: \.isHittable, toEqual: true, timeout: 10))
                choice.tap()
                XCTAssertTrue(choice.isSelected)
                app.navigationBars.buttons.firstMatch.tap()
            }
            XCTAssertTrue(scanner.wait(for: \.isHittable, toEqual: true, timeout: 15))
            XCTAssertGreaterThan(scanner.frame.height, previousHeight)
            previousHeight = scanner.frame.height
            let scan = app.buttons["quickScan"]
            XCTAssertTrue(scan.wait(for: \.isHittable, toEqual: true, timeout: 10))
            for item in ["diagnostics", "about"] {
                let support = app.buttons[item]
                XCTAssertTrue(support.wait(for: \.isHittable, toEqual: true, timeout: 10))
                XCTAssertFalse(support.frame.intersects(scan.frame), "Scan covers \(item) at \(name)")
            }
            let rendered = app.screenshot()
            // Stay above the Appearance icon so it cannot mask a missing title.
            let image = try XCTUnwrap(rendered.image.cgImage)
            let scale = CGFloat(image.width) / app.frame.width
            let title = try tones(
                image,
                in: CGRect(
                    x: 12 * scale, y: (card.frame.minY - 56) * scale,
                    width: CGFloat(image.width) * 0.55, height: 53 * scale))
            assertLegible(title, dark: title[title.count / 2] < 128, region: "Settings title")
            let shot = XCTAttachment(screenshot: rendered)
            shot.name = "Settings spacing \(name)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        let about = app.buttons["about"]
        if !about.isHittable { app.swipeUp() }
        XCTAssertTrue(about.wait(for: \.isHittable, toEqual: true, timeout: 15))
        app.terminate()
    }

    @MainActor
    private func capture(_ name: String, card: XCUIElement? = nil, windowWidth: CGFloat? = nil) throws -> Bool {
        let shot = XCUIScreen.main.screenshot()
        let image = try XCTUnwrap(shot.image.cgImage)
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        // Inspect the actual large navigation title and its background. Exclude
        // the status bar, trailing toolbar buttons and tab bar.
        let title = try tones(image, in: CGRect(x: w * 0.02, y: h * 0.115, width: w * 0.51, height: h * 0.115))
        let dark = title[title.count / 2] < 128
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "\(dark ? "Dark" : "Light") \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        assertLegible(title, dark: dark, region: name)
        if let card, let windowWidth {
            let frame = card.frame
            let scale = w / windowWidth
            let area = CGRect(
                x: (frame.minX + frame.width * 0.30) * scale,
                y: (frame.minY + frame.height * 0.15) * scale,
                width: frame.width * 0.57 * scale,
                height: frame.height * 0.7 * scale)
            let words = try tones(image, in: area)
            XCTAssertEqual(words[words.count / 2] < 128, dark)
            assertLegible(words, dark: dark, region: "Appearance card")
        }
        return dark
    }

    private func tones(_ screen: CGImage, in rect: CGRect) throws -> [UInt8] {
        let crop = try XCTUnwrap(screen.cropping(to: rect.integral))
        let w = crop.width
        let h = crop.height
        var gray = [UInt8](repeating: 0, count: w * h)
        try gray.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(
                CGContext(
                    data: bytes.baseAddress, width: w, height: h,
                    bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue))
            context.draw(crop, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return gray.sorted()
    }

    private func assertLegible(_ tones: [UInt8], dark: Bool, region: String) {
        let backdrop = Int(tones[tones.count / 2])
        let ink = Int(tones[dark ? tones.count - 1 - tones.count / 200 : tones.count / 200])
        XCTAssertGreaterThan(abs(ink - backdrop), 100, "\(region) has insufficient text contrast")
    }
}

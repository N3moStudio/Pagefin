import UIKit
import XCTest

@testable import Pagefin

// Detached view hierarchies and an isolated preferences domain. No application
// windows, document content or screen captures are needed for these checks.
final class PreviewTests: XCTestCase {
    @MainActor private func withPrivacy(_ body: (ScanPreviewPrivacy, UserDefaults) throws -> Void) throws {
        let suite = "PagefinPreviewTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        try body(ScanPreviewPrivacy(defaults: defaults), defaults)
    }

    @MainActor func testDefaultCoverIsOpaqueAndNoninteractiveAboveAnEditor() throws {
        try withPrivacy { privacy, defaults in
            XCTAssertNil(defaults.object(forKey: ScanPreviewPrivacy.preference))
            let window = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            let editor = UIButton(frame: window.bounds)
            editor.isSelected = true
            window.addSubview(editor)
            privacy.becameActive(in: window)
            XCTAssertEqual(window.subviews.count, 1)

            privacy.resignActive(in: nil)
            let shield = try XCTUnwrap(window.subviews.last)
            XCTAssertFalse(shield === editor)
            XCTAssertEqual(shield.frame, window.bounds)
            XCTAssertTrue(shield.isOpaque)
            XCTAssertFalse(shield.isHidden)
            XCTAssertEqual(shield.alpha, 1)
            let background = try XCTUnwrap(shield.backgroundColor)
            for style in [UIUserInterfaceStyle.light, .dark] {
                XCTAssertEqual(
                    background.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).cgColor.alpha, 1)
            }
            XCTAssertFalse(shield.isUserInteractionEnabled)
            XCTAssertTrue(shield.accessibilityElementsHidden)
            XCTAssertNil(shield.hitTest(CGPoint(x: 100, y: 100), with: nil))

            privacy.becameActive(in: window)
            XCTAssertNil(shield.superview)
            XCTAssertEqual(window.subviews.count, 1)
            XCTAssertTrue(window.subviews.first === editor)
            XCTAssertTrue(editor.isSelected)
            XCTAssertTrue(editor.isEnabled)
            XCTAssertFalse(editor.isHidden)
        }
    }

    @MainActor func testBackgroundReusesOneCoverAndDisconnectReleasesIt() throws {
        try withPrivacy { privacy, _ in
            let content = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 812))
            let other = UIView(frame: content.bounds)
            privacy.becameActive(in: content)
            privacy.resignActive(in: other)
            let first = try XCTUnwrap(content.subviews.last)
            XCTAssertTrue(other.subviews.isEmpty)

            // A transition can finish after willResignActive.
            content.addSubview(UIView())
            content.bounds.size = CGSize(width: 812, height: 375)
            privacy.resignActive(in: nil)
            privacy.resignActive(in: other)
            XCTAssertEqual(content.subviews.count, 2)
            XCTAssertTrue(content.subviews.last === first)
            XCTAssertEqual(first.frame, content.bounds)
            XCTAssertTrue(other.subviews.isEmpty)

            privacy.disconnect()
            privacy.disconnect()
            privacy.resignActive(in: nil)
            XCTAssertNil(first.superview)
            XCTAssertEqual(content.subviews.count, 1)
            privacy.becameActive(in: other)
            privacy.resignActive(in: nil)
            XCTAssertEqual(other.subviews.count, 1)
            XCTAssertEqual(content.subviews.count, 1)
            privacy.becameActive(in: nil)
            XCTAssertTrue(other.subviews.isEmpty)
        }
    }

    @MainActor func testPreferenceIsReadAtEachTransition() throws {
        try withPrivacy { privacy, defaults in
            let host = UIView(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
            defaults.set(false, forKey: ScanPreviewPrivacy.preference)
            privacy.becameActive(in: host)
            privacy.resignActive(in: host)
            XCTAssertTrue(host.subviews.isEmpty)

            privacy.becameActive(in: host)
            defaults.set(true, forKey: ScanPreviewPrivacy.preference)
            XCTAssertTrue(host.subviews.isEmpty)
            privacy.resignActive(in: nil)
            XCTAssertEqual(host.subviews.count, 1)
            privacy.becameActive(in: host)
            defaults.set(false, forKey: ScanPreviewPrivacy.preference)
            privacy.resignActive(in: host)
            XCTAssertTrue(host.subviews.isEmpty)
        }
    }
}

import SwiftUI
import XCTest

@testable import Pagefin

final class PaletteTests: XCTestCase {
    func testTextContrastForEveryPalette() {
        for palette in Palette.all {
            for scheme in [ColorScheme.light, .dark] {
                let look = Look(name: palette.name, scheme: scheme)
                let pairs = [
                    (look.ink, look.background), (look.ink, look.paper),
                    (look.muted, look.background), (look.muted, look.paper),
                    (look.accent, look.background), (look.accent, look.paper),
                    (look.onAccent, look.accent),
                ]
                for (text, surface) in pairs {
                    let a = luminance(text)
                    let b = luminance(surface)
                    let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
                    XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(palette.name), \(scheme), \(text) on \(surface)")
                }
            }
        }
    }

    private func luminance(_ color: Color) -> Double {
        let rgb = color.resolve(in: EnvironmentValues())
        return 0.2126 * Double(rgb.linearRed) + 0.7152 * Double(rgb.linearGreen) + 0.0722 * Double(rgb.linearBlue)
    }
}

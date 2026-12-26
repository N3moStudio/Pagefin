import Foundation

/// Position in the entire editor canvas, including the margins around the page.
struct Loupe {
    let diameter: CGFloat
    let center: CGPoint

    init(touch: CGPoint, bounds: CGSize) {
        let inset: CGFloat = 5
        let span = min(bounds.width, bounds.height)
        let size = max(0, min(116, span - 2 * inset, (max(bounds.width, bounds.height) - 100) / 2))
        diameter = size
        let margin = size / 2 + inset
        let offset = size / 2 + 44
        let x = max(margin, min(bounds.width - margin, touch.x))
        let y = max(margin, min(bounds.height - margin, touch.y))
        // Prefer above the touch. Near the top switch below, or use the
        // opposite side on shorter canvases.
        if touch.y - offset >= margin {
            center = CGPoint(x: x, y: touch.y - offset)
        } else if touch.y + offset <= bounds.height - margin {
            center = CGPoint(x: x, y: touch.y + offset)
        } else {
            center = CGPoint(x: touch.x < bounds.width / 2 ? bounds.width - margin : margin, y: y)
        }
    }
}

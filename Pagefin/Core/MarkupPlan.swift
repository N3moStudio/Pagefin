import Foundation

/// A page-relative selection, independent of the editor zoom and output resolution.
struct RedactionRegion: Equatable, Sendable {
    enum Surface {
        case editor(scale: CGFloat)
        case bitmap
    }

    let bounds: CGRect

    init?(start: CGPoint, end: CGPoint) {
        guard (0...1).contains(start.x), (0...1).contains(start.y),
            (0...1).contains(end.x), (0...1).contains(end.y),
            start.x != end.x, start.y != end.y
        else { return nil }
        bounds = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y),
            width: abs(start.x - end.x), height: abs(start.y - end.y))
    }

    // Use the actual touch down and lift locations, even if no intermediate event arrived.
    init?(dragFrom start: CGPoint, to end: CGPoint, in canvas: CGSize) {
        guard Self.valid(canvas), start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return nil }
        func clipped(_ p: CGPoint) -> CGPoint {
            CGPoint(x: min(canvas.width, max(0, p.x)), y: min(canvas.height, max(0, p.y)))
        }
        let a = clipped(start)
        let b = clipped(end)
        // A tap or a thin horizontal stroke can look like a mark without covering text.
        guard abs(a.x - b.x) >= 2, abs(a.y - b.y) >= 2 else { return nil }
        self.init(
            start: CGPoint(x: a.x / canvas.width, y: a.y / canvas.height),
            end: CGPoint(x: b.x / canvas.width, y: b.y / canvas.height))
    }

    private static func valid(_ size: CGSize) -> Bool {
        size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    func rect(in size: CGSize, on surface: Surface) -> CGRect {
        guard Self.valid(size) else { return .null }
        let rect = CGRect(
            x: bounds.minX * size.width, y: bounds.minY * size.height,
            width: bounds.width * size.width, height: bounds.height * size.height)
        switch surface {
        case .editor(let scale):
            // Round inward at screen pixel boundaries. Rounding outward in points
            // would make the preview conceal pixels that survive on a larger page.
            guard scale.isFinite, scale > 0 else { return .null }
            let x = ceil(rect.minX * scale) / scale
            let y = ceil(rect.minY * scale) / scale
            let right = floor(rect.maxX * scale) / scale
            let bottom = floor(rect.maxY * scale) / scale
            guard right > x, bottom > y else { return .null }
            return CGRect(x: x, y: y, width: right - x, height: bottom - y)
        case .bitmap:
            // Round outward only on the final bitmap, with an extra margin on all edges.
            let bleed = size.width * 0.002
            return rect.insetBy(dx: -bleed, dy: -bleed).integral.intersection(CGRect(origin: .zero, size: size))
        }
    }
}

struct PageMark: Sendable, Identifiable {
    enum Kind: String, CaseIterable, Sendable {
        case redact = "Redact"
        case highlight = "Highlight"
        case underline = "Underline"
        case pen = "Draw"
        case type = "Type"
    }
    let id = UUID()
    let kind: Kind
    var points: [CGPoint]
    var text = ""
    var width: CGFloat = 0.006

    var redaction: RedactionRegion? {
        guard kind == .redact, let first = points.first, let last = points.last else { return nil }
        return RedactionRegion(start: first, end: last)
    }

    static func redactionDrag(from start: CGPoint, to end: CGPoint, in size: CGSize) -> PageMark? {
        guard let box = RedactionRegion(dragFrom: start, to: end, in: size)?.bounds else { return nil }
        return PageMark(
            kind: .redact,
            points: [
                CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY),
            ])
    }
}

struct MarkupPlan: Sendable {
    private let pageImages: [UUID]
    init(for scan: Scan) {
        pageImages = scan.pages.map(\.image)
    }

    var marks = [Int: [PageMark]]()
    var watermark = ""
    var numbers = false

    var hasRedactions: Bool {
        marks.values.contains { items in items.contains { $0.kind == .redact } }
    }

    enum Invalid: LocalizedError {
        case pagesChanged, redaction
        var errorDescription: String? {
            switch self {
            case .pagesChanged: "The pages changed. Reopen the editor and check your marks before sharing."
            case .redaction: "A redaction no longer fits its page. Check the original and draw the box again."
            }
        }
    }

    // Never silently export a page when a requested redaction cannot be drawn.
    func validate(for scan: Scan) throws {
        guard scan.pages.map(\.image) == pageImages else { throw Invalid.pagesChanged }
        for (index, items) in marks {
            for item in items where item.kind == .redact {
                guard scan.pages.indices.contains(index), item.redaction != nil else { throw Invalid.redaction }
            }
        }
    }
}

import UIKit
import XCTest

@testable import Pagefin

final class ScanReaderTests: XCTestCase {
    @MainActor func testMissingThumbnailUsesOnlyCurrentPageAtSmallSize() throws {
        let root = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = try Archive(folder: root)
        let id = UUID()
        let page = archive.image(id)
        let thumbnail = archive.image(id, thumbnail: true)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 390, height: 670)).image { ctx in
            UIColor.blue.setFill()
            ctx.fill(CGRect(x: 0, y: 0, width: 390, height: 670))
        }
        let data = try XCTUnwrap(image.jpegData(compressionQuality: 0.9))
        try data.write(to: page)
        let small = try ScanPreview.read(thumbnail)
        XCTAssertLessThanOrEqual(max(small.size.width, small.size.height), 220)
        XCTAssertGreaterThan(try ScanPreview.read(page).size.height, small.size.height)
        XCTAssertFalse(FileManager.default.fileExists(atPath: thumbnail.path))
        try Data("broken".utf8).write(to: thumbnail)
        XCTAssertEqual(try ScanPreview.read(thumbnail).size, small.size)
        try FileManager.default.removeItem(at: page)
        XCTAssertThrowsError(try ScanPreview.read(thumbnail))
        try data.write(to: thumbnail)
        XCTAssertThrowsError(try ScanPreview.read(page))
    }

    @MainActor func testZoomFitsLongPagesAndResetsWhenViewportChanges() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 100, height: 650)).image { _ in }
        let view = PageScrollView(image: image)
        view.frame = CGRect(x: 0, y: 0, width: 300, height: 500)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        XCTAssertEqual(view.zoomScale, 500 / 650.0, accuracy: 0.001)
        XCTAssertGreaterThan(view.contentInset.left, 100)
        view.accessibilityIncrement()
        XCTAssertGreaterThan(view.zoomScale, view.minimumZoomScale)
        view.accessibilityDecrement()
        XCTAssertEqual(view.zoomScale, view.minimumZoomScale, accuracy: 0.001)
        view.frame.size = CGSize(width: 450, height: 320)
        view.layoutIfNeeded()
        XCTAssertEqual(view.zoomScale, 320 / 650.0, accuracy: 0.001)
    }
}

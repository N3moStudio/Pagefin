import SwiftUI

/// Only a missing thumbnail can fall back to a different file. A full-page
/// preview never falls back to an earlier (potentially unredacted) version.
enum ScanPreview {
    static func read(_ url: URL, maxEdge: Int = 7680) throws -> UIImage {
        try Task.checkCancellation()
        let name = url.lastPathComponent
        if name.hasSuffix("-thumb.jpg"), let id = UUID(uuidString: String(name.dropLast(10))) {
            if let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
                let thumb = try? Processor.decoded(bytes, maxEdge: 220)
            {
                return thumb
            }
            let page = url.deletingLastPathComponent().appendingPathComponent(id.uuidString + ".jpg")
            try Task.checkCancellation()
            return try Processor.decoded(Data(contentsOf: page, options: .mappedIfSafe), maxEdge: 220)
        }
        return try Processor.readingImage(Data(contentsOf: url, options: .mappedIfSafe), maxEdge: maxEdge)
    }
}

struct PageImage: View {
    let url: URL
    var matchPage: Sheet? = nil
    var term = ""
    var maxEdge = 7680
    var interactive = false
    @State private var result: (url: URL, image: UIImage?)?
    @State private var retry = 0

    var body: some View {
        Group {
            if let result, result.url == url {
                if let image = result.image {
                    if interactive {
                        ZoomedPage(image: image).id(url)
                    } else {
                        Image(uiImage: image).resizable().scaledToFit().overlay {
                            if let matchPage { MatchOverlay(page: matchPage, term: term) }
                        }
                    }
                } else if interactive {
                    ContentUnavailableView {
                        Label("Couldn’t load page", systemImage: "doc.badge.ellipsis")
                    } description: {
                        Text("Check the saved scan in Library if the image is still missing.")
                    } actions: {
                        Button("Try again") { retry += 1 }
                    }
                } else {
                    Image(systemName: "doc.badge.ellipsis").accessibilityLabel("Preview unavailable")
                }
            } else {
                ProgressView()
            }
        }
        .task(id: Request(url: url, retry: retry)) {
            if let result, result.url == url, result.image != nil { return }
            result = nil
            let work = Task.detached(priority: .userInitiated) { [url, maxEdge] in
                try? ScanPreview.read(url, maxEdge: maxEdge)
            }
            let image = await withTaskCancellationHandler {
                await work.value
            } onCancel: {
                work.cancel()
            }
            guard !Task.isCancelled else { return }
            result = (url, image)
        }
    }

    private struct Request: Equatable {
        let url: URL
        let retry: Int
    }
}

struct ScanReader: View {
    @Bindable var session: Session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.look) private var look

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                if let page = session.current {
                    PageImage(url: session.archive.image(page.image), interactive: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                HStack {
                    Button {
                        session.selected -= 1
                    } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Previous page").accessibilityIdentifier("readerPrevious")
                    .disabled(session.selected == 0)
                    Spacer()
                    Text("Pinch or double-tap to zoom").font(.footnote).multilineTextAlignment(.center)
                    Spacer()
                    Button {
                        session.selected += 1
                    } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Next page").accessibilityIdentifier("readerNext")
                    .disabled(session.selected + 1 >= session.document.pages.count)
                }.padding(.horizontal)
            }
            .background(look.background)
            .navigationTitle("Page \(session.selected + 1) of \(session.document.pages.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("readerDone")
                }
            }
        }
    }
}

private struct ZoomedPage: UIViewRepresentable {
    let image: UIImage
    func makeUIView(context: Context) -> PageScrollView { PageScrollView(image: image) }
    func updateUIView(_ view: PageScrollView, context: Context) {}
}

final class PageScrollView: UIScrollView, UIScrollViewDelegate {
    private let page: UIImageView
    private var lastSize = CGSize.zero

    init(image: UIImage) {
        page = UIImageView(image: image)
        super.init(frame: .zero)
        contentInsetAdjustmentBehavior = .never
        delegate = self
        addSubview(page)
        contentSize = image.size
        let tap = UITapGestureRecognizer(target: self, action: #selector(toggleZoom(_:)))
        tap.numberOfTapsRequired = 2
        addGestureRecognizer(tap)
        isAccessibilityElement = true
        accessibilityIdentifier = "readerPage"
        accessibilityLabel = "Scanned page"
        accessibilityTraits = [.image, .adjustable]
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        guard size.width > 0, size.height > 0, size != lastSize, let image = page.image,
            image.size.width > 0, image.size.height > 0
        else { return }
        lastSize = size
        let fit = min(size.width / image.size.width, size.height / image.size.height)
        maximumZoomScale = max(1, fit * 6)
        minimumZoomScale = fit
        zoomScale = fit
        centerPage()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { page }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPage() }

    private func centerPage() {
        let x = max(0, (bounds.width - page.frame.width) / 2)
        let y = max(0, (bounds.height - page.frame.height) / 2)
        contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        accessibilityValue = "\(Int((100 * zoomScale / minimumZoomScale).rounded()))%"
    }

    @objc private func toggleZoom(_ tap: UITapGestureRecognizer) {
        let animated = !UIAccessibility.isReduceMotionEnabled
        if zoomScale > minimumZoomScale * 1.01 {
            setZoomScale(minimumZoomScale, animated: animated)
            return
        }
        let scale = min(maximumZoomScale, max(minimumZoomScale * 2.5, bounds.width / page.bounds.width))
        let size = CGSize(width: bounds.width / scale, height: bounds.height / scale)
        let point = tap.location(in: page)
        zoom(
            to: CGRect(
                x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height),
            animated: animated)
    }

    override func accessibilityIncrement() { zoomScale = min(maximumZoomScale, zoomScale * 1.5) }
    override func accessibilityDecrement() { zoomScale = max(minimumZoomScale, zoomScale / 1.5) }
}

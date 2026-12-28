import AVFoundation
import PhotosUI
import SwiftUI
import VisionKit

enum CaptureStyle: String, CaseIterable, Identifiable, Sendable {
    case idCard = "ID card"
    case passport = "Passport"
    case receipt = "Receipt"
    case book = "Book"
    case whiteboard = "Whiteboard"
    case handwriting = "Handwriting"
    case batch = "Batch"
    var id: Self { self }
    var usesLayout: Bool { self == .idCard || self == .passport }
    var symbol: String {
        switch self {
        case .idCard: "person.text.rectangle"
        case .passport: "book.closed"
        case .receipt: "receipt"
        case .book: "book.pages"
        case .whiteboard: "rectangle.and.pencil.and.ellipsis"
        case .handwriting: "pencil.and.scribble"
        case .batch: "square.stack.3d.up"
        }
    }

    var directions: String {
        switch self {
        case .idCard:
            "Scan the front, then the back. Pagefin places each pair together on a white sheet. You can also scan just one side."
        case .passport:
            "Scan the photo page, keeping the corners and both lines at the bottom in frame. Each page gets its own white sheet."
        case .receipt:
            "Scan one receipt at a time. For a long one, take up to four shots from top to bottom, overlapping by a third. Pagefin keeps unclear joins separate. Check the totals when you finish."
        case .book:
            "Center the spine with both pages in view. Pagefin splits clear spreads from left to right and straightens curved lines where possible."
        case .whiteboard:
            "Include the edges and avoid reflections. Pagefin evens out shadows and strengthens colored marker strokes."
        case .handwriting:
            "Keep the page flat and evenly lit. Pagefin enhances faint strokes and reads handwritten notes after you finish. Check names and numbers."
        case .batch:
            "Scan several pages in order. Finish once to read all pages and review the document together."
        }
    }
    var batch: Int { self == .idCard ? 2 : 1 }

    func compose(_ images: [UIImage]) throws -> UIImage {
        guard usesLayout, !images.isEmpty, images.count <= batch else { throw ScannerError.unreadable }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let size = CGSize(width: 1754, height: 2480)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (index, image) in images.enumerated() {
                let width: CGFloat = self == .idCard ? 1200 : 1510
                let height: CGFloat = images.count == 2 ? 1020 : 2150
                let factor = min(width / image.size.width, height / image.size.height)
                let w = image.size.width * factor
                let h = image.size.height * factor
                let y: CGFloat = images.count == 2 ? (index == 0 ? 678 : 1802) : 1240
                image.draw(in: CGRect(x: (size.width - w) / 2, y: y - h / 2, width: w, height: h))
            }
        }
    }
}

struct ScanModes: View {
    @Environment(\.look) private var look
    let begin: (CaptureStyle) -> Void
    @State private var selected: CaptureStyle?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let count = size.isAccessibilitySize ? 1 : (size >= .xLarge ? 2 : 4)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: count), spacing: 8) {
            ForEach(CaptureStyle.allCases.filter { $0.usesLayout }) { style in
                Button {
                    selected = style
                } label: {
                    icon(style.rawValue, style.symbol)
                }
                .accessibilityIdentifier("mode-" + style.rawValue)
            }
            NavigationLink {
                QRReader()
            } label: {
                icon("QR code", "qrcode.viewfinder")
            }.accessibilityIdentifier("mode-QR")
            Menu {
                ForEach(CaptureStyle.allCases.filter { !$0.usesLayout }) { style in
                    Button(style.rawValue, systemImage: style.symbol) { selected = style }
                        .accessibilityIdentifier("mode-" + style.rawValue)
                }
            } label: {
                icon("More", "ellipsis.circle")
            }.accessibilityIdentifier("mode-More")
        }.buttonStyle(.plain)
            .confirmationDialog(
                selected?.rawValue ?? "Scan",
                isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }),
                titleVisibility: .visible, presenting: selected
            ) { style in
                Button("Start scan") { begin(style) }
                Button("Cancel", role: .cancel) {}
            } message: { style in
                Text(style.directions)
            }
    }

    private func icon(_ name: String, _ symbol: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: symbol).font(.title3).frame(height: 24)
            Text(name).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
        }.padding(.vertical, 12).frame(maxWidth: .infinity)
            .foregroundStyle(look.accent).background(look.accent.opacity(0.09), in: .rect(cornerRadius: 17))
    }
}

struct QRReader: View {
    @State private var payload: String?
    @State private var image: PhotosPickerItem?
    @State private var scanning = false
    @State private var working = false
    @State private var message: String?
    @State private var copied = false
    @Environment(\.look) private var look
    @Environment(\.openURL) private var openURL
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let value = payload {
                    Image(systemName: "qrcode").font(.largeTitle)
                    Text(value).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        .padding().background(look.paper, in: .rect(cornerRadius: 18))
                    HStack {
                        Button(copied ? "Copied" : "Copy") {
                            UIPasteboard.general.setItems(
                                [["public.utf8-plain-text": value]], options: [.localOnly: true])
                            copied = true
                        }
                        ShareLink(item: value)
                    }.buttonStyle(.glass)
                    if let url = URL(string: value), url.scheme?.lowercased() == "https", let host = url.host,
                        url.user == nil, url.password == nil
                    {
                        Button("Open \(host)") { openURL(url) }.buttonStyle(.glass)
                    }
                    Button("Read another code") {
                        payload = nil
                        copied = false
                        start()
                    }
                } else {
                    if scanning {
                        LiveQR { value in
                            scanning = false
                            payload = value
                            if value == nil { message = "Camera unavailable. Choose a photo or try again." }
                        }.aspectRatio(0.88, contentMode: .fit).clipShape(.rect(cornerRadius: 24))
                    } else {
                        Image(systemName: "qrcode.viewfinder").font(.system(size: 55)).padding(.top, 32)
                    }
                    Text(
                        "Point the camera at a QR code or choose a photo. You can check the result before opening a link."
                    )
                    .font(.subheadline).foregroundStyle(look.muted)
                    if let message { Text(message).font(.footnote).foregroundStyle(look.ink) }
                    if !scanning { Button("Use camera") { start() }.buttonStyle(.glassProminent) }
                    PhotosPicker(selection: $image, matching: .images) {
                        Label("Choose a photo", systemImage: "photo")
                    }.buttonStyle(.glass).disabled(working)
                    if working { ProgressView() }
                }
            }.padding()
        }.background(look.background).navigationTitle("QR code").navigationBarTitleDisplayMode(.inline)
            .onAppear { if payload == nil { start() } }
            .onDisappear { scanning = false }
            .onChange(of: image) { _, item in
                guard let item else { return }
                scanning = false
                working = true
                message = nil
                Task {
                    defer {
                        image = nil
                        working = false
                    }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw ScannerError.unreadable
                        }
                        payload = try await Task.detached { try QRDecoder.decode(data) }.value
                        if payload == nil { message = "No QR code found. Try a clearer photo." }
                    } catch { message = "Couldn’t read this photo." }
                }
            }
    }

    private func start() {
        message = nil
        guard DataScannerViewController.isSupported else {
            message = "Live scanning is unavailable on this device."
            return
        }
        Task {
            if await AVCaptureDevice.requestAccess(for: .video), DataScannerViewController.isAvailable {
                scanning = true
            } else {
                message = "Check camera access in Settings or choose a photo."
            }
        }
    }
}

private struct LiveQR: UIViewControllerRepresentable {
    let result: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(result) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let camera = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .balanced, recognizesMultipleItems: false, isHighlightingEnabled: true)
        camera.delegate = context.coordinator
        DispatchQueue.main.async {
            do { try camera.startScanning() } catch { result(nil) }
        }
        return camera
    }
    func updateUIViewController(_ camera: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ camera: DataScannerViewController, coordinator: Coordinator) {
        camera.stopScanning()
        camera.delegate = nil
    }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let result: (String?) -> Void
        init(_ result: @escaping (String?) -> Void) { self.result = result }
        func dataScanner(
            _ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]
        ) {
            for case .barcode(let item) in addedItems {
                if let value = item.payloadStringValue, !value.isEmpty {
                    dataScanner.stopScanning()
                    result(value)
                    return
                }
            }
        }
        func dataScanner(
            _ dataScanner: DataScannerViewController,
            becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
        ) {
            result(nil)
        }
    }
}

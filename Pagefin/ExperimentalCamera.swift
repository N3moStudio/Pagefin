import AVFoundation
import Combine
import SwiftUI

private final class CameraSurface: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

private struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> CameraSurface {
        let view = CameraSurface()
        view.preview.videoGravity = .resizeAspect
        view.preview.session = session
        if let link = view.preview.connection, link.isVideoRotationAngleSupported(90) {
            link.videoRotationAngle = 90
        }
        return view
    }
    func updateUIView(_ view: CameraSurface, context: Context) {}
    static func dismantleUIView(_ view: CameraSurface, coordinator: ()) { view.preview.session = nil }
}

private struct PageOutline: Shape {
    let points: [CGPoint]
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard points.count == 4 else { return path }
        path.addLines(points.map { CGPoint(x: $0.x * rect.width, y: $0.y * rect.height) })
        path.closeSubpath()
        return path
    }
}

struct ExperimentalCamera: View {
    let session: Session
    let cancel: () -> Void
    @Environment(\.scenePhase) private var phase
    @AppStorage("diagnosticsEnabled") private var logging = false
    @AppStorage("scannerTesting") private var testing = false
    @State private var feed = LiveCapture()
    @State private var ready = false
    @State private var unavailable = false
    @State private var hasTorch = false
    @State private var torch = false
    @State private var auto = true
    @State private var book = false
    @State private var initializedMode = false
    @State private var activity = HybridCaptureActivity()
    @State private var guide = LiveShutter.Guide.searching
    @State private var corners = [CGPoint]()
    @State private var pages = [PendingCapture]()
    @State private var discard = false
    @State private var finishing = false
    @State private var errorMessage: String?
    #if DEBUG && targetEnvironment(simulator)
    @State private var fixture: UIImage?
    #endif

    private var capturing: Bool { activity.busy }
    private var full: Bool { session.retaking && !pages.isEmpty }
    private var instructions: String {
        if capturing { return "Saving page…" }
        if full { return "Replacement ready" }
        if !auto && (guide == .ready || guide == .steady || guide == .turn) { return "Tap the shutter to capture" }
        if guide == .turn && session.captureStyle == .idCard && !pages.count.isMultiple(of: 2) {
            return "Flip the card and capture the back"
        }
        if guide == .turn && book { return "Turn the page, then hold still" }
        if guide == .turn && session.captureStyle == .receipt {
            return "Overlap the last third and tap the shutter"
        }
        if guide == .searching, let style = session.captureStyle {
            switch style {
            case .idCard:
                return pages.count.isMultiple(of: 2) ? "Center the front of the card" : "Center the back of the card"
            case .passport: return "Include the photo and both lines at the bottom"
            case .receipt: return "Start at the top and keep both edges in view"
            case .book: return "Center the spine between the two pages"
            case .whiteboard: return "Include the board edges and avoid reflections"
            case .handwriting: return "Keep the page flat in even light"
            case .batch: return "Fit one page at a time inside the frame"
            }
        }
        if guide == .back, let i = corners.firstIndex(where: { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) < 0.025 }), i < 4 {
            return "Include the " + ["top left", "top right", "bottom right", "bottom left"][i] + " corner"
        }
        return guide.text
    }

    var body: some View {
        cameraWithSessionEvents
            .onChange(of: phase, initial: true) { updateCamera(for: phase) }
            .onDisappear { feed.stop() }
            .onChange(of: discard) { feed.pause(discard) }
            .sensoryFeedback(.success, trigger: pages.count) { before, after in after > before }
            .confirmationDialog("Discard these scans?", isPresented: $discard, titleVisibility: .visible) {
                Button("Discard scans", role: .destructive) { close() }
                Button("Keep scanning", role: .cancel) {}
            } message: {
                Text("The pages in this camera session will be deleted.")
            }
            .alert("Camera", isPresented: showingError) {
                Button("OK") { feed.pause(false) }
            } message: {
                Text(errorMessage ?? "")
            }
    }

    private var showingError: Binding<Bool> {
        Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })
    }

    private func updateCamera(for value: ScenePhase) {
        guard value == .active && !finishing else {
            ready = false
            activity = HybridCaptureActivity()
            torch = false
            corners = []
            feed.stop()
            return
        }
        if !initializedMode {
            initializedMode = true
            book = session.captureStyle == CaptureStyle.book && !session.retaking
        }
        unavailable = false
        feed.setBook(book)
        feed.start(single: session.retaking, measurements: logging && testing, receive: receive)
    }

    private func sessionEvents(_ name: Notification.Name) -> AnyPublisher<Notification, Never> {
        NotificationCenter.default.publisher(for: name, object: feed.camera)
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    private var cameraWithSessionEvents: some View {
        cameraLayout
            .onReceive(sessionEvents(AVCaptureSession.wasInterruptedNotification)) { _ in
                ready = false
                corners = []
                Trace.log("live.interrupted")
            }
            .onReceive(sessionEvents(AVCaptureSession.interruptionEndedNotification)) { _ in
                if phase == .active && !finishing && !unavailable { ready = true }
            }
            .onReceive(sessionEvents(AVCaptureSession.runtimeErrorNotification)) { _ in
                Trace.log("live.runtimeError")
                cameraFailed()
            }
    }

    private func cameraFailed() {
        guard !finishing, !unavailable else { return }
        ready = false
        unavailable = true
        torch = false
        corners = []
        activity = HybridCaptureActivity()
        feed.stop(releaseDevice: true)
    }

    private var cameraLayout: some View {
        VStack(spacing: 10) {
            topBar
            cameraContent
            controls
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(Color.black.ignoresSafeArea()).foregroundStyle(.white)
        .environment(\.colorScheme, .dark).tint(.white)
        .disabled(finishing || capturing)
    }

    @ViewBuilder private var cameraContent: some View {
        if unavailable {
            ContentUnavailableView {
                Label("Camera unavailable", systemImage: "camera.fill")
            } description: {
                if pages.isEmpty {
                    Text("Try again to start the camera.")
                } else {
                    Text("Your captured pages are still here. Retry the camera or tap Done to review them.")
                }
            } actions: {
                Button("Retry camera") { updateCamera(for: phase) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("retryCamera")
            }
        } else {
            viewfinder
            let warning = guide == .reflection || guide == .dark
            Text(ready ? instructions : "Starting camera…")
                .font(.subheadline.weight(.medium)).multilineTextAlignment(.center)
                .foregroundStyle(warning ? Color.yellow : Color.white)
                .fixedSize(horizontal: false, vertical: true).frame(minHeight: 36)
        }
    }

    private var topBar: some View {
        GlassEffectContainer {
            HStack(spacing: 12) {
                Button {
                    if pages.isEmpty { close() } else { discard = true }
                } label: {
                    Image(systemName: "xmark").frame(width: 26, height: 28)
                }.accessibilityLabel("Close camera")
                Spacer()
                Button {
                    auto.toggle()
                    feed.setAuto(auto)
                } label: {
                    Label(auto ? "Auto" : "Manual", systemImage: auto ? "viewfinder" : "hand.tap")
                        .font(.subheadline.bold()).frame(minHeight: 28)
                }.accessibilityIdentifier("liveMode").accessibilityHint("Switch automatic capture on or off")
                Spacer()
                if (session.captureStyle == nil || session.captureStyle == .book) && !session.retaking {
                    Button {
                        book.toggle()
                        feed.setBook(book)
                    } label: {
                        Image(systemName: book ? "book.fill" : "book").foregroundStyle(book ? Color.mint : Color.white)
                            .frame(width: 26, height: 28)
                    }.accessibilityLabel("Detect book page turns").accessibilityValue(book ? "On" : "Off")
                }
                Button {
                    feed.torch(!torch)
                } label: {
                    Image(systemName: torch ? "flashlight.on.fill" : "flashlight.off.fill").frame(width: 26, height: 28)
                }.disabled(!hasTorch || !ready).accessibilityLabel(torch ? "Turn torch off" : "Turn torch on")
            }.buttonStyle(.glass).buttonBorderShape(.capsule)
        }
    }

    private var viewfinder: some View {
        Color.black.aspectRatio(9.0 / 16.0, contentMode: .fit)
            .overlay {
                if full, let last = pages.last {
                    Image(uiImage: last.thumbnail).resizable().scaledToFit()
                } else if ready {
                    #if DEBUG && targetEnvironment(simulator)
                    if let fixture { Image(uiImage: fixture).resizable().scaledToFit() }
                    #else
                    CameraPreview(session: feed.camera)
                    #endif
                    detectedOutline
                } else {
                    ProgressView().tint(.white)
                }
            }
            .clipShape(.rect(cornerRadius: 16))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var detectedOutline: some View {
        let points = corners
        let outline = PageOutline(points: points)
        let color: Color = (guide == .ready || capturing) ? .mint : .yellow
        outline.fill(color.opacity(0.10))
        GeometryReader { proxy in
            ForEach(points.indices, id: \.self) { i in
                let p = points[i]
                let edge = min(p.x, p.y, 1 - p.x, 1 - p.y) < 0.025
                Circle().fill(edge ? Color.red : color)
                    .frame(width: 9, height: 9)
                    .position(x: p.x * proxy.size.width, y: p.y * proxy.size.height)
            }
        }
        outline.stroke(.black.opacity(0.65), lineWidth: 4)
        outline.stroke(color, style: StrokeStyle(lineWidth: 2.5, lineJoin: .round))
    }

    private var controls: some View {
        HStack(spacing: 10) {
            Group {
                if let last = pages.last {
                    Button {
                        pages.removeLast()
                        feed.undo()
                    } label: {
                        HStack(spacing: 6) {
                            Image(uiImage: last.thumbnail).resizable().scaledToFit().frame(width: 32, height: 42)
                                .clipShape(.rect(cornerRadius: 4))
                            Image(systemName: "arrow.uturn.backward")
                        }.frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityLabel("Undo last capture")
                } else {
                    Label("Pagefin", systemImage: "camera.aperture").font(.caption.bold()).foregroundStyle(.secondary)
                }
            }.frame(maxWidth: .infinity)
            Button {
                guard !finishing, let id = activity.beginTap() else { return }
                feed.take(id)
            } label: {
                Circle().fill(.white).padding(6)
                    .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                    .frame(width: 72, height: 72)
            }.buttonStyle(.plain).disabled(!ready || full || unavailable)
                .accessibilityLabel("Capture page").accessibilityIdentifier("liveShutter")
            Button(action: finish) {
                Text(pages.isEmpty ? "Done" : "Done (\(pages.count))")
                    .font(.headline).foregroundStyle(.black).frame(minHeight: 30)
                    .lineLimit(1).minimumScaleFactor(0.75)
            }.buttonStyle(.glassProminent).tint(.mint).disabled(pages.isEmpty)
                .accessibilityIdentifier("liveDone").frame(maxWidth: .infinity)
        }
    }

    private func receive(_ event: LiveCapture.Event) {
        switch event {
        case .ready(let available):
            guard !finishing && !unavailable else { return }
            ready = true
            hasTorch = available
        case .outline(let points, let status):
            corners = points
            guide = status
        case .capturing(let value): activity.photographing = value
        case .tapEnded(let id): activity.endTap(id)
        case .page(let page, let completedTap):
            if let completedTap { activity.endTap(completedTap) }
            pages.append(page)
            guide = .turn
        case .torch(let enabled): torch = enabled
        case .problem(let description): errorMessage = description
        case .unavailable: cameraFailed()
        #if DEBUG && targetEnvironment(simulator)
        case .sample(let image): fixture = image
        #endif
        }
    }

    private func close() {
        finishing = true
        feed.stop {
            Trace.log("live.cancel", ["pages": pages.count])
            cancel()
        }
    }

    private func finish() {
        guard !finishing && !capturing else { return }
        finishing = true
        // Drain any in-flight write before snapshotting the ordered batch.
        feed.stop {
            let batch = pages
            session.receiveScan(count: batch.count, originals: batch.map(\.original)) { try batch[$0].load() }
        }
    }
}

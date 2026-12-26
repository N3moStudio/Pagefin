import AVFoundation
import SwiftUI

struct GuidedCamera: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("steadyCapture") private var auto = true
    @Bindable var session: Session
    @State private var engine = CaptureEngine()
    @State private var points = [CGPoint]()
    @State private var working = false
    @State private var ready = false
    @State private var message: String?
    @State private var check: Sheet?
    @State private var captures: [UUID] = []
    @State private var active = true
    #if targetEnvironment(simulator) && DEBUG
    @State private var demo: UIImage?
    #endif

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button("Close", systemImage: "xmark") { close() }.labelStyle(.iconOnly).buttonStyle(.glass)
                Spacer()
                Label("\(session.document.pages.count) captured", systemImage: "square.on.square").font(
                    .subheadline.bold())
                Spacer()
                Button(auto ? "Auto" : "Manual") {
                    auto.toggle()
                    engine.automatic(auto)
                }
                .buttonStyle(.glass)
            }.tint(.white).padding(.horizontal)
            feed
            if !session.document.pages.isEmpty && !session.retaking {
                PageStrip(session: session).padding(.horizontal)
            }
            if let check {
                VStack(spacing: 10) {
                    Label(
                        (check.quality ?? []).map(\.rawValue).joined(separator: " · "),
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.subheadline).foregroundStyle(.yellow)
                    HStack {
                        Button("Retake") {
                            self.check = nil
                            engine.resume()
                        }.buttonStyle(.glass)
                        Button("Keep page") { accept(check) }.buttonStyle(.glassProminent)
                    }
                }
            } else {
                HStack {
                    Button("Undo", systemImage: "arrow.uturn.backward") { undo() }
                        .disabled(captures.isEmpty).frame(maxWidth: .infinity)
                    Button {
                        #if targetEnvironment(simulator) && DEBUG
                        if let data = demo?.jpegData(compressionQuality: 0.98) { process(data) }
                        #else
                        engine.shutter()
                        #endif
                    } label: {
                        Circle().fill(.white).frame(width: 60, height: 60).padding(4).overlay(
                            Circle().stroke(.white, lineWidth: 2))
                    }.disabled(!ready).accessibilityLabel("Capture page")
                    Button("Review") {
                        session.review()
                        dismiss()
                    }
                    .accessibilityIdentifier("cameraReview")
                    .disabled(session.document.pages.isEmpty || session.retaking)
                    .buttonStyle(.glassProminent).tint(.yellow).foregroundStyle(.black).frame(maxWidth: .infinity)
                }.font(.subheadline.bold()).tint(.white)
            }
        }.padding(.vertical, 8).background(Color.black.ignoresSafeArea()).preferredColorScheme(.dark)
            .disabled(working).interactiveDismissDisabled().task { await start() }
            .onDisappear {
                active = false
                engine.stop()
            }
            .alert("Camera", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("Back to sources") { close() }
            } message: {
                Text(message ?? "")
            }
    }

    private var feed: some View {
        ZStack {
            if let check {
                PageImage(url: session.archive.image(check.image))
            } else {
                ZStack {
                    #if targetEnvironment(simulator) && DEBUG
                    if let demo { Image(uiImage: demo).resizable() }
                    #else
                    LiveFeed(session: engine.session)
                    #endif
                    GeometryReader { bounds in
                        Path { path in
                            path.addLines(
                                points.map { CGPoint(x: $0.x * bounds.size.width, y: $0.y * bounds.size.height) })
                            path.closeSubpath()
                        }.stroke(.yellow, lineWidth: 2)
                    }
                }.aspectRatio(0.75, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        Text(hint).font(.footnote.bold()).padding(10).background(.ultraThinMaterial, in: .capsule)
                            .padding(.bottom, 12)
                    }
            }
            if working || !ready { ProgressView().padding().background(.regularMaterial, in: .circle) }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hint: String {
        #if targetEnvironment(simulator) && DEBUG
        return "Simulator sample · Tap to capture"
        #else
        if working { return "Checking page…" }
        if points.isEmpty { return "Fit the whole page in view" }
        if !auto { return "Tap to capture" }
        if points.contains(where: { min($0.x, $0.y, 1 - $0.x, 1 - $0.y) <= 0.014 }) {
            return "Move back to show all edges"
        }
        return captures.isEmpty ? "Hold steady" : "Move the page away before the next scan"
        #endif
    }

    private func start() async {
        #if targetEnvironment(simulator) && DEBUG
        do {
            let image = try await session.processor.cameraSample(session.document.pages.count + 1)
            demo = image
            if let cg = image.cgImage { points = await Task.detached { PageEdits.detect(cg) ?? [] }.value }
            ready = true
        } catch { message = error.localizedDescription }
        #else
        let allowed = await AVCaptureDevice.requestAccess(for: .video)
        guard active, !Task.isCancelled else { return }
        guard allowed else {
            message = ScannerError.camera.localizedDescription
            return
        }
        engine.start(auto: auto) { event in
            guard active else { return }
            switch event {
            case .ready: ready = true
            case .outline(let p): points = p
            case .processing: working = true
            case .photo(let data): process(data)
            case .failed:
                working = false
                message = ScannerError.camera.localizedDescription
            }
        }
        #endif
    }

    private func process(_ bytes: Data) {
        working = true
        Task {
            defer { working = false }
            do {
                let page = try await session.processor.capture(bytes, autoCrop: true)
                guard active else { return }
                if page.quality?.isEmpty == false { check = page } else { accept(page) }
            } catch { message = error.localizedDescription }
        }
    }

    private func accept(_ page: Sheet) {
        var accepted = page
        accepted.quality = []
        check = nil
        if session.retaking {
            session.pending = accepted
            session.review()
            dismiss()
            return
        }
        session.accept(accepted)
        captures.append(accepted.id)
        if session.insertion != nil {
            session.review()
            dismiss()
            return
        }
        engine.resume()
        #if targetEnvironment(simulator) && DEBUG
        ready = false
        Task { await start() }
        #endif
    }

    private func undo() {
        guard let id = captures.popLast() else { return }
        session.commit { $0.pages.removeAll { $0.id == id } }
        session.selected = max(0, session.document.pages.count - 1)
    }
    private func close() {
        if session.document.pages.isEmpty { session.route = .choose } else { session.review() }
        dismiss()
    }
}

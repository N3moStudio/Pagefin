import AVFoundation
import SwiftUI
import VisionKit

struct DocumentCamera: UIViewControllerRepresentable {
    let onScan: (VNDocumentCameraScan) -> Void
    let cancel: () -> Void
    let failure: (Error) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let scanner = VNDocumentCameraViewController()
        scanner.delegate = context.coordinator
        return scanner
    }
    func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let parent: DocumentCamera
        init(parent: DocumentCamera) { self.parent = parent }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { parent.cancel() }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            parent.failure(error)
        }
        func documentCameraViewController(
            _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
        ) {
            parent.onScan(scan)
        }
    }
}

enum ScannerEngine: String, CaseIterable {
    case apple, pagefin
    var title: String { self == .apple ? "Apple Scanner" : "Pagefin Experimental" }
}

private enum CameraAvailability {
    case checking, ready, denied, unsupported, failed

    var explanation: String {
        switch self {
        case .denied: "Allow camera access in Settings to scan a document."
        case .unsupported: "Document scanning is unavailable on this device. Import from Files or Photos instead."
        default: "The camera stopped. Try again to continue scanning."
        }
    }
}

struct ScannerScreen: View {
    @AppStorage("scannerEngine") private var engine = ScannerEngine.apple
    @Bindable var session: Session
    let cancel: () -> Void
    @State private var availability = CameraAvailability.checking
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            switch availability {
            case .checking:
                ProgressView().task { await checkAccess() }
            case .ready:
                scanner
            case .denied, .unsupported, .failed:
                fallback
            }
        }
        .interactiveDismissDisabled()
        .onChange(of: phase) {
            if phase == .active && availability == .denied
                && AVCaptureDevice.authorizationStatus(for: .video) == .authorized
            {
                availability = .checking
            }
        }
    }

    private func checkAccess() async {
        #if targetEnvironment(simulator) && DEBUG
        availability = ProcessInfo.processInfo.arguments.contains("-UITesting") ? .ready : .unsupported
        #else
        guard engine == .pagefin || VNDocumentCameraViewController.isSupported else {
            Trace.log("scanner.unsupported")
            availability = .unsupported
            return
        }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        let allowed: Bool
        if status == .notDetermined {
            allowed = await AVCaptureDevice.requestAccess(for: .video)
        } else {
            allowed = status == .authorized
        }
        guard !Task.isCancelled else { return }
        Trace.log("scanner.permission", ["allowed": allowed ? 1 : 0, "experimental": engine == .pagefin ? 1 : 0])
        availability = allowed ? .ready : .denied
        #endif
    }

    private func scannerFailed(_ error: Error) {
        Trace.log("scanner.failed", ["code": (error as NSError).code])
        availability = .failed
    }

    @ViewBuilder private var scanner: some View {
        if engine == .pagefin {
            ExperimentalCamera(session: session, cancel: cancel)
        } else {
            #if targetEnvironment(simulator) && DEBUG
            // VisionKit requires a physical camera. Drive the actual finish
            // and failure callbacks with synthetic data in simulator UI tests.
            VStack(spacing: 20) {
                Text("Simulator · Scanner handoff")
                Button("Return two pages") {
                    session.receiveScan(count: 2) { Processor.fixtureImage($0 + 1) }
                }
                Button("Return one page") {
                    let number = session.document.pages.count + 1
                    session.receiveScan(count: 1) { _ in Processor.fixtureImage(number) }
                }
                Button("Cancel scan", action: cancel)
                if ProcessInfo.processInfo.arguments.contains("-CameraRecoveryFixture") {
                    Button("Simulate camera error") { scannerFailed(ScannerError.unreadable) }
                }
            }
            #else
            DocumentCamera { result in
                session.receiveScan(count: result.pageCount) { result.imageOfPage(at: $0) }
            } cancel: {
                Trace.log("scanner.cancel")
                cancel()
            } failure: { error in
                scannerFailed(error)
            }.ignoresSafeArea()
            #endif
        }
    }

    private var fallback: some View {
        ContentUnavailableView {
            Label("Camera unavailable", systemImage: "camera.fill")
        } description: {
            Text(availability.explanation)
        } actions: {
            if availability == .denied {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            } else if availability == .failed {
                Button("Retry camera") { availability = .checking }
                    .accessibilityIdentifier("retryCamera")
            }
            Button("Close", action: cancel)
        }
    }
}

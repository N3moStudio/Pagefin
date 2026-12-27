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

struct ScannerScreen: View {
    @AppStorage("scannerEngine") private var engine = ScannerEngine.apple
    @Bindable var session: Session
    let cancel: () -> Void
    @State private var unavailable = false
    @State private var authorized = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            #if targetEnvironment(simulator) && DEBUG
            if ProcessInfo.processInfo.arguments.contains("-UITesting") && engine == .pagefin {
                ExperimentalCamera(session: session, cancel: cancel)
            } else if ProcessInfo.processInfo.arguments.contains("-UITesting") {
                // VisionKit requires a physical camera. Drive the actual finish
                // callback with ordered page images in simulator UI tests only.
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
                }
            } else {
                fallback
            }
            #else
            if unavailable {
                fallback
            } else if authorized && engine == .pagefin {
                ExperimentalCamera(session: session, cancel: cancel)
            } else if authorized {
                DocumentCamera { result in
                    session.receiveScan(count: result.pageCount) { result.imageOfPage(at: $0) }
                } cancel: {
                    Trace.log("scanner.cancel")
                    cancel()
                } failure: { error in
                    Trace.log("scanner.failed", ["code": (error as NSError).code])
                    unavailable = true
                }.ignoresSafeArea()
            } else {
                ProgressView().task {
                    guard engine == .pagefin || VNDocumentCameraViewController.isSupported else {
                        Trace.log("scanner.unsupported")
                        unavailable = true
                        return
                    }
                    let allowed = await AVCaptureDevice.requestAccess(for: .video)
                    Trace.log("scanner.permission", ["allowed": allowed ? 1 : 0, "experimental": engine == .pagefin ? 1 : 0])
                    if allowed { authorized = true } else { unavailable = true }
                }
            }
            #endif
        }.interactiveDismissDisabled()
    }

    private var fallback: some View {
        ContentUnavailableView {
            Label("Camera unavailable", systemImage: "camera.fill")
        } description: {
            Text("Check camera access in Settings or import from Files or Photos.")
        } actions: {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Close", action: cancel)
        }
    }
}

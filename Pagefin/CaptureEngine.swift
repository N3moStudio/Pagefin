@preconcurrency import AVFoundation
import SwiftUI
import Vision

/// Session configuration, frame analysis and capture state are all serialized on queue.
final class CaptureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate,
    @unchecked Sendable
{
    enum Event {
        case ready
        case outline([CGPoint])
        case processing
        case photo(Data)
        case failed
    }
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "studio.n3mo.pagefin.capture", qos: .userInitiated)
    private let photos = AVCapturePhotoOutput()
    private var report: (@MainActor (Event) -> Void)?
    private var gate = StabilityGate()
    private var auto = true
    private var blocked = false
    private var lastFrame = 0.0
    private var configured = false

    func start(auto: Bool, report: @escaping @MainActor (Event) -> Void) {
        queue.async { [self] in
            self.report = report
            self.auto = auto
            if !configured {
                guard configure() else {
                    send(.failed)
                    return
                }
                configured = true
            }
            session.startRunning()
            send(session.isRunning ? .ready : .failed)
        }
    }
    private func send(_ event: Event) {
        if let report { DispatchQueue.main.async { report(event) } }
    }
    private func configure() -> Bool {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
            let input = try? AVCaptureDeviceInput(device: camera)
        else { return false }
        let frames = AVCaptureVideoDataOutput()
        frames.alwaysDiscardsLateVideoFrames = true
        frames.setSampleBufferDelegate(self, queue: queue)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input) else { return false }
        session.addInput(input)
        guard session.canAddOutput(frames) else { return false }
        session.addOutput(frames)
        guard session.canAddOutput(photos) else { return false }
        session.addOutput(photos)
        for connection in [frames.connection(with: .video), photos.connection(with: .video)].compactMap({ $0 }) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        }
        return true
    }

    func stop() {
        queue.async { [self] in
            report = nil
            if session.isRunning { session.stopRunning() }
        }
    }

    func automatic(_ value: Bool) {
        queue.async { [self] in
            auto = value
            gate = StabilityGate()
        }
    }

    func resume() { queue.async { [self] in blocked = false } }

    func shutter() {
        queue.async { [self] in take() }
    }

    private func take() {
        guard !blocked, session.isRunning else { return }
        blocked = true
        send(.processing)
        let settings = AVCapturePhotoSettings()
        settings.photoQualityPrioritization = .balanced
        photos.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let data = photo.fileDataRepresentation()
        queue.async { [self] in
            if let data, error == nil { send(.photo(data)) } else { send(.failed) }
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        let now = ProcessInfo.processInfo.systemUptime
        guard !blocked, now - lastFrame > 0.17, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastFrame = now
        let request = VNDetectRectanglesRequest()
        request.maximumObservations = 3
        request.minimumSize = 0.36
        request.minimumAspectRatio = 0.26
        request.minimumConfidence = 0.78
        request.quadratureTolerance = 25
        try? VNImageRequestHandler(cvPixelBuffer: buffer, options: [:]).perform([request])
        let points = request.results?.compactMap(PageEdits.quad).max { PageEdits.area($0) < PageEdits.area($1) } ?? []
        send(.outline(points))
        guard auto else { return }
        let clear = points.allSatisfy { $0.x > 0.014 && $0.y > 0.014 && $0.x < 0.986 && $0.y < 0.986 }
        if gate.update(points: clear ? points : [], at: now) { take() }
    }
}

struct LiveFeed: UIViewRepresentable {
    let session: AVCaptureSession
    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    }
    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        if let layer = view.layer as? AVCaptureVideoPreviewLayer {
            layer.session = session
            layer.videoGravity = .resizeAspect
            if let connection = layer.connection, connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        }
        return view
    }
    func updateUIView(_ uiView: Preview, context: Context) {}
}

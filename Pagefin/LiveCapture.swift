import AVFoundation
import CoreImage
import Darwin
import UIKit

/// A pending page owns its protected temporary file. No text recognition is
/// requested until Done passes the ordered batch to Session.
final class PendingCapture: Identifiable, @unchecked Sendable {
    let id = UUID()
    let thumbnail: UIImage
    private let url: URL

    private(set) var original: URL?
    init(_ image: UIImage, original source: UIImage? = nil) throws {
        guard let data = image.jpegData(compressionQuality: 0.98) else { throw ScannerError.unreadable }
        thumbnail = try Processor.decoded(data, maxEdge: 128)
        url = URL.temporaryDirectory.appendingPathComponent("PagefinCamera-\(id.uuidString).jpg")
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        if let source {
            let raw = url.appendingPathExtension("source")
            do {
                guard let bytes = source.jpegData(compressionQuality: 0.97) else { throw ScannerError.unreadable }
                try bytes.write(to: raw, options: [.atomic, .completeFileProtection])
                original = raw
            } catch {
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
    }
    func load() throws -> UIImage { try Processor.decoded(Data(contentsOf: url)) }
    deinit {
        try? FileManager.default.removeItem(at: url)
        if let original { try? FileManager.default.removeItem(at: original) }
    }
}

final class LiveCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    enum Event {
        case ready(torch: Bool)
        case outline([CGPoint], LiveShutter.Guide)
        case page(PendingCapture)
        case torch(Bool)
        case problem(String)
        case unavailable
        #if DEBUG && targetEnvironment(simulator)
        case sample(UIImage)
        #endif
    }

    let camera = AVCaptureSession()
    // All configuration, analysis, shutter and file writes run on one serial queue.
    // The preview layer remains independent of this throttled analysis path.
    private let queue = DispatchQueue(label: "studio.n3mo.pagefin.video", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var device: AVCaptureDevice?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var handler: (@MainActor (Event) -> Void)?
    private var detector = LiveAnalysis()
    private var shutter = LiveShutter()
    private var prior: (LiveFrame, CVPixelBuffer)?
    private var book = false
    private var turn = PageTurn()
    private var automatic = true
    private var manual = false
    private var paused = false
    private var onePage = false
    private var count = 0
    private var measuring = false
    private var started = 0.0
    private var waiting = 0.0
    private var lastSample = 0.0
    private var lastReport = 0.0
    private var lastDetection: Double?
    private var frames = 0, samples = 0, dropped = 0, misses = 0, analysisMS = 0
    #if DEBUG && targetEnvironment(simulator)
    private var timer: DispatchSourceTimer?
    private var sample: CVPixelBuffer?
    #endif

    private func send(_ event: Event) {
        guard let handler else { return }
        DispatchQueue.main.async { handler(event) }
    }

    func start(single: Bool, measurements: Bool, receive: @escaping @MainActor (Event) -> Void) {
        queue.async { [self] in
            guard handler == nil else { return }
            handler = receive
            prior = nil
            turn = PageTurn()
            measuring = measurements
            onePage = single
            started = Trace.now
            waiting = started
            lastReport = started
            lastSample = 0
            lastDetection = nil
            frames = 0
            samples = 0
            misses = 0
            dropped = 0
            analysisMS = 0
            detector = LiveAnalysis()
            shutter = LiveShutter()
            if count > 0 { shutter.saved() }
            Trace.log("live.start", ["measurements": measurements ? 1 : 0, "single": single ? 1 : 0])
            #if DEBUG && targetEnvironment(simulator)
            startFixture()
            #else
            do {
                if device == nil { try configure() }
                camera.startRunning()
                guard camera.isRunning else { throw ScannerError.unreadable }
                send(.ready(torch: device?.hasTorch == true))
            } catch {
                Trace.log("live.unavailable", ["code": (error as NSError).code])
                send(.unavailable)
            }
            #endif
        }
    }

    private func configure() throws {
        guard let back = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw ScannerError.unreadable
        }
        let input = try AVCaptureDeviceInput(device: back)
        camera.beginConfiguration()
        defer { camera.commitConfiguration() }
        guard camera.canAddInput(input) else { throw ScannerError.unreadable }
        camera.addInput(input)
        // Capture the exact analyzed frame, avoiding movement between a stable
        // outline and a later photo exposure. Prefer full 4K on capable phones.
        camera.sessionPreset = camera.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        guard camera.canAddOutput(output) else { throw ScannerError.unreadable }
        camera.addOutput(output)
        guard let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90)
        else { throw ScannerError.unreadable }
        connection.videoRotationAngle = 90
        output.setSampleBufferDelegate(self, queue: queue)
        device = back
    }

    func stop(completion: (@MainActor () -> Void)? = nil) {
        queue.async { [self] in
            if handler != nil {
                #if DEBUG && targetEnvironment(simulator)
                timer?.cancel()
                timer = nil
                sample = nil
                #endif
                if device?.isTorchActive == true { setTorch(false) }
                if camera.isRunning { camera.stopRunning() }
                if measuring { report(now: Trace.now) }
                Trace.log("live.stop", ["pages": count, "ms": Trace.ms(started)])
                handler = nil
                prior = nil
                turn = PageTurn()
                manual = false
            }
            if let completion { DispatchQueue.main.async { completion() } }
        }
    }

    func torch(_ on: Bool) { queue.async { [self] in setTorch(on) } }
    private func setTorch(_ on: Bool) {
        guard let device, device.hasTorch else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if on { try device.setTorchModeOn(level: 0.55) } else { device.torchMode = .off }
            send(.torch(on))
            Trace.log("live.torch", ["on": on ? 1 : 0])
        } catch { send(.problem("The torch is unavailable. Try adding light.")) }
    }

    func setBook(_ enabled: Bool) {
        queue.async { [self] in
            book = enabled
            turn = PageTurn()
        }
    }
    func setAuto(_ enabled: Bool) {
        queue.async { [self] in
            automatic = enabled
            Trace.log("live.auto", ["enabled": enabled ? 1 : 0])
        }
    }
    func pause(_ value: Bool) {
        queue.async { [self] in
            paused = value
            if value {
                manual = false
                prior = nil
            }
        }
    }
    func take() {
        queue.async { [self] in
            guard handler != nil && !paused else { return }
            manual = true
        }
    }
    func undo() {
        queue.async { [self] in
            prior = nil
            turn = PageTurn()
            count = max(0, count - 1)
            waiting = Trace.now
            lastDetection = nil
            detector = LiveAnalysis()
            shutter = LiveShutter()
            Trace.log("live.undo", ["pages": count])
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        guard let pixels = CMSampleBufferGetImageBuffer(buffer) else { return }
        autoreleasepool { process(pixels) }
    }
    func captureOutput(_ output: AVCaptureOutput, didDrop buffer: CMSampleBuffer, from connection: AVCaptureConnection)
    {
        dropped += 1
    }

    private func analyze(_ pixels: CVPixelBuffer) -> LiveFrame? {
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels) else { return nil }
        let buffer = UnsafeRawBufferPointer(start: bytes, count: CVPixelBufferGetDataSize(pixels))
        return detector.read(
            buffer, width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels),
            stride: CVPixelBufferGetBytesPerRow(pixels))
    }

    // Normalized print contrast inside a 16 by 24 grid. Only the grid from the
    // last shot is retained, in memory, while book mode is active.
    private func pattern(_ buffer: CVPixelBuffer, _ outline: LiveFrame) -> [Int] {
        let q = outline.corners
        guard q.count == 4, CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let p = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        var result = [Int]()
        for row in 0..<24 {
            for column in 0..<16 {
                var low = 255
                var high = 0
                for i in 0..<25 {
                    let u = (CGFloat(column) + CGFloat(i % 5) * 0.2 + 0.1) / 16
                    let v = (CGFloat(row) + CGFloat(i / 5) * 0.2 + 0.1) / 24
                    func at(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
                        ((1 - u) * a + u * b) * (1 - v) + ((1 - u) * d + u * c) * v
                    }
                    let x = Int(at(q[0].x, q[1].x, q[2].x, q[3].x) * CGFloat(width))
                    let y = Int(at(q[0].y, q[1].y, q[2].y, q[3].y) * CGFloat(height))
                    let l = Int(p[max(0, min(height - 1, y)) * stride + max(0, min(width - 1, x)) * 4 + 1])
                    low = min(low, l)
                    high = max(high, l)
                }
                result.append((high - low) / 3)
            }
        }
        return result
    }

    private func process(_ pixels: CVPixelBuffer) {
        guard handler != nil && !paused && (!onePage || count == 0) else { return }
        frames += 1
        let now = Trace.now
        guard manual || now - lastSample >= 0.075 else { return }
        lastSample = now
        guard var frame = analyze(pixels) else {
            prior = nil
            return
        }
        if book && automatic && shutter.guide == .turn {
            let disrupted = frame.mode == 0 || frame.skew > 100
            if turn.update(frame.problem == nil ? pattern(pixels, frame) : nil, disrupted: disrupted) {
                shutter = LiveShutter()
                Trace.log("live.bookTurn")
            }
        }
        let elapsed = Trace.ms(now)
        samples += 1
        analysisMS += elapsed
        if frame.mode == 0 {
            misses += 1
            lastDetection = nil
        } else if lastDetection == nil {
            lastDetection = now
        }
        let previous = shutter.guide
        let fire = shutter.update(frame, at: now, auto: automatic, waitForNewPrint: book && !turn.reference.isEmpty)
        let guide = shutter.guide
        send(.outline(frame.corners, guide))
        if measuring {
            if previous != guide || now - lastReport >= 1 {
                var fields = frame.metrics
                fields["guide"] = guide.rawValue
                fields["jitter"] = shutter.jitter
                fields["ms"] = elapsed
                Trace.log("live.sample", fields)
            }
            if now - lastReport >= 1 { report(now: now) }
        }
        guard manual || fire else {
            prior = automatic && guide == .steady ? (frame, pixels) : nil
            return
        }
        var chosen = pixels
        if !manual, let prior, FrameChoice.preferPrior(prior.0, over: frame) {
            frame = prior.0
            chosen = prior.1
            Trace.log("live.sharperFrame")
        }
        prior = nil
        let tapped = manual
        manual = false
        do {
            let crop = PageEdits(corners: frame.corners)
            let source = CIImage(cvPixelBuffer: chosen)
            guard let cg = context.createCGImage(source, from: source.extent) else { throw ScannerError.unreadable }
            let image = UIImage(cgImage: cg)
            // With no trustworthy rectangle a deliberate tap keeps the whole frame.
            let useCrop = crop.valid && frame.trusted
            guard tapped || useCrop else { return }
            let result = useCrop ? try crop.render(image) : image
            let page = try PendingCapture(result, original: useCrop ? image : nil)
            turn = PageTurn(reference: book ? pattern(chosen, frame) : [])
            count += 1
            Trace.log(
                "live.page",
                [
                    "page": count, "manual": tapped ? 1 : 0, "cropped": useCrop ? 1 : 0,
                    "waitMS": Int((now - waiting) * 1000), "saveMS": Trace.ms(now),
                ])
            if measuring {
                var fields = frame.metrics.merging(frame.vertices) { a, _ in a }
                fields["steadyMS"] = shutter.steadyMS
                fields["jitter"] = shutter.jitter
                fields["detectedMS"] = lastDetection.map { Int((now - $0) * 1000) } ?? -1
                fields["width"] = Int(result.size.width)
                fields["height"] = Int(result.size.height)
                fields["inputWidth"] = cg.width
                fields["inputHeight"] = cg.height
                Trace.log("live.crop", fields)
            }
            waiting = Trace.now
            lastDetection = nil
            shutter.saved()
            detector = LiveAnalysis()
            send(.page(page))
            #if DEBUG && targetEnvironment(simulator)
            prepareFixture()
            #endif
        } catch {
            Trace.log("live.writeFailed", ["code": (error as NSError).code])
            paused = true
            send(.problem("Couldn’t save this page. Check available storage and try again."))
        }
    }

    private func report(now: TimeInterval) {
        guard now - lastReport > 0.1 else { return }
        var usage = rusage()
        let peak = getrusage(RUSAGE_SELF, &usage) == 0 ? Int(usage.ru_maxrss) / 1_048_576 : -1
        Trace.log(
            "live.performance",
            [
                "inputFPS": Int((Double(frames) / (now - lastReport)).rounded()),
                "analysisFPS": Int((Double(samples) / (now - lastReport)).rounded()),
                "dropped": dropped, "misses": misses, "samples": samples,
                "meanMS": analysisMS / max(1, samples), "peakMB": peak,
                "thermal": ProcessInfo.processInfo.thermalState.rawValue,
            ])
        frames = 0
        samples = 0
        misses = 0
        dropped = 0
        analysisMS = 0
        lastReport = now
    }

    #if DEBUG && targetEnvironment(simulator)
    // Use the same detector, shutter, crop and temporary storage as a phone.
    private func startFixture() {
        prepareFixture()
        guard sample != nil else {
            send(.unavailable)
            return
        }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now(), repeating: .milliseconds(125))
        source.setEventHandler { [weak self] in
            guard let self, let pixels = self.sample else { return }
            autoreleasepool { self.process(pixels) }
        }
        timer = source
        source.resume()
        send(.ready(torch: false))
    }

    private func prepareFixture() {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1080, height: 1920), format: format).image { canvas in
            UIColor(white: 0.45, alpha: 1).setFill()
            canvas.fill(CGRect(x: 0, y: 0, width: 1080, height: 1920))
            Processor.fixtureImage(count + 1).draw(in: CGRect(x: 100, y: 366, width: 880, height: 1188))
        }
        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, 1080, 1920, kCVPixelFormatType_32BGRA, nil, &buffer) == kCVReturnSuccess,
            let buffer, let ci = CIImage(image: image)
        else { return }
        context.render(ci, to: buffer)
        sample = buffer
        send(.sample(image))
    }
    #endif
}

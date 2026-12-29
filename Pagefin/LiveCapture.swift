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
    func load() throws -> UIImage {
        try Processor.decoded(Data(contentsOf: url), maxEdge: HybridCapturePolicy.maximumEdge)
    }
    deinit {
        try? FileManager.default.removeItem(at: url)
        if let original { try? FileManager.default.removeItem(at: original) }
    }
}

final class LiveCapture: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate,
    @unchecked Sendable
{
    enum Event {
        case ready(torch: Bool)
        case outline([CGPoint], LiveShutter.Guide)
        case capturing(Bool)
        case tapEnded(UUID)
        case page(PendingCapture, completedTap: UUID?)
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
    private let photos = AVCapturePhotoOutput()
    private var photoSize: CMVideoDimensions?
    private struct Shot {
        let pixels: CVPixelBuffer
        let frame: LiveFrame
        let corners: [CGPoint]
        let tapped: Bool
        let time: Double
    }
    private var pending = HybridPending<Shot>()
    private var disputed = [CGPoint]()
    private var device: AVCaptureDevice?
    private let context = CIContext(options: [.cacheIntermediates: false])
    private var handler: (@MainActor (Event) -> Void)?
    private var detector = LiveAnalysis()
    private var shutter = LiveShutter()
    private var prior: (LiveFrame, CVPixelBuffer)?
    private var book = false
    private var turn = PageTurn()
    private var automatic = true
    private var tapID: UUID?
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
            disputed = []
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
                if device == nil {
                    try configure()
                    configurePhotos()
                }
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
        // The live frame remains the guaranteed fallback while a separate
        // exposure is verified. Keep the preview and replay's 9:16 geometry.
        let preset: AVCaptureSession.Preset = camera.canSetSessionPreset(.hd4K3840x2160) ? .hd4K3840x2160 : .hd1920x1080
        guard camera.canSetSessionPreset(preset) else { throw ScannerError.unreadable }
        camera.sessionPreset = preset
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        guard camera.canAddOutput(output) else { throw ScannerError.unreadable }
        camera.addOutput(output)
        guard let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90)
        else { throw ScannerError.unreadable }
        connection.videoRotationAngle = 90
        output.setSampleBufferDelegate(self, queue: queue)
        if camera.canAddOutput(photos) { camera.addOutput(photos) }
        device = back
    }

    // Configure the active format after committing the session, before it
    // starts running. Some formats do not offer a useful still at this preset.
    private func configurePhotos() {
        guard let device, let link = photos.connection(with: .video),
            link.isVideoRotationAngleSupported(90), photos.availablePhotoCodecTypes.contains(.jpeg)
        else { return }
        let sizes = device.activeFormat.supportedMaxPhotoDimensions.filter { size in
            let width = Int(size.width)
            let height = Int(size.height)
            return max(width, height) <= HybridCapturePolicy.maximumEdge
                && width * height <= HybridCapturePolicy.maximumPixels
        }
        guard
            let size = sizes.max(by: { a, b in
                Int(a.width) * Int(a.height) < Int(b.width) * Int(b.height)
            })
        else { return }
        link.videoRotationAngle = 90
        photos.maxPhotoDimensions = size
        photos.maxPhotoQualityPrioritization = .balanced
        if photos.isZeroShutterLagSupported { photos.isZeroShutterLagEnabled = true }
        photoSize = size
        Trace.log(
            "live.photoFormat",
            ["width": Int(size.width), "height": Int(size.height), "zeroLag": photos.isZeroShutterLagEnabled ? 1 : 0])
    }

    func stop(releaseDevice: Bool = false, completion: (@MainActor () -> Void)? = nil) {
        queue.async { [self] in
            if handler != nil {
                // Flush the already accepted frame before the main queue
                // sees Done, even if the shutter callback has not arrived.
                if let id = pending.id { finishPhoto(id, data: nil) }
                #if DEBUG && targetEnvironment(simulator)
                timer?.cancel()
                timer = nil
                sample = nil
                #endif
                if device?.isTorchActive == true { setTorch(false) }
                if camera.isRunning { camera.stopRunning() }
                if measuring { report(now: Trace.now) }
                Trace.log("live.stop", ["pages": count, "ms": Trace.ms(started)])
                endTap()
                handler = nil
                prior = nil
                turn = HybridCapturePolicy.interruptedTurn(turn, book: book)
            }
            // A setup fault may leave a partially attached input or output.
            // Tear down only hardware on this queue before a queued retry.
            // Keep the batch, turn reference and the user's capture choices.
            if releaseDevice {
                if !camera.inputs.isEmpty || !camera.outputs.isEmpty {
                    output.setSampleBufferDelegate(nil, queue: nil)
                    camera.beginConfiguration()
                    for attached in camera.outputs { camera.removeOutput(attached) }
                    for input in camera.inputs { camera.removeInput(input) }
                    camera.commitConfiguration()
                }
                device = nil
                photoSize = nil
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
            guard book != enabled else { return }
            if let id = pending.id { finishPhoto(id, data: nil) }
            if !turn.reference.isEmpty { shutter.saved() }
            prior = nil
            book = enabled
            turn = PageTurn()
        }
    }
    func setAuto(_ enabled: Bool) {
        queue.async { [self] in
            if !turn.reference.isEmpty {
                turn.cancelCandidate()
                shutter.saved()
            }
            prior = nil
            automatic = enabled
            Trace.log("live.auto", ["enabled": enabled ? 1 : 0])
        }
    }
    func pause(_ value: Bool) {
        queue.async { [self] in
            paused = value
            if value {
                if !turn.reference.isEmpty {
                    turn.cancelCandidate()
                    shutter.saved()
                }
                endTap()
                prior = nil
            }
        }
    }
    func take(_ id: UUID) {
        queue.async { [self] in
            guard handler != nil && !paused && pending.id == nil && tapID == nil && (!onePage || count == 0) else {
                send(.tapEnded(id))
                return
            }
            tapID = id
            // Interruption or an unreadable buffer may leave no next frame.
            // A stale timer must never consume a later tap.
            queue.asyncAfter(deadline: .now() + .milliseconds(1100)) { [weak self] in
                guard let self, self.tapID == id else { return }
                self.endTap()
                self.send(.problem("No camera frame arrived. Try capturing the page again."))
            }
        }
    }
    private func endTap() {
        guard let tapID else { return }
        self.tapID = nil
        send(.tapEnded(tapID))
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

    private func pattern(_ buffer: CVPixelBuffer, _ outline: LiveFrame) -> [Int] {
        guard CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { return [] }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(buffer) else { return [] }
        return BookPrint.sample(
            UnsafeRawBufferPointer(start: bytes, count: CVPixelBufferGetDataSize(buffer)),
            width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
            stride: CVPixelBufferGetBytesPerRow(buffer), corners: outline.corners)
    }

    private func process(_ pixels: CVPixelBuffer) {
        guard handler != nil && !paused && pending.id == nil && (!onePage || count == 0) else { return }
        frames += 1
        let now = Trace.now
        let manual = tapID != nil
        guard manual || now - lastSample >= 0.075 else { return }
        lastSample = now
        guard var frame = analyze(pixels) else {
            prior = nil
            return
        }
        // Hold the warning for this disputed rectangle. A steady hand must
        // not turn a veto into a fresh automatic shot on the next sample.
        if !disputed.isEmpty {
            if HybridCapturePolicy.sameOutline(disputed, frame.corners) {
                if !manual {
                    send(.outline(frame.corners, .contrast))
                    return
                }
            } else {
                disputed = []
            }
        }
        let grid = book && automatic && turn.needsPrint && frame.problem == nil ? pattern(pixels, frame) : nil
        let previous = shutter.guide
        let fire = shutter.update(frame, at: now, auto: automatic, turn: &turn, printGrid: grid)
        let elapsed = Trace.ms(now)
        samples += 1
        analysisMS += elapsed
        if frame.mode == 0 {
            misses += 1
            lastDetection = nil
        } else if lastDetection == nil {
            lastDetection = now
        }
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
        if !manual, let prior, FrameChoice.preferPrior(prior.0, over: frame),
            FrameChoice.matchesPrint(pattern(prior.1, prior.0), grid ?? pattern(pixels, frame))
        {
            frame = prior.0
            chosen = prior.1
            Trace.log("live.sharperFrame")
        }
        prior = nil
        // For a direct video save, release Done after the page event. For a
        // photo, .capturing(true) takes over before the tap is released.
        defer { endTap() }
        let tapped = manual
        let canCrop = frame.trusted && PageEdits(corners: frame.corners).valid
        guard tapped || canCrop else { return }
        var points = canCrop ? frame.corners : []
        let boundary = disputed.isEmpty ? HybridImage.checkBoundary(chosen, frame: frame, context: context) : .conflict
        switch boundary {
        case .unchanged: break
        case .extend(let outer):
            points = outer
            Trace.log("live.visionExtend")
        case .conflict:
            Trace.log("live.visionConflict")
            guard tapped else {
                disputed = frame.corners
                shutter = LiveShutter()
                send(.outline(frame.corners, .contrast))
                return
            }
            // A deliberate tap still works, retaining all four margins.
            points = []
        }
        let shot = Shot(pixels: chosen, frame: frame, corners: points, tapped: tapped, time: now)
        if boundary == .unchanged && requestPhoto(shot) { return }
        save(shot, photo: nil)
    }

    private func requestPhoto(_ shot: Shot) -> Bool {
        guard let photoSize, let device, !shot.corners.isEmpty, shot.frame.problem == nil,
            camera.isRunning, photos.captureReadiness == .ready, !device.isAdjustingFocus,
            photos.connection(with: .video)?.isActive == true,
            ProcessInfo.processInfo.thermalState.rawValue <= ProcessInfo.ThermalState.fair.rawValue,
            Trace.ms(shot.time) < 350
        else { return false }
        // A changed session format can invalidate previously advertised
        // settings. Avoid sending the output an unsupported request.
        let stillWidth = min(photoSize.width, photoSize.height)
        let stillHeight = max(photoSize.width, photoSize.height)
        guard Int(stillWidth) >= CVPixelBufferGetWidth(shot.pixels),
            Int(stillHeight) >= CVPixelBufferGetHeight(shot.pixels),
            device.activeFormat.supportedMaxPhotoDimensions.contains(where: {
                $0.width == photoSize.width && $0.height == photoSize.height
            })
        else { return false }
        let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        settings.maxPhotoDimensions = photoSize
        settings.photoQualityPrioritization = .balanced
        let id = settings.uniqueID
        guard pending.begin(shot, id: id) else { return false }
        send(.capturing(true))
        photos.capturePhoto(with: settings, delegate: self)
        queue.asyncAfter(deadline: .now() + .milliseconds(1100)) { [weak self] in
            self?.finishPhoto(id, data: nil)
        }
        return true
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?
    ) {
        let id = photo.resolvedSettings.uniqueID
        let data = error == nil ? photo.fileDataRepresentation() : nil
        queue.async { [weak self] in self?.finishPhoto(id, data: data) }
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: Error?
    ) {
        guard error != nil else { return }
        let id = resolvedSettings.uniqueID
        queue.async { [weak self] in self?.finishPhoto(id, data: nil) }
    }

    private func finishPhoto(_ id: Int64, data: Data?) {
        guard let shot = pending.take(id) else { return }
        defer { send(.capturing(false)) }
        Trace.log("live.photoResponse", ["received": data == nil ? 0 : 1, "ms": Trace.ms(shot.time)])
        autoreleasepool { save(shot, photo: data) }
    }

    private func save(_ shot: Shot, photo: Data?) {
        let frame = shot.frame
        let chosen = shot.pixels
        let now = shot.time
        let tapped = shot.tapped
        do {
            let printGrid = (book || photo != nil) ? pattern(chosen, frame) : []
            // Release any rejected photo and its proxy before rendering
            // another full-resolution source from the retained video.
            let still = autoreleasepool {
                photo.flatMap { bytes in
                    HybridImage.verifiedPhoto(
                        bytes, over: frame,
                        videoSize: CGSize(width: CVPixelBufferGetWidth(chosen), height: CVPixelBufferGetHeight(chosen)),
                        videoPrint: printGrid, context: context)
                }
            }
            let selected = try still ?? HybridImage.fromVideo(chosen, corners: shot.corners, context: context)
            let useCrop = !selected.corners.isEmpty
            let result = selected.page
            let page = try PendingCapture(result, original: useCrop ? selected.original : nil)
            disputed = []
            if !tapped && turn.ready { Trace.log("live.bookTurn") }
            turn = PageTurn(reference: book ? printGrid : [])
            count += 1
            Trace.log(
                "live.page",
                [
                    "page": count, "manual": tapped ? 1 : 0, "cropped": useCrop ? 1 : 0,
                    "still": still == nil ? 0 : 1,
                    "waitMS": Int((now - waiting) * 1000), "saveMS": Trace.ms(now),
                ])
            if measuring {
                var actual = frame
                actual.corners = selected.corners
                var fields = frame.metrics.merging(actual.vertices) { a, _ in a }
                fields["steadyMS"] = shutter.steadyMS
                fields["jitter"] = shutter.jitter
                fields["detectedMS"] = lastDetection.map { Int((now - $0) * 1000) } ?? -1
                fields["width"] = Int(result.size.width)
                fields["height"] = Int(result.size.height)
                fields["inputWidth"] = Int(selected.original.size.width)
                fields["inputHeight"] = Int(selected.original.size.height)
                Trace.log("live.crop", fields)
            }
            waiting = Trace.now
            lastDetection = nil
            shutter.saved()
            detector = LiveAnalysis()
            // Commit the visible count and release its manual tap in the
            // same UI update. Rendering the following preview can take time.
            let completedTap = tapped ? tapID : nil
            if tapped { tapID = nil }
            send(.page(page, completedTap: completedTap))
            #if DEBUG && targetEnvironment(simulator)
            let arguments = ProcessInfo.processInfo.arguments
            if count == 1 && arguments.contains("-UITesting") && arguments.contains("-CameraRecoveryFixture") {
                send(.unavailable)
            } else {
                prepareFixture()
            }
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

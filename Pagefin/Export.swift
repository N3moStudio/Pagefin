import SwiftUI

struct Output: Sendable {
    let files: [URL]
    let bytes: Int
}

struct PDFWriter: Sendable {
    let archive: Archive

    func render(pages: [Sheet], into url: URL, quality: Double, limit: Int?) throws -> Output {
        let upper = min(1.0, max(0.35, quality))
        // Measure each complete candidate, including fonts, OCR and PDF overhead.
        let profiles: [(Double, Int)] = [(upper, 2600), (min(upper, 0.72), 2200), (min(upper, 0.60), 1900),
                                         (min(upper, 0.50), 1600), (0.38, 1300), (0.35, 1050)]
        guard !pages.isEmpty else { throw ScannerError.unreadable }
        for (quality, edge) in profiles {
            try Task.checkCancellation()
            let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
            var failure: Error?
            try pdf.writePDF(to: url) { context in
                for page in pages {
                    do {
                        try Task.checkCancellation()
                        try autoreleasepool {
                            let data = try Data(contentsOf: archive.image(page.image))
                            let source = try Processor.decoded(data, maxEdge: edge)
                            guard let jpeg = source.jpegData(compressionQuality: quality), let photo = UIImage(data: jpeg) else { throw ScannerError.unreadable }
                            let factor = 792 / max(photo.size.width, photo.size.height)
                            let bounds = CGRect(origin: .zero, size: CGSize(width: photo.size.width * factor, height: photo.size.height * factor))
                            context.beginPage(withBounds: bounds, pageInfo: [:])
                            // One searchable text layer beneath the opaque page. No duplicate OCR from PDFKit.
                            for line in page.lines where line.box.height > 0 && line.box.width > 0 && !line.value.isEmpty {
                                let box = CGRect(x: line.box.minX * bounds.width, y: (1 - line.box.maxY) * bounds.height,
                                                 width: line.box.width * bounds.width, height: line.box.height * bounds.height)
                                let string = line.value as NSString
                                let attributes: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: box.height)]
                                let size = string.size(withAttributes: attributes)
                                context.cgContext.saveGState()
                                context.cgContext.translateBy(x: box.minX, y: box.minY)
                                context.cgContext.scaleBy(x: box.width / max(1, size.width), y: box.height / max(1, size.height))
                                string.draw(at: .zero, withAttributes: attributes)
                                context.cgContext.restoreGState()
                            }
                            photo.draw(in: bounds)
                        }
                    } catch { failure = error; break }
                }
            }
            if let failure { throw failure }
            let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard count > 0 else { throw ScannerError.unreadable }
            if let limit, count > limit { continue }
            return Output(files: [url], bytes: count)
        }
        try? FileManager.default.removeItem(at: url)
        throw ScannerError.noMatch
    }
}

struct ExportView: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var quality = 85.0
    @State private var limit = 0
    @State private var custom = "2"
    @State private var output: Output?
    @State private var busy = false
    @State private var error: String?
    @State private var first = 1
    @State private var last = 1
    @State private var job: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Form {
                Section("Pages") {
                    Stepper("First page · \(first)", value: $first, in: 1...last)
                    Stepper("Last page · \(last)", value: $last, in: first...max(first, session.document.pages.count))
                }
                Section("PDF size") {
                    Picker("Limit", selection: $limit) {
                        Text("None").tag(0)
                        ForEach([1, 2, 5], id: \.self) { Text("\($0) MB").tag($0) }
                        Text("Custom").tag(-1)
                    }
                    if limit < 0 { TextField("Size in MB", text: $custom).keyboardType(.decimalPad) }
                    LabeledContent("Image quality", value: "\(Int(quality))%")
                    Slider(value: $quality, in: 35...100, step: 1).accessibilityLabel("Image quality")
                    Text("Pagefin can reduce image quality to meet your limit. The original stays in your library.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let output {
                    LabeledContent("Final size", value: ByteCountFormatter.string(fromByteCount: Int64(output.bytes), countStyle: .file))
                    ShareLink(items: output.files) { Label("Share or save to Files", systemImage: "square.and.arrow.up") }
                } else if busy { ProgressView("Preparing a copy…") }
                else { Button("Prepare PDF") { prepare() }.accessibilityIdentifier("prepare") }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .disabled(busy)
            .navigationTitle("Export").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
        }
        .onAppear { last = session.document.pages.count }
        .onChange(of: first) { reset() }.onChange(of: last) { reset() }
        .onChange(of: quality) { reset() }.onChange(of: limit) { reset() }.onChange(of: custom) { reset() }
        .onDisappear { job?.cancel() }
    }

    private func reset() { output = nil; error = nil }
    private func prepare() {
        let mb = limit < 0 ? Double(custom.replacingOccurrences(of: ",", with: ".")) ?? 0 : Double(limit)
        guard limit == 0 || (0.01...1000).contains(mb) else { error = "Enter a size from 0.01 to 1000 MB."; return }
        let target = limit == 0 ? nil : Int(mb * 1_000_000)
        let archive = session.archive
        let scan = session.document
        let pages = Array(scan.pages[(first - 1)..<last])
        let fraction = quality / 100
        reset()
        busy = true
        job = Task {
            defer { busy = false }
            do {
                let task = Task.detached(priority: .userInitiated) {
                    let dir = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    let url = dir.appendingPathComponent(scan.filename).appendingPathExtension("pdf")
                    return try PDFWriter(archive: archive).render(pages: pages, into: url, quality: fraction, limit: target)
                }
                output = try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            } catch { self.error = error.localizedDescription }
        }
    }
}

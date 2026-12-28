import PDFKit
import SwiftUI

struct Output: Sendable {
    let files: [URL]
    let bytes: Int
}

struct PDFWriter: Sendable {
    let archive: Archive

    // Only the high-quality first attempt can expand a narrow page.
    // Size-limited retries must keep their edge and compression caps.
    static func pageImage(_ data: Data, quality: Double, edge: Int) throws -> UIImage {
        if edge == 2600 && quality >= 0.80 { return try Processor.readingImage(data) }
        return try Processor.decoded(data, maxEdge: edge)
    }

    func render(
        pages: [Sheet], into url: URL, quality: Double, limit: Int?, password: String? = nil, comments: Bool = false
    ) throws -> Output {
        let upper = min(1.0, max(0.35, quality))
        // Measure each complete candidate, including fonts, OCR and PDF overhead.
        let profiles: [(Double, Int)] = [
            (upper, 2600), (min(upper, 0.72), 2200), (min(upper, 0.60), 1900),
            (min(upper, 0.50), 1600), (0.38, 1300), (0.35, 1050),
        ]
        guard !pages.isEmpty else { throw ScannerError.unreadable }
        for (quality, edge) in profiles {
            try Task.checkCancellation()
            let pdf = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792))
            var failure: Error?
            var renderedEdge = 0
            try pdf.writePDF(to: url) { context in
                for page in pages {
                    do {
                        try Task.checkCancellation()
                        try autoreleasepool {
                            let data = try Data(contentsOf: archive.image(page.image))
                            let source = try Self.pageImage(data, quality: quality, edge: edge)
                            renderedEdge = max(renderedEdge, Int(max(source.size.width, source.size.height)))
                            guard let jpeg = source.jpegData(compressionQuality: quality),
                                let photo = UIImage(data: jpeg)
                            else { throw ScannerError.unreadable }
                            let factor = 792 / max(photo.size.width, photo.size.height)
                            let bounds = CGRect(
                                origin: .zero,
                                size: CGSize(width: photo.size.width * factor, height: photo.size.height * factor))
                            context.beginPage(withBounds: bounds, pageInfo: [:])
                            // One searchable text layer beneath the opaque page. No duplicate OCR from PDFKit.
                            for line in page.searchableLines
                            where line.box.height > 0 && line.box.width > 0 && !line.value.isEmpty {
                                let box = CGRect(
                                    x: line.box.minX * bounds.width, y: (1 - line.box.maxY) * bounds.height,
                                    width: line.box.width * bounds.width, height: line.box.height * bounds.height)
                                let string = line.value as NSString
                                let attributes: [NSAttributedString.Key: Any] = [
                                    .font: UIFont.systemFont(ofSize: box.height)
                                ]
                                let size = string.size(withAttributes: attributes)
                                context.cgContext.saveGState()
                                context.cgContext.translateBy(x: box.minX, y: box.minY)
                                context.cgContext.scaleBy(
                                    x: box.width / max(1, size.width), y: box.height / max(1, size.height))
                                string.draw(at: .zero, withAttributes: attributes)
                                context.cgContext.restoreGState()
                            }
                            photo.draw(in: bounds)
                        }
                    } catch {
                        failure = error
                        break
                    }
                }
            }
            if let failure { throw failure }
            try PDFOptions.finalize(url, pages: pages, password: password, comments: comments)
            let count = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            Trace.log("pdf.candidate", ["bytes": count, "edge": renderedEdge, "quality": Int(quality * 100)])
            guard count > 0 else { throw ScannerError.unreadable }
            if let limit, count > limit { continue }
            return Output(files: [url], bytes: count)
        }
        try? FileManager.default.removeItem(at: url)
        throw ScannerError.noMatch
    }
}

enum Format: String, CaseIterable, Identifiable, Sendable {
    case pdf = "PDF"
    case word = "Word"
    case txt = "Plain text"
    case jpeg = "JPEG"
    case png = "PNG"
    var id: String { rawValue }

    func export(
        pages: [Sheet], archive: Archive, name: String, quality: Double, limit: Int?, password: String? = nil,
        comments: Bool = false
    ) throws -> Output {
        let started = Trace.now
        var outputBytes = 0
        defer {
            Trace.log(
                "export.end",
                [
                    "format": Format.allCases.firstIndex(of: self) ?? -1, "pages": pages.count,
                    "ms": Trace.ms(started), "bytes": outputBytes, "limit": limit ?? -1,
                    "success": outputBytes > 0 ? 1 : 0,
                ])
        }
        let root = URL.temporaryDirectory.appendingPathComponent("PagefinExports", isDirectory: true)
        let dir = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let base = dir.appendingPathComponent(name)
        var success = false
        defer { if !success { try? FileManager.default.removeItem(at: dir) } }
        var files = [URL]()
        switch self {
        case .pdf:
            let result = try PDFWriter(archive: archive).render(
                pages: pages, into: base.appendingPathExtension("pdf"), quality: quality, limit: limit,
                password: password, comments: comments)
            success = true
            outputBytes = result.bytes
            return result
        case .word, .txt:
            let text = pages.map(\.text)
            guard text.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                throw ScannerError.noText
            }
            let file = base.appendingPathExtension(self == .word ? "docx" : "txt")
            let data =
                try self == .word ? WordDocument.make(pages: text) : Data(text.joined(separator: "\n\u{c}\n").utf8)
            try data.write(to: file, options: .completeFileProtection)
            files = [file]
        case .jpeg, .png:
            for (i, page) in pages.enumerated() {
                try Task.checkCancellation()
                let file = dir.appendingPathComponent(name + String(format: "-%03d", i + 1)).appendingPathExtension(
                    self == .png ? "png" : "jpg")
                try autoreleasepool {
                    let data = try Data(contentsOf: archive.image(page.image))
                    if self == .jpeg {
                        try data.write(to: file, options: .completeFileProtection)
                    } else {
                        guard let png = UIImage(data: data)?.pngData() else { throw ScannerError.unreadable }
                        try png.write(to: file, options: .completeFileProtection)
                    }
                }
                files.append(file)
            }
        }
        let total = try files.reduce(0) { count, file in
            count + (try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0)
        }
        success = true
        outputBytes = total
        return Output(files: files, bytes: total)
    }

    static func expireOldCopies() {
        let root = URL.temporaryDirectory.appendingPathComponent("PagefinExports", isDirectory: true)
        let items = try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.creationDateKey])
        for folder in items ?? [] {
            if let date = try? folder.resourceValues(forKeys: [.creationDateKey]).creationDate,
                date.timeIntervalSinceNow < -86400
            {
                try? FileManager.default.removeItem(at: folder)
            }
        }
    }
}

struct ExportView: View {
    @State private var format: Format = .pdf
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var tool: Tool?
    @State private var quality = 85.0
    @State private var limit = 0
    @State private var custom = "2"
    @State private var output: Output?
    @State private var busy = false
    @State private var error: String?
    @State private var protect = false
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var first = 1
    @State private var last = 1
    @State private var job: Task<Void, Never>?

    private var selectedPages: ArraySlice<Sheet> {
        session.document.pages.dropFirst(first - 1).prefix(max(0, last - first + 1))
    }

    var body: some View {
        NavigationStack {
            Form {
                if tool == .images {
                    Section("Image format") {
                        Picker("Image format", selection: $format) {
                            Text("JPEG").tag(Format.jpeg)
                            Text("PNG").tag(Format.png)
                        }.pickerStyle(.segmented)
                        Text(
                            format == .jpeg
                                ? "JPEG keeps files small for messages and email."
                                : "PNG avoids further compression loss. It usually takes more space and can’t restore lost detail."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                } else if tool == nil {
                    Picker("Format", selection: $format) {
                        ForEach(Format.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
                Section("Pages") {
                    Stepper("First page · \(first)", value: $first, in: 1...last)
                    Stepper("Last page · \(last)", value: $last, in: first...max(first, session.document.pages.count))
                    if format != .jpeg, format != .png,
                        let index = selectedPages.firstIndex(where: \.hasDisputedNumbers)
                    {
                        Label(
                            "Check numbers on page \(index + 1) in Text before sharing.",
                            systemImage: "exclamationmark.triangle"
                        )
                        .font(.footnote)
                    }
                }
                if format == .jpeg || format == .png {
                    let count = last - first + 1
                    Label(count == 1 ? "1 image" : "\(count) images, one per page", systemImage: "photo.on.rectangle")
                        .font(.subheadline)
                }
                if format == .pdf {
                    Section("PDF size") {
                        Picker("Limit", selection: $limit) {
                            Text("None").tag(0)
                            ForEach([1, 2, 5], id: \.self) { Text("\($0) MB").tag($0) }
                            Text("Custom").tag(-1)
                        }
                        if limit < 0 { TextField("Size in MB", text: $custom).keyboardType(.decimalPad) }
                        LabeledContent("Image quality", value: "\(Int(quality))%")
                        Slider(value: $quality, in: 35...100, step: 1).accessibilityLabel("Image quality")
                        Text("Pagefin may reduce image quality to meet your limit. The original is unchanged.")
                            .font(.footnote).foregroundStyle(.secondary)
                        if selectedPages.contains(where: { $0.correction != nil }) {
                            Text("PDF search uses your corrected text. The visible scan stays the same.")
                                .font(.footnote)
                        }
                    }
                    Section {
                        Toggle("Require PDF password", isOn: $protect)
                        if protect {
                            SecureField("Password", text: $password)
                            SecureField("Confirm password", text: $repeatPassword)
                            Text(
                                "Use 8–32 English letters, numbers, spaces or symbols. Only this copy will require the password. It can’t be recovered."
                            ).font(.footnote)
                        }
                    }
                } else if format == .word {
                    Text("Text and corrections become editable paragraphs. The layout may change.").font(.footnote)
                }
            }
            .disabled(busy)
            .safeAreaInset(edge: .bottom, spacing: 0) { exportActions }
            .navigationTitle(tool?.rawValue ?? "Export").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Apply") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
        }
        .onAppear {
            last = session.document.pages.count
            format = session.format
            if let initial = session.initialTool {
                tool = initial
                if initial == .compress { quality = 65 }
                session.initialTool = nil
            }
        }
        .onChange(of: format) {
            protect = false
            reset()
        }
        .onChange(of: protect) {
            password = ""
            repeatPassword = ""
            reset()
        }
        .onChange(of: password) { reset() }.onChange(of: repeatPassword) { reset() }
        .onChange(of: first) { reset() }.onChange(of: last) { reset() }
        .onChange(of: quality) { reset() }.onChange(of: limit) { reset() }.onChange(of: custom) { reset() }
        .onDisappear { job?.cancel() }
    }

    // Keep the result in reach even when OCR warnings or password fields
    // make the options longer than the screen.
    private var exportActions: some View {
        VStack(spacing: 8) {
            if let output {
                HStack {
                    let size = ByteCountFormatter.string(fromByteCount: Int64(output.bytes), countStyle: .file)
                    Text("Final size · \(size)").font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    if format == .pdf, !protect, let file = output.files.first {
                        NavigationLink("Inspect PDF") { PDFPreview(file: file).navigationTitle("Preview") }
                            .buttonStyle(.glass)
                    }
                }
                ShareLink(items: output.files) {
                    Label("Share or save to Files", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }.buttonStyle(.glassProminent).controlSize(.large)
            } else if busy {
                ProgressView("Preparing a copy…").frame(maxWidth: .infinity, minHeight: 50)
            } else {
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                Button(action: prepare) {
                    Text("Prepare \(format.rawValue)").frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.large).accessibilityIdentifier("prepare")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(.bar)
    }

    private func reset() {
        output = nil
        error = nil
    }
    private func prepare() {
        let mb =
            format != .pdf
            ? 0 : limit < 0 ? Double(custom.replacingOccurrences(of: ",", with: ".")) ?? 0 : Double(limit)
        guard format != .pdf || limit == 0 || (0.01...1000).contains(mb) else {
            error = "Enter a size from 0.01 to 1000 MB."
            return
        }
        let secret = format == .pdf && protect ? password : nil
        if let secret, !PDFOptions.valid(secret) || secret != repeatPassword {
            error = "Enter matching passwords using 8–32 standard keyboard characters."
            return
        }
        let type = format
        let target = format != .pdf || limit == 0 ? nil : Int(mb * 1_000_000)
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
                    try type.export(
                        pages: pages, archive: archive, name: scan.filename, quality: fraction, limit: target,
                        password: secret)
                }
                output = try await withTaskCancellationHandler {
                    try await task.value
                } onCancel: {
                    task.cancel()
                }
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct PDFPreview: UIViewRepresentable {
    let file: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.document = PDFDocument(url: file)
        view.autoScales = true
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
}

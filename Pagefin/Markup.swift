import PDFKit
import SwiftUI

struct PageMark: Sendable, Identifiable {
    enum Kind: String, CaseIterable, Sendable {
        case redact = "Redact"
        case highlight = "Highlight"
        case underline = "Underline"
        case pen = "Draw"
        case type = "Type"
        var icon: String {
            switch self {
            case .redact: "rectangle.fill"
            case .highlight: "highlighter"
            case .underline: "underline"
            case .pen: "pencil.tip"
            case .type: "textformat"
            }
        }
    }
    let id = UUID()
    let kind: Kind
    var points: [CGPoint]
    var text = ""
    var width: CGFloat = 0.006

    func draw(_ context: CGContext, size: CGSize) {
        let pixels = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
        guard let start = pixels.first, let end = pixels.last else { return }
        context.saveGState()
        defer { context.restoreGState() }
        let rect = CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(start.x - end.x), height: abs(start.y - end.y))
        switch kind {
        case .redact:
            context.setShouldAntialias(false)
            context.setFillColor(UIColor.black.cgColor)
            context.fill(rect.insetBy(dx: -size.width * 0.002, dy: -size.width * 0.002).integral)
        case .highlight:
            context.setBlendMode(.multiply)
            context.setFillColor(UIColor.systemYellow.withAlphaComponent(0.55).cgColor)
            context.fill(rect)
        case .pen, .underline:
            context.setStrokeColor(UIColor.systemBlue.cgColor)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(size.width * width)
            context.addLines(between: kind == .pen ? pixels : [start, CGPoint(x: end.x, y: start.y)])
            context.strokePath()
        case .type:
            UIGraphicsPushContext(context)
            (text as NSString).draw(
                at: start,
                withAttributes: [
                    .font: UIFont.systemFont(ofSize: size.width * width * 5), .foregroundColor: UIColor.black,
                ])
            UIGraphicsPopContext()
        }
    }
}

struct MarkupPlan: Sendable {
    var marks = [Int: [PageMark]]()
    var watermark = ""
    var numbers = false
    func draw(_ context: CGContext, size: CGSize, index: Int, count: Int) {
        UIGraphicsPushContext(context)
        defer { UIGraphicsPopContext() }
        let items = marks[index] ?? []
        for mark in items where mark.kind != .redact { mark.draw(context, size: size) }
        if !watermark.isEmpty {
            context.saveGState()
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.rotate(by: -CGFloat.pi / 6)
            let label = watermark as NSString
            let font = UIFont.boldSystemFont(ofSize: size.width * 0.11)
            let scaled = font.withSize(
                font.pointSize * min(1, size.width * 0.85 / max(1, label.size(withAttributes: [.font: font]).width)))
            let box = label.size(withAttributes: [.font: scaled])
            label.draw(
                at: CGPoint(x: -box.width / 2, y: -box.height / 2),
                withAttributes: [.font: scaled, .foregroundColor: UIColor.darkGray.withAlphaComponent(0.26)])
            context.restoreGState()
        }
        if numbers {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.monospacedDigitSystemFont(ofSize: size.width * 0.025, weight: .medium),
                .foregroundColor: UIColor.black, .backgroundColor: UIColor.white,
            ]
            let label = " \(index+1) / \(count) " as NSString
            let rect = label.size(withAttributes: attrs)
            label.draw(
                at: CGPoint(x: (size.width - rect.width) / 2, y: size.height - rect.height * 1.25),
                withAttributes: attrs)
        }
        for mark in items where mark.kind == .redact { mark.draw(context, size: size) }
    }
    func flatten(_ image: UIImage, index: Int, count: Int) -> UIImage {
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1
        f.opaque = true
        return UIGraphicsImageRenderer(size: image.size, format: f).image { renderer in
            image.draw(at: .zero)
            draw(renderer.cgContext, size: image.size, index: index, count: count)
        }
    }
    // Never draw a cover on an existing PDF. Only the already composited bitmap
    // enters a new PDF context. No metadata, source text or annotations are copied.
    func export(_ scan: Scan, archive: Archive) throws -> URL {
        guard !scan.pages.isEmpty else { throw ScannerError.unreadable }
        let folder = URL.temporaryDirectory.appendingPathComponent("PagefinExports").appendingPathComponent(
            UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Edited copy.pdf")
        var failure: Error?
        do {
            try UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 612, height: 792)).writePDF(to: url) { ctx in
                for (i, page) in scan.pages.enumerated() {
                    do {
                        try Task.checkCancellation()
                        try autoreleasepool {
                            let image = try Processor.decoded(Data(contentsOf: archive.image(page.image)))
                            let flat = flatten(image, index: i, count: scan.pages.count)
                            let f = 792 / max(flat.size.width, flat.size.height)
                            let rect = CGRect(x: 0, y: 0, width: flat.size.width * f, height: flat.size.height * f)
                            ctx.beginPage(withBounds: rect, pageInfo: [:])
                            flat.draw(in: rect)
                        }
                    } catch {
                        failure = error
                        break
                    }
                }
            }
            if let failure { throw failure }
            guard let pdf = PDFDocument(url: url), pdf.pageCount == scan.pages.count else { throw ScannerError.storage }
            try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
            return url
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }
}

struct PDFCanvas: UIViewRepresentable {
    let pdf: PDFDocument
    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = pdf
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        return v
    }
    func updateUIView(_ view: PDFView, context: Context) { if view.document !== pdf { view.document = pdf } }
}

struct ReviewFile: Identifiable {
    let id = UUID()
    let url: URL
    let pdf: PDFDocument
    init(_ url: URL) throws {
        guard let pdf = PDFDocument(url: url) else { throw ScannerError.unreadable }
        self.url = url
        self.pdf = pdf
    }
}

struct MarkupEditor: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var index: Int
    @State private var plan = MarkupPlan()
    @State private var tool = PageMark.Kind.redact
    @State private var text = ""
    @State private var thickness = 0.006
    @State private var image: UIImage?
    @State private var drawing: PageMark?
    @State private var busy = false
    @State private var message: String?
    @State private var copy: ReviewFile?
    @State private var share: FavoriteShare?
    @State private var options = false

    init(session: Session) {
        self.session = session
        _index = State(initialValue: session.selected)
    }
    private var count: Int { session.document.pages.count }
    private var hasMarks: Bool { plan.numbers || !plan.watermark.isEmpty || plan.marks.values.contains { !$0.isEmpty } }
    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                if let copy {
                    PDFCanvas(pdf: copy.pdf)
                    Text(
                        "Inspect every page. This image-only copy omits OCR and notes. The original remains in Library if saved."
                    ).font(.footnote)
                    Button("Share edited PDF", systemImage: "square.and.arrow.up") {
                        share = FavoriteShare(files: [copy.url])
                    }.buttonStyle(.glassProminent)
                } else {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit().overlay { surface }.shadow(radius: 3)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer()
                        ProgressView()
                        Spacer()
                    }
                    HStack {
                        Button("Previous", systemImage: "chevron.left") { move(-1) }.labelStyle(.iconOnly).disabled(
                            index == 0)
                        Spacer()
                        Text("\(index+1) of \(count)").monospacedDigit()
                        Spacer()
                        Button("Next", systemImage: "chevron.right") { move(1) }.labelStyle(.iconOnly).disabled(
                            index + 1 == count)
                    }.padding(.horizontal)
                    HStack {
                        Menu {
                            ForEach(PageMark.Kind.allCases, id: \.self) { kind in
                                Button(kind.rawValue, systemImage: kind.icon) { tool = kind }
                            }
                        } label: {
                            Label(tool.rawValue, systemImage: tool.icon)
                        }
                        Spacer()
                        Button("Undo", systemImage: "arrow.uturn.backward") { _ = plan.marks[index]?.popLast() }
                            .disabled(plan.marks[index]?.isEmpty != false)
                        Button("Options", systemImage: "slider.horizontal.3") { options = true }.labelStyle(.iconOnly)
                    }.buttonStyle(.glass)
                    if tool == .type { TextField("Text to place", text: $text).textFieldStyle(.roundedBorder) }
                    Text(
                        tool == .redact
                            ? "Drag over private text. Cover all edges. Only the edited PDF removes covered pixels and hidden text."
                            : tool == .type ? "Tap the page to place your text." : "Drag on the page to mark it."
                    ).font(.footnote).foregroundStyle(.secondary)
                }
                if let message { Text(message).foregroundStyle(.red) }
            }.padding().navigationTitle(copy == nil ? "Markup & redact" : "Check edited copy")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }.accessibilityIdentifier("closeMarkup")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(copy == nil ? "Preview" : "Edit") {
                            if copy != nil { copy = nil } else { render() }
                        }.disabled(!hasMarks)
                    }
                }
        }.disabled(busy).interactiveDismissDisabled(busy).overlay {
            if busy {
                ProgressView("Creating a clean PDF…").padding().background(
                    .regularMaterial, in: .rect(cornerRadius: 16))
            }
        }
        .task(id: index) {
            do {
                let result = try await session.processor.preview(session.document.pages[index])
                if !Task.isCancelled { image = result }
            } catch { message = error.localizedDescription }
        }
        .sheet(item: $share) { FavoriteActivity(copy: $0) }
        .sheet(isPresented: $options) {
            NavigationStack {
                Form {
                    Section("All pages") {
                        TextField("Watermark", text: $plan.watermark)
                        Toggle("Page numbers", isOn: $plan.numbers)
                    }
                    Section("Pen and text size") { Slider(value: $thickness, in: 0.003...0.018) }
                }.navigationTitle("Options").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Done") { options = false } }
            }.presentationDetents([.medium, .large])
        }
    }
    private func move(_ step: Int) {
        image = nil
        drawing = nil
        index += step
    }
    private var surface: some View {
        GeometryReader { proxy in
            Canvas { ctx, size in
                var live = plan
                if let drawing { live.marks[index, default: []].append(drawing) }
                ctx.withCGContext { live.draw($0, size: size, index: index, count: count) }
            }.contentShape(.rect).gesture(
                DragGesture(minimumDistance: 0).onChanged { value in
                    let p = CGPoint(
                        x: min(1, max(0, value.location.x / max(1, proxy.size.width))),
                        y: min(1, max(0, value.location.y / max(1, proxy.size.height))))
                    if drawing == nil {
                        drawing = PageMark(kind: tool, points: [p], text: text, width: thickness)
                    } else if tool != .type {
                        drawing?.points.append(p)
                    }
                }.onEnded { _ in
                    if let drawing, tool == .type ? !text.isEmpty : drawing.points.count > 1 {
                        plan.marks[index, default: []].append(drawing)
                    }
                    drawing = nil
                })
        }
    }
    private func render() {
        let work = plan
        let scan = session.document
        let archive = session.archive
        busy = true
        Task {
            defer { busy = false }
            do {
                let url = try await Task.detached { try work.export(scan, archive: archive) }.value
                copy = try ReviewFile(url)
            } catch { message = error.localizedDescription }
        }
    }
}

struct FormFiller: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var document: PDFDocument?
    @State private var share: FavoriteShare?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if let document {
                    PDFCanvas(pdf: document)
                    Text("Tap a field on the PDF to fill it. Check your entries before sharing.").font(.footnote)
                    Button("Share filled PDF", systemImage: "square.and.arrow.up") {
                        UIApplication.shared.sendAction(
                            #selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                            .appendingPathComponent("Filled form.pdf")
                        do {
                            try FileManager.default.createDirectory(
                                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                            guard document.write(to: url) else { throw ScannerError.storage }
                            share = FavoriteShare(files: [url])
                        } catch { self.error = error.localizedDescription }
                    }.buttonStyle(.glassProminent)
                } else {
                    ContentUnavailableView(
                        "Fill a PDF form", systemImage: "rectangle.and.pencil.and.ellipsis",
                        description: Text(
                            "Open the original interactive PDF. For a paper form, use Type in Markup & redact."))
                    Button("Choose PDF", systemImage: "folder") { picking = true }.buttonStyle(.glassProminent)
                }
                if let error { Text(error).font(.footnote).foregroundStyle(.red) }
            }.padding().navigationTitle("Fill form").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }.fileImporter(isPresented: $picking, allowedContentTypes: [.pdf]) { result in
            do {
                let url = try result.get()
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let pdf = PDFDocument(data: try Data(contentsOf: url)), !pdf.isLocked, pdf.allowsFormFieldEntry
                else { throw ScannerError.locked }
                guard
                    (0..<pdf.pageCount).contains(where: {
                        pdf.page(at: $0)?.annotations.contains(where: { $0.type == "Widget" }) == true
                    })
                else {
                    error = "No interactive fields found. Use Markup & redact to add text."
                    return
                }
                error = nil
                document = pdf
            } catch { self.error = error.localizedDescription }
        }.sheet(item: $share) { FavoriteActivity(copy: $0) }
    }
}

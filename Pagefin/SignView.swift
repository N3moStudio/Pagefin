import SwiftUI

struct Ink: Sendable {
    var strokes = [[CGPoint]]()
    var center = CGPoint(x: 0.6, y: 0.78)
    var width: CGFloat = 0.34
    var stamp: Stamp?

    func rect(_ size: CGSize) -> CGRect {
        let w = min(size.width * width, size.height * 2.5)
        let h = w / 3
        return CGRect(
            x: max(0, min(size.width - w, center.x * size.width - w / 2)),
            y: max(0, min(size.height - h, center.y * size.height - h / 2)), width: w, height: h)
    }

    func draw(in context: CGContext, rect: CGRect) {
        if let stamp {
            stamp.draw(in: context, rect: rect)
            return
        }
        context.setLineWidth(rect.width * 0.008)
        context.setStrokeColor(UIColor(red: 0.05, green: 0.12, blue: 0.31, alpha: 1).cgColor)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for points in strokes where !points.isEmpty {
            let scaled = points.map { CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height) }
            context.addLines(between: scaled)
            context.strokePath()
        }
    }

    func render(on source: UIImage) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: source.size, format: format).image { ctx in
            source.draw(at: .zero)
            draw(in: ctx.cgContext, rect: rect(source.size))
        }
    }
}

extension Processor {
    func sign(_ page: Sheet, with ink: Ink) throws -> Sheet {
        let image = try Self.decoded(Data(contentsOf: archive.image(page.image)))
        let rendered = try save(ink.render(on: image), embedded: page.lines)
        var signed = page
        signed.image = rendered.image
        signed.signature = rendered.signature
        signed.original = page.original ?? page.image
        signed.beforeEdits = page.original == nil ? PageReading(page) : page.beforeEdits
        return signed
    }
}

struct SignView: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var ink = Ink()
    @State private var stroke = [CGPoint]()
    @State private var placing = false
    @State private var image: UIImage?
    @State private var error: String?
    @State private var busy = false
    @Environment(\.scenePhase) private var phase
    @State private var stamp = Stamp()
    @State private var stamping = false
    @State private var askSave = false
    @State private var signatureName = ""
    @State private var saved = [SavedSignature]()
    @State private var showingSaved = false
    @State private var reused = false
    @State private var savedMessage = false

    private func unlock(_ operation: SignatureVault.Operation) {
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                let result = try await SignatureVault.shared.perform(operation)
                guard phase != .background else { return }
                if case .unlock = operation {
                    saved = result
                    showingSaved = true
                } else {
                    savedMessage = true
                }
            } catch { self.error = error.localizedDescription }
        }
    }
    private func point(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, p.x / max(1, size.width))), y: min(1, max(0, p.y / max(1, size.height))))
    }
    private var pad: some View {
        Canvas { context, size in
            var sample = ink
            sample.strokes.append(stroke)
            context.withCGContext { sample.draw(in: $0, rect: CGRect(origin: .zero, size: size)) }
        }
        .background(.white).clipShape(.rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(.secondary.opacity(0.45)))
        .overlay {
            GeometryReader { proxy in
                Color.clear.contentShape(.rect).gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { event in stroke.append(point(event.location, proxy.size)) }
                        .onEnded { _ in
                            if stroke.count > 1 { ink.strokes.append(stroke) }
                            stroke = []
                        })
            }
        }.aspectRatio(3, contentMode: .fit).accessibilityLabel("Signature pad")
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if placing, let image {
                    Text(stamping ? "Drag to place your stamp." : "Drag to place your signature.").font(.subheadline)
                    Image(uiImage: image).resizable().scaledToFit().overlay {
                        Canvas { context, size in
                            context.withCGContext { ink.draw(in: $0, rect: ink.rect(size)) }
                            context.stroke(
                                Path(ink.rect(size)), with: .color(.blue),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        }
                        GeometryReader { proxy in
                            Color.clear.contentShape(.rect).gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { event in ink.center = point(event.location, proxy.size) })
                        }
                    }.shadow(radius: 3)
                    HStack {
                        Text("Size")
                        Slider(value: $ink.width, in: 0.10...0.9)
                    }
                    Button(stamping ? "Edit stamp" : "Edit signature") {
                        placing = false
                        ink.stamp = nil
                    }
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            Picker("Mark", selection: $stamping) {
                                Text("Signature").tag(false)
                                Text("Stamp").tag(true)
                            }.pickerStyle(.segmented)
                            if stamping { StampEditor(stamp: $stamp) } else { signatureTools }
                        }.padding(.horizontal, 3)
                    }.scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(.interactively)
                }
                if let error { Text(error).foregroundStyle(.red) }
                if busy { ProgressView() }
            }.padding().navigationTitle("Sign page").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(placing ? "Apply" : "Place") {
                            if placing {
                                apply()
                            } else {
                                stamp.text = stamp.text.trimmingCharacters(in: .whitespacesAndNewlines)
                                ink.stamp = stamping ? stamp : nil
                                placing = true
                            }
                        }.disabled(
                            image == nil
                                || (stamping
                                    ? stamp.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    : ink.strokes.isEmpty)
                        )
                    }
                }
        }.disabled(busy).interactiveDismissDisabled(busy)
            .sheet(isPresented: $showingSaved, onDismiss: { saved = [] }) {
                SignaturePicker(items: saved) { record in
                    ink.strokes = record.strokes
                    reused = true
                    error = nil
                }
            }
            .alert("Save signature", isPresented: $askSave) {
                TextField("Name", text: $signatureName)
                Button("Cancel", role: .cancel) {}
                Button("Save") {
                    let name = String(signatureName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
                    unlock(.save(SavedSignature(name: name, strokes: ink.strokes)))
                    signatureName = ""
                }.disabled(signatureName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: {
                Text("Unlock with your iPhone passcode each time you reuse this signature.")
            }
            .alert("Signature saved", isPresented: $savedMessage) { Button("OK") {} }
            .privacySensitive()
            .onChange(of: phase) { _, value in
                if value == .background {
                    saved = []
                    showingSaved = false
                    if reused {
                        ink = Ink()
                        placing = false
                        reused = false
                    }
                }
            }
            .task {
                guard let page = session.current else { return }
                do { image = try await session.processor.preview(page) } catch {
                    self.error = error.localizedDescription
                }
            }
    }
    @ViewBuilder private var signatureTools: some View {
        Text("Sign with your finger").font(.title3.bold())
        pad
        HStack {
            Button("Undo", systemImage: "arrow.uturn.backward") { _ = ink.strokes.popLast() }
            Spacer()
            Button("Clear", role: .destructive) { ink.strokes = [] }
        }.disabled(ink.strokes.isEmpty)
        Button("Saved signatures", systemImage: "lock.open") { unlock(.unlock) }
            .buttonStyle(.glass)
        Button("Save signature", systemImage: "plus.circle") { askSave = true }
            .disabled(ink.strokes.isEmpty)
        Text(
            "Your mark becomes part of page \(session.selected + 1). Only save a signature if you want to reuse it. Signing adds no digital certificate."
        )
        .font(.footnote).foregroundStyle(.secondary)
    }
    private func apply() {
        guard let page = session.current else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let signed = try await session.processor.sign(page, with: ink)
                session.commit { _ = $0.replace(at: session.selected, with: signed) }
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}

import SwiftUI

struct CleanupView: View {
    enum Mode: String, CaseIterable {
        case crop = "Crop"
        case erase = "Erase"
        case book = "Book"
        case preview = "Preview"
    }
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: Session
    @State private var mode = Mode.crop
    @State private var input: UIImage?
    @State private var preview: UIImage?
    @State private var previewEdits: PageEdits?
    @State private var edits = PageEdits()
    @State private var stroke = [CGPoint]()
    @State private var busy = false
    @State private var message: String?
    @State private var confirm = false
    @State private var revert = false
    private var rendered: Bool { mode == .book || mode == .preview }

    var body: some View {
        NavigationStack {
            VStack(spacing: 15) {
                Picker("Adjust", selection: $mode) {
                    ForEach(Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).disabled(!edits.valid)
                canvas
                controls
                if let message { Text(message).foregroundStyle(.orange).font(.footnote) }
                HStack {
                    Toggle("Boost contrast", isOn: $edits.contrast).font(.subheadline).fixedSize()
                    Spacer()
                    if session.current?.original != nil {
                        Button("Restore original") { revert = true }.font(.subheadline)
                    }
                }
            }.padding().navigationTitle("Clean up page").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply") {
                            if session.current?.correction != nil || session.current?.tables != nil {
                                confirm = true
                            } else {
                                save(false)
                            }
                        }.disabled(
                            !edits.valid || edits == PageEdits() || input == nil || (rendered && previewEdits != edits))
                    }
                }
        }.disabled(busy).interactiveDismissDisabled(busy)
            .overlay { if busy { ProgressView().padding().background(.regularMaterial, in: .circle) } }
            .task {
                guard let page = session.current else { return }
                do { input = try await session.processor.preview(page) } catch { message = error.localizedDescription }
            }
            .task(id: PreviewKey(edits: edits, rendered: rendered)) {
                guard rendered, edits.valid, let page = session.current else { return }
                do {
                    try await Task.sleep(for: .milliseconds(120))
                    let result = try await session.processor.preview(page, edits: edits)
                    try Task.checkCancellation()
                    preview = result
                    previewEdits = edits
                    message = nil
                } catch is CancellationError {} catch { message = error.localizedDescription }
            }
            .confirmationDialog("Read the edited page again?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Apply and read again") { save(false) }
            } message: {
                Text("This replaces the current text and table edits. You can restore the original page.")
            }
            .confirmationDialog("Restore the original page?", isPresented: $revert, titleVisibility: .visible) {
                Button("Restore original", role: .destructive) { save(true) }
            } message: {
                Text("This removes changes made since the first crop or cleanup.")
            }
    }

    private struct PreviewKey: Equatable {
        var edits: PageEdits
        var rendered: Bool
    }

    @ViewBuilder private var controls: some View {
        switch mode {
        case .crop:
            Text(
                edits.valid
                    ? "Drag each corner to the edge of the paper." : "Separate the corners so the edges don’t cross."
            ).font(.footnote)
            HStack {
                Button("Detect edges") {
                    guard let cg = input?.cgImage else { return }
                    busy = true
                    Task {
                        defer { busy = false }
                        let found = await Task.detached { PageEdits.detect(cg) }.value
                        if let found {
                            edits.corners = found
                            message = nil
                        } else {
                            message = "No clear outline found. Adjust the corners by hand."
                        }
                    }
                }.buttonStyle(.glass)
                Button("Full page") {
                    edits.corners = PageEdits.full
                    message = nil
                }.buttonStyle(.glass)
            }
        case .erase:
            Text("Brush over a finger or a mark in the margin to cover it with white. Hidden text can’t be recovered.")
                .font(.footnote)
            Button("Undo stroke", systemImage: "arrow.uturn.backward") { _ = edits.strokes.popLast() }
                .disabled(edits.strokes.isEmpty).buttonStyle(.glass)
        case .book:
            Text("Straighten bowed lines with the slider.").font(.footnote)
            HStack {
                Slider(value: $edits.bow, in: -1...1).accessibilityLabel("Page curve")
                Button("Reset") { edits.bow = 0 }
            }
        case .preview:
            Text("Check the edges and text before applying.").font(.footnote)
            Button("Reset adjustments") { edits = PageEdits() }.buttonStyle(.glass)
        }
    }

    @ViewBuilder private var canvas: some View {
        if let image = rendered ? (preview ?? input) : input {
            GeometryReader { proxy in
                let scale = min(proxy.size.width / image.size.width, proxy.size.height / image.size.height)
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                ZStack {
                    Image(uiImage: image).resizable().shadow(color: .black.opacity(0.16), radius: 7)
                    if mode == .crop {
                        Path { path in
                            path.addLines(edits.corners.map { scaled($0, size) })
                            path.closeSubpath()
                        }.stroke(edits.valid ? Color.accentColor : .red, lineWidth: 2)
                        ForEach(0..<4, id: \.self) { i in
                            Circle().fill(.tint).frame(width: 19, height: 19).overlay(
                                Circle().stroke(.white, lineWidth: 2)
                            )
                            .frame(width: 44, height: 44).contentShape(.rect)
                            .position(scaled(edits.corners[i], size))
                            .gesture(
                                DragGesture(minimumDistance: 0, coordinateSpace: .named("paper"))
                                    .onChanged { edits.corners[i] = normalized($0.location, size) })
                        }
                    } else if mode == .erase {
                        Canvas { context, size in
                            for points in edits.strokes + [stroke] {
                                var path = Path()
                                path.addLines(points.map { scaled($0, size) })
                                context.stroke(
                                    path, with: .color(.white),
                                    style: StrokeStyle(lineWidth: size.width * 0.065, lineCap: .round, lineJoin: .round)
                                )
                            }
                        }.contentShape(.rect).gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { stroke.append(normalized($0.location, size)) }
                                .onEnded { end in
                                    stroke.append(normalized(end.location, size))
                                    edits.strokes.append(stroke)
                                    stroke = []
                                })
                    }
                }.frame(width: size.width, height: size.height).coordinateSpace(name: "paper")
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }.padding(10)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scaled(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: p.x * size.width, y: p.y * size.height)
    }
    private func normalized(_ p: CGPoint, _ size: CGSize) -> CGPoint {
        CGPoint(x: min(1, max(0, p.x / size.width)), y: min(1, max(0, p.y / size.height)))
    }

    private func save(_ restore: Bool) {
        guard let current = session.current else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let result: Sheet
                if restore {
                    result = try await session.processor.restore(current)
                } else {
                    result = try await session.processor.apply(edits, to: current)
                }
                let index = session.selected
                session.commit { _ = $0.replace(at: index, with: result) }
                session.undo = nil
                dismiss()
            } catch { message = error.localizedDescription }
        }
    }
}

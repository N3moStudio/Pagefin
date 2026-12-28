import SwiftUI

struct Transcript: View {
    @Bindable var session: Session
    var handwriting = false
    @Environment(\.dismiss) private var dismiss
    @State private var details = false
    @State private var settings = false
    @State private var options = ReadingOptions()
    @State private var languages = [String]()
    @State private var text = ""
    @State private var selection: TextSelection?
    @State private var proposed: Sheet?
    @State private var comparison: Sheet?
    @State private var inspected: ReviewWord?
    @State private var busy = false
    @State private var beforeRetry: String?
    @State private var message: String?
    @FocusState private var focused: Bool

    private var page: Sheet? { proposed ?? session.current }
    private var editedPage: Sheet? {
        guard var current = page else { return nil }
        if text != current.text { current.correction = text }
        return current
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button("Retry OCR", systemImage: "arrow.clockwise") { read(false) }.accessibilityIdentifier(
                        "retryOCR")
                    Spacer()
                    Button("Read handwriting", systemImage: "pencil") { read(true) }
                }.buttonStyle(.glass).font(.subheadline).disabled(busy)
                Group {
                    if busy {
                        ProgressView("Reading this page…")
                    } else if let message {
                        Text(message).foregroundStyle(.orange)
                    } else if proposed != nil {
                        HStack {
                            if proposed?.recognition == .handwriting {
                                Text("Check handwriting against the original, especially names and numbers.")
                            } else {
                                Text("Check this reading before saving.")
                            }
                            Spacer()
                            Button("Undo") { reset() }.accessibilityIdentifier("undoOCR")
                        }
                    } else if page?.recognition == .failed {
                        Text("Recognition failed. Your scan is safe. Retry or type below.")
                    } else if text.isEmpty {
                        Text("No text recognized. Retry or type below.")
                    } else if page?.recognition == .handwriting {
                        Label("Text from enhanced handwriting", systemImage: "pencil")
                    } else if page?.recognition == .embedded {
                        Label("Text from the original PDF", systemImage: "doc.text")
                    } else {
                        Label("Recognized text", systemImage: "text.viewfinder")
                    }
                }.font(.footnote).foregroundStyle(.secondary)
                if editedPage?.hasDisputedNumbers == true {
                    Button("Compare numbers", systemImage: "exclamationmark.triangle") {
                        focused = false
                        comparison = editedPage
                    }.buttonStyle(.glass).font(.subheadline).disabled(busy)
                        .accessibilityIdentifier("compareNumbers")
                }
                wordReview
                HStack {
                    Button("Page details & actions", systemImage: "text.magnifyingglass") { details = true }
                        .disabled(text.isEmpty)
                        .sheet(isPresented: $details) { Insights(text: text, lines: editedPage?.searchableLines ?? []) }
                    Spacer()
                    Button {
                        settings = true
                    } label: {
                        Label(
                            "OCR options",
                            systemImage: options == ReadingOptions() ? "slider.horizontal.3" : "checkmark.circle.fill"
                        )
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                    }.accessibilityIdentifier("readingOptions")
                }.font(.subheadline).disabled(busy)
                    .sheet(isPresented: $settings) { readingOptions }
                TextEditor(text: $text, selection: $selection).focused($focused).accessibilityLabel("Page text")
                    .disabled(busy)
                HStack {
                    Button("Copy text") { UIPasteboard.general.string = text }.disabled(text.isEmpty)
                    if session.document.pages.count > 1 {
                        Button("Copy all pages") {
                            let pages = session.document.pages.enumerated().map {
                                $0.offset == session.selected ? text : $0.element.text
                            }
                            UIPasteboard.general.string = pages.joined(separator: "\n\n")
                        }
                    }
                    Spacer()
                    ShareLink(item: text).disabled(text.isEmpty)
                }.font(.subheadline)
            }.padding().navigationTitle("\(handwriting ? "Handwriting" : "Text") · Page \(session.selected+1)")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            let index = session.selected
                            if let result = editedPage, result != session.current {
                                guard let current = session.current, result.id == current.id,
                                    result.image == current.image
                                else {
                                    message = "The page changed. Copy your edits before closing."
                                    return
                                }
                                session.commit { $0.pages[index] = result }
                            }
                            dismiss()
                        }.disabled(busy)
                    }
                }
        }.sheet(item: $comparison) { source in
            NumberReviewView(page: source, processor: session.processor, onApply: propose)
        }.task {
            reset()
            if handwriting && page?.recognition != .handwriting { read(true) }
        }
    }

    @ViewBuilder
    private var wordReview: some View {
        let suspects = page?.wordsForReview(in: text) ?? []
        if let inspected, inspected.image == session.current?.image, suspects.contains(inspected) {
            HStack {
                WordPreview(word: inspected, processor: session.processor).id(inspected.id)
                Button("Close preview", systemImage: "xmark.circle.fill") { self.inspected = nil }
                    .labelStyle(.iconOnly).frame(width: 44, height: 44)
            }
        } else if !suspects.isEmpty {
            Text("Check these words").font(.caption.bold())
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(suspects) { word in
                        Button {
                            guard let current = page?.wordsForReview(in: text).first(where: { $0 == word }),
                                current.image == session.current?.image
                            else { return }
                            inspected = current
                            focused = true
                            selection = TextSelection(range: current.range)
                        } label: {
                            HStack(spacing: 6) {
                                Text(word.value)
                                Text("Line \(word.line)").font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 12).frame(minHeight: 44)
                            .background(.yellow.opacity(0.22), in: .capsule)
                        }
                        .disabled(busy)
                        .accessibilityHint("Selects this word and shows its scanned line")
                    }
                }
            }
        }
    }

    private var readingOptions: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Language", selection: $options.language) {
                        Text("Automatic").tag("")
                        ForEach(languages, id: \.self) { code in
                            Text(ReadingOptions.name(code)).tag(code)
                        }
                    }.pickerStyle(.navigationLink)
                    Toggle("Correct spelling", isOn: $options.correctWords)
                } header: {
                    Text("Next reading of this page")
                } footer: {
                    Text(
                        "Pick the printed language if Pagefin gets it wrong. Try turning off spelling correction for serial numbers, names or ID codes. Always check the result against the image."
                    )
                }
                Button("Retry OCR", systemImage: "arrow.clockwise") {
                    settings = false
                    read(false)
                }
                Button("Read handwriting", systemImage: "pencil") {
                    settings = false
                    read(true)
                }
            }.navigationTitle("OCR options").navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Close") { settings = false } }
                .task { languages = await session.processor.supportedLanguages() }
        }.presentationDetents([.medium, .large])
    }

    private func reset() {
        selection = nil
        inspected = nil
        proposed = nil
        text = beforeRetry ?? session.current?.text ?? ""
        beforeRetry = nil
        message = nil
    }

    private func propose(_ candidate: Sheet) {
        if proposed == nil { beforeRetry = text }
        proposed = candidate
        selection = nil
        inspected = nil
        text = candidate.text
        message = nil
    }

    private func read(_ ink: Bool) {
        guard !busy, let page = session.current else { return }
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                let candidate = try await session.processor.retry(page, handwriting: ink, options: options)
                propose(candidate)
            } catch { message = error.localizedDescription }
        }
    }
}

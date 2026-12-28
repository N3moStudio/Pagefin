import SwiftUI

struct NumberReviewView: View {
    let page: Sheet
    let processor: Processor
    let onApply: (Sheet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var source: CGImage?
    @State private var choices = [Int: String]()
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            List {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.triangle")
                } else if let source {
                    Text(
                        "Compare each line with the scan. Choose a reading or leave it for later. Only the text changes."
                    )
                    .font(.subheadline).foregroundStyle(.secondary).listRowBackground(Color.clear)
                    ForEach(page.numberConflicts) { conflict in
                        Section("Line \(conflict.id + 1)") {
                            if let crop = preview(conflict, in: source) {
                                Image(decorative: crop, scale: 1, orientation: .up)
                                    .resizable().scaledToFit()
                                    .frame(maxWidth: .infinity, maxHeight: 110)
                                option(conflict.line.value, for: conflict, current: true)
                                ForEach(conflict.alternatives, id: \.self) { value in
                                    option(value, for: conflict, current: false)
                                }
                            } else {
                                Text("Preview unavailable. Check the original and edit this line in Page text.")
                            }
                        }
                    }
                } else {
                    ProgressView("Loading scan…")
                }
            }
            .navigationTitle("Compare numbers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { apply() }.disabled(choices.isEmpty || problem != nil)
                }
            }
            .task(id: page.image) {
                do {
                    let image = try await processor.numberReviewImage(page.image)
                    guard !Task.isCancelled else { return }
                    source = image
                } catch {
                    if !Task.isCancelled { problem = "Couldn’t load the scan. Your text is unchanged." }
                }
            }
        }
    }

    private func preview(_ conflict: NumberConflict, in image: CGImage) -> CGImage? {
        let size = CGSize(width: CGFloat(image.width), height: CGFloat(image.height))
        guard let rect = conflict.previewRect(in: size) else { return nil }
        return image.cropping(to: rect)
    }

    private func option(_ value: String, for conflict: NumberConflict, current: Bool) -> some View {
        let selected = choices[conflict.id] == value
        return Button {
            choices[conflict.id] = selected ? nil : value
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(current ? "Keep current" : "Use instead").font(.caption).foregroundStyle(.secondary)
                    Text(verbatim: value).monospacedDigit().foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
            }.contentShape(.rect)
        }
        .accessibilityIdentifier(current ? "currentNumber" : "alternateNumber")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func apply() {
        var edited = page
        for conflict in page.numberConflicts {
            guard let value = choices[conflict.id] else { continue }
            guard let updated = edited.resolving(conflict, with: value) else {
                problem = "Couldn’t match a line safely. Cancel and edit the text directly."
                return
            }
            edited = updated
        }
        onApply(edited)
        dismiss()
    }
}

struct WordPreview: View {
    let word: ReviewWord
    let processor: Processor
    @State private var crop: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let crop {
                Image(decorative: crop, scale: 1, orientation: .up)
                    .resizable().scaledToFit()
                    .accessibilityLabel("Scanned line \(word.line)")
            } else if failed {
                Text("Preview unavailable. Check the scan before editing.").font(.caption)
            } else {
                ProgressView("Loading line…")
            }
        }
        .frame(maxWidth: .infinity).frame(height: 56)
        .accessibilityIdentifier("wordPreview")
        .task {
            do {
                let strip = try await processor.wordReviewImage(word)
                guard !Task.isCancelled else { return }
                crop = strip
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

extension Processor {
    /// Read only the current page pixels. Never consult its pre-edit original.
    func wordReviewImage(_ word: ReviewWord) throws -> CGImage {
        try Task.checkCancellation()
        let source = try numberReviewImage(word.image)
        let size = CGSize(width: CGFloat(source.width), height: CGFloat(source.height))
        guard let rect = TextRecovery.previewRect(for: word.box, in: size),
            let strip = source.cropping(to: rect)
        else { throw ScannerError.unreadable }
        return strip
    }

    // Decode just this page off the main actor, at OCR resolution for fine print.
    fileprivate func numberReviewImage(_ id: UUID) throws -> CGImage {
        let data = try Data(contentsOf: archive.image(id))
        guard let image = try Self.readingImage(data).cgImage else { throw ScannerError.unreadable }
        return image
    }
}

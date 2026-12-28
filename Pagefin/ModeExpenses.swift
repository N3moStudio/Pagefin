import SwiftUI

struct ExpenseRow: Identifiable {
    let id: UUID
    let image: UUID
    let number: Int
    var details: ReceiptDetails
    let disputed: Bool

    init(_ page: Sheet, number: Int) {
        id = page.id
        image = page.image
        self.number = number
        disputed = page.hasDisputedNumbers
        details = ReceiptDetails(page.text)
    }

    var table: String? {
        guard !disputed, let total = details.total, !total.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return details.table
    }
}

// Keep corrections local to this export. Expense fields and clipboard data
// are never used to rewrite OCR or populate diagnostics.
struct ExpenseReview: View {
    let session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var rows = [ExpenseRow]()
    @State private var copied: UUID?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(
                        "Check each total against the receipt. Changes here apply only to the spreadsheet row you copy."
                    )
                    .font(.subheadline).foregroundStyle(.secondary)
                }
                ForEach($rows) { $row in
                    expenseSection($row)
                }
            }
            .navigationTitle("Expenses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            // Returning from a page preview must not reload OCR over unsaved edits.
            guard rows.isEmpty else { return }
            let pages = session.document.pages
            let initial = await Task.detached(priority: .userInitiated) {
                pages.enumerated().map { index, page in
                    #if DEBUG && targetEnvironment(simulator)
                    // The UI test exercises manual entry with a known missing total,
                    // independent of Vision differences between simulator versions.
                    let arguments = ProcessInfo.processInfo.arguments
                    if arguments.contains("-UITesting"), arguments.contains("-ExpenseEntryFixture") {
                        let sample = Sheet(
                            id: page.id, image: page.image, lines: [], correction: "Marina Studio\n2026-06-18")
                        return ExpenseRow(sample, number: index + 1)
                    }
                    #endif
                    return ExpenseRow(page, number: index + 1)
                }
            }.value
            guard !Task.isCancelled, rows.isEmpty else { return }
            rows = initial
        }
    }

    private func expenseSection(_ binding: Binding<ExpenseRow>) -> some View {
        let row = binding.wrappedValue
        return Section("Page \(row.number)") {
            if row.disputed {
                Label(
                    "Check conflicting numbers on this page before copying.",
                    systemImage: "exclamationmark.triangle")
            } else {
                field("Merchant", binding.details.merchant)
                field("Date", binding.details.date)
                field("Subtotal", binding.details.subtotal)
                field("Tax", binding.details.tax)
                field("Tip", binding.details.tip)
                field("Total", binding.details.total)
                Button {
                    guard let table = row.table else { return }
                    UIPasteboard.general.setItems(
                        [["public.utf8-plain-text": table]], options: [.localOnly: true])
                    copied = row.id
                } label: {
                    Label(copied == row.id ? "Copied" : "Copy spreadsheet row", systemImage: "doc.on.doc")
                }.disabled(row.table == nil).accessibilityIdentifier("expenseCopy")
            }
            NavigationLink("View page") {
                ExpensePage(url: session.archive.image(row.image), number: row.number)
                    .onAppear {
                        if let index = session.document.pages.firstIndex(where: { $0.id == row.id }) {
                            session.selected = index
                        }
                    }
            }.accessibilityIdentifier("expenseViewPage")
        }
    }

    private func field(_ label: String, _ value: Binding<String?>) -> some View {
        LabeledContent(label) {
            TextField(
                "Add \(label.lowercased())",
                text: Binding(
                    get: { value.wrappedValue ?? "" },
                    set: {
                        value.wrappedValue = $0
                        copied = nil
                    }
                )
            )
            .multilineTextAlignment(.trailing)
            .submitLabel(.done)
            .accessibilityLabel(label)
            .accessibilityIdentifier("expense-" + label)
        }
    }
}

private struct ExpensePage: View {
    let url: URL
    let number: Int
    @State private var image: UIImage?
    @State private var failed = false
    @State private var zoom: CGFloat = 1

    var body: some View {
        VStack {
            if let image {
                GeometryReader { bounds in
                    // Fit the width, so long receipts can scroll at a readable scale.
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: bounds.size.width * zoom)
                            .accessibilityLabel("Scanned receipt")
                            .accessibilityIdentifier("expensePreview")
                    }
                }
                Slider(value: $zoom, in: 1...4).accessibilityLabel("Zoom").padding(.horizontal)
            } else if failed {
                ContentUnavailableView("Couldn’t open page", systemImage: "doc.badge.ellipsis")
            } else {
                ProgressView("Loading scan…")
            }
        }
        .navigationTitle("Receipt page \(number)")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: url) {
            let preview = await Task.detached(priority: .userInitiated) { [url] in
                try? Processor.readingImage(Data(contentsOf: url, options: .mappedIfSafe))
            }.value
            guard !Task.isCancelled else { return }
            image = preview
            failed = preview == nil
        }
    }
}

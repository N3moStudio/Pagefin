import SwiftUI

struct ExpenseRow: Identifiable {
    let id: UUID
    let number: Int
    var details: ReceiptDetails
    let disputed: Bool

    init(_ page: Sheet, number: Int) {
        id = page.id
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
                    Section("Page \(row.number)") {
                        if row.disputed {
                            Label(
                                "Check conflicting numbers on this page before copying.",
                                systemImage: "exclamationmark.triangle")
                        } else {
                            field("Merchant", $row.details.merchant)
                            field("Date", $row.details.date)
                            field("Subtotal", $row.details.subtotal)
                            field("Tax", $row.details.tax)
                            field("Tip", $row.details.tip)
                            field("Total", $row.details.total)
                            Button {
                                guard let table = row.table else { return }
                                UIPasteboard.general.setItems(
                                    [["public.utf8-plain-text": table]], options: [.localOnly: true])
                                copied = row.id
                            } label: {
                                Label(copied == row.id ? "Copied" : "Copy spreadsheet row", systemImage: "doc.on.doc")
                            }.disabled(row.table == nil)
                        }
                        Button("View page") {
                            if let index = session.document.pages.firstIndex(where: { $0.id == row.id }) {
                                session.selected = index
                            }
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Expenses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task {
                let pages = session.document.pages
                rows = await Task.detached(priority: .userInitiated) {
                    pages.enumerated().map { ExpenseRow($0.element, number: $0.offset + 1) }
                }.value
            }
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
            .accessibilityLabel(label)
        }
    }
}

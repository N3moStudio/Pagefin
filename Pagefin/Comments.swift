import PDFKit
import SwiftUI

struct CommentsView: View {
    let session: Session
    @State private var author = ""
    @State private var bodyText = ""
    @State private var quote: String?
    @State private var quick = QuickShare()
    @Environment(\.dismiss) private var dismiss
    private var notes: [PageNote] { session.current?.comments ?? [] }
    private var trimmed: String { bodyText.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        NavigationStack {
            Form {
                Section("Page \(session.selected+1)") {
                    if notes.isEmpty { Text("No comments on this page.").foregroundStyle(.secondary) }
                    ForEach(notes) { note in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(note.author).font(.headline)
                            Text(note.display).textSelection(.enabled)
                            Button("Reply") { quote = String(note.body.prefix(75)) }.buttonStyle(.borderless)
                        }.swipeActions {
                            Button("Delete", role: .destructive) {
                                session.commit { $0.pages[session.selected].comments?.removeAll { $0.id == note.id } }
                            }
                        }
                    }
                }
                Section {
                    if let quote {
                        HStack {
                            Text("Reply to “\(quote)”").font(.footnote)
                            Spacer()
                            Button("Cancel reply", systemImage: "xmark") { self.quote = nil }.labelStyle(.iconOnly)
                        }
                    }
                    TextField("Name (optional)", text: $author)
                    TextField("Write a comment", text: $bodyText, axis: .vertical).lineLimit(2...6)
                    Button(quote == nil ? "Add comment" : "Add reply") {
                        let name = author.trimmingCharacters(in: .whitespacesAndNewlines)
                        let entry = PageNote(author: name.isEmpty ? "Reviewer" : name, body: trimmed, replyTo: quote)
                        let next = notes + [entry]
                        session.commit { $0.pages[session.selected].comments = next }
                        bodyText = ""
                        quote = nil
                    }.disabled(trimmed.isEmpty)
                }
                Section {
                    Button("Share review copy", systemImage: "square.and.arrow.up") {
                        quick.start(session.document, in: session.archive, comments: true)
                    }
                } footer: {
                    Text(
                        "Includes names and comments on every page as PDF notes. Import a returned copy to read feedback. Regular sharing leaves these notes out."
                    )
                }
            }.navigationTitle("Comments").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }.modifier(QuickSharePresenter(share: quick))
    }
}

enum PDFOptions {
    static func finalize(_ url: URL, pages: [Sheet], password: String?, comments: Bool) throws {
        guard comments || password != nil else { return }
        guard let pdf = PDFDocument(url: url), pdf.pageCount == pages.count else { throw ScannerError.unreadable }
        if comments {
            for (index, sheet) in pages.enumerated() {
                guard let page = pdf.page(at: index) else { throw ScannerError.unreadable }
                let bounds = page.bounds(for: .mediaBox)
                for (i, note) in (sheet.comments ?? []).enumerated() {
                    let sticky = PDFAnnotation(
                        bounds: CGRect(
                            x: bounds.maxX - 28 - CGFloat(i / 24 % 12) * 23,
                            y: bounds.maxY - 30 - CGFloat(i % 24) * 23, width: 20, height: 20), forType: .text,
                        withProperties: nil)
                    sticky.userName = note.author
                    sticky.contents = note.display
                    sticky.modificationDate = note.date
                    page.addAnnotation(sticky)
                }
            }
        }
        var options: [PDFDocumentWriteOption: Any] = [:]
        if let password {
            guard valid(password) else { throw ScannerError.invalidPassword }
            options = [.ownerPasswordOption: UUID().uuidString, .userPasswordOption: password]
        }
        guard let bytes = pdf.dataRepresentation(options: options), let verified = PDFDocument(data: bytes) else {
            throw ScannerError.unreadable
        }
        if let password {
            guard verified.isLocked, verified.unlock(withPassword: password) else { throw ScannerError.invalidPassword }
        }
        guard verified.pageCount == pages.count else { throw ScannerError.unreadable }
        try bytes.write(to: url, options: [.atomic, .completeFileProtection])
    }

    static func valid(_ password: String) -> Bool {
        (8...32).contains(password.utf8.count) && password.utf8.allSatisfy { (32...126).contains($0) }
            && !password.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

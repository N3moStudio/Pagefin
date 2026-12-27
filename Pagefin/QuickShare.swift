import SwiftUI

struct PDFCopy: Identifiable {
    let id = UUID()
    let url: URL
    let saveOnly: Bool
}

@MainActor @Observable
final class QuickShare {
    var copy: PDFCopy?
    var error: String?
    var preparing = false

    func start(
        _ scan: Scan, in archive: Archive, saveOnly: Bool = false, printOnly: Bool = false, comments: Bool = false
    ) {
        guard !preparing && copy == nil else { return }
        Trace.log("share.start", ["saveToFiles": saveOnly ? 1 : 0, "pages": scan.pages.count])
        preparing = true
        Task {
            defer { preparing = false }
            do {
                let output = try await Task.detached(priority: .userInitiated) {
                    try Format.pdf.export(
                        pages: scan.pages, archive: archive, name: scan.filename, quality: 0.9, limit: nil,
                        comments: comments)
                }.value
                guard let url = output.files.first else { throw ScannerError.unreadable }
                Trace.log("share.ready", ["bytes": output.bytes])
                if printOnly {
                    let printer = UIPrintInteractionController.shared
                    printer.printingItem = url
                    let displayed = printer.present(animated: true) { _, _, failure in
                        if let failure { self.error = failure.localizedDescription }
                    }
                    if !displayed { self.error = "Printing is unavailable on this device." }
                    return
                }
                copy = PDFCopy(url: url, saveOnly: saveOnly)
            } catch {
                Trace.log("share.failed", ["code": (error as NSError).code])
                self.error = error.localizedDescription
            }
        }
    }
}

struct QuickSharePresenter: ViewModifier {
    @Bindable var share: QuickShare
    func body(content: Content) -> some View {
        content.disabled(share.preparing)
            .overlay {
                if share.preparing {
                    ProgressView("Preparing PDF…").padding(24).background(.regularMaterial, in: .rect(cornerRadius: 18))
                }
            }
            .sheet(item: $share.copy) { copy in
                SystemShare(copy: copy).ignoresSafeArea()
            }
            .alert(
                "Couldn’t prepare PDF",
                isPresented: Binding(get: { share.error != nil }, set: { _ in share.error = nil })
            ) {
                Button("OK") {}
            } message: {
                Text(share.error ?? "")
            }
    }
}

private struct SystemShare: UIViewControllerRepresentable {
    let copy: PDFCopy
    func makeUIViewController(context: Context) -> UIViewController {
        if copy.saveOnly { return UIDocumentPickerViewController(forExporting: [copy.url], asCopy: true) }
        return UIActivityViewController(activityItems: [copy.url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

struct SequenceWarning: View {
    @Bindable var session: Session
    let issue: PageIssue
    var body: some View {
        HStack {
            switch issue.kind {
            case .gap(let gap):
                Text(gap.label).bold()
                Spacer()
                Button("Insert here") {
                    session.insertion = gap.after + 1
                    session.route = .choose
                }
            case .duplicate(let first, let second):
                Text("Pages \(first+1) and \(second+1) may match").bold()
                Spacer()
                Button("Compare") { session.selected = session.selected == first ? second : first }
            case .order(let from, let to):
                Text("Page \(from+1) looks out of order").bold()
                Spacer()
                Button("Move to \(to+1)") {
                    let pages = session.document.pages
                    guard pages.indices.contains(from), pages.indices.contains(to) else { return }
                    session.move(from: pages[from].id, to: pages[to].id)
                }
            }
            Button("Ignore") { session.commit { $0.ignoredGaps.insert(issue.key) } }
        }.font(.footnote).padding(.horizontal, 12).frame(minHeight: 48)
            .background(.orange.opacity(0.17), in: .rect(cornerRadius: 16))
    }
}

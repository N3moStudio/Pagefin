import PDFKit
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
enum DocumentConverter {
    static let formats = ["txt", "csv", "cvs", "doc", "docx", "xls", "xlsm", "xlsx", "ppt", "pptm", "pptx"]
    static var types: [UTType] { [.pdf, .image] + formats.compactMap { UTType(filenameExtension: $0) } }
    static func convertIfNeeded(_ url: URL) async throws -> URL {
        let kind = url.pathExtension.lowercased()
        guard formats.contains(kind) else { return url }
        let data = try await Task.detached {
            guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 32_000_000 else {
                throw ScannerError.tooLarge
            }
            return try Data(contentsOf: url)
        }.value
        switch kind {
        case "txt", "csv", "cvs":
            guard data.count <= 1_000_000,
                let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16)
            else { throw ScannerError.unreadable }
            return try printText(text)
        case "docx", "xlsx", "xlsm", "pptx", "pptm":
            let text = try await Task.detached { try OfficeText.read(data, kind: kind) }.value
            return try printText(text)
        default:
            let preview = OfficePreview()
            defer { withExtendedLifetime(preview) {} }
            return try await preview.convert(data, kind: kind)
        }
    }
    static func printText(_ text: String) throws -> URL {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ScannerError.noText }
        let formatter = UISimpleTextPrintFormatter(text: text)
        formatter.font = .systemFont(ofSize: 12)
        formatter.color = .black
        return try render(formatter)
    }
    static func render(_ formatter: UIPrintFormatter) throws -> URL {
        let renderer = Paper()
        renderer.addPrintFormatter(formatter, startingAtPageAt: 0)
        let count = renderer.numberOfPages
        guard count > 0 else { throw ScannerError.unreadable }
        guard count <= 250 else { throw ScannerError.tooLarge }
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: count))
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("pdf")
        do {
            try UIGraphicsPDFRenderer(bounds: renderer.paperRect).writePDF(to: url) { context in
                for number in 0..<count {
                    context.beginPage()
                    renderer.drawPage(at: number, in: renderer.paperRect)
                }
            }
            guard PDFDocument(url: url)?.pageCount == count else { throw ScannerError.unreadable }
            return url
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
    private final class Paper: UIPrintPageRenderer {
        override var paperRect: CGRect { CGRect(x: 0, y: 0, width: 612, height: 792) }
        override var printableRect: CGRect { paperRect.insetBy(dx: 30, dy: 34) }
    }
}

// Older binary Office files depend on iOS preview support. Deny remote
// subresources and scripts. Each preview has an ephemeral, isolated store.
@MainActor private final class OfficePreview: NSObject, WKNavigationDelegate {
    private var state: Bool?
    func convert(_ data: Data, kind: String) async throws -> URL {
        let types = [
            "doc": "application/msword", "xls": "application/vnd.ms-excel", "ppt": "application/vnd.ms-powerpoint",
        ]
        guard let mime = types[kind], data.starts(with: [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) else {
            throw ScannerError.unreadable
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let rules = try await WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "PagefinLocal",
            encodedContentRuleList: #"[{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}}]"#)
        guard let rules else { throw ScannerError.unreadable }
        config.userContentController.add(rules)
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 720, height: 960), configuration: config)
        view.navigationDelegate = self
        view.load(data, mimeType: mime, characterEncodingName: "utf-8", baseURL: URL(fileURLWithPath: "/dev/null"))
        defer { view.stopLoading() }
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(100))
            if let state {
                guard state else { throw ScannerError.unreadable }
                return try DocumentConverter.render(view.viewPrintFormatter())
            }
        }
        throw ScannerError.unreadable
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { state = true }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { state = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        state = false
    }
}

@MainActor private final class WebPage: NSObject, ObservableObject, WKNavigationDelegate {
    let view: WKWebView
    @Published var busy = false
    @Published var ready = false
    @Published var problem: String?
    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        view = WKWebView(frame: .zero, configuration: config)
        super.init()
        view.navigationDelegate = self
    }
    func load(_ input: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = text.contains("://") ? text : "https://" + text
        guard let url = URL(string: link), valid(url) else {
            problem = "Enter an HTTPS address."
            return
        }
        ready = false
        busy = true
        problem = nil
        view.load(URLRequest(url: url, timeoutInterval: 25))
    }
    private func valid(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host?.isEmpty == false && url.user == nil && url.password == nil
    }
    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        decisionHandler(action.request.url.map(valid) == true ? .allow : .cancel)
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        busy = true
        ready = false
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        busy = false
        ready = true
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed()
    }
    private func failed() {
        busy = false
        ready = false
        problem = "Couldn’t load this page. Check the address and try again."
    }
}

private struct WebPreview: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

struct WebPDF: View {
    let finish: (URL) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var page = WebPage()
    @State private var address = ""
    @FocusState private var typing: Bool
    private func load() {
        typing = false
        page.load(address)
    }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack {
                    TextField("https://example.com", text: $address).keyboardType(.URL).textInputAutocapitalization(
                        .never
                    )
                    .autocorrectionDisabled().focused($typing).submitLabel(.go).onSubmit { load() }
                    Button("Load") { load() }.disabled(address.isEmpty)
                }.padding(12).background(.thinMaterial, in: .capsule).padding(.horizontal)
                if page.busy { ProgressView() }
                if let problem = page.problem { Text(problem).font(.footnote) }
                if !page.ready {
                    Text("Load a public page to preview it. The site receives a visit from your device.").font(
                        .footnote
                    ).padding(.horizontal)
                }
                WebPreview(view: page.view)
            }.navigationTitle("Web page").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Create PDF") {
                            do { finish(try DocumentConverter.render(page.view.viewPrintFormatter())) } catch {
                                page.problem = error.localizedDescription
                            }
                        }.disabled(!page.ready)
                    }
                }
        }.onDisappear { page.view.stopLoading() }
    }
}

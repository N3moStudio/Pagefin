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
            let sections = try await Task.detached { try OfficeText.sections(data, kind: kind) }.value
            if ["docx", "xlsx", "pptx"].contains(kind) {
                let preview = OfficePreview()
                if let url = try? await preview.convert(data, kind: kind),
                    hasExpectedContent(url, sections: sections)
                {
                    Trace.log("office.layout.preview")
                    return url
                }
                try Task.checkCancellation()
            }
            Trace.log("office.layout.structured", ["sections": sections.count])
            return try structured(sections, kind: kind)
        default:
            let preview = OfficePreview()
            defer { withExtendedLifetime(preview) {} }
            return try await preview.convert(data, kind: kind)
        }
    }
    // Some iOS previews can finish with a blank page or only the first sheet.
    private static func hasExpectedContent(_ url: URL, sections: [String]) -> Bool {
        func tokens(_ text: String) -> [String] {
            text.lowercased().split(whereSeparator: { !$0.isNumber && !$0.isLetter }).map(String.init)
        }
        if let pdf = PDFDocument(url: url), pdf.pageCount >= sections.count, let output = pdf.string {
            let found = Set(tokens(output))
            if !found.isEmpty,
                sections.allSatisfy({ section in
                    let wanted = Set(tokens(section))
                    return !wanted.isEmpty && wanted.intersection(found).count * 10 >= wanted.count * 9
                })
            {
                return true
            }
        }
        try? FileManager.default.removeItem(at: url)
        return false
    }
    static func printText(_ text: String) throws -> URL {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ScannerError.noText }
        let formatter = UISimpleTextPrintFormatter(text: text)
        formatter.font = .systemFont(ofSize: 12)
        formatter.color = .black
        return try render(formatter)
    }
    static func renderWebPage(_ view: WKWebView) throws -> URL {
        // A new navigation can start between the toolbar update and a tap.
        // Asking WebKit for a formatter during a load can fail inside UIKit.
        guard !view.isLoading, view.estimatedProgress == 1 else { throw ScannerError.unreadable }
        return try render(view.viewPrintFormatter())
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

// Use iOS preview for layout when available. Deny remote
// subresources and scripts. Each preview has an ephemeral, isolated store.
@MainActor private final class OfficePreview: NSObject, WKNavigationDelegate {
    private var state: Bool?
    func convert(_ data: Data, kind: String) async throws -> URL {
        let types = [
            "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            "doc": "application/msword", "xls": "application/vnd.ms-excel", "ppt": "application/vnd.ms-powerpoint",
        ]
        let magic: [UInt8] =
            kind.hasSuffix("x") ? [0x50, 0x4b, 0x03, 0x04] : [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]
        guard let mime = types[kind], data.starts(with: magic) else {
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
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed() }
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
                            do { finish(try DocumentConverter.renderWebPage(page.view)) } catch {
                                page.problem = error.localizedDescription
                            }
                        }.disabled(!page.ready)
                    }
                }
        }.onDisappear { page.view.stopLoading() }
    }
}

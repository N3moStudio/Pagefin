import SwiftUI
import WebKit

@MainActor @Observable
final class WebConnection: NSObject, WKNavigationDelegate {
    @ObservationIgnored private(set) var view: WKWebView?
    @ObservationIgnored private var terminated = false
    var canResume: Bool {
        guard let view, !terminated, view.navigationDelegate === self else { return false }
        return viewer?.canResume ?? true
    }

    func park() {
        guard let view else { return }
        view.endEditing(true)
        view.isHidden = true
        view.accessibilityElementsHidden = true
        view.isUserInteractionEnabled = false
        view.removeFromSuperview()
        view.pauseAllMediaPlayback(completionHandler: nil)
        view.closeAllMediaPresentations(completionHandler: nil)
        if let viewer { viewer.park() } else { view.setAllMediaPlaybackSuspended(true, completionHandler: nil) }
    }

    func discard() {
        viewer?.discard()
        view?.retireFromPagefin()
        view = nil
    }

    func revealIfUncovered() {
        guard viewer == nil, let view else { return }
        view.isHidden = false
        view.accessibilityElementsHidden = false
        view.isUserInteractionEnabled = true
        view.setAllMediaPlaybackSuspended(false, completionHandler: nil)
    }
    private let sharedURL: URL?
    var isViewer: Bool { sharedURL != nil }
    private(set) var viewer: WebConnection?
    private(set) var speed: SharedPostSpeed = .normal

    init(sharedURL: URL? = nil, focus: InstagramFocus = InstagramFocus()) {
        self.sharedURL = sharedURL
        self.focus = focus
        super.init()
    }

    func changeSpeed(_ value: SharedPostSpeed) {
        guard let view, isViewer, !loading, value != speed else { return }
        speed = value
        let controller = view.configuration.userContentController
        controller.removeAllUserScripts()
        installFilters(in: controller)
        view.evaluateJavaScript(value.update, in: nil, in: .defaultClient) { [weak self] result in
            guard case .failure = result, let self, self.speed == value else { return }
            self.notice = "Reload the post to apply this speed."
            self.canRetry = true
        }
    }

    func dismissViewer() {
        guard let viewer else { return }
        viewer.view?.retireFromPagefin()
        self.viewer = nil
        revealIfUncovered()
    }

    private func showPost(_ url: URL, over chat: WKWebView) {
        guard !isViewer, viewer == nil, chat === view, !chat.isHidden else { return }
        chat.endEditing(true)
        chat.pauseAllMediaPlayback(completionHandler: nil)
        chat.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        // WKWebView exposes its own accessibility tree under SwiftUI overlays.
        chat.accessibilityElementsHidden = true
        chat.isUserInteractionEnabled = false
        chat.isHidden = true
        viewer = WebConnection(sharedURL: url, focus: focus)
    }

    var origin = "instagram.com"
    var loading = true
    var canGoBack = false
    var canGoForward = false
    @ObservationIgnored private var history: [NSKeyValueObservation] = []

    func attach(_ browser: WKWebView) {
        view = browser
        // Single-page history changes do not necessarily trigger didFinish.
        history = [\WKWebView.canGoBack, \WKWebView.canGoForward].map { key in
            browser.observe(key, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    guard let self, let browser = self.view else { return }
                    self.canGoBack = browser.canGoBack
                    self.canGoForward = browser.canGoForward
                }
            }
        }
    }

    func go(to destination: URL) {
        guard let view, focus.permitsPage(destination) else { return }
        if fixture {
            loadFixture(in: view, destination: destination)
            return
        }
        guard view.url != destination else {
            view.scrollView.setContentOffset(
                CGPoint(x: 0, y: -view.scrollView.adjustedContentInset.top), animated: true)
            return
        }
        // Let WebKit restore a neighboring page, including its scroll position.
        let list = view.backForwardList
        for case let item? in [list.backItem, list.forwardItem] where item.url == destination {
            if view.go(to: item) != nil { return }
        }
        view.load(URLRequest(url: destination))
    }

    var notice: String?
    var canRetry = false
    var focus: InstagramFocus

    private var fixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-UITesting") && args.contains("-PrivateWebFixture")
        #else
        return false
        #endif
    }

    /// Update both this document and future navigations. Keeping the same
    /// web view preserves scroll position, history and drafts on allowed pages.
    func apply(_ settings: InstagramFocus) -> Bool {
        guard let view, let url = view.url, settings.permitsPage(url) else { return false }
        if fixture && settings.startURL != focus.startURL { return false }
        focus = settings
        let controller = view.configuration.userContentController
        controller.removeAllUserScripts()
        installFilters(in: controller)
        view.evaluateJavaScript(settings.webUpdate, in: nil, in: .defaultClient) { [weak self] result in
            guard case .failure = result, let self, self.focus == settings else { return }
            self.canRetry = true
            self.notice = "Filters saved. Reload to apply them to this page."
        }
        return true
    }

    func installFilters(in controller: WKUserContentController) {
        controller.addUserScript(
            WKUserScript(
                source: focus.webUpdate, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        if isViewer {
            controller.addUserScript(
                WKUserScript(
                    source: speed.script, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        }
    }

    func loadStart() {
        guard let view else { return }
        notice = nil
        canRetry = false
        loading = true
        if fixture {
            loadFixture(in: view, destination: focus.startURL)
            return
        }
        // Let the isolated profile reuse fresh HTTP cache entries. Never
        // force stale authenticated pages or prefetch another account.
        view.load(URLRequest(url: sharedURL ?? focus.startURL, cachePolicy: .useProtocolCachePolicy))
    }

    func reload() {
        guard let view else { return }
        notice = nil
        canRetry = false
        if isViewer {
            loadStart()
            return
        }
        if fixture {
            loadFixture(in: view, destination: focus.startURL)
            return
        }
        if let url = view.url, focus.permitsPage(url) {
            view.reload()
        } else {
            loadStart()
        }
    }

    private func loadFixture(in view: WKWebView, destination: URL) {
        #if DEBUG && targetEnvironment(simulator)
        if let sharedURL {
            let label = sharedURL.pathComponents.last == "first" ? "Post one" : "Post two"
            view.loadHTMLString("<html><body><p>\(label)</p></body></html>", baseURL: sharedURL)
            return
        }
        if ProcessInfo.processInfo.arguments.contains("-PrivateChatFixture") {
            view.loadHTMLString(
                """
                <meta name="viewport" content="width=device-width">
                <button onclick="this.textContent='Unsent draft'">Prepare draft</button>
                <p><a href="/reel/first/">First clip</a></p>
                <p><a href="/p/second/?img_index=2">Second clip</a></p>
                """, baseURL: URL(string: "https://www.instagram.com/direct/t/sample/"))
            return
        }
        view.loadHTMLString(
            """
            <html><head><meta name="viewport" content="width=device-width"></head>
            <body><p>Local private browser fixture</p>
            <button onclick="this.textContent='Unsaved sample'">Prepare draft</button>
            <p>\(destination == InstagramFocus.inboxURL ? "Inbox fixture" : "Home fixture")</p>
            <nav><a href="/reels/">Sample Reels</a><a href="/direct/inbox/">Messages</a></nav>
            </body></html>
            """, baseURL: destination)
        #endif
    }

    private func permitted(_ url: URL?) -> Bool {
        if fixture {
            return url?.absoluteString == "about:blank" || url == nil || url == focus.startURL
                || url == focus.homeDestination || url == InstagramFocus.inboxURL
                || url == sharedURL || url?.absoluteString == "https://www.instagram.com/direct/t/sample/"
        }
        return url.map(focus.permitsPage) == true
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        // Take the source from the committed page, not the pending request.
        // A provisional URL may already contain the new location.
        let committed = webView.backForwardList.currentItem?.url
        let source = committed?.scheme == "https" ? committed : webView.url ?? action.sourceFrame.request.url
        if !isViewer, action.sourceFrame.isMainFrame,
            action.navigationType == .linkActivated || action.navigationType == .other,
            let link = focus.sharedPost(from: source, to: action.request.url, method: action.request.httpMethod)
        {
            decisionHandler(.cancel)
            showPost(link, over: webView)
            return
        }
        guard permitted(action.request.url) else {
            loading = false
            canRetry = false
            notice =
                action.request.url.map(PrivateWebPolicy.allows) == true
                ? "Hidden by your Instagram view settings." : "External links stay closed in private web."
            decisionHandler(.cancel)
            return
        }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            webView.load(action.request)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
        decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
    ) {
        guard !response.isForMainFrame || permitted(response.response.url) else {
            loading = false
            canRetry = false
            notice = "This destination is outside your private view."
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        canRetry = false
        notice = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // Don't cover usable content with a spinner while subresources load.
        terminated = false
        loading = false
        origin = webView.url?.host ?? "Local test"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        canGoBack = webView.canGoBack
        canGoForward = webView.canGoForward
    }

    private func failed(_ error: Error) {
        // A cancelled load may already have been replaced by a new request.
        if (error as NSError).code == NSURLErrorCancelled, view?.isLoading == true { return }
        loading = false
        if (error as NSError).code != NSURLErrorCancelled && notice == nil {
            canRetry = true
            notice = "Couldn’t load the page. Check your connection."
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        canRetry = true
        terminated = true
        notice = "The page closed unexpectedly."
    }
}

/// Retain the live page but detach it completely from the window while
/// covered. SwiftUI manages this container, not the web view's visibility.
final class AccountPageContainer: UIView {
    let page: WKWebView

    init(page: WKWebView) {
        self.page = page
        super.init(frame: CGRect(origin: .zero, size: page.bounds.size))
        page.frame = bounds
        page.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(page)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setCovered(_ covered: Bool) {
        if covered {
            if page.superview === self { page.removeFromSuperview() }
        } else if page.superview == nil {
            page.frame = bounds
            addSubview(page)
        }
    }
}

struct AccountWebView: UIViewRepresentable {
    let profile: UUID
    let gate: PrivateWebGate
    let visit: UUID
    let connection: WebConnection

    func makeUIView(context: Context) -> AccountPageContainer {
        if gate.visit == visit, let page = connection.view {
            if connection.isViewer { gate.viewer = page } else { gate.browser = page }
            let container = AccountPageContainer(page: page)
            container.setCovered(connection.viewer != nil)
            connection.revealIfUncovered()
            return container
        }
        let config = WKWebViewConfiguration()
        if connection.isViewer, let chat = gate.browser {
            config.websiteDataStore = chat.configuration.websiteDataStore
        } else {
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: profile)
        }
        connection.installFilters(in: config.userContentController)
        config.allowsInlineMediaPlayback = true
        config.suppressesIncrementalRendering = false
        config.allowsPictureInPictureMediaPlayback = false
        config.allowsAirPlayForMediaPlayback = false
        let view = WKWebView(frame: .zero, configuration: config)
        guard gate.visit == visit else {
            view.isHidden = true
            return AccountPageContainer(page: view)
        }
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = connection
        if connection.isViewer {
            gate.viewer = view
        } else {
            gate.browser = view
        }
        connection.attach(view)
        connection.loadStart()
        return AccountPageContainer(page: view)
    }

    func updateUIView(_ container: AccountPageContainer, context: Context) {
        container.setCovered(connection.viewer != nil || gate.visit != visit)
    }

    static func dismantleUIView(_ view: AccountPageContainer, coordinator: ()) {
        if view.page.superview === view { view.page.retireFromPagefin() }
    }
}

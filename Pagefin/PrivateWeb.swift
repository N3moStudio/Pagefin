import SwiftUI
import WebKit

@MainActor @Observable
final class PrivateWebGate: NSObject {
    private(set) var visit: UUID?
    private(set) var libraryID = UUID()
    @ObservationIgnored weak var browser: WKWebView?
    @ObservationIgnored weak var surface: UIView?

    init(notifications: NotificationCenter = .default) {
        super.init()
        // UIKit posts both on the main thread. Hide even when the user
        // glances at the app switcher without fully entering the background.
        for name in [UIApplication.willResignActiveNotification, UIScene.willDeactivateNotification] {
            notifications.addObserver(self, selector: #selector(deactivate(_:)), name: name, object: nil)
        }
    }

    @objc private func deactivate(_ note: Notification) { close() }

    func open() {
        guard visit == nil else { return }
        // Rebuild the tab stack underneath the private view before it can display any content.
        libraryID = UUID()
        visit = UUID()
    }

    func close() {
        guard visit != nil else { return }
        // Do this synchronously, before the system snapshots the scene. Do not
        // rely on the completion of a sheet dismissal or on SwiftUI layout.
        surface?.isHidden = true
        surface = nil
        browser?.retireFromPagefin()
        browser = nil
        visit = nil
    }
}

// Keep the entire browser, toolbar and PIN prompt on a single surface
// above the already visible Library. Hiding it needs no layout pass.
struct PrivateWebSurface<Content: View>: UIViewControllerRepresentable {
    let gate: PrivateWebGate
    let visit: UUID
    @ViewBuilder var content: Content

    func makeUIViewController(context: Context) -> UIHostingController<Content> {
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        host.view.isHidden = gate.visit != visit
        if gate.visit == visit { gate.surface = host.view }
        return host
    }

    func updateUIViewController(_ host: UIHostingController<Content>, context: Context) {
        if gate.visit == visit { host.rootView = content }
    }
}

extension WKWebView {
    fileprivate func retireFromPagefin() {
        guard !isHidden else { return }
        isHidden = true
        endEditing(true)
        navigationDelegate = nil
        stopLoading()
        pauseAllMediaPlayback(completionHandler: nil)
        closeAllMediaPresentations(completionHandler: nil)
    }
}

struct PrivateWebSession: View {
    let gate: PrivateWebGate
    let visit: UUID
    @Environment(\.look) private var look
    @State private var stage = Stage.loading
    @State private var digits = ""
    @State private var firstPIN = ""
    @State private var profiles: [UUID] = []
    @State private var selected: UUID?
    @State private var error: String?
    @State private var working = false
    @State private var showClear = false
    @State private var connection = WebConnection()

    private enum Stage: String {
        case loading = "Checking Keychain…"
        case create = "Create a private PIN"
        case confirm = "Confirm your PIN"
        case unlock = "Enter your PIN"
        case failed = "Private web unavailable"
    }

    private var vault: PrivateWebVault { .shared }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    gate.close()
                } label: {
                    Image(systemName: "xmark").frame(width: 32, height: 32)
                }.buttonStyle(.glass).accessibilityLabel("Close private web").accessibilityIdentifier("closePrivate")
                Spacer()
                if let selected {
                    Label(connection.origin, systemImage: "lock.fill")
                        .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer()
                    accountMenu(selected)
                } else {
                    Text("Private web").font(.headline)
                    Spacer()
                    Color.clear.frame(width: 48, height: 1)
                }
            }.padding(.horizontal, 14).padding(.vertical, 8)
            if let selected {
                browser(selected)
            } else {
                keypad
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(look.ink)
        .background(look.background.ignoresSafeArea())
        .task {
            do {
                let configured = try await vault.configured()
                guard gate.visit == visit else { return }
                stage = configured ? .unlock : .create
            } catch {
                stage = .failed
                self.error = error.localizedDescription
            }
        }
        .onDisappear {
            digits = ""
            firstPIN = ""
        }
    }

    private var keypad: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "lock.shield").font(.system(size: 40)).foregroundStyle(look.accent)
                Text(stage.rawValue).font(.title2.bold()).accessibilityIdentifier("privatePrompt")
                if stage == .create {
                    Text(
                        "Use eight digits to protect Instagram on the web. Sign-ins stay on this iPhone. Leaving Pagefin locks this space."
                    )
                    .font(.subheadline).foregroundStyle(look.muted)
                }
                if stage == .loading || working { ProgressView() }
                if stage != .failed && stage != .loading {
                    HStack(spacing: 12) {
                        ForEach(0..<PrivateWebPolicy.digits, id: \.self) { index in
                            Image(systemName: index < digits.count ? "circle.fill" : "circle")
                        }
                    }.font(.footnote).accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(digits.count) of 8 digits entered")
                }
                if let error {
                    Text(error).font(.subheadline).foregroundStyle(.red).accessibilityIdentifier("privateError")
                }
                if stage != .failed && stage != .loading {
                    Grid(horizontalSpacing: 22, verticalSpacing: 12) {
                        ForEach(0..<3, id: \.self) { row in
                            GridRow { ForEach(1...3, id: \.self) { column in key(row * 3 + column) } }
                        }
                        GridRow {
                            Color.clear.frame(width: 58, height: 58)
                            key(0)
                            Button {
                                if !digits.isEmpty { digits.removeLast() }
                            } label: {
                                Image(systemName: "delete.left").font(.title2).frame(width: 58, height: 58)
                            }.accessibilityLabel("Delete digit")
                        }
                    }.disabled(working)
                }
            }
            .multilineTextAlignment(.center).frame(maxWidth: 340)
            .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 24)
        }
    }

    private func key(_ number: Int) -> some View {
        Button {
            guard !working, digits.count < PrivateWebPolicy.digits else { return }
            error = nil
            digits.append(String(number))
            if digits.count == PrivateWebPolicy.digits { submit() }
        } label: {
            Text(String(number)).font(.title.bold()).monospacedDigit().frame(width: 74, height: 64)
                .background(look.paper, in: .capsule).contentShape(.capsule)
        }.buttonStyle(.plain).accessibilityIdentifier("privateKey\(number)")
    }

    private func submit() {
        let pin = digits
        digits = ""
        if stage == .create {
            firstPIN = pin
            stage = .confirm
            return
        }
        let confirming = stage == .confirm
        if confirming && pin != firstPIN {
            firstPIN = ""
            error = "PINs didn’t match. Start again."
            stage = .create
            return
        }
        firstPIN = ""
        working = true
        Task {
            defer { working = false }
            do {
                let unlocked: [UUID]
                if !confirming {
                    unlocked = try await vault.unlock(pin)
                } else if profiles.isEmpty {
                    unlocked = try await vault.setUp(pin)
                } else {
                    try await vault.changePIN(pin, for: profiles)
                    unlocked = profiles
                }
                // A slow verifier must never reopen a session after app switching.
                guard gate.visit == visit else { return }
                profiles = unlocked
                selected = unlocked.first
            } catch {
                if confirming { stage = .create }
                self.error = error.localizedDescription
            }
        }
    }

    private func accountMenu(_ current: UUID) -> some View {
        Menu {
            Section("Accounts on this iPhone") {
                ForEach(Array(profiles.enumerated()), id: \.element) { index, id in
                    Button {
                        switchTo(id)
                    } label: {
                        Label("Account \(index + 1)", systemImage: current == id ? "checkmark" : "person")
                    }
                }
                Button("Add account", systemImage: "person.badge.plus") {
                    working = true
                    Task {
                        defer { working = false }
                        do {
                            let updated = try await vault.addProfile(to: profiles)
                            guard gate.visit == visit else { return }
                            profiles = updated
                            switchTo(updated.last)
                        } catch { self.error = error.localizedDescription }
                    }
                }
            }
            Button("Change PIN", systemImage: "key") {
                stage = .create
                switchTo(nil)
            }
            Button("Clear this sign-in", systemImage: "trash", role: .destructive) { showClear = true }
        } label: {
            Image(systemName: "person.crop.circle").font(.title3).frame(width: 32, height: 32)
        }.buttonStyle(.glass).disabled(working)
            .accessibilityLabel("Accounts").accessibilityIdentifier("privateAccounts")
            .confirmationDialog(
                "Clear this account on this iPhone?", isPresented: $showClear, titleVisibility: .visible
            ) {
                Button("Clear sign-in", role: .destructive) {
                    let store =
                        connection.view?.configuration.websiteDataStore ?? WKWebsiteDataStore(forIdentifier: current)
                    gate.close()
                    store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {}
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Clears this profile’s website data and locks private web. Other profiles stay signed in.")
            }
    }

    private func switchTo(_ profile: UUID?) {
        guard gate.visit == visit, selected != profile else { return }
        connection.view?.retireFromPagefin()
        connection = WebConnection()
        selected = profile
        error = nil
    }

    private func browser(_ profile: UUID) -> some View {
        VStack(spacing: 0) {
            if connection.loading { ProgressView().controlSize(.small).padding(.vertical, 4) }
            if let notice = error ?? connection.notice {
                Text(notice).font(.footnote).padding(8).accessibilityIdentifier("webNotice")
            }
            AccountWebView(profile: profile, gate: gate, visit: visit, connection: connection)
                .id(profile)
            HStack {
                Button("Back", systemImage: "chevron.left") { connection.view?.goBack() }
                    .disabled(!connection.canGoBack)
                Spacer()
                Text("Account \((profiles.firstIndex(of: profile) ?? 0) + 1)")
                    .font(.subheadline.weight(.medium)).accessibilityIdentifier("privateAccount")
                Spacer()
                Button("Reload", systemImage: "arrow.clockwise") { connection.reload() }
            }
            .buttonStyle(.glass).labelStyle(.iconOnly).padding(.horizontal, 16).padding(.vertical, 8)
        }
    }
}

@MainActor @Observable
private final class WebConnection: NSObject, WKNavigationDelegate {
    @ObservationIgnored weak var view: WKWebView?
    var origin = "instagram.com"
    var loading = true
    var canGoBack = false
    var notice: String?
    private static let home = URL(string: "https://www.instagram.com/")!

    private var fixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-UITesting") && args.contains("-PrivateWebFixture")
        #else
        return false
        #endif
    }

    func reload() {
        guard let view else { return }
        #if DEBUG && targetEnvironment(simulator)
        if fixture {
            view.loadHTMLString(
                "<html><head><meta name='viewport' content='width=device-width'></head><body><p>Local private browser fixture</p></body></html>",
                baseURL: nil)
            return
        }
        #endif
        if let url = view.url, PrivateWebPolicy.allows(url) {
            view.reload()
        } else {
            view.load(URLRequest(url: Self.home))
        }
    }

    private func permitted(_ url: URL?) -> Bool {
        if fixture { return url?.absoluteString == "about:blank" || url == nil }
        return url.map(PrivateWebPolicy.allows) == true
    }

    func webView(
        _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        if action.targetFrame?.isMainFrame == false {
            decisionHandler(.allow)
            return
        }
        guard permitted(action.request.url) else {
            notice = "External links stay closed in private web."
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
            notice = "This destination is outside private web."
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true
        notice = nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        origin = webView.url?.host ?? "Local test"
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
        canGoBack = webView.canGoBack
    }

    private func failed(_ error: Error) {
        loading = false
        if (error as NSError).code != NSURLErrorCancelled && notice == nil {
            notice = "This page couldn’t load. Check your connection and tap Reload."
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loading = false
        notice = "The page closed. Tap Reload to try again."
    }
}

private struct AccountWebView: UIViewRepresentable {
    let profile: UUID
    let gate: PrivateWebGate
    let visit: UUID
    let connection: WebConnection

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier: profile)
        config.allowsInlineMediaPlayback = true
        config.allowsPictureInPictureMediaPlayback = false
        config.allowsAirPlayForMediaPlayback = false
        let view = WKWebView(frame: .zero, configuration: config)
        guard gate.visit == visit else {
            view.isHidden = true
            return view
        }
        view.allowsLinkPreview = false
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = connection
        gate.browser = view
        connection.view = view
        connection.reload()
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        view.retireFromPagefin()
    }
}

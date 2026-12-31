import SwiftUI
import WebKit

@MainActor @Observable
final class PrivateWebGate: NSObject {
    private(set) var visit: UUID?
    private(set) var libraryID = UUID()
    private(set) var requestingFaceID = false
    @ObservationIgnored private let faceID = PrivateFaceID()
    @ObservationIgnored weak var browser: WKWebView?
    @ObservationIgnored weak var viewer: WKWebView?
    @ObservationIgnored weak var surface: UIView?

    init(notifications: NotificationCenter = .default) {
        super.init()
        // UIKit posts both on the main thread. Hide even when the user
        // glances at the app switcher without fully entering the background.
        for name in [UIApplication.willResignActiveNotification, UIScene.willDeactivateNotification] {
            notifications.addObserver(self, selector: #selector(deactivate(_:)), name: name, object: nil)
        }
        for name in [UIApplication.didEnterBackgroundNotification, UIScene.didEnterBackgroundNotification] {
            notifications.addObserver(self, selector: #selector(background(_:)), name: name, object: nil)
        }
    }

    @objc private func deactivate(_ note: Notification) { resignActive() }
    @objc private func background(_ note: Notification) { close() }

    func resignActive() {
        // A system Face ID prompt can briefly make the scene inactive. Only
        // the locked screen can wait for it. Backgrounding always ends the visit.
        if requestingFaceID && browser == nil {
            surface?.isHidden = true
        } else {
            close()
        }
    }

    var faceIDAvailable: Bool { faceID.available }

    private var isForeground: Bool {
        UIApplication.shared.applicationState == .active
            && surface?.window?.windowScene?.activationState == .foregroundActive
    }

    func authenticate(_ purpose: PrivateFaceID.Purpose, for id: UUID) async throws -> PrivateFaceID.Verification {
        guard visit == id, !requestingFaceID, browser == nil, isForeground else { throw CancellationError() }
        requestingFaceID = true
        defer {
            if visit == id {
                requestingFaceID = false
                if isForeground { surface?.isHidden = false } else { close() }
            }
        }
        let result: Result<PrivateFaceID.Verification, Error>
        do { result = .success(try await faceID.authenticate(purpose)) } catch { result = .failure(error) }
        // The authentication callback can precede scene activation. Never
        // restore a browser while inactive, or deliver results to another visit.
        for _ in 0..<100 {
            guard visit == id, !Task.isCancelled else { throw CancellationError() }
            if isForeground { return try result.get() }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw CancellationError()
    }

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
        viewer?.retireFromPagefin()
        viewer = nil
        browser?.retireFromPagefin()
        browser = nil
        visit = nil
        requestingFaceID = false
        faceID.cancel()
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
    func retireFromPagefin() {
        // A covered chat can already be hidden but still needs teardown.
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
    @State private var pinLength = PrivateWebPolicy.legacyLength
    @State private var pause: PINPause?
    @State private var editingPause = false
    @State private var editingFaceID = false
    @State private var faceIDAvailable = false
    @State private var faceIDPreference: FaceIDPreference?
    @State private var editingView = false
    @State private var preferences = PrivateWebVault.Preferences()
    @State private var profiles: [UUID] = []
    @State private var selected: UUID?
    @State private var error: String?
    @State private var working = false
    private enum Panel { case accounts, settings }
    @State private var panel: Panel?
    @State private var previousProfile: UUID?
    @AppStorage("privateWebHold") private var shortcut = PrivateWebShortcut.inbox
    @State private var editingAccount = false
    @State private var cleanedStores = false
    @State private var connection = WebConnection()

    private enum Stage: String {
        case loading = "Checking Keychain…"
        case create = "Create Pagefin PIN"
        case confirm = "Confirm Pagefin PIN"
        case verify = "Enter current Pagefin PIN"
        case unlock = "Enter Pagefin PIN"
        case failed = "Private web unavailable"
    }

    private var vault: PrivateWebVault { .shared }
    private var editing: Bool { panel != nil || editingPause || editingView || editingFaceID || editingAccount }

    var body: some View {
        ZStack {
            if let selected {
                // Keep the same chat view mounted under the viewer. Its DOM,
                // draft and history never need to pass through Pagefin.
                browser(selected)
                    .allowsHitTesting(!editing && connection.viewer == nil)
                    .accessibilityHidden(editing || connection.viewer != nil)
                if let viewer = connection.viewer {
                    SharedPostViewer(
                        profile: selected, gate: gate, visit: visit,
                        connection: viewer, done: connection.dismissViewer
                    )
                    .id(ObjectIdentifier(viewer))
                }
                if let panel {
                    optionsPanel(panel, current: selected)
                        .background(look.background.ignoresSafeArea())
                } else if editingAccount {
                    PrivateAccountSettings(
                        fallback: "Account \((profiles.firstIndex(of: selected) ?? 0) + 1)",
                        canRemove: profiles.count > 1, name: preferences.names?[selected] ?? "",
                        cancel: { editingAccount = false }, save: renameAccount, retire: retireAccount
                    )
                    .background(look.background.ignoresSafeArea())
                } else if editingFaceID {
                    PrivateFaceIDSettings(
                        length: pinLength, current: faceIDPreference?.window, available: faceIDAvailable,
                        cancel: { editingFaceID = false }, enable: enableFaceID, disable: disableFaceID
                    )
                    .background(look.background.ignoresSafeArea())
                } else if editingView {
                    InstagramOptions(
                        current: preferences.view(for: selected),
                        account: preferences.name(for: selected, in: profiles),
                        cancel: { editingView = false }
                    ) { changed in
                        editingView = false
                        if changed != preferences.view(for: selected) {
                            activate(selected, settings: changed)
                        }
                    }
                    .background(look.background.ignoresSafeArea())
                } else if editingPause {
                    PrivatePINPause(length: pinLength, cancel: { editingPause = false }) { enabled in
                        guard gate.visit == visit else { return }
                        pause = enabled
                        faceIDPreference = nil
                        editingPause = false
                    }
                    .background(look.background.ignoresSafeArea())
                }
            } else if stage == .loading {
                ProgressView()
            } else {
                PrivatePINPad(
                    prompt: stage.rawValue,
                    hint: stage == .create
                        ? "Choose your own length, then tap Next.\nUse a different PIN from your iPhone." : nil,
                    error: error, count: working ? pinLength : digits.utf8.count,
                    expected: stage == .create ? nil : pinLength,
                    next: stage == .create ? submit : nil,
                    busy: working, showKeys: stage != .failed,
                    onKey: enter, delete: { if !digits.isEmpty { digits.removeLast() } }, cancel: gate.close,
                    useFaceID: stage == .unlock && faceIDPreference != nil ? retryFaceID : nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(look.ink)
        .background(look.background.ignoresSafeArea())
        .task {
            do {
                let opening = try await vault.opening()
                guard gate.visit == visit else { return }
                switch opening.entry {
                case .setup: stage = .create
                case .locked(let length):
                    pinLength = length
                    faceIDPreference = opening.faceID
                    stage = .unlock
                    if faceIDPreference != nil { await unlockWithFaceID(.automatic) }
                case .paused(let enabled, let ids):
                    guard enabled.active(at: Date()) else {
                        gate.close()
                        return
                    }
                    pause = enabled
                    try await restore(ids)
                }
            } catch {
                stage = .failed
                self.error = error.localizedDescription
            }
        }
        // Defer retired-store cleanup until the first page starts to display.
        .task(id: connection.loading) {
            guard selected != nil, !connection.loading, gate.visit == visit, !cleanedStores else { return }
            cleanedStores = true
            await Self.cleanRetiredProfiles()
        }
        .task(id: faceIDPreference) {
            guard let preference = faceIDPreference, case .timed(_, let end) = preference.window else { return }
            while !Task.isCancelled, gate.visit == visit {
                let now = Date()
                if !preference.active(at: now) {
                    await refreshFaceID()
                    return
                }
                do { try await Task.sleep(for: .seconds(min(60, end.timeIntervalSince(now)))) } catch { return }
            }
        }
        .task(id: pause) {
            guard let pause, case .timed(_, let end) = pause else { return }
            while !Task.isCancelled, gate.visit == visit {
                let now = Date()
                guard pause.active(at: now) else {
                    finishExpiredPause()
                    return
                }
                do { try await Task.sleep(for: .seconds(min(60, end.timeIntervalSince(now)))) } catch { return }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
            if let pause, !pause.active(at: Date()) { finishExpiredPause() }
            if faceIDPreference != nil { Task { await refreshFaceID() } }
        }
        .onDisappear {
            digits = ""
            firstPIN = ""
        }
    }

    private func refreshFaceID() async {
        let updated = try? await vault.faceIDPreference()
        guard gate.visit == visit, !Task.isCancelled else { return }
        faceIDPreference = updated
    }

    private func enableFaceID(_ request: PINPause.Request, pin: String) async throws {
        guard gate.visit == visit, editingFaceID, !working, pause == nil else { throw CancellationError() }
        let unlocked = try await vault.unlock(pin)
        guard gate.visit == visit, editingFaceID, unlocked == profiles else { throw CancellationError() }
        // A system authentication dialog may deactivate the app. Discard the
        // browser before requesting it, just as when leaving Private Web.
        editingFaceID = false
        working = true
        defer { working = false }
        stage = .loading
        switchTo(nil)
        do {
            let verification = try await gate.authenticate(.enable, for: visit)
            guard gate.visit == visit else { return }
            faceIDPreference = try await vault.enableFaceID(
                request, pin: pin, verification: verification, for: unlocked)
            try await restore(unlocked)
        } catch {
            guard gate.visit == visit else { return }
            stage = .unlock
            self.error =
                error is CancellationError ? "Face ID settings unchanged. Enter your PIN." : error.localizedDescription
        }
    }

    private func disableFaceID() async throws {
        guard gate.visit == visit, editingFaceID, !working else { throw CancellationError() }
        try await vault.disableFaceID(for: profiles)
        faceIDPreference = nil
        editingFaceID = false
    }

    private func retryFaceID() { Task { await unlockWithFaceID(.retry) } }

    private func unlockWithFaceID(_ purpose: PrivateFaceID.Purpose) async {
        guard gate.visit == visit, stage == .unlock, !working, let preference = faceIDPreference else { return }
        working = true
        defer { working = false }
        digits = ""
        error = nil
        do {
            let verification = try await gate.authenticate(purpose, for: visit)
            guard gate.visit == visit else { return }
            let unlocked: [UUID]
            do {
                unlocked = try await vault.unlockWithFaceID(preference, verification: verification)
            } catch {
                await refreshFaceID()
                if verification.state != preference.domain { throw PrivateFaceID.Failure.changed }
                throw error
            }
            try await restore(unlocked)
        } catch is CancellationError {
            error = "Enter your PIN or try Face ID again."
        } catch {
            self.error =
                faceIDPreference == nil && !(error is PrivateFaceID.Failure)
                ? "Enter your PIN to continue." : error.localizedDescription
        }
    }

    private func finishExpiredPause() {
        guard gate.visit == visit else { return }
        gate.close()
        // A subsequent entry always checks expiry even if iOS suspends this task.
        Task { _ = try? await vault.entry() }
    }

    private func resumePIN() {
        working = true
        Task {
            defer { working = false }
            do {
                try await vault.resumePIN()
                if gate.visit == visit { gate.close() }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func enter(_ number: Int) {
        guard !working else { return }
        error = nil
        digits.append(String(number))
        if stage != .create && digits.utf8.count == pinLength { submit() }
    }

    private func submit() {
        guard !working, !digits.isEmpty else { return }
        let pin = digits
        digits = ""
        if stage == .create {
            pinLength = pin.utf8.count
            firstPIN = pin
            stage = .confirm
            return
        }
        let confirming = stage == .confirm
        let verifying = stage == .verify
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
                    if verifying {
                        guard gate.visit == visit, profiles == unlocked else { return }
                        stage = .create
                        return
                    }
                } else if profiles.isEmpty {
                    unlocked = try await vault.setUp(pin)
                } else {
                    try await vault.changePIN(pin, for: profiles)
                    faceIDPreference = nil
                    unlocked = profiles
                }
                // A slow verifier must never reopen a session after app switching.
                guard gate.visit == visit else { return }
                try await restore(unlocked)
            } catch {
                if confirming { stage = .create }
                self.error = error.localizedDescription
            }
        }
    }

    private func restore(_ unlocked: [UUID]) async throws {
        let stored = try await vault.preferences(for: unlocked)
        guard gate.visit == visit else { return }
        if let pause, !pause.active(at: Date()) {
            finishExpiredPause()
            return
        }
        profiles = unlocked
        preferences = stored
        let profile = stored.lastProfile.flatMap { unlocked.contains($0) ? $0 : nil } ?? unlocked[0]
        switchTo(profile)
    }

    private func activate(_ id: UUID, settings: InstagramFocus? = nil) {
        guard gate.visit == visit, !working, selected != id || settings != nil else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let updated = try await vault.select(id, view: settings, in: profiles)
                guard gate.visit == visit else { return }
                preferences = updated
                if selected == id, let settings, connection.apply(settings) { return }
                switchTo(id)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func renameAccount(_ name: String) async throws {
        guard gate.visit == visit, let selected, editingAccount else { throw CancellationError() }
        preferences = try await vault.rename(selected, to: name, in: profiles)
        editingAccount = false
    }

    private func retireAccount(_ remove: Bool) async throws {
        guard gate.visit == visit, let selected, editingAccount else { throw CancellationError() }
        try await vault.retire(selected, remove: remove, in: profiles)
        if gate.visit == visit { gate.close() }
        // Wait for SwiftUI to release the old view. If WebKit is still using
        // the store, the next Private Web visit retries this cleanup.
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            await Self.cleanRetiredProfiles()
        }
    }

    private static func cleanRetiredProfiles() async {
        let vault = PrivateWebVault.shared
        guard let ids = try? await vault.pendingRemoval(), !ids.isEmpty else { return }
        for id in ids {
            do {
                try await WKWebsiteDataStore.remove(forIdentifier: id)
                try await vault.removed(id)
            } catch { continue }
        }
    }

    private func runShortcut() {
        guard gate.visit == visit, !working, !editing, connection.viewer == nil else { return }
        switch shortcut {
        case .inbox: connection.go(to: InstagramFocus.inboxURL)
        case .accounts: openPanel(.accounts)
        case .previous:
            if let previousProfile, profiles.contains(previousProfile), previousProfile != selected {
                activate(previousProfile)
            } else {
                openPanel(.accounts)
            }
        case .filters:
            connection.view?.pauseAllMediaPlayback(completionHandler: nil)
            editingView = true
        case .close: gate.close()
        }
    }

    private func openPanel(_ next: Panel) {
        connection.view?.pauseAllMediaPlayback(completionHandler: nil)
        panel = next
    }

    private func optionsPanel(_ choice: Panel, current: UUID) -> some View {
        NavigationStack {
            List {
                if choice == .accounts {
                    Section {
                        ForEach(profiles, id: \.self) { id in
                            HStack {
                                Button {
                                    panel = nil
                                    activate(id)
                                } label: {
                                    HStack {
                                        Image(systemName: current == id ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(current == id ? look.accent : look.muted)
                                        Text(preferences.name(for: id, in: profiles)).foregroundStyle(look.ink)
                                        Spacer()
                                    }.contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(current == id ? .isSelected : [])
                                if current == id && pause == nil {
                                    Button {
                                        panel = nil
                                        editingAccount = true
                                    } label: {
                                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                                    }.buttonStyle(.borderless).accessibilityLabel("Edit account")
                                }
                            }
                        }
                        Button("Add account", systemImage: "plus.circle.fill", action: addAccount)
                    } footer: {
                        Text("Each account keeps its own sign-in. Select an account to switch to it.")
                    }
                } else {
                    Section(connection.origin) {
                        Button("Instagram view", systemImage: "slider.horizontal.3") {
                            panel = nil
                            editingView = true
                        }
                        Button("Open inbox", systemImage: "paperplane") {
                            panel = nil
                            connection.go(to: InstagramFocus.inboxURL)
                        }
                    }
                    Section {
                        Picker("Hold the menu", selection: $shortcut) {
                            ForEach(PrivateWebShortcut.allCases, id: \.self) { action in
                                Label(action.rawValue, systemImage: action.icon).tag(action)
                            }
                        }.accessibilityIdentifier("privateHoldAction")
                    } footer: {
                        Text(
                            shortcut == .previous
                                ? "Hold and release to switch between the last two accounts this visit. Switching closes the current page."
                                : "Hold the floating button until its icon changes, then release. Drag to cancel.")
                    }
                    if let pause {
                        Section(pause.label) {
                            Button("Turn PIN On", systemImage: "lock.fill") { resumePIN() }
                        }
                    } else {
                        Section("Access") {
                            Button("Face ID & PIN", systemImage: "faceid") {
                                panel = nil
                                faceIDAvailable = gate.faceIDAvailable
                                editingFaceID = true
                            }
                            Button("Pause PIN", systemImage: "clock") {
                                panel = nil
                                editingPause = true
                            }
                            Button("Change PIN", systemImage: "key") {
                                panel = nil
                                stage = .verify
                                switchTo(nil)
                            }
                        }
                    }
                    Section {
                        Button("Close private web", systemImage: "lock", action: gate.close)
                    }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .scrollContentBackground(.hidden).background(look.background)
            .navigationTitle(choice == .accounts ? "Instagram accounts" : "Private web settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { panel = nil }.accessibilityIdentifier("privatePanelDone")
                }
            }
            .disabled(working)
        }
    }

    private func addAccount() {
        guard gate.visit == visit, !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                let result = try await vault.addAndSelectProfile(to: profiles)
                guard gate.visit == visit else { return }
                profiles = result.ids
                preferences = result.preferences
                panel = nil
                switchTo(result.added)
            } catch { self.error = error.localizedDescription }
        }
    }

    private func accountMenu(_ current: UUID) -> some View {
        PrivateWebToolbar(
            account: preferences.name(for: current, in: profiles), paused: pause != nil,
            shortcut: shortcut, performShortcut: runShortcut,
            canGoBack: connection.canGoBack, canGoForward: connection.canGoForward,
            inboxOnly: connection.focus.effective.contains(.home),
            back: { connection.view?.goBack() }, forward: { connection.view?.goForward() },
            reload: { connection.reload() }, accounts: { openPanel(.accounts) }, settings: { openPanel(.settings) },
            home: { connection.go(to: connection.focus.homeDestination) }, close: gate.close
        ).disabled(working)
    }

    private func switchTo(_ profile: UUID?) {
        guard gate.visit == visit else { return }
        if let selected, let profile, selected != profile { previousProfile = selected }
        connection.dismissViewer()
        connection.view?.retireFromPagefin()
        gate.browser = nil
        connection = WebConnection()
        if let profile { connection.focus = preferences.view(for: profile) }
        selected = profile
        error = nil
    }

    private func browser(_ profile: UUID) -> some View {
        VStack(spacing: 0) {
            // Keep a destination indicator on the supported third-party sign-in pages.
            if connection.origin.hasSuffix(".facebook.com") {
                Label(connection.origin, systemImage: "lock.fill").font(.footnote).padding(6)
            }
            if let notice = error ?? connection.notice {
                HStack {
                    Text(notice).font(.footnote).accessibilityIdentifier("webNotice")
                    Spacer(minLength: 4)
                    if error == nil && connection.canRetry {
                        Button("Retry") { connection.reload() }.buttonStyle(.bordered)
                            .accessibilityIdentifier("privateRetryLoad")
                    }
                    Button {
                        error = nil
                        connection.notice = nil
                    } label: {
                        Image(systemName: "xmark").frame(width: 44, height: 44)
                    }.accessibilityLabel("Dismiss notice")
                }.padding(.leading, 12)
            }
            AccountWebView(profile: profile, gate: gate, visit: visit, connection: connection)
                .id(ObjectIdentifier(connection))
                .overlay(alignment: .center) {
                    if connection.loading { ProgressView().allowsHitTesting(false) }
                }
                .overlay { accountMenu(profile) }
        }
    }
}

extension PINPause {
    fileprivate var label: String {
        switch self {
        case .manual: "PIN paused until turned on"
        case .timed(_, let end): "PIN paused until \(end.formatted(date: .abbreviated, time: .shortened))"
        }
    }
}

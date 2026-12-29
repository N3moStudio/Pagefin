import ActivityKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class ReadingActivity {
    private var live: Activity<ReadingProgress>?
    private var total = 0
    func begin(_ count: Int) {
        guard count >= 5, ActivityAuthorizationInfo().areActivitiesEnabled,
            UIApplication.shared.applicationState == .active
        else { return }
        total = count
        live = try? Activity.request(
            attributes: ReadingProgress(count: count),
            content: ActivityContent(state: .init(completed: 0), staleDate: Date().addingTimeInterval(180)),
            pushType: nil)
    }
    func update(_ i: Int) async {
        guard let live, i % max(1, total / 25) == 0 else { return }
        await live.update(ActivityContent(state: .init(completed: i), staleDate: Date().addingTimeInterval(180)))
    }
    func end() async {
        guard let live else { return }
        await live.end(ActivityContent(state: .init(completed: total), staleDate: nil), dismissalPolicy: .immediate)
        self.live = nil
    }
}

final class PagefinDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = PagefinScene.self
        return config
    }
}
@MainActor final class PagefinScene: NSObject, UIWindowSceneDelegate {
    private let privacy = ScanPreviewPrivacy()

    // Use only this scene's normal app window, never enumerate or modify
    // keyboard, alert or other system windows.
    private func contentWindow(in scene: UIScene) -> UIWindow? {
        guard let window = (scene as? UIWindowScene)?.keyWindow,
            window.windowLevel == .normal, window.rootViewController != nil
        else { return nil }
        return window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        privacy.becameActive(in: contentWindow(in: scene))
    }

    func sceneWillResignActive(_ scene: UIScene) {
        privacy.resignActive(in: contentWindow(in: scene))
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        // A transition may have placed another view above the cover.
        privacy.resignActive(in: contentWindow(in: scene))
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        privacy.disconnect()
    }

    func scene(
        _ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions
    ) {
        if let action = connectionOptions.shortcutItem { _ = perform(action) }
    }
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(perform(shortcutItem))
    }
    @MainActor private func perform(_ action: UIApplicationShortcutItem) -> Bool {
        switch action.type {
        case "studio.n3mo.Pagefin.scan": ScanLauncher.shared.start()
        case "studio.n3mo.Pagefin.favorite": ScanLauncher.shared.start(Favorites.shared.preferred?.id, required: true)
        default: return false
        }
        return true
    }
}

struct SharedBatch: Identifiable {
    let folder: URL
    let urls: [URL]
    var id: URL { folder }
    static func first() -> Self? {
        let fm = FileManager.default
        guard let root = fm.containerURL(forSecurityApplicationGroupIdentifier: "group.studio.n3mo.Pagefin") else {
            return nil
        }
        guard let batches = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return nil }
        for folder in batches.sorted(by: { $0.lastPathComponent < $1.lastPathComponent })
        where folder.pathExtension == "inbox" {
            if let files = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil), !files.isEmpty {
                return Self(folder: folder, urls: files.sorted { $0.lastPathComponent < $1.lastPathComponent })
            }
        }
        return nil
    }
}

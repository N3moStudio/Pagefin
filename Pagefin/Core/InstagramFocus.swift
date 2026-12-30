import Foundation

/// Local display preferences. These never identify the Instagram user.
struct InstagramFocus: Codable, Equatable, Sendable {
    enum Feature: String, Codable, CaseIterable, Sendable {
        case reels = "Reels"
        case suggestions = "Suggested posts"
        case explore = "Explore grid"
        case stories = "Stories"
        case home = "Home feed"
        case counts = "Like and comment counts"
    }

    enum Preset: String, CaseIterable, Sendable {
        case light = "Light"
        case calm = "Calm"
        case minimal = "Minimal"
        case custom = "Custom"

        var hidden: Set<Feature>? {
            switch self {
            case .light: []
            case .calm: [.reels, .suggestions, .explore]
            case .minimal: Set(Feature.allCases)
            case .custom: nil
            }
        }
    }

    var hidden: Set<Feature> = []
    var grayscale = false
    var messagesOnly = false
    var startInInbox = false
    var previewSharedPosts: Bool?

    var effective: Set<Feature> {
        messagesOnly ? hidden.union([.home, .reels, .stories, .explore, .suggestions]) : hidden
    }

    var opensInbox: Bool { startInInbox || effective.contains(.home) }
    static let inboxURL = URL(string: "https://www.instagram.com/direct/inbox/")!
    static let homeURL = URL(string: "https://www.instagram.com/")!
    var startURL: URL { opensInbox ? Self.inboxURL : Self.homeURL }
    var homeDestination: URL { effective.contains(.home) ? Self.inboxURL : Self.homeURL }

    // Filter top-level destinations separately from the site allowlist.
    // Do not treat this as parental controls or a network/content blocker.
    func permitsPage(_ url: URL) -> Bool {
        guard PrivateWebPolicy.allows(url) else { return false }
        guard ["instagram.com", "www.instagram.com", "m.instagram.com"].contains(url.host?.lowercased()) else {
            return true
        }
        let section = url.pathComponents.dropFirst().first?.lowercased() ?? ""
        if messagesOnly {
            return [
                "direct", "accounts", "challenge", "auth_platform", "oauth", "two_factor", "checkpoint",
                "privacy", "consent", "login", "web", "emails", "terms",
            ].contains(section)
        }
        if section.isEmpty { return !hidden.contains(.home) }
        if section == "stories" { return !hidden.contains(.stories) }
        if section == "reel" || section == "reels" { return !hidden.contains(.reels) }
        return true
    }
}

extension InstagramFocus {
    // Missing on earlier installations. Only a deliberate opt-out stores a value.
    var usesViewer: Bool {
        get { previewSharedPosts ?? true }
        set { previewSharedPosts = newValue ? nil : false }
    }

    /// Only a top-level GET of a single post in the current Instagram origin
    /// can use the chat viewer. Do not carry cookies, headers or form bodies
    /// from a navigation request into a second request.
    func sharedPost(from source: URL?, to destination: URL?, method: String?) -> URL? {
        guard usesViewer, !messagesOnly, method == "GET", let source, let destination,
            permitsPage(source), permitsPage(destination),
            let host = source.host?.lowercased(),
            ["www.instagram.com", "instagram.com", "m.instagram.com"].contains(host),
            host == destination.host?.lowercased(),
            let origin = URLComponents(url: source, resolvingAgainstBaseURL: false),
            let target = URLComponents(url: destination, resolvingAgainstBaseURL: false),
            origin.percentEncodedPath.range(
                of: #"^/direct/t/[a-zA-Z0-9_-]+/?$"#, options: [.regularExpression, .caseInsensitive]) != nil,
            target.percentEncodedPath.range(
                of: #"^/(p|reels?)/[a-zA-Z0-9_-]+/?$"#, options: [.regularExpression, .caseInsensitive]) != nil
        else { return nil }
        return destination
    }
}

/// A hold runs on release only. Moving beyond the slop cancels it even
/// when the user drags back over the initial position.
struct PrivateMenuPress {
    enum Result { case tap, hold, drag }
    static let delay = 0.45
    let start: Date
    private(set) var moved = false

    mutating func track(_ translation: CGSize) {
        if hypot(translation.width, translation.height) >= 6 { moved = true }
    }

    func result(at end: Date) -> Result {
        if moved { return .drag }
        return end.timeIntervalSince(start) >= Self.delay ? .hold : .tap
    }
}

enum PrivateWebShortcut: String, CaseIterable {
    case inbox = "Open inbox"
    case accounts = "Choose account"
    case previous = "Previous account"
    case filters = "Instagram view"
    case close = "Close private web"

    var icon: String {
        switch self {
        case .inbox: "paperplane.fill"
        case .accounts: "person.crop.circle"
        case .previous: "arrow.left.arrow.right"
        case .filters: "slider.horizontal.3"
        case .close: "lock.fill"
        }
    }
}

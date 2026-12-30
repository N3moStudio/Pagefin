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

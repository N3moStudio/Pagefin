import Foundation

enum PrivateWebPolicy {
    static let digits = 8

    static func validPIN(_ pin: String) -> Bool {
        pin.utf8.count == digits && pin.utf8.allSatisfy { (48...57).contains($0) }
    }

    // Only the intended sites may present a top-level page inside the locked browser.
    static func allows(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased(),
            url.user == nil, url.password == nil, url.port == nil || url.port == 443
        else { return false }
        return host == "instagram.com" || host.hasSuffix(".instagram.com")
            || ["www.facebook.com", "m.facebook.com", "accountscenter.facebook.com"].contains(host)
    }
}

struct PINAttempts: Codable, Equatable, Sendable {
    private(set) var failures = 0
    private(set) var retryAfter: Date?

    func remaining(at now: Date) -> Int {
        guard let retryAfter else { return 0 }
        return Int(max(0, retryAfter.timeIntervalSince(now).rounded(.up)))
    }

    mutating func recordFailure(at now: Date) {
        failures = min(failures + 1, 9)
        if failures >= 5 {
            retryAfter = now.addingTimeInterval(TimeInterval(min(900, 60 << (failures - 5))))
        }
    }
}

import Foundation

enum PrivateWebPolicy {
    static let legacyLength = 8

    static func validPIN(_ pin: String, length: Int? = nil) -> Bool {
        guard !pin.isEmpty, length == nil || length == pin.utf8.count else { return false }
        return pin.utf8.allSatisfy { (48...57).contains($0) }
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

/// An absent pause always means the PIN is required. Manual is an explicit
/// choice so a missing end date cannot turn a timed pause into a permanent one.
enum PINPause: Codable, Equatable, Sendable {
    case timed(start: Date, end: Date)
    case manual

    func active(at now: Date) -> Bool {
        switch self {
        case .manual: return true
        case .timed(let start, let end): return start <= now && now < end
        }
    }

    enum Request: Equatable, Sendable {
        case duration(minutes: Int)
        case deadline(Date)
        case manual

        func starting(at now: Date) -> PINPause? {
            switch self {
            case .manual: return .manual
            case .duration(let minutes):
                guard minutes > 0 else { return nil }
                return .timed(start: now, end: now.addingTimeInterval(Double(minutes) * 60))
            case .deadline(let end):
                guard end > now, end.timeIntervalSinceReferenceDate.isFinite else { return nil }
                return .timed(start: now, end: end)
            }
        }
    }
}

/// A time window permits a Face ID prompt, never access by itself. A new
/// enrollment gets a fresh identifier even when the device state is unchanged.
struct FaceIDPreference: Codable, Equatable, Sendable {
    let window: PINPause
    let domain: Data
    private let enrollment: UUID

    init(window: PINPause, domain: Data) {
        self.window = window
        self.domain = domain
        enrollment = UUID()
    }

    func active(at now: Date, lastCheck: Date? = nil) -> Bool {
        guard !domain.isEmpty, now.timeIntervalSinceReferenceDate.isFinite else { return false }
        if case .timed(let start, let end) = window {
            guard start.timeIntervalSinceReferenceDate.isFinite, end.timeIntervalSinceReferenceDate.isFinite,
                now >= (lastCheck ?? start)
            else { return false }
        }
        return window.active(at: now)
    }
}

import Foundation
import Security

// The website owns its cookies. Only the local PIN verifier, rate limit, pause,
// display preferences and
// opaque WebKit store IDs belong to Pagefin. None enter the document archive.
actor PrivateWebVault {
    static let shared = PrivateWebVault()
    enum Failure: LocalizedError {
        case invalid, unavailable, wrong, expired
        case wait(Int)
        var errorDescription: String? {
            switch self {
            case .invalid: "Enter a numeric PIN."
            case .unavailable: "Private web is unavailable. Lock and unlock your iPhone, then try again."
            case .expired: "That time has passed. Choose a future time."
            case .wrong: "Incorrect PIN. Try again."
            case .wait(let seconds): "Too many attempts. Try again in \(seconds) seconds."
            }
        }
    }

    private struct Record: Codable {
        var key: AccessKey
        var attempts = PINAttempts()
        var profiles = [UUID()]
        var pause: PINPause?
        var preferences: Preferences?
        // Build 10 always used eight digits and omitted this field.
        var pinLength: Int?
        var length: Int { pinLength ?? PrivateWebPolicy.legacyLength }
    }

    struct Preferences: Codable, Equatable, Sendable {
        var lastProfile: UUID?
        var views: [UUID: InstagramFocus] = [:]

        func view(for profile: UUID) -> InstagramFocus { views[profile] ?? InstagramFocus() }
    }

    func preferences(for unlocked: [UUID]) throws -> Preferences {
        guard let record = try read(), record.profiles == unlocked else { throw Failure.unavailable }
        return record.preferences ?? Preferences()
    }

    func select(_ profile: UUID, view: InstagramFocus? = nil, in unlocked: [UUID]) throws -> Preferences {
        guard var record = try read(), record.profiles == unlocked, unlocked.contains(profile) else {
            throw Failure.unavailable
        }
        var preferences = record.preferences ?? Preferences()
        preferences.lastProfile = profile
        if let view { preferences.views[profile] = view == InstagramFocus() ? nil : view }
        if preferences != record.preferences {
            record.preferences = preferences
            try write(record)
        }
        return preferences
    }

    private let service: String
    init(service: String = "studio.n3mo.Pagefin.privateWeb") {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-UITesting") {
            self.service = service + ".tests." + (ProcessInfo.processInfo.environment["PagefinTestKey"] ?? "default")
            return
        }
        #endif
        self.service = service
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "local",
        ]
    }

    private func read() throws -> Record? {
        var request = query
        request[kSecReturnData as String] = true
        var data: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &data)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = data as? Data,
            let record = try? PropertyListDecoder().decode(Record.self, from: bytes),
            !record.profiles.isEmpty, record.length > 0
        else { throw Failure.unavailable }
        return record
    }

    private func write(_ record: Record, create: Bool = false) throws {
        let data = try PropertyListEncoder().encode(record)
        let status: OSStatus
        if create {
            var item = query
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            item[kSecValueData as String] = data
            status = SecItemAdd(item as CFDictionary, nil)
        } else {
            status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw Failure.unavailable }
    }

    enum Entry: Equatable, Sendable {
        case setup
        case locked(length: Int)
        case paused(PINPause, [UUID])
    }

    func entry(at now: Date = Date()) throws -> Entry {
        guard var record = try read() else { return .setup }
        guard let pause = record.pause else { return .locked(length: record.length) }
        if pause.active(at: now) { return .paused(pause, record.profiles) }
        // Consume an expired pause so setting the clock back cannot revive it.
        record.pause = nil
        try write(record)
        return .locked(length: record.length)
    }

    func beginPause(_ request: PINPause.Request, pin: String) throws -> PINPause {
        var record = try verifiedRecord(pin)
        guard record.pause == nil else { throw Failure.unavailable }
        guard let pause = request.starting(at: Date()) else { throw Failure.expired }
        record.pause = pause
        try write(record)
        return pause
    }

    func resumePIN() throws {
        guard var record = try read() else { throw Failure.unavailable }
        guard record.pause != nil else { return }
        record.pause = nil
        try write(record)
    }

    func setUp(_ pin: String) throws -> [UUID] {
        guard PrivateWebPolicy.validPIN(pin) else { throw Failure.invalid }
        let record = try Record(key: AccessKey(privatePIN: pin), pinLength: pin.utf8.count)
        // Add only. A second setup request cannot replace an existing PIN.
        try write(record, create: true)
        return record.profiles
    }

    func unlock(_ pin: String) throws -> [UUID] {
        try verifiedRecord(pin).profiles
    }

    private func verifiedRecord(_ pin: String) throws -> Record {
        guard PrivateWebPolicy.validPIN(pin) else { throw Failure.invalid }
        guard var record = try read() else { throw Failure.unavailable }
        let remaining = record.attempts.remaining(at: Date())
        guard remaining == 0 else { throw Failure.wait(remaining) }
        guard pin.utf8.count == record.length, try record.key.acceptsPIN(pin) else {
            let now = Date()
            record.attempts.recordFailure(at: now)
            try write(record)
            let delay = record.attempts.remaining(at: now)
            throw delay > 0 ? Failure.wait(delay) : Failure.wrong
        }
        if record.attempts.failures > 0 {
            record.attempts = PINAttempts()
            try write(record)
        }
        return record
    }

    func addProfile(to unlocked: [UUID]) throws -> [UUID] {
        guard var record = try read(), record.profiles == unlocked else { throw Failure.unavailable }
        record.profiles.append(UUID())
        try write(record)
        return record.profiles
    }

    func changePIN(_ pin: String, for unlocked: [UUID]) throws {
        guard PrivateWebPolicy.validPIN(pin), var record = try read(), record.pause == nil, record.profiles == unlocked
        else {
            throw Failure.unavailable
        }
        record.key = try AccessKey(privatePIN: pin)
        record.pinLength = pin.utf8.count
        try write(record)
    }

    #if DEBUG && targetEnvironment(simulator)
    func eraseTestRecord() {
        guard service.hasPrefix("studio.n3mo.Pagefin.vaultTests.") else { return }
        SecItemDelete(query as CFDictionary)
    }
    #endif
}

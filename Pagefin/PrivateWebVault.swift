import Foundation
import Security

// The device Keychain stores the PIN verifier, profile identifiers and preferences.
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
        var retiredProfiles: Set<UUID>?
        var pause: PINPause?
        var preferences: Preferences?
        // Build 10 always used eight digits and omitted this field.
        var pinLength: Int?
        var length: Int { pinLength ?? PrivateWebPolicy.legacyLength }

    }

    struct Preferences: Codable, Equatable, Sendable {
        var lastProfile: UUID?
        var views: [UUID: InstagramFocus] = [:]
        var names: [UUID: String]?

        func view(for profile: UUID) -> InstagramFocus { views[profile] ?? InstagramFocus() }

        func name(for profile: UUID, in profiles: [UUID]) -> String {
            names?[profile] ?? "Account \((profiles.firstIndex(of: profile) ?? 0) + 1)"
        }
    }

    enum NameFailure: LocalizedError {
        case duplicate
        var errorDescription: String? { "Choose a different name for this account." }
    }

    func rename(_ profile: UUID, to name: String, in unlocked: [UUID]) throws -> Preferences {
        guard var record = try read(), record.profiles == unlocked, record.pause == nil, unlocked.contains(profile)
        else { throw Failure.unavailable }
        var settings = record.preferences ?? Preferences()
        var names = settings.names ?? [:]
        let clean = String(name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(28))
        if !clean.isEmpty {
            let duplicate = unlocked.contains { other in
                other != profile
                    && clean.localizedCaseInsensitiveCompare(settings.name(for: other, in: unlocked)) == .orderedSame
            }
            guard !duplicate else { throw NameFailure.duplicate }
        }
        names[profile] = clean.isEmpty ? nil : clean
        settings.names = names.isEmpty ? nil : names
        record.preferences = settings
        try write(record)
        return settings
    }

    // Commit a fresh profile ID before requesting website data removal. Even if
    // iOS suspends the process during cleanup, the old sign-in cannot reopen.
    func retire(_ profile: UUID, remove: Bool, in unlocked: [UUID]) throws {
        guard var record = try read(), record.profiles == unlocked, record.pause == nil,
            let index = unlocked.firstIndex(of: profile), !remove || unlocked.count > 1
        else { throw Failure.unavailable }
        var settings = record.preferences ?? Preferences()
        let view = settings.views.removeValue(forKey: profile)
        let name = settings.names?.removeValue(forKey: profile)
        if remove {
            record.profiles.remove(at: index)
        } else {
            let replacement = UUID()
            record.profiles[index] = replacement
            settings.views[replacement] = view
            settings.names?[replacement] = name
        }
        if settings.lastProfile == profile {
            settings.lastProfile = remove ? record.profiles.first : record.profiles[index]
        }
        record.preferences = settings
        record.retiredProfiles = (record.retiredProfiles ?? []).union([profile])
        try write(record)
    }

    func pendingRemoval() throws -> Set<UUID> {
        guard let record = try read() else { return [] }
        return (record.retiredProfiles ?? []).subtracting(record.profiles)
    }

    func removed(_ id: UUID) throws {
        guard var record = try read(), record.retiredProfiles?.remove(id) != nil else { return }
        try write(record)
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
        // Rewrite old records without the obsolete enrollment fields.
        if let fields = try? PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
            fields["faceID"] != nil || fields["lastFaceIDCheck"] != nil
        {
            try write(record)
        }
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
        if let pause = record.pause {
            if pause.active(at: now) { return .paused(pause, record.profiles) }
            // Consume an expired pause so setting the clock back cannot revive it.
            record.pause = nil
            try write(record)
        }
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

    // Add and select in one Keychain write. A failed switch cannot leave a
    // second, unselected profile behind.
    func addAndSelectProfile(to unlocked: [UUID]) throws -> (ids: [UUID], added: UUID, preferences: Preferences) {
        guard var record = try read(), record.profiles == unlocked else { throw Failure.unavailable }
        let added = UUID()
        var settings = record.preferences ?? Preferences()
        settings.lastProfile = added
        record.preferences = settings
        record.profiles.append(added)
        try write(record)
        return (record.profiles, added, settings)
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

import Foundation
import Security

// The website owns its cookies. Only the local PIN verifier, rate limit and
// opaque WebKit store IDs belong to Pagefin. None enter the document archive.
actor PrivateWebVault {
    static let shared = PrivateWebVault()
    enum Failure: LocalizedError {
        case invalid, unavailable, wrong
        case wait(Int)
        var errorDescription: String? {
            switch self {
            case .invalid: "Enter eight digits."
            case .unavailable: "Private web is unavailable. Lock and unlock your iPhone, then try again."
            case .wrong: "Incorrect PIN. Try again."
            case .wait(let seconds): "Too many attempts. Try again in \(seconds) seconds."
            }
        }
    }

    private struct Record: Codable {
        var key: AccessKey
        var attempts = PINAttempts()
        var profiles = [UUID()]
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
            !record.profiles.isEmpty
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

    func configured() throws -> Bool { try read() != nil }

    func setUp(_ pin: String) throws -> [UUID] {
        guard PrivateWebPolicy.validPIN(pin) else { throw Failure.invalid }
        let record = try Record(key: AccessKey(pin))
        // Add only. A second setup request cannot replace an existing PIN.
        try write(record, create: true)
        return record.profiles
    }

    func unlock(_ pin: String) throws -> [UUID] {
        guard PrivateWebPolicy.validPIN(pin) else { throw Failure.invalid }
        guard var record = try read() else { throw Failure.unavailable }
        let remaining = record.attempts.remaining(at: Date())
        guard remaining == 0 else { throw Failure.wait(remaining) }
        guard try record.key.accepts(pin) else {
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
        return record.profiles
    }

    func addProfile(to unlocked: [UUID]) throws -> [UUID] {
        guard var record = try read(), record.profiles == unlocked else { throw Failure.unavailable }
        record.profiles.append(UUID())
        try write(record)
        return record.profiles
    }

    func changePIN(_ pin: String, for unlocked: [UUID]) throws {
        guard PrivateWebPolicy.validPIN(pin), var record = try read(), record.profiles == unlocked else {
            throw Failure.unavailable
        }
        record.key = try AccessKey(pin)
        try write(record)
    }

    #if DEBUG && targetEnvironment(simulator)
    func eraseTestRecord() {
        guard service.hasPrefix("studio.n3mo.Pagefin.vaultTests.") else { return }
        SecItemDelete(query as CFDictionary)
    }
    #endif
}

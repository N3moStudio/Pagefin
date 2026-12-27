import CommonCrypto
import Foundation
import Security

struct Folder: Codable, Identifiable, Equatable {
    let id: UUID
    var name: String
}

struct LibraryIndex: Codable {
    var folders: [Folder] = []
    var membership: [UUID: UUID] = [:]
    var keys: [UUID: AccessKey] = [:]
    var order: [UUID] = []
}

// App-level access gate. Export encryption is a separate option in PDFOptions.
struct AccessKey: Codable, Sendable, Equatable {
    private let salt: Data
    private let value: Data
    init(_ password: String) throws {
        guard (8...256).contains(password.utf8.count) else { throw ScannerError.invalidPassword }
        var bytes = [UInt8](repeating: 0, count: 16)
        guard SecRandomCopyBytes(kSecRandomDefault, 16, &bytes) == errSecSuccess else { throw ScannerError.storage }
        salt = Data(bytes)
        value = try Self.derive(password, salt: bytes)
    }
    func accepts(_ password: String) throws -> Bool {
        guard salt.count == 16, value.count == 32, password.utf8.count <= 256 else { return false }
        let check = try Self.derive(password, salt: Array(salt))
        var difference: UInt8 = 0
        for (x, y) in zip(check, value) { difference |= x ^ y }
        return difference == 0
    }
    private static func derive(_ password: String, salt: [UInt8]) throws -> Data {
        var key = [UInt8](repeating: 0, count: 32)
        let status = password.withCString { pointer in
            CCKeyDerivationPBKDF(
                CCPBKDFAlgorithm(kCCPBKDF2), pointer, password.utf8.count, salt, salt.count,
                CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600000, &key, 32)
        }
        guard status == kCCSuccess else { throw ScannerError.storage }
        return Data(key)
    }
}

extension Archive {
    private var indexURL: URL { folder.appendingPathComponent("folders.json") }
    func loadIndex() throws -> LibraryIndex {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return LibraryIndex() }
        return try JSONDecoder().decode(LibraryIndex.self, from: Data(contentsOf: indexURL))
    }
    func storeIndex(_ index: LibraryIndex) throws {
        try JSONEncoder().encode(index).write(to: indexURL, options: [.atomic, .completeFileProtection])
    }
}

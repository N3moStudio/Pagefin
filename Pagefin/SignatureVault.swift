import LocalAuthentication
import Security
import SwiftUI

struct SavedSignature: Identifiable, Codable, Sendable {
    var id = UUID()
    var name: String
    var strokes: [[CGPoint]]
}

/// Strokes live in one biometric keychain record. No serialized signature
/// or preview is written to preferences, diagnostics or the document library.
actor SignatureVault {
    static let shared = SignatureVault()
    enum Failure: LocalizedError {
        case unavailable, storage, limit
        var errorDescription: String? {
            switch self {
            case .unavailable: "Set up Face ID or Touch ID to use saved signatures. You can still sign once."
            case .storage: "The protected signatures couldn’t be opened or saved."
            case .limit: "Delete a saved signature or draw a shorter one."
            }
        }
    }
    enum Operation: Sendable {
        case unlock
        case save(SavedSignature)
        case remove(UUID)
    }

    func perform(_ operation: Operation) async throws -> [SavedSignature] {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            throw Failure.unavailable
        }
        defer { context.invalidate() }
        guard
            try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: "Unlock your saved Pagefin signatures.")
        else { throw Failure.unavailable }
        return try access(operation, context: context)
    }

    private func access(_ operation: Operation, context: LAContext) throws -> [SavedSignature] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "studio.n3mo.Pagefin.signatures",
            kSecAttrAccount as String: "local",
            kSecUseAuthenticationContext as String: context,
        ]
        var lookup = query
        lookup[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(lookup as CFDictionary, &value)
        var items = [SavedSignature]()
        if status == errSecSuccess, let bytes = value as? Data {
            items = try PropertyListDecoder().decode([SavedSignature].self, from: bytes)
        } else if status != errSecItemNotFound {
            throw Failure.storage
        }
        switch operation {
        case .unlock: return items
        case .save(let item):
            guard !item.strokes.isEmpty, items.count < 12 else { throw Failure.limit }
            items.append(item)
        case .remove(let id):
            guard items.contains(where: { $0.id == id }) else { throw Failure.storage }
            items.removeAll { $0.id == id }
        }
        if items.isEmpty {
            guard SecItemDelete(query as CFDictionary) == errSecSuccess else { throw Failure.storage }
            return []
        }
        let data = try PropertyListEncoder().encode(items)
        guard data.count <= 500_000 else { throw Failure.limit }
        if status == errSecItemNotFound {
            guard
                let access = SecAccessControlCreateWithFlags(
                    nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly,
                    .biometryCurrentSet, nil)
            else { throw Failure.unavailable }
            var addition = query
            addition[kSecAttrAccessControl as String] = access
            addition[kSecValueData as String] = data
            guard SecItemAdd(addition as CFDictionary, nil) == errSecSuccess else { throw Failure.storage }
        } else {
            let changes = [kSecValueData as String: data]
            guard SecItemUpdate(query as CFDictionary, changes as CFDictionary) == errSecSuccess else {
                throw Failure.storage
            }
        }
        return items
    }
}

struct SignaturePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State var items: [SavedSignature]
    let choose: (SavedSignature) -> Void
    @State private var removal: SavedSignature?
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                if items.isEmpty { Text("No saved signatures on this iPhone.") }
                ForEach(items) { item in
                    Button {
                        choose(item)
                        dismiss()
                    } label: {
                        HStack {
                            Canvas { context, size in
                                context.withCGContext {
                                    Ink(strokes: item.strokes).draw(in: $0, rect: CGRect(origin: .zero, size: size))
                                }
                            }.frame(width: 96, height: 32).padding(4).background(.white, in: .rect(cornerRadius: 8))
                            Text(item.name)
                        }
                    }.swipeActions { Button("Delete", role: .destructive) { removal = item } }
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.navigationTitle("Saved signatures").navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
                .confirmationDialog(
                    "Delete this saved signature?",
                    isPresented: Binding(get: { removal != nil }, set: { if !$0 { removal = nil } }),
                    titleVisibility: .visible, presenting: removal
                ) { item in
                    Button("Delete signature", role: .destructive) {
                        Task {
                            do { items = try await SignatureVault.shared.perform(.remove(item.id)) } catch {
                                self.error = error.localizedDescription
                            }
                        }
                    }
                }
        }.privacySensitive().onChange(of: phase) { _, value in
            if value == .background {
                items = []
                dismiss()
            }
        }
    }
}

import SwiftUI

struct PrivateAccountSettings: View {
    let fallback: String
    let canRemove: Bool
    @State var name: String
    let cancel: () -> Void
    let save: (String) async throws -> Void
    let retire: (Bool) async throws -> Void

    @Environment(\.look) private var look
    @State private var decision: Decision?
    @State private var busy = false
    @State private var failure: String?

    private enum Decision: String, Identifiable {
        case clear = "Clear sign-in"
        case remove = "Remove account"
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(fallback, text: $name)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .onChange(of: name) { name = String(name.prefix(28)) }
                        .accessibilityIdentifier("privateAccountName")
                } header: {
                    Text("Name on this iPhone")
                } footer: {
                    Text("Only Pagefin uses this label. Leave it blank to show \(fallback).")
                }
                Section {
                    Button("Clear sign-in", systemImage: "person.crop.circle.badge.minus") { decision = .clear }
                    if canRemove {
                        Button("Remove account", systemImage: "trash", role: .destructive) { decision = .remove }
                    }
                } footer: {
                    Text("Clearing signs this profile out on this iPhone. Other profiles keep their sign-ins.")
                }
                if let failure {
                    Section { Label(failure, systemImage: "exclamationmark.triangle") }
                }
            }
            .scrollContentBackground(.hidden).background(look.background)
            .navigationTitle("Edit account").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { perform { try await save(name) } }
                        .accessibilityIdentifier("savePrivateName")
                }
            }
            .disabled(busy)
            .alert(item: $decision) { choice in
                let message =
                    choice == .remove
                    ? "Remove the local name, view settings and sign-in from Pagefin? This leaves the Instagram account itself intact."
                    : "Clear website data for this account and return to Library? Its local name and view settings will stay."
                return Alert(
                    title: Text(choice.rawValue + "?"), message: Text(message),
                    primaryButton: .destructive(Text(choice.rawValue)) {
                        perform { try await retire(choice == .remove) }
                    }, secondaryButton: .cancel())
            }
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do { try await operation() } catch { failure = error.localizedDescription }
        }
    }
}

import Foundation
import LocalAuthentication

/// A fresh Face ID challenge for each attempt. Only the enrollment state goes
/// to the Keychain. It is checked again after successful authentication.
@MainActor
final class PrivateFaceID {
    /// A stored enrollment hash is not proof that a Face ID challenge succeeded.
    struct Verification: Sendable {
        let state: Data
        fileprivate init(_ state: Data) { self.state = state }

        #if DEBUG && targetEnvironment(simulator)
        static func simulated(_ state: Data) -> Self { Self(state) }
        #endif
    }

    enum Purpose { case enable, automatic, retry }
    enum Failure: LocalizedError {
        case unavailable, incomplete, changed

        var errorDescription: String? {
            switch self {
            case .unavailable: "Face ID is unavailable. Enter your Pagefin PIN."
            case .incomplete: "Face ID didn’t finish. Enter your PIN or try again."
            case .changed: "Face ID has changed. Use your PIN and set up Face ID again."
            }
        }
    }

    private var context: LAContext?

    #if DEBUG && targetEnvironment(simulator)
    private var fixture: Bool {
        let args = ProcessInfo.processInfo.arguments
        return ["-UITesting", "-PrivateWebFixture", "-PrivateFaceIDFixture"].allSatisfy(args.contains)
            && ProcessInfo.processInfo.environment["PagefinTestKey"]?.isEmpty == false
    }
    #endif

    var available: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if fixture { return true }
        #endif
        let check = LAContext()
        defer { check.invalidate() }
        return check.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
            && check.biometryType == .faceID
    }

    func cancel() {
        context?.invalidate()
        context = nil
    }

    func authenticate(_ purpose: Purpose) async throws -> Verification {
        #if DEBUG && targetEnvironment(simulator)
        if fixture {
            guard purpose != .automatic else { throw CancellationError() }
            return Verification(Data("simulator-enrollment".utf8))
        }
        #endif
        let check = LAContext()
        guard context == nil, check.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil),
            check.biometryType == .faceID
        else { throw Failure.unavailable }
        context = check
        defer {
            check.invalidate()
            if context === check { context = nil }
        }
        check.localizedFallbackTitle = ""
        if purpose != .enable { check.localizedCancelTitle = "Use PIN" }
        let reason = purpose == .enable ? "Turn on Face ID for Private Web." : "Unlock Private Web in Pagefin."
        do {
            guard try await check.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason),
                context === check, let state = check.domainState.biometry.stateHash, !state.isEmpty
            else { throw Failure.unavailable }
            return Verification(state)
        } catch let error as LAError {
            switch error.code {
            case .userFallback, .userCancel, .appCancel, .systemCancel: throw CancellationError()
            case .biometryLockout, .biometryNotEnrolled, .biometryNotAvailable: throw Failure.unavailable
            default: throw Failure.incomplete
            }
        }
    }
}

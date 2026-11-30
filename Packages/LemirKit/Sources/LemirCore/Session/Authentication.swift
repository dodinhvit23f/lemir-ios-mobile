import Foundation

/// Outcome of the password step. `otpToken` lives for three minutes.
public struct SignInChallenge: Equatable, Sendable {
    public var otpToken: String
    public var requiresEnrollment: Bool

    public init(otpToken: String, requiresEnrollment: Bool) {
        self.otpToken = otpToken
        self.requiresEnrollment = requiresEnrollment
    }
}

public protocol AuthRepository: Sendable {
    func signIn(username: String, password: String) async throws -> SignInChallenge
    /// An `otpauth://` URI to show as a QR code or open in an authenticator app.
    func enrollmentURI(otpToken: String) async throws -> String
    func confirmEnrollment(otp: String, otpToken: String) async throws
    func completeSignIn(otp: String, otpToken: String) async throws -> SessionIdentity
    func resetPassword(username: String, newPassword: String, otp: String) async throws
    /// The stored session, or nil when there is none or the server rejected it.
    /// Being offline must not discard a stored session.
    func restoreSession() async throws -> SessionIdentity?
    func signOut() async
    /// Emits when the server definitively ends the session.
    func sessionExpirations() async -> AsyncStream<Void>
}

public enum PasswordIssue: Equatable, Sendable {
    case required
    case tooShort(minimum: Int)
    case tooLong(maximum: Int)
    case mustStartUppercase
    case needsLowercase
    case needsDigit
    case needsSymbol
    case mismatch
}

public enum PasswordPolicy {
    public static let minimumLength = 8
    public static let maximumLength = 16

    /// The rule for a password a user chooses for themselves.
    public static func validate(_ password: String, confirmation: String) -> PasswordIssue? {
        if password.isEmpty { return .required }
        if password.count < minimumLength { return .tooShort(minimum: minimumLength) }
        if password.count > maximumLength { return .tooLong(maximum: maximumLength) }
        if password.first?.isUppercase != true { return .mustStartUppercase }
        if !password.contains(where: \.isLowercase) { return .needsLowercase }
        if !password.contains(where: \.isNumber) { return .needsDigit }
        if !password.contains(where: { !$0.isLetter && !$0.isNumber && !$0.isWhitespace }) {
            return .needsSymbol
        }
        if password != confirmation { return .mismatch }
        return nil
    }

    /// The looser rule for initial and reset passwords an administrator sets.
    public static func validateAssigned(_ password: String) -> PasswordIssue? {
        if password.isEmpty { return .required }
        if password.count < minimumLength { return .tooShort(minimum: minimumLength) }
        return nil
    }
}

public enum OneTimeCode {
    public static let length = 6

    /// Keeps only digits, at most six, so pasted codes with spaces still work.
    public static func sanitize(_ input: String) -> String {
        String(input.filter { $0.isASCII && $0.isNumber }.prefix(length))
    }

    public static func isComplete(_ code: String) -> Bool {
        code.count == length && sanitize(code) == code
    }
}

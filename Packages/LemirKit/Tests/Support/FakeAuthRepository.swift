import LemirCore

/// Scriptable sign-in backend for model tests.
public actor FakeAuthRepository: AuthRepository {
    public var challenge = SignInChallenge(otpToken: "otp", requiresEnrollment: false)
    public var identity = SessionIdentity(username: "lan", roles: [.sale], tenant: "lemir_de_fleur")
    public var failure: AppError?
    public private(set) var calls: [String] = []

    private var expiry: AsyncStream<Void>.Continuation?

    public init() {}

    public func set(challenge: SignInChallenge) { self.challenge = challenge }
    public func set(failure: AppError?) { self.failure = failure }
    public func expire() { expiry?.yield() }

    private func record(_ call: String) throws {
        calls.append(call)
        if let failure { throw failure }
    }

    public func signIn(username: String, password: String) async throws -> SignInChallenge {
        try record("signIn \(username)")
        return challenge
    }

    public func enrollmentURI(otpToken: String) async throws -> String {
        try record("enrollmentURI")
        return "otpauth://totp/Lemir:lan?secret=ABC"
    }

    public func confirmEnrollment(otp: String, otpToken: String) async throws {
        try record("confirmEnrollment \(otp)")
    }

    public func completeSignIn(otp: String, otpToken: String) async throws -> SessionIdentity {
        try record("completeSignIn \(otp)")
        return identity
    }

    public func resetPassword(username: String, newPassword: String, otp: String) async throws {
        try record("resetPassword \(username)")
    }

    public func restoreSession() async throws -> SessionIdentity? {
        try record("restore")
        return identity
    }

    public func signOut() async { calls.append("signOut") }

    public func sessionExpirations() async -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        expiry = continuation
        return stream
    }
}

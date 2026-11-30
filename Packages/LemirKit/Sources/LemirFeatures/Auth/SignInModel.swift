import Foundation
import LemirCore
import Observation

public enum SignInIssue: Equatable, Sendable {
    case missingUsername
    case missingPassword
    case passwordTooShort(minimum: Int)
    case incompleteCode
    case wrongCode
    case challengeExpired
    case tooManyAttempts
    case failure(AppError)
}

/// Password, then either authenticator enrolment (first time) or a one-time code.
@MainActor @Observable
public final class SignInModel {
    public enum Step: Equatable {
        case credentials
        /// Shows the `otpauth://` URI and asks for the first code.
        case enrollment(uri: String)
        case code
    }

    public static let minimumPasswordLength = 7
    static let challengeLifetime: TimeInterval = 180

    public var username = ""
    public var password = ""
    public var code = "" {
        didSet {
            let clean = OneTimeCode.sanitize(code)
            if clean != code { code = clean }
        }
    }
    public private(set) var step: Step = .credentials
    public private(set) var isWorking = false
    public var issue: SignInIssue?
    /// Set after enrolment, when the user has to sign in once more.
    public private(set) var didEnroll = false

    private var otpToken: String?
    private var challengeDate = Date.distantPast

    private let auth: any AuthRepository
    private let now: @Sendable () -> Date
    private let onSignedIn: (SessionIdentity) -> Void

    public init(
        auth: any AuthRepository,
        now: @escaping @Sendable () -> Date = { Date() },
        onSignedIn: @escaping (SessionIdentity) -> Void
    ) {
        self.auth = auth
        self.now = now
        self.onSignedIn = onSignedIn
    }

    public func submitCredentials() async {
        guard !isWorking else { return }
        let name = username.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { issue = .missingUsername; return }
        if password.isEmpty { issue = .missingPassword; return }
        if password.count < Self.minimumPasswordLength {
            issue = .passwordTooShort(minimum: Self.minimumPasswordLength)
            return
        }
        await work {
            let challenge = try await auth.signIn(username: name, password: password)
            otpToken = challenge.otpToken
            challengeDate = now()
            code = ""
            didEnroll = false
            if challenge.requiresEnrollment {
                step = .enrollment(uri: try await auth.enrollmentURI(otpToken: challenge.otpToken))
            } else {
                step = .code
            }
        }
    }

    public func submitCode() async {
        guard !isWorking, step != .credentials else { return }
        guard OneTimeCode.isComplete(code) else { issue = .incompleteCode; return }
        guard let otpToken, now().timeIntervalSince(challengeDate) < Self.challengeLifetime else {
            restart(with: .challengeExpired)
            return
        }
        let enrolling = step != .code
        await work {
            if enrolling {
                try await auth.confirmEnrollment(otp: code, otpToken: otpToken)
                restart(with: nil)
                didEnroll = true
            } else {
                let identity = try await auth.completeSignIn(otp: code, otpToken: otpToken)
                password = ""
                restart(with: nil)
                onSignedIn(identity)
            }
        }
    }

    public func back() {
        restart(with: nil)
    }

    private func restart(with issue: SignInIssue?) {
        step = .credentials
        otpToken = nil
        code = ""
        self.issue = issue
    }

    private func work(_ operation: () async throws -> Void) async {
        isWorking = true
        issue = nil
        defer { isWorking = false }
        do {
            try await operation()
        } catch {
            handle(AppError(error))
        }
    }

    private func handle(_ error: AppError) {
        guard error != .cancelled else { return }
        if error.has("ERROR_AUTH_027") {
            restart(with: .tooManyAttempts)
        } else if step == .credentials {
            issue = .failure(error)
        } else if error.has("ERROR_AUTH_004") || error.has("ERROR_AUTH_015") {
            // The login endpoint reports a wrong code with the token error.
            code = ""
            issue = .wrongCode
        } else if error == .unauthorized {
            restart(with: .challengeExpired)
        } else {
            issue = .failure(error)
        }
    }
}

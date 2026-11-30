import LemirCore
import Observation

public enum ForgotPasswordIssue: Equatable, Sendable {
    case missingUsername
    case password(PasswordIssue)
    case incompleteCode
    case wrongCode
    case failure(AppError)
}

/// Sets a new password, proven by the account's authenticator code.
/// Attempt limits are enforced by the server.
@MainActor @Observable
public final class ForgotPasswordModel {
    public enum Step: Equatable {
        case form, code, done
    }

    public var username = ""
    public var password = ""
    public var confirmation = ""
    public var code = "" {
        didSet {
            let clean = OneTimeCode.sanitize(code)
            if clean != code { code = clean }
        }
    }
    public private(set) var step: Step = .form
    public private(set) var isWorking = false
    public var issue: ForgotPasswordIssue?

    private let auth: any AuthRepository

    public init(auth: any AuthRepository) {
        self.auth = auth
    }

    public func submitForm() {
        if username.trimmingCharacters(in: .whitespaces).isEmpty {
            issue = .missingUsername
        } else if let problem = PasswordPolicy.validate(password, confirmation: confirmation) {
            issue = .password(problem)
        } else {
            issue = nil
            code = ""
            step = .code
        }
    }

    public func backToForm() {
        step = .form
        issue = nil
    }

    public func submitCode() async {
        guard !isWorking, step == .code else { return }
        guard OneTimeCode.isComplete(code) else { issue = .incompleteCode; return }
        isWorking = true
        issue = nil
        defer { isWorking = false }
        do {
            try await auth.resetPassword(
                username: username.trimmingCharacters(in: .whitespaces),
                newPassword: password,
                otp: code
            )
            password = ""
            confirmation = ""
            step = .done
        } catch {
            let failure = AppError(error)
            if failure.has("ERROR_AUTH_015") {
                code = ""
                issue = .wrongCode
            } else if failure != .cancelled {
                issue = .failure(failure)
            }
        }
    }
}

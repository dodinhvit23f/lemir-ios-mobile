import LemirCore
import Observation

@MainActor @Observable
public final class SessionModel {
    public enum State: Equatable {
        case restoring
        case signedOut(expired: Bool)
        case signedIn(SessionIdentity)
    }

    public private(set) var state: State = .restoring

    private let auth: any AuthRepository

    public init(auth: any AuthRepository) {
        self.auth = auth
    }

    /// Restores the stored session, then watches for the server ending it.
    /// Runs until cancelled; call it from the root view's task.
    public func start() async {
        // Subscribe first so an expiry during restore is not missed.
        let expirations = await auth.sessionExpirations()
        if state == .restoring {
            let identity = try? await auth.restoreSession()
            if state == .restoring {
                state = identity.map(State.signedIn) ?? .signedOut(expired: false)
            }
        }
        for await _ in expirations {
            if case .signedIn = state {
                state = .signedOut(expired: true)
            }
        }
    }

    public func didSignIn(_ identity: SessionIdentity) {
        state = .signedIn(identity)
    }

    public func signOut() async {
        await auth.signOut()
        state = .signedOut(expired: false)
    }
}

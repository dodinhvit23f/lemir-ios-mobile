import Foundation
import LemirCore

private let basePath = "/authentication/v1"

private struct TokenDTO: Decodable {
    var accessToken: String?
    var refreshToken: String?
    var roles: [String]?
    var otpToken: String?
    var requiredGenerateOTP: Bool?

    var pair: TokenPair? {
        guard let accessToken, let refreshToken else { return nil }
        return TokenPair(accessToken: accessToken, refreshToken: refreshToken)
    }
}

private struct IdentityDTO: Decodable {
    var username: String?
    var authorities: [String]?
    var tenant: String?
}

public struct RemoteAuthRepository: AuthRepository {
    private let client: APIClient
    private let session: AuthSession

    public init(client: APIClient, session: AuthSession) {
        self.client = client
        self.session = session
    }

    /// Builds the refresh call used by `AuthSession`.
    public static func refresher(sender: RequestSender) -> AuthSession.Refresher {
        { refreshToken in
            let request = try APIRequest(.post, .auth, "\(basePath)/refresh/token", authorization: .bearer(refreshToken))
                .json(["refreshToken": refreshToken])
            let data = try await sender.send(request, token: refreshToken)
            guard let envelope = try? JSONDecoder().decode(Envelope<TokenDTO>.self, from: data),
                  let pair = envelope.data?.pair
            else { throw AppError.invalidResponse }
            return pair
        }
    }

    public func signIn(username: String, password: String) async throws -> SignInChallenge {
        let request = try APIRequest(.post, .auth, "\(basePath)/login", authorization: .none)
            .json(["username": username, "password": password])
        let dto: TokenDTO = try await client.value(request)
        guard let otpToken = dto.otpToken else { throw AppError.invalidResponse }
        return SignInChallenge(otpToken: otpToken, requiresEnrollment: dto.requiredGenerateOTP ?? false)
    }

    public func enrollmentURI(otpToken: String) async throws -> String {
        let request = try APIRequest(.post, .auth, "\(basePath)/otp/generate", authorization: .bearer(otpToken))
            .json([String: String]())
        return try await client.value(request)
    }

    public func confirmEnrollment(otp: String, otpToken: String) async throws {
        let request = try APIRequest(.post, .auth, "\(basePath)/otp/verify", authorization: .bearer(otpToken))
            .json(["otp": otp])
        try await client.command(request)
    }

    public func completeSignIn(otp: String, otpToken: String) async throws -> SessionIdentity {
        let request = try APIRequest(.post, .auth, "\(basePath)/otp/login", authorization: .bearer(otpToken))
            .json(["otp": otp])
        let dto: TokenDTO = try await client.value(request)
        guard let pair = dto.pair else { throw AppError.invalidResponse }
        // The server's own view of the user name: order writes are rejected unless
        // `saleAccount` and `editor` match it exactly.
        let identity = try await verify(authorization: .bearer(pair.accessToken), fallbackRoles: dto.roles ?? [])
        try await session.adopt(StoredSession(tokens: pair, identity: identity))
        return identity
    }

    public func resetPassword(username: String, newPassword: String, otp: String) async throws {
        let request = try APIRequest(.post, .auth, "\(basePath)/password/forgot", authorization: .none)
            .json(["username": username, "password": newPassword, "otp": otp])
        try await client.command(request)
    }

    public func restoreSession() async throws -> SessionIdentity? {
        guard let stored = await session.stored else { return nil }
        do {
            let identity = try await verify(
                authorization: .session,
                fallbackRoles: stored.identity.roles.map(\.rawValue)
            )
            await session.update(identity: identity)
            return identity
        } catch AppError.unauthorized {
            await session.end()
            return nil
        } catch AppError.cancelled {
            throw AppError.cancelled
        } catch {
            // Unreachable or failing server: keep the user signed in.
            return stored.identity
        }
    }

    public func signOut() async {
        // Best effort: the local session is removed even if the server is unreachable.
        if let token = try? await session.accessToken() {
            let request = APIRequest(.post, .auth, "\(basePath)/logout", authorization: .bearer(token))
            _ = try? await client.command(request)
        }
        await session.end()
    }

    public func sessionExpirations() async -> AsyncStream<Void> {
        await session.expirations()
    }

    private func verify(authorization: Authorization, fallbackRoles: [String]) async throws -> SessionIdentity {
        let request = APIRequest(.get, .auth, "\(basePath)/verify/token", authorization: authorization)
        let dto: IdentityDTO = try await client.value(request)
        guard let username = dto.username else { throw AppError.invalidResponse }
        var roles = Set((dto.authorities ?? []).compactMap(Role.init(wire:)))
        if roles.isEmpty {
            roles = Set(fallbackRoles.compactMap(Role.init(wire:)))
        }
        return SessionIdentity(username: username, roles: roles, tenant: dto.tenant ?? "")
    }
}

import Foundation
import LemirCore

public struct TokenPair: Codable, Equatable, Sendable {
    public var accessToken: String
    public var refreshToken: String

    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}

public struct StoredSession: Codable, Equatable, Sendable {
    public var tokens: TokenPair
    public var identity: SessionIdentity

    public init(tokens: TokenPair, identity: SessionIdentity) {
        self.tokens = tokens
        self.identity = identity
    }
}

/// Secure persistence for the session. The app stores it in the Keychain.
public protocol TokenStore: Sendable {
    func load() -> StoredSession?
    func save(_ session: StoredSession) throws
    func clear()
}

public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: StoredSession?

    public init(_ value: StoredSession? = nil) {
        self.value = value
    }

    public func load() -> StoredSession? { lock.withLock { value } }
    public func save(_ session: StoredSession) throws { lock.withLock { value = session } }
    public func clear() { lock.withLock { value = nil } }
}

/// Owns the tokens. The server rotates refresh tokens and blacklists the old one,
/// so at most one refresh may run at a time.
public actor AuthSession {
    public typealias Refresher = @Sendable (_ refreshToken: String) async throws -> TokenPair

    private let store: any TokenStore
    private let refresher: Refresher
    private var current: StoredSession?
    /// Bumped on every sign-in and sign-out so a late refresh cannot revive an old session.
    private var generation = 0
    private var pendingRefresh: Task<String, any Error>?
    private var observers: [UUID: AsyncStream<Void>.Continuation] = [:]

    public init(store: any TokenStore, refresher: @escaping Refresher) {
        self.store = store
        self.refresher = refresher
        self.current = store.load()
    }

    public var stored: StoredSession? { current }

    public func accessToken() throws -> String {
        guard let current else { throw AppError.unauthorized }
        return current.tokens.accessToken
    }

    public func adopt(_ session: StoredSession) throws {
        try store.save(session)
        generation += 1
        pendingRefresh = nil
        current = session
    }

    public func update(identity: SessionIdentity) {
        guard var session = current else { return }
        session.identity = identity
        current = session
        try? store.save(session)
    }

    /// Returns a usable token after `stale` was refused.
    public func refresh(rejecting stale: String) async throws -> String {
        guard let session = current else { throw AppError.unauthorized }
        // Someone else already renewed it.
        if session.tokens.accessToken != stale { return session.tokens.accessToken }
        if let pendingRefresh { return try await pendingRefresh.value }

        let started = generation
        let refreshToken = session.tokens.refreshToken
        // A separate task so that cancelling one caller cannot lose the new token pair.
        let task = Task { () async throws -> String in
            do {
                let pair = try await refresher(refreshToken)
                return try finishRefresh(pair, startedIn: started)
            } catch {
                throw failRefresh(error, startedIn: started)
            }
        }
        pendingRefresh = task
        return try await task.value
    }

    private func finishRefresh(_ pair: TokenPair, startedIn started: Int) throws -> String {
        guard started == generation, var session = current else { throw AppError.unauthorized }
        pendingRefresh = nil
        session.tokens = pair
        current = session
        // Keep working in memory even if the Keychain write fails.
        try? store.save(session)
        return pair.accessToken
    }

    private func failRefresh(_ error: any Error, startedIn started: Int) -> AppError {
        let failure = AppError(error)
        guard started == generation else { return .unauthorized }
        pendingRefresh = nil
        guard Self.isDefinitive(failure) else { return failure }
        expire()
        return .unauthorized
    }

    /// Only an explicit refusal ends the session; being offline or a server fault does not.
    private static func isDefinitive(_ error: AppError) -> Bool {
        if error == .unauthorized || error == .forbidden { return true }
        let refusals = ["ERROR_AUTH_004", "ERROR_AUTH_005", "ERROR_AUTH_009", "ERROR_AUTH_010", "token_invalid"]
        return refusals.contains { error.has($0) }
    }

    /// Signs out locally.
    public func end() {
        generation += 1
        pendingRefresh = nil
        current = nil
        store.clear()
    }

    /// Ends the session because the server refused it, and tells observers.
    public func expire() {
        guard current != nil else { return }
        end()
        for observer in observers.values {
            observer.yield()
        }
    }

    public func expire(ifCurrent token: String) {
        if current?.tokens.accessToken == token { expire() }
    }

    public func expirations() -> AsyncStream<Void> {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self)
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return stream
    }

    private func removeObserver(_ id: UUID) {
        observers[id] = nil
    }
}

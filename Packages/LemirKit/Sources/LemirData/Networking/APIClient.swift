import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore

/// Sends one request and turns non-success responses into `AppError`.
/// Knows nothing about sessions, so token refresh can use it too.
public struct RequestSender: Sendable {
    public let configuration: ServerConfiguration
    private let transport: any HTTPTransport

    public init(configuration: ServerConfiguration, transport: any HTTPTransport) {
        self.configuration = configuration
        self.transport = transport
    }

    public func send(_ request: APIRequest, token: String?) async throws -> Data {
        let urlRequest = try request.urlRequest(configuration: configuration, token: token)
        let (data, response) = try await transport.send(urlRequest)
        guard (200..<300).contains(response.statusCode) else {
            throw ErrorMapping.error(status: response.statusCode, body: data)
        }
        return data
    }
}

/// The single path to both backends. Handles authorization, one transparent
/// refresh-and-retry, and the response envelope.
public struct APIClient: Sendable {
    private let sender: RequestSender
    private let session: AuthSession

    public init(sender: RequestSender, session: AuthSession) {
        self.sender = sender
        self.session = session
    }

    public var configuration: ServerConfiguration { sender.configuration }

    /// The raw body of a successful response.
    public func body(_ request: APIRequest) async throws -> Data {
        switch request.authorization {
        case .none:
            return try await sender.send(request, token: nil)
        case let .bearer(token):
            return try await sender.send(request, token: token)
        case .session:
            let token = try await session.accessToken()
            do {
                return try await sender.send(request, token: token)
            } catch let error as AppError where Self.rejectsToken(error) {
                // Safe for writes too: the server refused the request before acting on it.
                let renewed = try await session.refresh(rejecting: token)
                do {
                    return try await sender.send(request, token: renewed)
                } catch let error as AppError where Self.rejectsToken(error) {
                    await session.expire(ifCurrent: renewed)
                    throw AppError.unauthorized
                }
            }
        }
    }

    /// `data` from the envelope; throws when the server sent none.
    public func value<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) async throws -> T {
        guard let value: T = try await optionalValue(request) else { throw AppError.invalidResponse }
        return value
    }

    public func optionalValue<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) async throws -> T? {
        let envelope: Envelope<T> = try await envelope(request)
        return envelope.data
    }

    /// A list in `data`. The server omits empty arrays altogether.
    public func list<T: Decodable>(_ request: APIRequest, of type: T.Type = T.self) async throws -> [T] {
        try await optionalValue(request, as: [T].self) ?? []
    }

    /// A write whose only interesting result is that it succeeded.
    @discardableResult
    public func command(_ request: APIRequest) async throws -> CommandReceipt {
        let data = try await body(request)
        guard !data.isEmpty else { return CommandReceipt(traceID: "") }
        let envelope: Envelope<IgnoredPayload> = try Self.decode(data)
        try Self.check(envelope.errorCodes)
        return CommandReceipt(traceID: envelope.traceId ?? "")
    }

    /// For the few endpoints that return an object without the envelope.
    public func bare<T: Decodable>(_ request: APIRequest, as type: T.Type = T.self) async throws -> T {
        try Self.decode(try await body(request))
    }

    private func envelope<T: Decodable>(_ request: APIRequest) async throws -> Envelope<T> {
        let envelope: Envelope<T> = try Self.decode(try await body(request))
        try Self.check(envelope.errorCodes)
        return envelope
    }

    private static func check(_ codes: [String]?) throws {
        if let codes, !codes.isEmpty {
            throw AppError.rejected(codes: codes, fields: [:])
        }
    }

    private static func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw AppError.invalidResponse
        }
    }

    private static func rejectsToken(_ error: AppError) -> Bool {
        error == .unauthorized || error.has("ERROR_AUTH_004")
    }
}

private struct IgnoredPayload: Decodable {
    init(from decoder: any Decoder) throws {}
}

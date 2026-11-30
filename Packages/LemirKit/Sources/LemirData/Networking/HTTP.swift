import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore

public protocol HTTPTransport: Sendable {
    /// Throws `AppError.offline` when the request never left the device,
    /// `AppError.outcomeUnknown` when it may have reached the server.
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw AppError.invalidResponse }
            return (data, http)
        } catch let error as URLError {
            throw Self.map(error, method: request.httpMethod ?? "GET")
        }
    }

    static func map(_ error: URLError, method: String) -> AppError {
        switch error.code {
        case .cancelled:
            return .cancelled
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed,
             .internationalRoamingOff, .dataNotAllowed, .secureConnectionFailed:
            return .offline
        default:
            // A read can simply be repeated; a write may already have been applied.
            return method == "GET" ? .offline : .outcomeUnknown
        }
    }
}

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case delete = "DELETE"
}

/// Which backend a request goes to.
public enum Service: Sendable {
    case api
    case auth
}

public struct ServerConfiguration: Sendable, Equatable {
    public var apiBaseURL: URL
    public var authBaseURL: URL

    public init(apiBaseURL: URL, authBaseURL: URL) {
        self.apiBaseURL = apiBaseURL
        self.authBaseURL = authBaseURL
    }

    /// Validates the two build settings, naming the one that is missing.
    public init(api: String?, auth: String?) throws {
        func url(_ text: String?, _ name: String) throws -> URL {
            guard let text, let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
                  url.scheme == "https" || url.scheme == "http", url.host != nil
            else { throw AppError.configuration(name) }
            return url
        }
        apiBaseURL = try url(api, "API_BASE_URL")
        authBaseURL = try url(auth, "AUTH_BASE_URL")
    }

    public func baseURL(_ service: Service) -> URL {
        service == .api ? apiBaseURL : authBaseURL
    }
}

public enum Authorization: Sendable, Equatable {
    /// The signed-in access token, refreshed automatically.
    case session
    case bearer(String)
    case none
}

public struct APIRequest: Sendable {
    public var service: Service
    public var method: HTTPMethod
    public var path: String
    public var query: [URLQueryItem]
    public var body: Data?
    public var contentType: String?
    public var authorization: Authorization

    public init(
        _ method: HTTPMethod,
        _ service: Service,
        _ path: String,
        query: [URLQueryItem] = [],
        authorization: Authorization = .session
    ) {
        self.method = method
        self.service = service
        self.path = path
        self.query = query
        self.authorization = authorization
    }

    public func json(_ value: some Encodable) throws -> APIRequest {
        var copy = self
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        copy.body = try encoder.encode(value)
        copy.contentType = "application/json"
        return copy
    }

    public func multipart(field: String, fileName: String, mimeType: String, data: Data,
                          boundary: String = "lemir-\(UUID().uuidString)") -> APIRequest {
        var copy = self
        var body = Data()
        body.append(Data("--\(boundary)\r\n".utf8))
        body.append(Data("Content-Disposition: form-data; name=\"\(field)\"; filename=\"\(fileName)\"\r\n".utf8))
        body.append(Data("Content-Type: \(mimeType)\r\n\r\n".utf8))
        body.append(data)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        copy.body = body
        copy.contentType = "multipart/form-data; boundary=\(boundary)"
        return copy
    }

    public func urlRequest(configuration: ServerConfiguration, token: String?) throws -> URLRequest {
        let base = configuration.baseURL(service).absoluteString
        let trimmed = base.hasSuffix("/") ? String(base.dropLast()) : base
        guard var components = URLComponents(string: trimmed + path) else {
            throw AppError.configuration("URL")
        }
        if !query.isEmpty {
            components.percentEncodedQuery = QueryEncoding.encode(query)
        }
        guard let url = components.url else { throw AppError.configuration("URL") }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let contentType {
            request.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }
}

public enum QueryEncoding {
    /// `URLComponents` leaves `+` unescaped and the server reads it as a space,
    /// which corrupts timezone offsets, so everything but unreserved
    /// characters is escaped here.
    private static let allowed = CharacterSet(
        charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~,:"
    )

    public static func encode(_ items: [URLQueryItem]) -> String {
        items.map { item in
            let name = escape(item.name)
            return item.value.map { "\(name)=\(escape($0))" } ?? name
        }
        .joined(separator: "&")
    }

    public static func escape(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: allowed) ?? text
    }
}

extension Array where Element == URLQueryItem {
    /// Appends the item unless the value is nil or empty.
    mutating func add(_ name: String, _ value: String?) {
        guard let value, !value.isEmpty else { return }
        append(URLQueryItem(name: name, value: value))
    }

    mutating func add(_ name: String, _ value: Int) {
        append(URLQueryItem(name: name, value: String(value)))
    }
}

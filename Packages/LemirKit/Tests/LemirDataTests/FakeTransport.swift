import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore
@testable import LemirData

/// Records requests and answers them from a closure.
actor FakeTransport: HTTPTransport {
    struct Reply: Sendable {
        var status = 200
        var body = "{}"
        var failure: AppError?

        static func ok(_ body: String) -> Reply { Reply(body: body) }
        static func status(_ status: Int, _ body: String = "") -> Reply { Reply(status: status, body: body) }
        static func fail(_ error: AppError) -> Reply { Reply(failure: error) }
    }

    private(set) var requests: [URLRequest] = []
    private let handler: @Sendable (URLRequest) async -> Reply

    init(_ handler: @escaping @Sendable (URLRequest) async -> Reply) {
        self.handler = handler
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        requests.append(request)
        let reply = await handler(request)
        if let failure = reply.failure { throw failure }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        return (Data(reply.body.utf8), response)
    }

    func count(path suffix: String) -> Int {
        requests.filter { $0.url!.path.hasSuffix(suffix) }.count
    }

    var lastBody: String {
        requests.last?.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

struct TestBackend {
    let transport: FakeTransport
    let store: InMemoryTokenStore
    let session: AuthSession
    let client: APIClient

    static let configuration = ServerConfiguration(
        apiBaseURL: URL(string: "https://api.example.test")!,
        authBaseURL: URL(string: "https://auth.example.test")!
    )

    static let identity = SessionIdentity(username: "lan", roles: [.sale], tenant: "lemir_de_fleur")

    init(signedIn: Bool = true, _ handler: @escaping @Sendable (URLRequest) async -> FakeTransport.Reply) {
        let transport = FakeTransport(handler)
        let stored = signedIn
            ? StoredSession(tokens: TokenPair(accessToken: "old", refreshToken: "r1"), identity: Self.identity)
            : nil
        let store = InMemoryTokenStore(stored)
        let sender = RequestSender(configuration: Self.configuration, transport: transport)
        let session = AuthSession(store: store, refresher: RemoteAuthRepository.refresher(sender: sender))
        self.transport = transport
        self.store = store
        self.session = session
        self.client = APIClient(sender: sender, session: session)
    }

    static let refreshedTokens = #"{"traceId":"t","data":{"accessToken":"new","refreshToken":"r2"}}"#
}

extension URLRequest {
    var bearer: String? { value(forHTTPHeaderField: "Authorization")?.replacingOccurrences(of: "Bearer ", with: "") }
    var isRefresh: Bool { url!.path.hasSuffix("/refresh/token") }
}

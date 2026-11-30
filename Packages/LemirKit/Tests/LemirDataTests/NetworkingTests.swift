import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import LemirCore
@testable import LemirData
import Testing

@Suite struct ErrorMappingTests {
    private func map(_ status: Int, _ body: String) -> AppError {
        ErrorMapping.error(status: status, body: Data(body.utf8))
    }

    @Test func businessBackendShapes() {
        #expect(map(400, #"{"extraMessage":{"error":"phone_duplicate"}}"#).has("phone_duplicate"))
        #expect(map(400, #"{"extraMessage":{"conflict":"record_have_been_updated"}}"#) == .conflict)
        #expect(
            map(400, #"{"errorCodes":["validation_failed"],"extraMessage":{"name":"must not be blank"}}"#)
                == .rejected(codes: ["validation_failed"], fields: ["name": "must not be blank"])
        )
        #expect(map(401, #"{"errorCodes":["token_invalid"]}"#) == .unauthorized)
        #expect(map(403, "") == .forbidden)
        #expect(map(404, #"{"extraMessage":{"error":"order_not_exist"}}"#) == .notFound(code: "order_not_exist"))
    }

    @Test func authBackendShapes() {
        #expect(map(400, #"{"errorCodes":["ERROR_AUTH_007"],"extraMessage":{"ERROR_AUTH_007":"x"}}"#).has("ERROR_AUTH_007"))
        #expect(map(404, #"{"errorCodes":["ERROR_OPT_001"]}"#) == .conflict)
        #expect(map(400, #"{"data":{"newPassword":"ERROR_AUTH_025"}}"#).has("ERROR_AUTH_025"))
        #expect(map(500, #"{"traceId":"x"}"#) == .server(status: 500))
        #expect(map(502, "<html>bad gateway</html>") == .server(status: 502))
    }
}

@Suite struct RequestTests {
    @Test func escapesPlusAndKeepsRepeatedKeys() throws {
        let request = APIRequest(.get, .auth, "/user/v1/attendances", query: [
            URLQueryItem(name: "startDate", value: "01-11-2026T00:00:00+07:00"),
            URLQueryItem(name: "statuses", value: "done"),
            URLQueryItem(name: "statuses", value: "cancel"),
            URLQueryItem(name: "search", value: "a&b c"),
        ])
        let url = try request.urlRequest(configuration: TestBackend.configuration, token: "t").url!.absoluteString
        #expect(url.contains("startDate=01-11-2026T00:00:00%2B07:00"))
        #expect(url.contains("statuses=done&statuses=cancel"))
        #expect(url.contains("search=a%26b%20c"))
        #expect(url.hasPrefix("https://auth.example.test/user/v1/attendances?"))
    }

    @Test func buildsMultipartBodies() {
        let request = APIRequest(.post, .api, "/file/v1/upload")
            .multipart(field: "file", fileName: "a.jpg", mimeType: "image/jpeg", data: Data("IMG".utf8), boundary: "B")
        let body = String(decoding: request.body!, as: UTF8.self)
        #expect(request.contentType == "multipart/form-data; boundary=B")
        #expect(body.hasPrefix("--B\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.jpg\"\r\n"))
        #expect(body.hasSuffix("IMG\r\n--B--\r\n"))
    }

    @Test func configurationNamesTheMissingSetting() {
        #expect(throws: AppError.configuration("AUTH_BASE_URL")) {
            try ServerConfiguration(api: "https://api.example.test", auth: "")
        }
    }
}

@Suite struct APIClientTests {
    @Test func omittedListsDecodeAsEmpty() async throws {
        let backend = TestBackend { _ in .ok(#"{"traceId":"t"}"#) }
        let items: [String] = try await backend.client.list(APIRequest(.get, .api, "/x"))
        #expect(items.isEmpty)
    }

    @Test func emptyBodyIsASuccessfulCommand() async throws {
        let backend = TestBackend { _ in .status(204) }
        let receipt = try await backend.client.command(APIRequest(.delete, .api, "/x"))
        #expect(receipt.traceID.isEmpty)
    }

    @Test func concurrentRejectionsRefreshOnce() async throws {
        let backend = TestBackend { request in
            if request.isRefresh {
                try? await Task.sleep(for: .milliseconds(30))
                return .ok(TestBackend.refreshedTokens)
            }
            return request.bearer == "new" ? .ok(#"{"data":"ok"}"#) : .status(401)
        }
        try await withThrowingTaskGroup(of: String.self) { group in
            for _ in 0..<12 {
                group.addTask { try await backend.client.value(APIRequest(.get, .api, "/x")) }
            }
            for try await value in group {
                #expect(value == "ok")
            }
        }
        #expect(await backend.transport.count(path: "/refresh/token") == 1)
        #expect(backend.store.load()?.tokens == TokenPair(accessToken: "new", refreshToken: "r2"))
    }

    @Test func theAuthTokenErrorAlsoTriggersARefresh() async throws {
        let backend = TestBackend { request in
            if request.isRefresh { return .ok(TestBackend.refreshedTokens) }
            return request.bearer == "new" ? .ok(#"{"data":"ok"}"#) : .status(400, #"{"errorCodes":["ERROR_AUTH_004"]}"#)
        }
        let value: String = try await backend.client.value(APIRequest(.get, .auth, "/x"))
        #expect(value == "ok")
    }

    @Test(arguments: [FakeTransport.Reply.fail(.offline), .status(503), .fail(.outcomeUnknown)])
    func anUnreachableRefreshKeepsTheSession(reply: FakeTransport.Reply) async {
        let backend = TestBackend { request in
            request.isRefresh ? reply : .status(401)
        }
        await #expect(throws: AppError.self) {
            try await backend.client.command(APIRequest(.get, .api, "/x"))
        }
        #expect(backend.store.load() != nil)
    }

    @Test func aRefusedRefreshEndsTheSessionAndNotifies() async {
        let backend = TestBackend { request in
            request.isRefresh ? .status(400, #"{"errorCodes":["ERROR_AUTH_004"]}"#) : .status(401)
        }
        var expirations = await backend.session.expirations().makeAsyncIterator()
        await #expect(throws: AppError.unauthorized) {
            try await backend.client.command(APIRequest(.get, .api, "/x"))
        }
        #expect(await expirations.next() != nil)
        #expect(backend.store.load() == nil)
    }

    @Test func signingOutDuringARefreshStaysSignedOut() async {
        let (started, signalStarted) = AsyncStream.makeStream(of: Void.self)
        let backend = TestBackend { request in
            if request.isRefresh {
                signalStarted.yield()
                try? await Task.sleep(for: .milliseconds(50))
                return .ok(TestBackend.refreshedTokens)
            }
            return .status(401)
        }
        let call = Task { try await backend.client.command(APIRequest(.get, .api, "/x")) }
        for await _ in started { break }
        await backend.session.end()
        await #expect(throws: AppError.unauthorized) { try await call.value }
        #expect(backend.store.load() == nil)
    }
}

@Suite struct AuthRepositoryTests {
    @Test func signInStoresTheServersUserName() async throws {
        let backend = TestBackend(signedIn: false) { request in
            if request.url!.path.hasSuffix("/otp/login") {
                return .ok(#"{"data":{"accessToken":"a","refreshToken":"r","roles":["SALE"]}}"#)
            }
            return .ok(#"{"data":{"username":"Lan.Nguyen","authorities":["SALE"],"tenant":"lemir_de_fleur"}}"#)
        }
        let repository = RemoteAuthRepository(client: backend.client, session: backend.session)
        let identity = try await repository.completeSignIn(otp: "123456", otpToken: "otp")
        #expect(identity == SessionIdentity(username: "Lan.Nguyen", roles: [.sale], tenant: "lemir_de_fleur"))
        #expect(backend.store.load()?.identity == identity)
        let first = await backend.transport.requests[0]
        #expect(first.bearer == "otp")
    }

    @Test func restoringOfflineKeepsTheUserSignedIn() async throws {
        let backend = TestBackend { _ in .fail(.offline) }
        let repository = RemoteAuthRepository(client: backend.client, session: backend.session)
        #expect(try await repository.restoreSession() == TestBackend.identity)
        #expect(backend.store.load() != nil)
    }

    @Test func forgotPasswordSendsTheServersPayload() async throws {
        let backend = TestBackend(signedIn: false) { _ in .ok(#"{"traceId":"t"}"#) }
        let repository = RemoteAuthRepository(client: backend.client, session: backend.session)
        try await repository.resetPassword(username: "lan", newPassword: "Abcdef1!", otp: "111222")
        let request = await backend.transport.requests[0]
        #expect(request.httpMethod == "POST")
        #expect(request.url!.path == "/authentication/v1/password/forgot")
        #expect(await backend.transport.lastBody == #"{"otp":"111222","password":"Abcdef1!","username":"lan"}"#)
    }
}

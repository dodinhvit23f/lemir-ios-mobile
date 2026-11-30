// Imports without `@testable`: compiling this file proves the app target can
// reach everything it needs to assemble the object graph.
import Foundation
import LemirCore
import LemirData
import LemirFeatures
import Testing

@MainActor @Suite struct CompositionTests {
    @Test func theAppCanBuildTheGraph() throws {
        let configuration = try ServerConfiguration(api: "https://api.example.test", auth: "http://localhost:8080")
        let sender = RequestSender(configuration: configuration, transport: URLSessionTransport())
        let session = AuthSession(
            store: InMemoryTokenStore(),
            refresher: RemoteAuthRepository.refresher(sender: sender)
        )
        let client = APIClient(sender: sender, session: session)
        let auth = RemoteAuthRepository(client: client, session: session)
        let model = SessionModel(auth: auth)
        #expect(model.state == .restoring)
        _ = SignInModel(auth: auth) { model.didSignIn($0) }
        _ = ForgotPasswordModel(auth: auth)
    }
}

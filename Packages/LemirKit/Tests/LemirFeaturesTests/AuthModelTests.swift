import Foundation
import LemirCore
import LemirFeatures
import LemirTestSupport
import Testing

@MainActor @Suite struct SignInModelTests {
    private func filledModel(
        _ auth: FakeAuthRepository,
        now: @escaping @Sendable () -> Date = { Date() },
        onSignedIn: @escaping (SessionIdentity) -> Void = { _ in }
    ) -> SignInModel {
        let model = SignInModel(auth: auth, now: now, onSignedIn: onSignedIn)
        model.username = " lan "
        model.password = "Secret1!"
        return model
    }

    @Test func passwordThenCodeSignsIn() async {
        let auth = FakeAuthRepository()
        var signedIn: SessionIdentity?
        let model = filledModel(auth, onSignedIn: { signedIn = $0 })
        await model.submitCredentials()
        #expect(model.step == .code)
        model.code = "12 34 56"
        await model.submitCode()
        #expect(signedIn?.username == "lan")
        #expect(model.password.isEmpty)
        #expect(await auth.calls == ["signIn lan", "completeSignIn 123456"])
    }

    @Test func firstSignInEnrollsThenAsksToSignInAgain() async {
        let auth = FakeAuthRepository()
        await auth.set(challenge: SignInChallenge(otpToken: "o", requiresEnrollment: true))
        let model = filledModel(auth)
        await model.submitCredentials()
        #expect(model.step == .enrollment(uri: "otpauth://totp/Lemir:lan?secret=ABC"))
        model.code = "111111"
        await model.submitCode()
        #expect(model.step == .credentials)
        #expect(model.didEnroll)
    }

    @Test func wrongCodeStaysOnTheCodeStep() async {
        let auth = FakeAuthRepository()
        let model = filledModel(auth)
        await model.submitCredentials()
        await auth.set(failure: .code("ERROR_AUTH_004"))
        model.code = "000000"
        await model.submitCode()
        #expect(model.step == .code)
        #expect(model.issue == .wrongCode)
        #expect(model.code.isEmpty)
    }

    @Test func tooManyAttemptsRestarts() async {
        let auth = FakeAuthRepository()
        let model = filledModel(auth)
        await model.submitCredentials()
        await auth.set(failure: .code("ERROR_AUTH_027"))
        model.code = "000000"
        await model.submitCode()
        #expect(model.step == .credentials)
        #expect(model.issue == .tooManyAttempts)
    }

    @Test func anExpiredChallengeRestartsWithoutCallingTheServer() async {
        let auth = FakeAuthRepository()
        let clock = TestClock()
        let model = filledModel(auth, now: { clock.now })
        await model.submitCredentials()
        clock.advance(200)
        model.code = "123456"
        await model.submitCode()
        #expect(model.issue == .challengeExpired)
        #expect(await auth.calls.count == 1)
    }

    @Test func validatesBeforeCalling() async {
        let auth = FakeAuthRepository()
        let model = SignInModel(auth: auth) { _ in }
        await model.submitCredentials()
        #expect(model.issue == .missingUsername)
        model.username = "lan"
        model.password = "123"
        await model.submitCredentials()
        #expect(model.issue == .passwordTooShort(minimum: 7))
        #expect(await auth.calls.isEmpty)
    }
}

@MainActor @Suite struct SessionModelTests {
    @Test func restoresThenReactsToExpiry() async {
        let auth = FakeAuthRepository()
        let model = SessionModel(auth: auth)
        let watcher = Task { await model.start() }
        await eventually { if case .signedIn = model.state { true } else { false } }
        await auth.expire()
        await eventually { model.state == .signedOut(expired: true) }
        watcher.cancel()
    }
}

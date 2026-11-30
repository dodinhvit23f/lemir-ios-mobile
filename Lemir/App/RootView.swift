import LemirCore
import LemirFeatures
import SwiftUI

struct RootView: View {
    let container: AppContainer
    /// Messages on the signed-out screens; each session has its own centre.
    @State var toasts = ToastCenter()

    var body: some View {
        Group {
            switch container.session.state {
            case .restoring:
                SplashView()
            case .signedOut:
                SignInView(auth: container.auth) { identity in
                    container.session.didSignIn(identity)
                }
                .toastOverlay()
                .environment(toasts)
            case let .signedIn(identity):
                SignedInView(container: container, identity: identity)
                    .id(identity.username)
            }
        }
        .task { await container.session.start() }
        .onChange(of: container.session.state) { _, state in
            guard case let .signedOut(expired) = state else { return }
            container.forgetSessionData()
            if expired {
                toasts.show(Messages.text(.unauthorized), .warning)
            }
        }
    }
}

private struct SplashView: View {
    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            Image("Logo").resizable().scaledToFit().frame(width: 72, height: 72)
            ProgressView().tint(Theme.Colors.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .screenBackground()
    }
}

private struct SignedInView: View {
    @State private var scope: SessionScope
    @Environment(\.scenePhase) private var scenePhase

    init(container: AppContainer, identity: SessionIdentity) {
        _scope = State(initialValue: SessionScope(container: container, identity: identity))
    }

    var body: some View {
        MainTabView(scope: scope)
            .toastOverlay()
            .environment(scope)
            .environment(scope.toasts)
            // The live feed runs only in the foreground; returning resynchronises.
            .task(id: scenePhase != .background) {
                guard scenePhase != .background, scope.capabilities.orderScope != nil else { return }
                await scope.hub.run()
            }
            .onChange(of: scope.hub.alert) { _, alert in
                guard let alert else { return }
                scope.toasts.show(Messages.text(alert), .brand)
                scope.hub.dismissAlert()
            }
    }
}

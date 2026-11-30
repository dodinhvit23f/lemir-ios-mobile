import LemirCore
import SwiftUI

@main
struct LemirApp: App {
    private let startup: Result<AppContainer, AppError>

    init() {
        do {
            startup = .success(try AppContainer())
        } catch {
            startup = .failure(AppError(error))
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch startup {
                case let .success(container):
                    RootView(container: container)
                case let .failure(error):
                    // A build that is missing a server address says so plainly.
                    EmptyStateView(
                        title: "Không thể khởi động",
                        message: LocalizedStringKey(Messages.text(error)),
                        systemImage: "gearshape.2"
                    )
                    .screenBackground()
                }
            }
            .tint(Theme.Colors.primary)
            .vietnamTime()
        }
    }
}

import Observation
import SwiftUI

struct Toast: Identifiable, Equatable {
    enum Kind {
        case success, error, warning, info
        /// Events raised by the app itself, such as order updates.
        case brand

        var palette: (text: Color, accent: Color) {
            switch self {
            case .success: (Theme.Colors.success.dark, Theme.Colors.success.main)
            case .error: (Theme.Colors.error.dark, Theme.Colors.error.main)
            case .warning: (Theme.Colors.warning.dark, Theme.Colors.warning.main)
            case .info: (Theme.Colors.info.dark, Theme.Colors.info.main)
            case .brand: (Theme.Colors.primaryDark, Theme.Colors.primary)
            }
        }

        var systemImage: String {
            switch self {
            case .success: "checkmark.circle.fill"
            case .error: "exclamationmark.octagon.fill"
            case .warning: "exclamationmark.triangle.fill"
            case .info: "info.circle.fill"
            case .brand: "bell.fill"
            }
        }

        var duration: Duration {
            switch self {
            case .error: .seconds(8)
            case .warning: .seconds(6)
            default: .seconds(4)
            }
        }
    }

    let id = UUID()
    var text: String
    var kind: Kind
}

/// Shows one message at a time, in order.
@MainActor @Observable
final class ToastCenter {
    private(set) var current: Toast?
    private var queue: [Toast] = []

    func show(_ text: String, _ kind: Toast.Kind = .info) {
        let toast = Toast(text: text, kind: kind)
        if current == nil {
            current = toast
        } else if current?.text != text, !queue.contains(where: { $0.text == text }) {
            queue.append(toast)
        }
    }

    func dismiss(_ id: Toast.ID) {
        guard current?.id == id else { return }
        current = queue.isEmpty ? nil : queue.removeFirst()
    }
}

private struct ToastOverlay: ViewModifier {
    @Environment(ToastCenter.self) private var center

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let toast = center.current {
                ToastView(toast: toast) { center.dismiss(toast.id) }
                    .padding(.horizontal, Theme.Spacing.xs)
                    .padding(.top, Theme.Spacing.xs)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: toast.id) {
                        do {
                            try await Task.sleep(for: toast.kind.duration)
                        } catch {
                            return
                        }
                        center.dismiss(toast.id)
                    }
            }
        }
        .animation(.easeOut(duration: 0.22), value: center.current)
    }
}

private struct ToastView: View {
    let toast: Toast
    let close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.xs) {
            Image(systemName: toast.kind.systemImage).foregroundStyle(toast.kind.palette.accent)
            Text(toast.text)
                .font(.inter(14, .medium, relativeTo: .subheadline))
                .foregroundStyle(toast.kind.palette.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: close) {
                Image(systemName: "xmark").foregroundStyle(toast.kind.palette.text)
            }
            .accessibilityLabel(Text("Đóng"))
        }
        .padding(Theme.Spacing.sm)
        .background {
            ZStack(alignment: .leading) {
                Theme.Colors.paper
                toast.kind.palette.accent.opacity(0.12)
                toast.kind.palette.accent.frame(width: 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.input))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.input).stroke(toast.kind.palette.accent.opacity(0.4))
        )
        .shadow(color: Theme.Colors.shadow.opacity(0.15), radius: 8, y: 4)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Add to the root and to every sheet, which is presented above the root.
    func toastOverlay() -> some View {
        modifier(ToastOverlay())
    }
}

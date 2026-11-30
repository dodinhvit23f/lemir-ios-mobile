import LemirCore
import LemirFeatures
import SwiftUI

// MARK: - Containers

struct CardModifier: ViewModifier {
    var padding: CGFloat = Theme.Spacing.md
    var radius: CGFloat = Theme.Radius.card

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(Theme.Colors.paper, in: RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(Theme.Colors.divider, lineWidth: 1))
            .shadow(color: Theme.Colors.shadow.opacity(0.06), radius: 4, y: 2)
    }
}

extension View {
    func card(padding: CGFloat = Theme.Spacing.md, radius: CGFloat = Theme.Radius.card) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }

    func screenBackground() -> some View {
        background(Theme.Colors.background.ignoresSafeArea())
    }
}

/// A titled card, used by forms and detail screens.
struct SectionCard<Content: View>: View {
    let title: LocalizedStringKey
    var systemImage: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xs) {
                if let systemImage {
                    Image(systemName: systemImage).foregroundStyle(Theme.Colors.primary)
                }
                Text(title).textRole(.section)
            }
            Divider().overlay(Theme.Colors.divider)
            content
        }
        .card()
    }
}

// MARK: - Buttons

struct LemirButtonStyle: ButtonStyle {
    enum Kind {
        case primary, outlined, soft, destructive
    }

    var kind: Kind = .primary
    var isSmall = false
    var fillsWidth = false

    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.inter(isSmall ? 13 : 14, .medium, relativeTo: .subheadline))
            .foregroundStyle(foreground)
            .padding(.horizontal, isSmall ? 12 : 20)
            .frame(minHeight: isSmall ? 34 : 44)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .background(background, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
            .overlay {
                if kind == .outlined {
                    RoundedRectangle(cornerRadius: Theme.Radius.button)
                        .stroke(isEnabled ? Theme.Colors.primary : Theme.Colors.textDisabled, lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }

    private var foreground: Color {
        guard isEnabled else { return Theme.Colors.textDisabled }
        return switch kind {
        case .primary, .destructive: .white
        case .outlined, .soft: Theme.Colors.primary
        }
    }

    private var background: Color {
        guard isEnabled else { return kind == .outlined ? .clear : Theme.Colors.surface }
        return switch kind {
        case .primary: Theme.Colors.primary
        case .destructive: Theme.Colors.error.main
        case .soft: Theme.Colors.surface
        case .outlined: .clear
        }
    }
}

extension ButtonStyle where Self == LemirButtonStyle {
    static func lemir(_ kind: LemirButtonStyle.Kind = .primary, small: Bool = false, fill: Bool = false) -> Self {
        LemirButtonStyle(kind: kind, isSmall: small, fillsWidth: fill)
    }
}

/// A button label that swaps in a spinner while working.
struct BusyLabel: View {
    let title: LocalizedStringKey
    var systemImage: String?
    var isBusy: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            if isBusy {
                ProgressView().controlSize(.small)
            } else if let systemImage {
                Image(systemName: systemImage)
            }
            Text(title)
        }
    }
}

// MARK: - Chips

struct Chip: View {
    let text: String
    var tone: StatusTone = .neutral
    var systemImage: String?

    var body: some View {
        HStack(spacing: Theme.Spacing.xxs) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(.inter(12, .medium, relativeTo: .caption))
        .foregroundStyle(tone.colors.text)
        .padding(.horizontal, 8)
        .frame(minHeight: 24)
        .background(tone.colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.button))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.button).stroke(tone.colors.border, lineWidth: 1))
    }
}

/// A selectable pill, for quick filters.
struct FilterPill: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.inter(13, .medium, relativeTo: .subheadline))
                .foregroundStyle(isSelected ? .white : Theme.Colors.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(isSelected ? Theme.Colors.primary : Theme.Colors.paper, in: Capsule())
                .overlay(Capsule().stroke(isSelected ? .clear : Theme.Colors.divider, lineWidth: 1.5))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Wraps its children onto as many lines as needed.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(width: bounds.width, subviews: subviews)
        for (subview, origin) in zip(subviews, result.origins) {
            subview.place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: ProposedViewSize(width: bounds.width, height: nil)
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var origins: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            x += size.width + spacing
            widest = max(widest, x - spacing)
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: widest, height: y + rowHeight), origins)
    }
}

// MARK: - Rows

/// "Label: value", wrapping as one paragraph.
struct LabeledLine: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        (Text(label).font(TextRole.label.font) + Text(verbatim: ": \(value)").font(TextRole.secondary.font))
            .foregroundStyle(Theme.Colors.text)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - States

struct EmptyStateView: View {
    let title: LocalizedStringKey
    var message: LocalizedStringKey?
    var systemImage = "tray"
    var actionTitle: LocalizedStringKey?
    var action: (() -> Void)?

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: systemImage)
                .font(.system(size: 48))
                .foregroundStyle(Theme.Colors.textDisabled)
            Text(title).textRole(.headline).multilineTextAlignment(.center)
            if let message {
                Text(message).textRole(.secondary).multilineTextAlignment(.center)
            }
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.lemir())
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

struct ErrorStateView: View {
    let error: AppError
    let retry: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 40))
                .foregroundStyle(Theme.Colors.error.main)
            Text(Messages.text(error)).textRole(.secondary).multilineTextAlignment(.center)
            Button("Thử lại", action: retry).buttonStyle(.lemir(.outlined))
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

struct LoadingView: View {
    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ProgressView().controlSize(.large).tint(Theme.Colors.primary)
            Text("Đang tải...").textRole(.section)
        }
        .frame(maxWidth: .infinity, minHeight: 240)
    }
}

/// The loading, failure, empty and content states of a paged list, with
/// pull-to-refresh and infinite scrolling.
struct PagedContent<Query: Equatable & Sendable, Item: Identifiable & Sendable, Row: View, Header: View>: View {
    let model: PagedListModel<Query, Item>
    var emptyTitle: LocalizedStringKey
    var emptyImage = "tray"
    /// Replaces the default pull-to-refresh when a screen has more to reload.
    var refresh: (() async -> Void)?
    @ViewBuilder var header: Header
    @ViewBuilder var row: (Item) -> Row

    var body: some View {
        ScrollView {
            LazyVStack(spacing: Theme.Spacing.sm) {
                header
                switch model.phase {
                case .idle, .loading:
                    LoadingView()
                case let .failed(error):
                    ErrorStateView(error: error) { Task { await model.reload() } }
                case .loaded:
                    if model.items.isEmpty {
                        EmptyStateView(title: emptyTitle, systemImage: emptyImage)
                    }
                    ForEach(model.items) { item in
                        row(item)
                    }
                    if model.hasMore {
                        ProgressView()
                            .padding()
                            // A new identity after each page lets it trigger again.
                            .id(model.items.count)
                            .task { await model.loadMore() }
                    }
                }
            }
            .padding(Theme.Spacing.md)
        }
        .screenBackground()
        .refreshable {
            if let refresh {
                await refresh()
            } else {
                await model.refresh()
            }
        }
        .task { await model.start() }
    }
}

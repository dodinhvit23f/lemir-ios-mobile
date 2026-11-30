import SwiftUI

/// The web type scale in Inter, scaling with Dynamic Type.
enum TextRole {
    case title, headline, section, body, secondary, label, button, caption, overline

    var font: Font {
        switch self {
        case .title: .inter(20, .semibold, relativeTo: .title2)
        case .headline: .inter(16, .semibold, relativeTo: .headline)
        case .section: .inter(14, .semibold, relativeTo: .subheadline)
        case .body: .inter(16, .regular, relativeTo: .body)
        case .secondary: .inter(14, .regular, relativeTo: .subheadline)
        case .label: .inter(14, .semibold, relativeTo: .subheadline)
        case .button: .inter(14, .medium, relativeTo: .subheadline)
        case .caption: .inter(12, .regular, relativeTo: .caption)
        case .overline: .inter(12, .semibold, relativeTo: .caption)
        }
    }

    var color: Color {
        switch self {
        case .secondary, .caption, .overline: Theme.Colors.textSecondary
        case .section: Theme.Colors.heading
        default: Theme.Colors.text
        }
    }

    var isUppercase: Bool { self == .section || self == .overline }
}

extension Font {
    static func inter(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        let name = switch weight {
        case .bold, .heavy, .black: "Inter-Bold"
        case .semibold: "Inter-SemiBold"
        case .medium: "Inter-Medium"
        default: "Inter-Regular"
        }
        return .custom(name, size: size, relativeTo: style)
    }
}

extension View {
    /// Applies a role's font, colour and casing.
    func textRole(_ role: TextRole, color: Color? = nil) -> some View {
        font(role.font)
            .foregroundStyle(color ?? role.color)
            .textCase(role.isUppercase ? .uppercase : nil)
            .tracking(role.isUppercase ? 0.6 : 0)
    }
}

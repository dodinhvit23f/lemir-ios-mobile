import LemirCore
import SwiftUI

/// Design tokens ported from the web client's `theme/tokens.ts`. Light mode only.
enum Theme {
    enum Colors {
        static let primary = Color(hex: 0x6B4F3F)
        static let primaryLight = Color(hex: 0x8B6B55)
        static let primaryDark = Color(hex: 0x5A3F2E)
        static let secondary = Color(hex: 0x8B6B55)
        static let accent = Color(hex: 0xC2A27E)

        static let success = Palette(main: 0x5F8A4E, light: 0x7AA168, dark: 0x4A6B3D)
        static let warning = Palette(main: 0xD4A574, light: 0xE1B88A, dark: 0xB8895E)
        static let error = Palette(main: 0xB85C5C, light: 0xC87676, dark: 0x9A4949)
        static let info = Palette(main: 0x7A8FA3, light: 0x94A7B8, dark: 0x60728A)

        static let background = Color(hex: 0xFAF7F4)
        static let paper = Color.white
        static let surface = Color(hex: 0xF5F2EF)
        static let divider = Color(hex: 0xE6DED8)

        static let text = Color(hex: 0x3E2F25)
        static let textSecondary = Color(hex: 0x7A6658)
        static let textDisabled = Color(hex: 0xB8AFA8)
        static let textHint = Color(hex: 0x9B8F87)
        static let heading = Color(hex: 0x5C4F45)
        static let shadow = Color(hex: 0x3E2F25)
    }

    struct Palette {
        let main: Color
        let light: Color
        let dark: Color

        init(main: UInt32, light: UInt32, dark: UInt32) {
            self.main = Color(hex: main)
            self.light = Color(hex: light)
            self.dark = Color(hex: dark)
        }
    }

    enum Spacing {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 24
        static let xl: CGFloat = 32
    }

    enum Radius {
        static let button: CGFloat = 6
        static let input: CGFloat = 8
        static let card: CGFloat = 16
        static let tile: CGFloat = 12
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension StatusTone {
    /// Text and border colours of a status.
    var colors: (text: Color, border: Color, fill: Color) {
        switch self {
        case .success:
            (Theme.Colors.success.dark, Theme.Colors.success.light, Theme.Colors.success.main.opacity(0.12))
        case .warning:
            (Theme.Colors.warning.dark, Theme.Colors.warning.main, Theme.Colors.warning.main.opacity(0.12))
        case .danger:
            (Theme.Colors.error.dark, Theme.Colors.error.light, Theme.Colors.error.main.opacity(0.12))
        case .debt:
            (Theme.Colors.info.dark, Theme.Colors.info.main, Theme.Colors.info.main.opacity(0.12))
        case .neutral:
            (Theme.Colors.heading, Theme.Colors.textHint, Theme.Colors.textHint.opacity(0.16))
        }
    }
}

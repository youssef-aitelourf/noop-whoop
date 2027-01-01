import NoopCore
import SwiftUI
import UIKit

// MARK: - Adaptive colors

extension UIColor {
    fileprivate convenience init(hex: UInt32, alpha: CGFloat) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension Color {
    /// A color that follows the light or dark setting and Increase Contrast.
    fileprivate init(
        _ light: UInt32, _ dark: UInt32,
        high: (light: UInt32, dark: UInt32)? = nil,
        alpha: (light: CGFloat, dark: CGFloat) = (1, 1)
    ) {
        self.init(uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            if traits.accessibilityContrast == .high, let high {
                return UIColor(hex: isDark ? high.dark : high.light, alpha: 1)
            }
            return UIColor(hex: isDark ? dark : light, alpha: isDark ? alpha.dark : alpha.light)
        })
    }
}

// MARK: - Design tokens

/// The colors of a tinted card: text and icons in `ink` on `fill`.
struct Tint {
    let ink: Color
    let fill: Color
}

enum NoopTheme {
    // Increased contrast (`high`): text and data at 7:1 on cards, with soft grays and muted colors rather than
    // pure black and bright ones.

    // Surfaces
    static let background = Color(0xFFFFFF, 0x000000, high: (0xF7F7FA, 0x121216))
    static let card = Color(0xF1F1F5, 0x161619, high: (0xFFFFFF, 0x1D1D22))
    /// Field, secondary button or inner element of a card.
    static let cardElevated = Color(0xE4E4EB, 0x28282E, high: (0xE6E6EC, 0x2E2E35))
    /// Outline of tiles, and of filled cards with increased contrast.
    static let outline = Color(0x0A0A0C, 0xFFFFFF, high: (0x5C5C68, 0xA0A0AC), alpha: (0.34, 0.42))
    static let separator = Color(0x0A0A0C, 0xFFFFFF, high: (0xA5A5B0, 0x55555F), alpha: (0.13, 0.15))
    /// Empty part of a bar, soft neutral fill.
    static let track = Color(0xE4E4EB, 0x28282E, high: (0xE0E0E7, 0x34343C))

    // Text
    static let textPrimary = Color(0x0A0A0C, 0xFFFFFF, high: (0x16161A, 0xF2F2F5))
    static let textSecondary = Color(0x55555F, 0xB6B6C0, high: (0x3A3A43, 0xD0D0D8))
    static let textMuted = Color(0x656570, 0x94949F, high: (0x44444E, 0xC0C0CA))

    // Actions are ink: colors only carry data.
    static let accent = textPrimary
    /// Text on a fill of `accent` or of a data color.
    static let onAccent = Color(0xFFFFFF, 0x0A0A0C, high: (0xFFFFFF, 0x121216))

    // Data and states
    static let recoveryGreen = Color(0x0A7F48, 0x3ECF8E, high: (0x1D5E42, 0x86D9B0))
    static let recoveryYellow = Color(0x8A5A00, 0xFFC233, high: (0x664A14, 0xE6C46A))
    static let recoveryRed = Color(0xC4281C, 0xFF7A6E, high: (0x8F2F27, 0xF5A097))
    static let strainCyan = Color(0x2C63EC, 0x5C98FF, high: (0x2A4C9E, 0x93B9F5))
    static let sleepLavender = Color(0x5A35C0, 0xC3B2FF, high: (0x4B3A8C, 0xC9BCF2))
    static let protein = Color(0xC83363, 0xFF7A9C, high: (0x8A2F4E, 0xF2A6B8))
    static let carbs = Color(0x956300, 0xF2C230, high: (0x664A14, 0xE3C477))
    static let fat = Color(0x007893, 0x3FB6C9, high: (0x1F5866, 0x8CCFDB))
    /// Amber bars and chart marks.
    static let amberFill = recoveryYellow
    /// Figures computed by the iPhone because the server's could not be used.
    static let offlineOrange = Tints.breakfast.ink

    enum Tints {
        static let breakfast = tint(ink: (0xA8480F, 0xFFA36B), fill: (0xFCEFE6, 0x2A1A10), highInk: (0x7A3208, 0xFFC19B))
        static let lunch = tint(ink: (0x2C6E43, 0x7FD09A), fill: (0xE9F4EC, 0x11241A), highInk: (0x1F5230, 0xA6E0B9))
        static let dinner = tint(ink: (0x3A4FAE, 0x9DB0FF), fill: (0xF0F2FD, 0x161B33), highInk: (0x2C3C8A, 0xC0CCFF))
        static let snack = tint(ink: (0x87418F, 0xE0A3E8), fill: (0xF9F0FA, 0x28172B), highInk: (0x66306D, 0xEDC4F2))
        static let sleep = tint(ink: (0x5A35C0, 0xC3B2FF), fill: (0xF0ECFB, 0x1E1833), highInk: (0x4B3A8C, 0xC9BCF2))
        static let activity = tint(ink: (0x2558D8, 0x5C98FF), fill: (0xE9F0FE, 0x101C33), highInk: (0x1C43A6, 0xA8C8FF))
        static let body = tint(ink: (0x7A5638, 0xD9B797), fill: (0xF6EFE8, 0x261D15), highInk: (0x5C3F28, 0xE8CFB8))
        static let recoveryHigh = tint(ink: (0x0A7F48, 0x3ECF8E), fill: (0xE8F6EF, 0x0D2419), highInk: (0x115536, 0x86D9B0))
        static let recoveryMedium = tint(ink: (0x8A5A00, 0xFFC233), fill: (0xFBF1DC, 0x2A2008), highInk: (0x684300, 0xF0C96A))
        static let recoveryLow = tint(ink: (0xC4281C, 0xFF7A6E), fill: (0xFDECEA, 0x301513), highInk: (0x96190F, 0xFFB0A8))
        /// A card that is about no family.
        static let neutral = Tint(ink: textPrimary, fill: card)
        /// A card without data.
        static let empty = Tint(ink: textSecondary, fill: card)

        static func recovery(_ zone: RecoveryZone) -> Tint {
            switch zone {
            case .green: recoveryHigh
            case .yellow: recoveryMedium
            case .red: recoveryLow
            }
        }

        /// With increased contrast the fill is the one of `card`, so that the ink reaches 7:1.
        private static func tint(
            ink: (light: UInt32, dark: UInt32),
            fill: (light: UInt32, dark: UInt32),
            highInk: (light: UInt32, dark: UInt32)
        ) -> Tint {
            Tint(
                ink: Color(ink.light, ink.dark, high: highInk),
                fill: Color(fill.light, fill.dark, high: (0xFFFFFF, 0x1D1D22))
            )
        }
    }

    /// Card text, one size below the system defaults (chosen with Youssef on 31/12/2026). All scale with Dynamic Type.
    enum Fonts {
        /// Title of a large card (night, naps).
        static let cardTitle = Font.headline
        /// Title of a section card.
        static let sectionTitle = Font.subheadline.weight(.semibold)
        static let rowName = Font.subheadline
        static let rowValue = Font.subheadline.weight(.semibold)
        static let note = Font.caption
    }

    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let s: CGFloat = 12
        static let m: CGFloat = 16
        static let l: CGFloat = 24
        static let xl: CGFloat = 32
        /// Screen side margin.
        static let screen: CGFloat = 20
    }

    /// Continuous corners. Buttons and pills are capsules.
    enum Radius {
        static let bar: CGFloat = 4
        /// Macro badge.
        static let badge: CGFloat = 6
        static let small: CGFloat = 12
        static let inner: CGFloat = 16
        static let card: CGFloat = 24
    }

    static let outlineWidth: CGFloat = 1.5

    static func recoveryColor(for zone: RecoveryZone) -> Color {
        switch zone {
        case .green: recoveryGreen
        case .yellow: recoveryYellow
        case .red: recoveryRed
        }
    }

    static func recoveryColor(for score: Double) -> Color {
        recoveryColor(for: NoopAnalyticsEngine.recoveryZone(for: score))
    }

    // MARK: Formatting

    /// "7h 42min" in French, "7h 42m" in English.
    static func formatDuration(milli: Int) -> String {
        let minutes = Swift.max(0, Int((Double(milli) / 60_000.0).rounded()))
        return Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.hours, .minutes], width: .narrow).locale(AppLocale.current))
    }

    /// "15 déc." or "Dec 15".
    static func formatShortDate(_ isoDate: String) -> String {
        DayKey.format(isoDate, .dateTime.day().month(.abbreviated))
    }
}

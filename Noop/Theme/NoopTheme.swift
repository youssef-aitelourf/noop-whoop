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

enum NoopTheme {
    // Surfaces
    static let background = Color(0xFFFFFF, 0x000000)
    static let card = Color(0xF1F1F5, 0x161619, high: (0xFFFFFF, 0x000000))
    /// Field, secondary button or inner element of a card.
    static let cardElevated = Color(0xE4E4EB, 0x28282E)
    /// Outline of tiles, and of filled cards with increased contrast.
    static let outline = Color(0x0A0A0C, 0xFFFFFF, high: (0x000000, 0xFFFFFF), alpha: (0.34, 0.42))
    static let separator = Color(0x0A0A0C, 0xFFFFFF, high: (0x000000, 0xFFFFFF), alpha: (0.13, 0.15))
    /// Empty part of a bar, soft neutral fill.
    static let track = Color(0xE4E4EB, 0x28282E)

    // Text
    static let textPrimary = Color(0x0A0A0C, 0xFFFFFF, high: (0x000000, 0xFFFFFF))
    static let textSecondary = Color(0x55555F, 0xB6B6C0, high: (0x1C1C22, 0xFFFFFF))
    static let textMuted = Color(0x656570, 0x94949F, high: (0x1C1C22, 0xFFFFFF))

    // Actions are ink: colors only carry data.
    static let accent = textPrimary
    /// Text on a fill of `accent` or of a data color.
    static let onAccent = Color(0xFFFFFF, 0x0A0A0C)

    // Data and states
    static let recoveryGreen = Color(0x0A7F48, 0x3ECF8E, high: (0x00572F, 0x6BF0B5))
    static let recoveryYellow = Color(0x8A5A00, 0xFFC233, high: (0x6B4600, 0xFFD84D))
    static let recoveryRed = Color(0xC4281C, 0xFF7A6E)
    static let strainCyan = Color(0x2C63EC, 0x5C98FF, high: (0x1F57E0, 0x5C98FF))
    static let sleepLavender = Color(0x5A35C0, 0xC3B2FF)
    static let protein = Color(0xC83363, 0xFF7A9C, high: (0xA3123F, 0xFFA3BA))
    static let carbs = Color(0x956300, 0xF2C230, high: (0x6B4600, 0xFFD84D))
    static let fat = Color(0x007893, 0x3FB6C9, high: (0x005468, 0x7FE0EF))
    /// Amber bars and chart marks.
    static let amberFill = recoveryYellow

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

    static func outlineWidth(_ contrast: ColorSchemeContrast) -> CGFloat {
        contrast == .increased ? 2 : 1.5
    }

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

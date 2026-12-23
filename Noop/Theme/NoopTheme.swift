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
    /// A color that follows the light or dark setting.
    fileprivate init(_ light: UInt32, _ dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) {
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

// MARK: - Design tokens

enum NoopTheme {
    // Surfaces
    static let background = Color(0xF2F2F7, 0x000000)
    static let card = Color(0xFFFFFF, 0x1C1C1E)
    /// Field or inner element of a card. Same as `background` in light mode: only use it on a card.
    static let cardElevated = Color(0xF2F2F7, 0x2C2C2E)
    static let separator = Color(0x000000, 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.1)
    /// Empty part of a bar, soft neutral fill.
    static let track = Color(0x000000, 0xFFFFFF, lightAlpha: 0.08, darkAlpha: 0.12)

    // Text
    static let textPrimary = Color(0x0B1220, 0xF5F7FA)
    static let textSecondary = Color(0x565F6D, 0xA3ABB8)
    static let textMuted = Color(0x656D7A, 0x8E96A3)

    // Actions
    static let accent = Color(0x0E7A4B, 0x45D18C)
    /// Text on a fill of `accent` or of a data color.
    static let onAccent = Color(0xFFFFFF, 0x0B1220)

    // Data and states
    static let recoveryGreen = accent
    static let recoveryYellow = Color(0x8F5A00, 0xF5B700)
    static let recoveryRed = Color(0xC81E3A, 0xFF6B7C)
    static let strainCyan = Color(0x0A66C2, 0x55ADFF)
    static let sleepLavender = Color(0x6A4FD0, 0xA897FF)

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
        static let small: CGFloat = 12
        static let inner: CGFloat = 16
        static let card: CGFloat = 24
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

    static func healthStatusColor(for status: HealthMetricStatus) -> Color {
        switch status {
        case .optimal: recoveryGreen
        case .warning: recoveryYellow
        case .alert: recoveryRed
        }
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

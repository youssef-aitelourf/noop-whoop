import NoopCore
import SwiftUI

// MARK: - Color(hex:)

extension Color {
    /// Crée une couleur sRGB depuis un entier hexadécimal `0xRRGGBB`.
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(.sRGB, red: r, green: g, blue: b, opacity: alpha)
    }
}

// MARK: - Obsidian Performance design tokens

enum NoopTheme {
    // Surfaces
    static let background = Color(hex: 0x090A0D)
    static let card = Color(hex: 0x111319)
    static let cardElevated = Color(hex: 0x161922)
    static let border = Color(hex: 0x1D212B)

    // Texte
    static let textPrimary = Color(hex: 0xF4F6FA)
    static let textSecondary = Color(hex: 0x8E95A5)
    static let textMuted = Color(hex: 0x5B6272)

    // Sémantique physiologique
    static let recoveryGreen = Color(hex: 0x16E065)
    static let recoveryYellow = Color(hex: 0xF5B700)
    static let recoveryRed = Color(hex: 0xFF2E4C)
    static let strainCyan = Color(hex: 0x00A8FF)
    static let sleepLavender = Color(hex: 0x8B7CFF)

    // Rayons
    static let cardRadius: CGFloat = 20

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

    /// `7h42`, `45m`, `0m`.
    static func formatDuration(milli: Int) -> String {
        let totalMinutes = Swift.max(0, Int((Double(milli) / 60_000.0).rounded()))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            let mm = minutes < 10 ? "0\(minutes)" : "\(minutes)"
            return "\(hours)h\(mm)"
        }
        return "\(minutes)m"
    }

    private static let monthsShortFr = [
        "janv.", "févr.", "mars", "avr.", "mai", "juin",
        "juil.", "août", "sept.", "oct.", "nov.", "déc.",
    ]
    private static let monthsLongFr = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre",
    ]
    /// Indexé par `Calendar.weekday - 1` (1 = dimanche).
    private static let weekdaysLongFr = [
        "Dimanche", "Lundi", "Mardi", "Mercredi", "Jeudi", "Vendredi", "Samedi",
    ]
    private static let weekdaysShortFr = ["Dim", "Lun", "Mar", "Mer", "Jeu", "Ven", "Sam"]

    private struct YMD {
        let year: Int
        let month: Int
        let day: Int
    }

    private static func parse(_ isoDate: String) -> YMD? {
        let head = isoDate.prefix(10).split(separator: "-")
        guard head.count == 3,
              let y = Int(head[0]), let m = Int(head[1]), let d = Int(head[2]),
              (1...12).contains(m), (1...31).contains(d)
        else { return nil }
        return YMD(year: y, month: m, day: d)
    }

    /// Index 0…6 (dimanche = 0) du jour de la semaine pour une date du calendrier grégorien.
    private static func weekdayIndex(_ ymd: YMD) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        let comps = DateComponents(year: ymd.year, month: ymd.month, day: ymd.day, hour: 12)
        guard let date = calendar.date(from: comps) else { return 0 }
        return calendar.component(.weekday, from: date) - 1
    }

    /// `"15 déc."`
    static func formatShortDate(_ isoDate: String) -> String {
        guard let ymd = parse(isoDate) else { return isoDate }
        return "\(ymd.day) \(monthsShortFr[ymd.month - 1])"
    }

    /// `"Mar"`
    static func formatWeekdayShort(_ isoDate: String) -> String {
        guard let ymd = parse(isoDate) else { return isoDate }
        return weekdaysShortFr[weekdayIndex(ymd)]
    }

    /// `"Mardi 15 décembre"`
    static func formatFullDateFr(_ isoDate: String) -> String {
        guard let ymd = parse(isoDate) else { return isoDate }
        return "\(weekdaysLongFr[weekdayIndex(ymd)]) \(ymd.day) \(monthsLongFr[ymd.month - 1])"
    }
}

// MARK: - Card style

extension View {
    /// Carte Obsidian : surface `#111319`, rayon 20 pt, liseré 1 pt `#1D212B`.
    func noopCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: NoopTheme.cardRadius, style: .continuous)
                    .fill(NoopTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NoopTheme.cardRadius, style: .continuous)
                    .strokeBorder(NoopTheme.border, lineWidth: 1)
            )
    }
}

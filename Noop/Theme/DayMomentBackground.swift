import NoopCore
import SwiftUI

/// Vertical gradient behind each page, down most of the screen (sketch croquis-ui-harmonisation, 31/12/2026).
/// Each page has its own color — Sleep violet, Activity blue, Nutrition green — and Home follows the time of
/// day (inspired by NOOP 12). Zero timers, zero motion sensors: recomputed lazily with the view hierarchy.
struct DayMomentBackground: View {
    var page: AppPage = .home
    var phase: AmbientDayPhase = .current()

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    /// Lighter in light mode and with Increase Contrast, so the secondary text keeps its contrast.
    private var strength: Double {
        if contrast == .increased { return 0.3 }
        return scheme == .light ? 0.55 : 1
    }

    var body: some View {
        ZStack {
            NoopTheme.background
            LinearGradient(
                stops: [
                    .init(color: topTint.opacity(0.36 * strength), location: 0),
                    .init(color: midTint.opacity(0.18 * strength), location: 0.45),
                    .init(color: midTint.opacity(0.07 * strength), location: 0.8),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var topTint: Color { Self.topTint(page, phase) }

    static func topTint(_ page: AppPage, _ phase: AmbientDayPhase) -> Color {
        switch page {
        case .sleep: NoopTheme.Tints.sleep.ink
        case .activity: NoopTheme.Tints.activity.ink
        case .nutrition: NoopTheme.Tints.lunch.ink
        case .home:
            switch phase {
            case .morning: Color(red: 0.96, green: 0.67, blue: 0.34)
            case .day: Color(red: 0.22, green: 0.56, blue: 0.92)
            case .evening: Color(red: 0.72, green: 0.36, blue: 0.56)
            case .night: Color(red: 0.26, green: 0.30, blue: 0.68)
            }
        }
    }

    private var midTint: Color {
        switch page {
        case .sleep: NoopTheme.sleepLavender
        case .activity: NoopTheme.Tints.activity.ink
        case .nutrition: NoopTheme.Tints.lunch.ink
        case .home:
            switch phase {
            case .morning: Color(red: 0.32, green: 0.52, blue: 0.85)
            case .day: Color(red: 0.14, green: 0.38, blue: 0.66)
            case .evening: Color(red: 0.34, green: 0.22, blue: 0.58)
            case .night: Color(red: 0.14, green: 0.18, blue: 0.42)
            }
        }
    }
}

/// Opaque, of the color the top of the page has: nothing scrolls through it (Nutrition band, #36).
struct DayMomentBand: View {
    var page: AppPage = .home
    var phase: AmbientDayPhase = .current()

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let strength = contrast == .increased ? 0.3 : scheme == .light ? 0.55 : 1
        ZStack {
            NoopTheme.background
            DayMomentBackground.topTint(page, phase).opacity(0.33 * strength)
        }
        .accessibilityHidden(true)
    }
}

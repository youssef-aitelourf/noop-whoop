import NoopCore
import SwiftUI

/// Subtle OLED-safe vertical gradient tinted by time of day (inspired by NOOP 12).
/// Zero timers, zero motion sensors — recomputes lazily with the view hierarchy.
struct DayMomentBackground: View {
    var phase: AmbientDayPhase = .current()

    var body: some View {
        ZStack(alignment: .top) {
            NoopTheme.background
            LinearGradient(
                colors: [topTint.opacity(0.22), midTint.opacity(0.08), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 320)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private var topTint: Color {
        switch phase {
        case .morning: Color(red: 0.96, green: 0.67, blue: 0.34)
        case .day: Color(red: 0.22, green: 0.56, blue: 0.92)
        case .evening: Color(red: 0.72, green: 0.36, blue: 0.56)
        case .night: Color(red: 0.26, green: 0.30, blue: 0.68)
        }
    }

    private var midTint: Color {
        switch phase {
        case .morning: Color(red: 0.32, green: 0.52, blue: 0.85)
        case .day: Color(red: 0.14, green: 0.38, blue: 0.66)
        case .evening: Color(red: 0.34, green: 0.22, blue: 0.58)
        case .night: Color(red: 0.14, green: 0.18, blue: 0.42)
        }
    }
}

import NoopCore
import SwiftUI

/// Locale of the language the app is shown in, not of the iPhone's region.
enum AppLocale {
    static var current: Locale {
        AppLanguage.current.locale
    }
}

extension Double {
    func appFormatted(decimals: Int) -> String {
        formatted(.number.precision(.fractionLength(decimals)).locale(AppLocale.current))
    }
}

extension VitalsMetric {
    var title: String {
        switch self {
        case .recovery: String(localized: "Récupération")
        case .strain: String(localized: "Strain")
        case .sleep: String(localized: "Sommeil")
        }
    }

    func color(for day: DaySummary) -> Color {
        switch self {
        case .recovery:
            day.recoveryZone == .yellow ? NoopTheme.amberFill : NoopTheme.recoveryColor(for: day.recoveryZone)
        case .strain: NoopTheme.strainCyan
        case .sleep: NoopTheme.sleepLavender
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .recovery, .sleep: "\(value.appFormatted(decimals: 0))\u{00A0}%"
        case .strain: value.appFormatted(decimals: 1)
        }
    }
}

extension VitalsTile {
    var title: String {
        switch self {
        case .calories: String(localized: "kcal dépensées")
        case .steps: String(localized: "Pas")
        case .skinTemp: String(localized: "Température")
        case .weight: String(localized: "Poids")
        case .hrv: String(localized: "VFC")
        case .rhr: String(localized: "FC au repos")
        case .spo2: String(localized: "Oxygène du sang")
        case .respiratory: String(localized: "Respiration")
        }
    }

    var symbol: String {
        switch self {
        case .calories: "flame.fill"
        case .steps: "figure.walk"
        case .skinTemp: "thermometer.medium"
        case .weight: "scalemass.fill"
        case .hrv: "waveform.path.ecg"
        case .rhr: "heart.fill"
        case .spo2: "drop.fill"
        case .respiratory: "lungs.fill"
        }
    }

    /// Activity, recovery or sleep measure; weight is neither.
    var color: Color {
        switch self {
        case .calories, .steps: NoopTheme.strainCyan
        case .skinTemp, .hrv, .rhr, .spo2: NoopTheme.recoveryGreen
        case .respiratory: NoopTheme.sleepLavender
        case .weight: NoopTheme.textSecondary
        }
    }

    func format(_ value: Double) -> String {
        switch self {
        case .calories, .steps: value.appFormatted(decimals: 0)
        case .skinTemp: "\(value.appFormatted(decimals: 1))\u{00A0}°C"
        case .weight: "\(value.appFormatted(decimals: 1))\u{00A0}kg"
        case .hrv: "\(value.appFormatted(decimals: 0))\u{00A0}ms"
        case .rhr: "\(value.appFormatted(decimals: 0))\u{00A0}bpm"
        case .spo2: "\(value.appFormatted(decimals: 0))\u{00A0}%"
        case .respiratory: "\(value.appFormatted(decimals: 1))\u{00A0}/min"
        }
    }
}

struct ThinBar: View {
    let fraction: Double
    let color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            Capsule()
                .fill(NoopTheme.track)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(color)
                        .frame(width: geometry.size.width * min(1, max(0, fraction)))
                        .animation(reduceMotion ? nil : .snappy, value: fraction)
                }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

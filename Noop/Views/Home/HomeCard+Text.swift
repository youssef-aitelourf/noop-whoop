import NoopCore

extension HomeCard {
    var title: String {
        switch self {
        case .liveWorkout: String(localized: "Activité en direct")
        case .coach: String(localized: "Coach")
        case .recovery: VitalsMetric.recovery.title
        case .strain: VitalsMetric.strain.title
        case .sleep: VitalsMetric.sleep.title
        case .sessions: String(localized: "Séances")
        case .meals: String(localized: "Repas (carte)", defaultValue: "Repas")
        case .night: String(localized: "La nuit")
        case .macros: String(localized: "Macros")
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.title ?? ""
        }
    }

    var symbol: String {
        switch self {
        case .liveWorkout: "bolt.heart.fill"
        case .coach: CoachLogo.symbol
        case .recovery: VitalsMetric.recovery.symbol
        case .strain: VitalsMetric.strain.symbol
        case .sleep: VitalsMetric.sleep.symbol
        case .sessions: "figure.run"
        case .meals: "fork.knife"
        case .night: "bed.double"
        case .macros: "chart.bar.fill"
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.symbol ?? ""
        }
    }

    /// The color of its family, where no figure says more.
    var tint: Tint {
        switch self {
        case .liveWorkout: NoopTheme.Tints.activity
        case .coach: NoopTheme.Tints.neutral
        case .recovery: NoopTheme.Tints.recoveryHigh
        case .strain, .sessions: NoopTheme.Tints.activity
        case .sleep, .night: NoopTheme.Tints.sleep
        case .meals, .macros: NoopTheme.Tints.breakfast
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.tint ?? NoopTheme.Tints.neutral
        }
    }
}

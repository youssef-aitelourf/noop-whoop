import NoopCore

extension HomeCard {
    var title: String {
        switch self {
        case .coach: String(localized: "Coach")
        case .recovery: VitalsMetric.recovery.title
        case .strain: VitalsMetric.strain.title
        case .sleep: VitalsMetric.sleep.title
        case .sessions: String(localized: "Séances")
        case .meals: String(localized: "Repas (carte)", defaultValue: "Repas")
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.title ?? ""
        }
    }

    var symbol: String {
        switch self {
        case .coach: "sparkles"
        case .recovery: VitalsMetric.recovery.symbol
        case .strain: VitalsMetric.strain.symbol
        case .sleep: VitalsMetric.sleep.symbol
        case .sessions: "figure.run"
        case .meals: "fork.knife"
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.symbol ?? ""
        }
    }

    /// The color of its family, where no figure says more.
    var tint: Tint {
        switch self {
        case .coach: NoopTheme.Tints.neutral
        case .recovery: NoopTheme.Tints.recoveryHigh
        case .strain, .sessions: NoopTheme.Tints.activity
        case .sleep: NoopTheme.Tints.sleep
        case .meals: NoopTheme.Tints.breakfast
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: tile?.tint ?? NoopTheme.Tints.neutral
        }
    }
}

import NoopCore
import SwiftUI

/// A value split for `HeroFigure`: the number, then its unit.
struct Figure {
    let number: String
    var unit: String?

    var text: String { unit.map { "\(number) \($0)" } ?? number }
}

extension VitalsTile {
    func figure(_ value: Double) -> Figure {
        switch self {
        case .calories, .steps: Figure(number: value.appFormatted(decimals: 0))
        case .skinTemp: Figure(number: value.appFormatted(decimals: 1), unit: "°C")
        case .weight: Figure(number: value.appFormatted(decimals: 1), unit: "kg")
        case .hrv: Figure(number: value.appFormatted(decimals: 0), unit: "ms")
        case .rhr: Figure(number: value.appFormatted(decimals: 0), unit: "bpm")
        case .spo2: Figure(number: value.appFormatted(decimals: 0), unit: "%")
        case .respiratory: Figure(number: value.appFormatted(decimals: 1), unit: "/min")
        }
    }
}

extension VitalsMetric {
    var symbol: String {
        switch self {
        case .recovery: "heart"
        case .strain: "figure.run"
        case .sleep: "moon"
        }
    }

    var tint: Color {
        switch self {
        case .recovery: NoopTheme.recoveryGreen
        case .strain: NoopTheme.strainCyan
        case .sleep: NoopTheme.sleepLavender
        }
    }
}

extension VitalsTile {
    /// Of the cards of this data.
    var tint: Tint {
        switch self {
        case .calories, .steps: NoopTheme.Tints.activity
        case .skinTemp, .hrv, .rhr, .spo2, .respiratory: NoopTheme.Tints.recoveryHigh
        case .weight: NoopTheme.Tints.body
        }
    }
}

extension UsualPosition {
    var label: String {
        switch self {
        case .below: String(localized: "Sous ta normale")
        case .within: String(localized: "Dans ta normale")
        case .above: String(localized: "Au-dessus de ta normale")
        }
    }
}

extension StrainTarget {
    /// "12 à 15", without useless decimals.
    var rangeText: String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...1)).locale(AppLocale.current)
        return String(localized: "\(min.formatted(style)) à \(max.formatted(style))")
    }
}

/// What one score says for one day, shared by its tile, its large card and its page.
struct ScoreSummary {
    let metric: VitalsMetric
    var figure: Figure?
    /// Why there is no figure.
    var missing: String?
    var state: VitalsState?
    private var zone: RecoveryZone?
    /// Target of the strain, share of the sleep need.
    var note: String?
    /// Filled share of the bar. Nil without a bar to draw.
    var fraction: Double?
    var target: ClosedRange<Double>?

    /// Of the cards: the recovery takes the color of its zone.
    var tint: Tint {
        guard figure != nil else { return NoopTheme.Tints.empty }
        return switch metric {
        case .recovery: zone.map(NoopTheme.Tints.recovery) ?? NoopTheme.Tints.empty
        case .strain: NoopTheme.Tints.activity
        case .sleep: NoopTheme.Tints.sleep
        }
    }

    /// Value, state and target, for VoiceOver.
    var spoken: String {
        [figure?.text ?? missing, state?.word, note].compactMap { $0 }.joined(separator: ", ")
    }

    @MainActor
    init(_ metric: VitalsMetric, appState: AppState, date: String) {
        self.metric = metric
        let day = appState.daySummary(on: date)
        var score: Double?
        if case .value(let value) = VitalsReader.reading(metric, in: day) { score = value }
        switch metric {
        case .recovery:
            guard let score else { break }
            figure = Figure(number: score.appFormatted(decimals: 0), unit: "%")
            zone = NoopAnalyticsEngine.recoveryZone(for: score)
            state = zone.map(VitalsState.recovery)
            fraction = VitalsReader.fraction(metric, value: score)
        case .strain:
            guard let score else { break }
            figure = Figure(number: score.appFormatted(decimals: 1), unit: String(localized: "sur 21"))
            fraction = VitalsReader.fraction(metric, value: score)
            if appState.hasDailyTarget(on: date) {
                let goal = day.strainTarget
                state = .strain(score, target: goal)
                note = String(localized: "Cible \(goal.rangeText)")
                target = VitalsReader.fraction(metric, value: goal.min)...VitalsReader.fraction(metric, value: goal.max)
            }
        case .sleep:
            if let minutes = appState.asleepMinutes(on: date) {
                figure = Figure(number: NoopTheme.formatDuration(milli: Int(minutes * 60_000)))
            }
            guard let score else { break }
            let percent = metric.format(score)
            // A score without a duration: the share of the need is the value.
            if figure == nil { figure = Figure(number: score.appFormatted(decimals: 0), unit: "%") }
            state = .sleep(percent: score)
            note = String(localized: "\(percent) du besoin")
            fraction = VitalsReader.fraction(metric, value: score)
        }
        guard figure == nil else { return }
        // A night still to be scored is not a night without data.
        missing = metric == .sleep && day.sleep == nil
            ? String(localized: "Pas de données de sommeil")
            : appState.missingReason(metric, on: date)?.label ?? String(localized: "Pas de données")
    }
}

/// What one data tile says for one day.
struct TileSummary {
    let tile: VitalsTile
    let title: String
    var figure: Figure?
    var missing: String?
    var note: String?
    /// Today against the usual range, on the scale of `RangeBar`.
    var range: (value: Double, usual: ClosedRange<Double>)?
    /// Last days for the small line. Empty when there are not two values.
    var line: [Double?] = []
    /// Change of the weight over the last 30 days.
    var change: String?

    var spoken: String {
        [figure?.text ?? missing, note ?? change].compactMap { $0 }.joined(separator: ", ")
    }

    @MainActor
    init(_ tile: VitalsTile, appState: AppState, date: String, stepsAuthorized: Bool) {
        self.tile = tile
        title = Self.title(tile, appState: appState, date: date)
        let value = appState.tileValue(tile, on: date)
        figure = value.map(tile.figure)
        if value == nil {
            // With Apple Health sync there is nothing to activate, even on a day without steps.
            let needsActivation = tile == .steps && !stepsAuthorized
                && !(appState.healthKit.isEnabled && appState.healthKit.syncSteps)
            missing = needsActivation
                ? String(localized: "Activer les pas")
                : appState.missingReason(tile, on: date)?.label ?? String(localized: "Pas de données")
        }
        if tile == .weight {
            let points = appState.trend(for: .weight, days: 30, ending: date)
            let weighIns = points.compactMap { point in point.value.map { WeightEntry(date: point.date, kilograms: $0) } }
            if weighIns.count > 1 {
                let trend = Dictionary(uniqueKeysWithValues: WeightTrend.smoothed(weighIns).map { ($0.date, $0.kilograms) })
                // Days without weighing carry no point: the line joins the weigh-ins.
                line = points.compactMap { trend[$0.date] }
                change = WeightChange(
                    from: weighIns[0].kilograms, to: weighIns[weighIns.count - 1].kilograms,
                    over: TrendPeriod.month.spokenName
                ).text
            }
            return
        }
        if tile == .hrv || tile == .rhr, let value, let usual = appState.usualRange(tile, ending: date) {
            range = UsualPosition.barPositions(value, usual: usual)
            note = UsualPosition(value, in: usual).label
            return
        }
        let week = appState.trend(for: tile, days: 7, ending: date).map(\.value)
        if week.compactMap({ $0 }).count > 1 { line = week }
    }

    @MainActor
    static func title(_ tile: VitalsTile, appState: AppState, date: String) -> String {
        if tile == .hrv { return appState.hrvTitle(on: date) }
        guard tile == .calories, appState.energyBurned(on: date)?.isEstimated == true else { return tile.title }
        return String(localized: "kcal estimées")
    }
}

/// The change between the first and the last weigh-in of a period, in words.
struct WeightChange {
    let symbol: String?
    let amount: String
    let period: String

    var text: String { "\(amount) \(period)" }

    init(from first: Double, to last: Double, over span: String) {
        let delta = ((last - first) * 10).rounded() / 10
        let kilograms = VitalsTile.weight.format(abs(delta))
        if delta > 0 {
            symbol = "arrowtriangle.up.fill"
            amount = String(localized: "\(kilograms) de plus")
        } else if delta < 0 {
            symbol = "arrowtriangle.down.fill"
            amount = String(localized: "\(kilograms) de moins")
        } else {
            symbol = nil
            amount = String(localized: "Stable")
        }
        period = String(localized: "en \(span)")
    }
}

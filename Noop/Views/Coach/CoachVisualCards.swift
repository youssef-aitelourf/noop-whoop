import NoopCore
import SwiftUI

/// Up to four figures of the day, as the rows of the advice.
struct CoachFiguresCard: View {
    let readings: [CoachVisual.Reading]
    let date: Date

    var body: some View {
        let lines = readings.map(line)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                if index > 0 { Hairline() }
                CoachMeasureRow(line: line)
            }
        }
        .noopTile(padding: NoopTheme.Space.m)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.map(\.spoken).joined(separator: " "))
    }

    private func line(_ reading: CoachVisual.Reading) -> CoachMeasureLine {
        let metric = reading.metric
        let value = reading.value
        var state: VitalsState?
        var bar: CoachMeasureLine.Bar?

        switch metric {
        case .recovery:
            let zone = NoopAnalyticsEngine.recoveryZone(for: value)
            state = .recovery(zone)
            bar = .notch(fraction: value / 100, color: NoopTheme.recoveryColor(for: zone), mark: nil, target: nil)
        case .strain:
            state = reading.range.map { .strain(value, target: $0) }
            bar = .notch(
                fraction: value / 21, color: NoopTheme.strainCyan, mark: nil,
                target: reading.range.map { $0.lowerBound / 21 ... $0.upperBound / 21 }
            )
        case .sleep:
            state = .sleep(percent: value)
            bar = .notch(fraction: value / 100, color: NoopTheme.sleepLavender, mark: nil, target: nil)
        default:
            if let usual = reading.range {
                let positions = UsualPosition.barPositions(value, usual: usual)
                bar = .range(value: positions.value, usual: positions.usual)
                if metric == .steps {
                    // During the day, a count under the usual says nothing yet.
                    let isComparable = Calendar.current.component(.hour, from: date) >= 17
                    state = .steps(value, usual: usual, showsUnder: isComparable)
                } else {
                    state = .usual(UsualPosition(value, in: usual))
                }
            }
        }
        return CoachMeasureLine(id: metric.rawValue, name: metric.title, value: metric.format(value), state: state, bar: bar)
    }
}

private extension VitalsState {
    /// Ink: away from the usual is neither good nor bad in itself.
    static func usual(_ position: UsualPosition) -> VitalsState {
        let level: Level = switch position {
        case .below: .low
        case .within: .middle
        case .above: .high
        }
        return VitalsState(level: level, word: position.label, color: NoopTheme.textPrimary)
    }
}

/// The calories and macros of the day of the message, as on the Nutrition page.
struct CoachMacrosCard: View {
    let eaten: Nutrients
    let targets: MacroTargets?
    let date: Date

    var body: some View {
        let day = date.formatted(.dateTime.day().month(.abbreviated).locale(AppLocale.current))
        let title = String(localized: "Mangé le \(day)")
        NutritionSummary(title: title, totals: eaten, targets: targets)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken(title))
    }

    private func spoken(_ title: String) -> String {
        let calories = figure(eaten.kcal.kcalText, of: targets?.kcal.wholeKcalText)
        let macros = Macro.allCases.map { macro in
            let target = targets.map { macro.grams(in: $0).gramsText }
            let amount = figure(macro.grams(in: eaten).gramsText, of: target)
            return String(localized: "\(macro.title) : \(amount)")
        }
        return ([title, calories] + macros).joined(separator: ", ") + "."
    }

    private func figure(_ value: String, of target: String?) -> String {
        target.map { String(localized: "\(value) sur \($0)") } ?? value
    }
}

/// Numbered steps: the only content the coach writes itself.
struct CoachPlanCard: View {
    let title: String
    let steps: [CoachPlanStep]

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(verbatim: title)
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                    Text(verbatim: "\(index + 1)")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textSecondary)
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        Text(verbatim: step.label)
                            .fontWeight(.semibold)
                            .foregroundStyle(NoopTheme.textPrimary)
                        if !step.detail.isEmpty {
                            Text(verbatim: step.detail)
                                .font(.subheadline)
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let sentences = steps.enumerated().map { index, step in
            let text = [step.label, step.detail].filter { !$0.isEmpty }.joined(separator: ", ")
            return String(localized: "Étape \(index + 1) : \(text).")
        }
        return (["\(title)."] + sentences).joined(separator: " ")
    }
}

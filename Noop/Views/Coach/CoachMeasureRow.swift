import NoopCore
import SwiftUI

/// One measure behind the advice, ready to draw and to read aloud.
struct CoachMeasureLine: Identifiable {
    enum Bar {
        case notch(fraction: Double, color: Color, mark: Double?, target: ClosedRange<Double>?)
        case range(value: Double, usual: ClosedRange<Double>)
    }

    let id: String
    let name: String
    let value: String
    var state: VitalsState?
    /// Nil when there is nothing to compare the value with.
    var bar: Bar?

    var spoken: String {
        [name, value, state?.word].compactMap { $0 }.joined(separator: ", ") + "."
    }

    init(id: String, name: String, value: String, state: VitalsState? = nil, bar: Bar? = nil) {
        self.id = id
        self.name = name
        self.value = value
        self.state = state
        self.bar = bar
    }

    init?(_ measure: CoachAdvice.Measure, input: CoachAdvice.Input) {
        id = "\(measure)"
        switch measure {
        case .recovery:
            guard let score = input.recovery, let zone = input.recoveryZone else { return nil }
            name = VitalsMetric.recovery.title
            value = VitalsMetric.recovery.format(score)
            state = .recovery(zone)
            bar = .notch(fraction: score / 100, color: NoopTheme.recoveryColor(for: zone), mark: nil, target: nil)
        case .strain:
            guard let strain = input.strain else { return nil }
            let target = input.recovery == nil ? nil : input.target
            name = VitalsMetric.strain.title
            value = VitalsMetric.strain.format(strain)
            state = target.map { .strain(strain, target: $0) }
            bar = .notch(
                fraction: strain / 21, color: NoopTheme.strainCyan, mark: nil,
                target: target.map { $0.min / 21 ... $0.max / 21 }
            )
        case .sleep:
            guard let minutes = input.asleepMinutes else { return nil }
            name = VitalsMetric.sleep.title
            value = NoopTheme.formatDuration(milli: Int(minutes * 60_000))
            state = input.sleepPercent.map { .sleep(percent: $0) }
            bar = input.sleepPercent.map {
                .notch(fraction: $0 / 100, color: NoopTheme.sleepLavender, mark: nil, target: nil)
            }
        case .steps:
            guard let steps = input.steps else { return nil }
            name = VitalsTile.steps.title
            value = VitalsTile.steps.format(Double(steps))
            // During the day, a count under the usual says nothing yet.
            let isComparable = input.isPast || input.hour >= 17
            if let usual = input.usualSteps {
                let top = max(Double(steps), usual.upperBound) * 1.2
                state = .steps(Double(steps), usual: usual, showsUnder: isComparable)
                bar = .range(value: Double(steps) / top, usual: usual.lowerBound / top ... usual.upperBound / top)
            }
        case .calories:
            if let eaten = input.eatenKcal {
                name = String(localized: "Calories notées")
                value = eaten.wholeKcalText
                bar = input.goalKcal.map {
                    .notch(fraction: eaten / max(1, $0), color: NoopTheme.textPrimary, mark: nil, target: nil)
                }
            } else if let burned = input.burnedKcal {
                name = VitalsTile.calories.title
                value = burned.appFormatted(decimals: 0)
            } else {
                return nil
            }
        }
    }
}

extension VitalsState {
    static func steps(_ steps: Double, usual: ClosedRange<Double>, showsUnder: Bool) -> VitalsState? {
        let color = NoopTheme.textPrimary
        if steps < usual.lowerBound {
            return showsUnder
                ? VitalsState(level: .low, word: String(localized: "Moins que d'habitude"), color: color)
                : nil
        }
        return steps > usual.upperBound
            ? VitalsState(level: .high, word: String(localized: "Plus que d'habitude"), color: color)
            : VitalsState(level: .middle, word: String(localized: "Comme d'habitude"), color: color)
    }
}

/// Name and state on one line, figure and bar under them. Stacked at accessibility text sizes.
struct CoachMeasureRow: View {
    let line: CoachMeasureLine

    @Environment(\.dynamicTypeSize) private var typeSize

    /// Keeps the bars of the rows aligned.
    @ScaledMetric(relativeTo: .title2) private var valueWidth = 104.0

    var body: some View {
        let isStacked = typeSize.isAccessibilitySize
        let header = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))
        let figure = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))

        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            header {
                Text(verbatim: line.name)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let state = line.state {
                    StateMark(state)
                        .fontWeight(.semibold)
                }
            }
            .font(.subheadline)
            figure {
                Text(verbatim: line.value)
                    .font(.title2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(minWidth: isStacked ? nil : valueWidth, alignment: .leading)
                bar
            }
        }
        .padding(.vertical, NoopTheme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.spoken)
    }

    @ViewBuilder
    private var bar: some View {
        switch line.bar {
        case let .notch(fraction, color, mark, target):
            NotchBar(fraction: fraction, color: color, mark: mark, target: target)
        case let .range(value, usual):
            RangeBar(value: value, usual: usual, color: NoopTheme.strainCyan)
        case nil:
            EmptyView()
        }
    }
}

import NoopCore
import SwiftUI

/// The night that ended on the day: time asleep and its phases, or why there is none.
struct SleepNightCard: View {
    let day: DaySummary
    /// Over the last nights, on the home card only.
    var average: String?

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let night = NightSummary(day: day, phone: appState.phoneDay(on: day.date))
        let tint = night == nil ? NoopTheme.Tints.empty : NoopTheme.Tints.sleep
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            CardHeader(title: title, symbol: VitalsMetric.sleep.symbol, tint: tint, font: .title3)
                .accessibilityAddTraits(.isHeader)
            if let night {
                content(night)
            } else if day.sleep != nil {
                DetailNote("Aucune nuit analysée pour ce jour.")
            } else {
                noNight
            }
            if let average {
                Hairline()
                CardNote(average)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopTintedCard(tint)
    }

    /// With its date when the day above is another one.
    private var title: String {
        day.date == appState.selectedDay.date
            ? String(localized: "La nuit")
            : String(localized: "Nuit du \(NoopTheme.formatShortDate(day.date))")
    }

    @ViewBuilder
    private func content(_ night: NightSummary) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            HeroFigure(text: NoopTheme.formatDuration(milli: night.asleepMilli))
            Text("Temps dormi")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        if case .value(let percent) = VitalsReader.reading(.sleep, in: day) {
            let layout = dynamicTypeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
                : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))
            layout {
                Text("\(VitalsMetric.sleep.format(percent)) du besoin")
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                StateMark(.sleep(percent: percent))
            }
            .font(.subheadline.weight(.semibold))
        }
        if !night.phases.isEmpty {
            SegmentBar(segments: (night.phases + [night.awake].compactMap { $0 }).map { ($0.milli, $0.color) })
            boxes(night.phases)
        }
        if let awake = night.awake {
            LegendItem(name: awake.name, value: NoopTheme.formatDuration(milli: awake.milli), color: awake.color)
        }
    }

    /// One box per phase, one under the other at accessibility sizes.
    private func boxes(_ phases: [NightSummary.Phase]) -> some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        return layout {
            ForEach(phases) { phase in
                VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
                    Text(verbatim: NoopTheme.formatDuration(milli: phase.milli))
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                    HStack(spacing: NoopTheme.Space.xxs) {
                        Circle()
                            .fill(phase.color)
                            .frame(width: 8, height: 8)
                        Text(verbatim: phase.name)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
                .padding(.horizontal, isStacked ? NoopTheme.Space.s : NoopTheme.Space.xxs)
                .padding(.vertical, NoopTheme.Space.xs)
                .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Apple does not say whether reading was refused: only what the settings of Noop know is claimed.
    @ViewBuilder
    private var noNight: some View {
        DetailNote("Pas de données de sommeil")
        if !appState.showsExamples {
            if appState.healthKit.isEnabled && appState.healthKit.readsVitals {
                DetailNote("Une montre, l'iPhone ou une autre app doit enregistrer ton sommeil dans Apple Santé.")
            } else {
                NavigationLink("Régler Apple Santé") {
                    HealthKitSettingsView()
                }
                .buttonStyle(.noopSecondary)
            }
        }
    }
}

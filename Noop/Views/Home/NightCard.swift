import NoopCore
import SwiftUI

/// The night of the day. Small: time slept and the two phases that rest. Large: as on the Sleep page,
/// with the average of the week. Opens the Sleep page.
struct NightCard: View {
    var size = HomeCardSize.large
    var showsAverage = true

    @Environment(AppState.self) private var appState

    var body: some View {
        let day = appState.daySummary(on: appState.selectedDay.date)
        let content = HomeCardContent(.night, size, day.date, appState)
        if size == .small {
            small(content)
        } else {
            large(day, average: showsAverage ? content.averageText(duration) : nil)
        }
    }

    @ViewBuilder
    private func large(_ day: DaySummary, average: String?) -> some View {
        if NightSummary(day: day, phone: appState.phoneDay(on: day.date)) == nil {
            // Without a night, the card has its own button to Apple Health.
            SleepNightCard(day: day, average: average)
        } else {
            Button {
                appState.selectedTab = .sleep
            } label: {
                SleepNightCard(day: day, average: average)
            }
            .buttonStyle(.pressable)
        }
    }

    private func small(_ content: HomeCardContent) -> some View {
        let tint = content.figure == nil ? NoopTheme.Tints.empty : NoopTheme.Tints.sleep
        let phases = phases(content)
        let missing = String(localized: "Pas de données de sommeil")
        return Button {
            appState.selectedTab = .sleep
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CardHeader(title: HomeCard.night.title, symbol: VitalsMetric.sleep.symbol, tint: tint)
                TileFigure(
                    figure: content.figure.map { Figure(number: duration($0)) }, missing: missing
                )
                if !phases.isEmpty {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        ForEach(phases, id: \.self) { CardNote($0).smallNote() }
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopSmallCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(HomeCard.night.title)
        .accessibilityValue(([content.figure.map(duration) ?? missing] + phases).joined(separator: ". "))
    }

    /// "Profond 1h", those that are known.
    private func phases(_ content: HomeCardContent) -> [String] {
        let names: [(HomeCardContent.Part.Kind, String)] = [
            (.deep, String(localized: "Profond")), (.rem, String(localized: "Paradoxal")),
        ]
        return names.compactMap { kind, name in
            content.part(kind)?.value.map { "\(name) \(duration($0))" }
        }
    }

    private func duration(_ minutes: Double) -> String {
        NoopTheme.formatDuration(milli: Int(minutes * 60_000))
    }
}

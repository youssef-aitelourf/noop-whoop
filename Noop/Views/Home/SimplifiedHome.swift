import NoopCore
import SwiftUI

/// One score at a time, large, then the data as a plain list.
struct SimplifiedHome: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var index = 0
    @State private var stepsAuthorized = StepCounter.isAuthorized

    private var hasStrapData: Bool { appState.showsExamples || appState.hasWhoopData }

    /// The chosen scores. Sleep does not need the strap: its card is there even without a night.
    private var metrics: [VitalsMetric] {
        appState.homeCards.compactMap { VitalsMetric(rawValue: $0.rawValue) }
            .filter { hasStrapData || $0 == .sleep }
    }

    var body: some View {
        let metrics = metrics
        let cards = appState.homeCards
        VStack(spacing: NoopTheme.Space.m) {
            if !hasStrapData, cards.contains(.recovery) || cards.contains(.strain) { StrapTile().homeStrapMenu() }
            if !metrics.isEmpty {
                let shown = min(index, metrics.count - 1)
                ScoreCard(metric: metrics[shown])
                    .homeCardMenu(HomeCard(metrics[shown]), canResize: false)
                if metrics.count > 1 {
                    HStack(spacing: NoopTheme.Space.m) {
                        arrow("chevron.left", "Score précédent", to: (shown + metrics.count - 1) % metrics.count)
                        arrow("chevron.right", "Score suivant", to: (shown + 1) % metrics.count)
                    }
                }
            }
            ForEach(cards) { card in
                switch card {
                case .liveWorkout: LiveWorkoutHomeCard().homeCardMenu(card, canResize: false)
                case .coach: CoachCard().homeCardMenu(card, canResize: false)
                // Large and without the week chart, like the rest of this screen.
                case .sessions: SessionsCard(showsChart: false).homeCardMenu(card, canResize: false)
                case .meals: MealsCard(size: .large, showsHistory: false).homeCardMenu(card, canResize: false)
                case .night: NightCard(showsAverage: false).homeCardMenu(card, canResize: false)
                case .macros: MacrosCard(showsHistory: false).homeCardMenu(card, canResize: false)
                default: EmptyView()
                }
            }
            list
            OrganizeButton()
        }
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
        .noopFeedback(.selection, trigger: index)
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, to target: Int) -> some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy) { index = target }
        } label: {
            Image(systemName: symbol)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.noopSecondary)
        .accessibilityLabel(label)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(appState.homeCards.compactMap(\.tile)) { tile in
                let summary = TileSummary(
                    tile, appState: appState, date: appState.selectedDay.date, stepsAuthorized: stepsAuthorized
                )
                NavigationLink {
                    TileDestination(tile: tile)
                } label: {
                    HStack(spacing: NoopTheme.Space.s) {
                        CardIcon(
                            symbol: tile.symbol,
                            tint: summary.figure == nil ? NoopTheme.Tints.empty : tile.tint
                        )
                        DetailRow(name: summary.title, value: summary.figure?.text ?? "", explanation: summary.missing)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.vertical, NoopTheme.Space.xs)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(summary.title)
                .accessibilityValue(summary.spoken)
                Hairline()
            }
        }
    }
}

import NoopCore
import SwiftUI

/// The chosen cards, in their order.
struct HomeBoard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var stepsAuthorized = StepCounter.isAuthorized

    var body: some View {
        let oneColumn = dynamicTypeSize.isAccessibilitySize
        let rows = HomeItem.rows(
            appState.homeCards, resized: appState.resizedCards, oneColumn: oneColumn,
            hasStrapData: appState.showsExamples || appState.hasWhoopData
        )
        VStack(spacing: NoopTheme.Space.m) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: NoopTheme.Space.m) {
                    ForEach(row) { item in
                        switch item {
                        case .strap: StrapTile().homeStrapMenu()
                        case .card(let card):
                            self.card(card, isLarge: oneColumn)
                                .homeCardMenu(card, canResize: !oneColumn)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if rows.isEmpty {
                EmptyStateView(symbol: "square.grid.2x2", message: "Aucune carte sélectionnée.")
            }
            OrganizeButton()
        }
        // Permission is not observable: read it again when coming back from the steps page.
        .onAppear { stepsAuthorized = StepCounter.isAuthorized }
    }

    @ViewBuilder
    private func card(_ card: HomeCard, isLarge: Bool) -> some View {
        let date = appState.selectedDay.date
        let isWide = card.isFullWidth(resized: appState.resizedCards)
        switch card {
        case .coach: CoachCard()
        case .recovery:
            score(.recovery, isLarge: isLarge, isWide: isWide, date: date)
        case .strain:
            if isLarge { ScoreCard(metric: .strain) } else { ScoreTile(metric: .strain) }
        case .sleep:
            score(.sleep, isLarge: isLarge, isWide: isWide, date: date)
        case .sessions: SessionsCard()
        case .meals: MealsCard()
        case .night: NightCard()
        case .macros: MacrosCard()
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory:
            if let tile = card.tile { DataTile(tile: tile, stepsAuthorized: stepsAuthorized, isWide: isWide) }
        }
    }

    @ViewBuilder
    private func score(_ metric: VitalsMetric, isLarge: Bool, isWide: Bool, date: String) -> some View {
        if isLarge {
            ScoreCard(metric: metric)
        } else if isWide {
            WideScoreTile(metric: metric, date: date)
        } else {
            ScoreTile(metric: metric)
        }
    }
}

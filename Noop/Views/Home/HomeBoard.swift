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
            appState.homeCards, oneColumn: oneColumn,
            hasStrapData: appState.showsExamples || appState.hasWhoopData
        )
        VStack(spacing: NoopTheme.Space.m) {
            ForEach(rows, id: \.self) { row in
                HStack(spacing: NoopTheme.Space.m) {
                    ForEach(row) { item in
                        switch item {
                        case .strap: StrapTile()
                        case .card(let card): self.card(card, isLarge: oneColumn)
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
        switch card {
        case .coach: CoachCard()
        case .recovery:
            if isLarge { ScoreCard(metric: .recovery) } else { WideScoreTile(metric: .recovery, date: date) }
        case .strain:
            if isLarge { ScoreCard(metric: .strain) } else { ScoreTile(metric: .strain) }
        case .sleep:
            if isLarge { ScoreCard(metric: .sleep) } else { WideScoreTile(metric: .sleep, date: date) }
        case .sessions: SessionsCard()
        case .meals: MealsCard()
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory:
            if let tile = card.tile { DataTile(tile: tile, stepsAuthorized: stepsAuthorized) }
        }
    }
}

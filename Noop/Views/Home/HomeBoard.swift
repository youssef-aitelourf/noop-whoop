import NoopCore
import SwiftUI

/// The chosen cards, in their order.
struct HomeBoard: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var stepsAuthorized = StepCounter.isAuthorized

    var body: some View {
        let oneColumn = dynamicTypeSize.isAccessibilitySize
        let hasStrapData = appState.showsExamples || appState.hasWhoopData
        let showsRings = HomeBoardFilter.showsThreeScoresRow(hasStrapData: hasStrapData, oneColumn: oneColumn)
        let filteredCards = HomeBoardFilter.cardsForGrid(
            appState.homeCards, resized: appState.resizedCards,
            hasStrapData: hasStrapData, oneColumn: oneColumn
        )
        let rows = HomeItem.rows(
            filteredCards, resized: appState.resizedCards, oneColumn: oneColumn,
            hasStrapData: hasStrapData
        )
        VStack(spacing: NoopTheme.Space.m) {
            if showsRings {
                VStack(spacing: NoopTheme.Space.xxs) {
                    ThreeScoresRow(date: appState.selectedDay.date)
                    if let origin = appState.daysOrigin { CalculationStampLine(origin: origin) }
                }
            }
            ForEach(rows, id: \.self) { row in
                let isHalf = !oneColumn && !row[0].isFullWidth(resized: appState.resizedCards)
                HStack(spacing: NoopTheme.Space.m) {
                    ForEach(row) { item in
                        switch item {
                        case .strap: StrapTile().homeStrapMenu()
                        case .card(let card):
                            self.card(card, oneColumn: oneColumn)
                                .squareCard(isHalf)
                                // Very large text shows a score the same way at both sizes.
                                .homeCardMenu(card, canResize: card != .liveWorkout && !(oneColumn && card.isScore))
                        }
                    }
                    // Alone on its row, a small card stays a square.
                    if isHalf && row.count == 1 {
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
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
    private func card(_ card: HomeCard, oneColumn: Bool) -> some View {
        let size = card.size(resized: appState.resizedCards)
        switch card {
        case .liveWorkout: LiveWorkoutHomeCard()
        case .coach: CoachCard(isLarge: size == .large)
        case .recovery: score(.recovery, size: size, oneColumn: oneColumn)
        case .strain: score(.strain, size: size, oneColumn: oneColumn)
        case .sleep: score(.sleep, size: size, oneColumn: oneColumn)
        case .sessions: SessionsCard(size: size)
        case .meals: MealsCard(size: size)
        case .night: NightCard(size: size)
        case .macros: MacrosCard(size: size)
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory:
            if let tile = card.tile { DataTile(tile: tile, size: size, stepsAuthorized: stepsAuthorized) }
        }
    }

    @ViewBuilder
    private func score(_ metric: VitalsMetric, size: HomeCardSize, oneColumn: Bool) -> some View {
        if oneColumn {
            ScoreCard(metric: metric)
        } else if size == .large {
            LargeScoreTile(metric: metric, date: appState.selectedDay.date)
        } else {
            ScoreTile(metric: metric)
        }
    }
}

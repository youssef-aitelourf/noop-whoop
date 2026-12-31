import NoopCore
import SwiftUI

/// The point of the day, or its advice while there is none. Opens the coach.
struct CoachCard: View {
    var isLarge = true

    @Environment(AppState.self) private var appState

    var body: some View {
        // Every minute: a moment over 3 hours old gives way to the card of now.
        TimelineView(.everyMinute) { _ in
            if let board = DayPointBoard(appState, now: AppClock.now) {
                if isLarge {
                    DayPointCard(board: board)
                } else {
                    DayPointTile(board: board)
                }
            } else {
                CoachAdviceCard(isLarge: isLarge)
            }
        }
        // The live figures count the meals, even when no meal card is on the page.
        .loadsMeals(on: appState.selectedDay.date, from: appState.nutrition)
    }
}

/// The advice of the day. Half a row only has room for its title.
private struct CoachAdviceCard: View {
    let isLarge: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        let input = appState.coachAdviceInput
        let wording = CoachAdviceWording(
            advice: CoachAdvice(input), input: input, healthEnabled: appState.healthKit.isEnabled
        )
        Button {
            appState.showCoach = true
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CardHeader(title: String(localized: "Coach"), symbol: CoachLogo.symbol, tint: NoopTheme.Tints.neutral)
                Text(verbatim: wording.title)
                    .font(isLarge ? .title3.weight(.semibold) : .headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                if isLarge {
                    Text(verbatim: wording.reason)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: isLarge ? nil : .infinity, alignment: .topLeading)
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre le coach")
    }
}

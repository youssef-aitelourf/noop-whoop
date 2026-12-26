import NoopCore
import SwiftUI

/// The advice of the day. Opens the coach.
struct CoachCard: View {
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
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(verbatim: wording.reason)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Ouvre le coach")
    }
}

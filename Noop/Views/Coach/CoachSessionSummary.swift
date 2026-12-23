import NoopCore
import SwiftUI

/// A suggested session: sport, when, how long, what it burns and its exercises.
struct CoachSessionSummary: View {
    let session: ManualSession
    let isEstimated: Bool

    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: WhoopSports.meta(for: session.sportId).localizedName)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(verbatim: "\(CoachWording.day(session.date)) · \(SessionTime.text(session.start)) · \(SessionTime.duration(session.minutes))")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                if let kilograms {
                    let burned = EnergyExpenditure.kilocalories(of: session, kilograms: kilograms)
                    Text("Environ \(burned.wholeKcalText) en plus du repos")
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textPrimary)
                }
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            ExerciseList(session: session)
            if isEstimated {
                Label("Heure et durée à vérifier.", systemImage: "clock.badge.questionmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.recoveryYellow)
            }
        }
    }

    private var kilograms: Double? {
        WeightLog.value(on: session.date, in: appState.weights) ?? appState.weights.first?.kilograms
    }
}

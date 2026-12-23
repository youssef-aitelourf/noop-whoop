import NoopCore
import SwiftUI

/// Recovery, strain and sleep of the day the coach talks about.
struct CoachSummaryCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let day = appState.coachDay
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text(verbatim: NoopTheme.formatShortDate(day.date))
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: NoopTheme.Space.m) { values(day) }
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xs) { values(day) }
                }
            }
            if appState.coachSource == .local {
                Hairline()
                Button {
                    appState.showSettings = true
                } label: {
                    Label(
                        appState.nutrition.needsPassword ? "Se reconnecter" : "Ajouter une clé",
                        systemImage: appState.nutrition.needsPassword ? "person.crop.circle" : "key"
                    )
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(NoopTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.pressable)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private func values(_ day: DaySummary) -> some View {
        value(
            VitalsMetric.recovery.title,
            day.recovery?.score.map { VitalsMetric.recovery.format($0.recoveryScore) },
            color: day.recovery?.score == nil ? NoopTheme.textPrimary : NoopTheme.recoveryColor(for: day.recoveryZone)
        )
        value(
            String(localized: "Strain"),
            day.cycle?.score.map { VitalsMetric.strain.format($0.strain) },
            color: NoopTheme.strainCyan
        )
        value(
            String(localized: "Sommeil"),
            day.sleep?.score.map { VitalsMetric.sleep.format($0.sleepPerformancePercentage) },
            color: NoopTheme.sleepLavender
        )
    }

    private func value(_ name: String, _ value: String?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: name)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(verbatim: value ?? "–")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

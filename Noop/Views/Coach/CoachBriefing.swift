import NoopCore
import SwiftUI

/// The top of the coach panel: one advice computed on the iPhone, what it rests on, and questions to send.
struct CoachBriefing: View {
    let submit: (String) -> Void

    @Environment(AppState.self) private var appState

    var body: some View {
        let date = appState.coachDay.date
        let input = appState.coachAdviceInput
        let advice = CoachAdvice(input, page: appState.selectedTab)
        let wording = CoachAdviceWording(advice: advice, input: input, healthEnabled: appState.healthKit.isEnabled)
        let measures = advice.measures.compactMap { CoachMeasureLine($0, input: input) }
        let missing = missingLines(on: date)

        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: stamp(date))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textSecondary)
                Text(verbatim: wording.title)
                    .font(.largeTitle.weight(.bold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: wording.reason)
                    .foregroundStyle(NoopTheme.textSecondary)
                ListenButton {
                    ([wording.title, wording.reason] + measures.map(\.spoken) + missing).joined(separator: " ")
                }
            }

            if !measures.isEmpty || !missing.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(measures) { measure in
                        Hairline()
                        CoachMeasureRow(line: measure)
                    }
                    ForEach(missing, id: \.self) { line in
                        Hairline()
                        Text(verbatim: line)
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)
                            .padding(.vertical, NoopTheme.Space.s)
                    }
                }
            }

            if appState.coachSource == .local { connectionLink }

            VStack(spacing: 0) {
                ForEach(advice.questions, id: \.self) { question in
                    Hairline()
                    CoachQuestionRow(text: question.text(on: date)) { submit(question.text(on: date)) }
                }
                Hairline()
            }
            .disabled(appState.isSendingCoach)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The meals of the day may not have been opened yet.
        .task(id: date) {
            guard appState.nutrition.isConnected, !appState.nutrition.needsPassword else { return }
            try? await appState.nutrition.loadDay(date)
        }
    }

    private func stamp(_ date: String) -> String {
        guard date == LocalDay.today else {
            return String(localized: "Le point du \(NoopTheme.formatShortDate(date))")
        }
        let time = Date().formatted(.dateTime.hour().minute().locale(AppLocale.current))
        return String(localized: "Le point de \(time)")
    }

    /// A score that is not there is said, with what would give it.
    private func missingLines(on date: String) -> [String] {
        VitalsMetric.allCases.compactMap { metric in
            appState.missingReason(metric, on: date).map {
                String(localized: "\(metric.title) : \($0.label)")
            }
        }
    }

    private var connectionLink: some View {
        Button {
            appState.openSettingsFromCoach()
        } label: {
            Label(
                appState.nutrition.needsPassword ? "Se reconnecter" : "Ajouter une clé",
                systemImage: appState.nutrition.needsPassword ? "person.crop.circle" : "key"
            )
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.pressable)
    }
}

/// A question that is sent as soon as it is touched.
private struct CoachQuestionRow: View {
    let text: String
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: NoopTheme.Space.s) {
                Text(verbatim: text)
                    .foregroundStyle(isEnabled ? NoopTheme.textPrimary : NoopTheme.textMuted)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, NoopTheme.Space.s)
            .frame(minHeight: 44)
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Envoie la question au coach")
    }
}

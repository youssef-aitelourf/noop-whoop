import NoopCore
import SwiftUI

/// Steps a day: typed, or changed by steps of 500. Left empty, the usual steps stand for it.
struct StepGoalEditor: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize

    private var usual: Int? {
        StepGoal.resolved(chosen: nil, steps: appState.stepsByDay, before: LocalDay.today)?.steps
    }

    private var typed: Int? { Int(text.filter { !$0.isWhitespace }) }

    /// What the buttons start from.
    private var shown: Int { typed ?? usual ?? 8000 }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Pas par jour")
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            // Beside the field, the two buttons leave it no room at the largest text sizes.
            if typeSize.isAccessibilitySize {
                field
                HStack(spacing: NoopTheme.Space.xs) {
                    minusButton
                    plusButton
                }
            } else {
                HStack(spacing: NoopTheme.Space.xs) {
                    minusButton
                    field
                    plusButton
                }
            }
            Text(verbatim: usualText)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .noopCard()
    }

    private var usualText: String {
        guard let usual else {
            return String(localized: "Tes pas habituels seront connus après une semaine de mesures.")
        }
        return String(localized: "Tes pas habituels : \(VitalsTile.steps.format(Double(usual))) par jour.")
    }

    /// Written like the fields of the macros below it.
    private var field: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            TextField(usual.map(String.init) ?? "–", text: $text)
                .keyboardType(.numberPad)
                .focused(isFocused)
                .multilineTextAlignment(.trailing)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityLabel("Pas par jour")
            Text("pas")
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .noopField(isFocused: isFocused.wrappedValue)
    }

    private var minusButton: some View {
        button("minus", label: "Retirer 500 pas") { set(shown - StepGoal.step) }
            .disabled(shown <= StepGoal.range.lowerBound)
    }

    private var plusButton: some View {
        button("plus", label: "Ajouter 500 pas") { set(shown + StepGoal.step) }
            .disabled(shown >= StepGoal.range.upperBound)
    }

    private func button(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .accessibilityLabel(label)
    }

    private func set(_ value: Int) {
        isFocused.wrappedValue = false
        text = String(min(StepGoal.range.upperBound, max(StepGoal.range.lowerBound, value)))
    }
}

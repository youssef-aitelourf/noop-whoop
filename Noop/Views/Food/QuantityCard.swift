import NoopCore
import SwiftUI

struct QuantityCard: View {
    @Binding var choice: ServingChoice
    var isEditing: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Quantité")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: NoopTheme.Space.s) {
                stepButton("minus", label: Text("Diminuer la quantité"), isEnabled: choice.canDecrease) {
                    choice.decrease()
                }
                TextField("Quantité", text: $choice.text)
                    .keyboardType(.decimalPad)
                    .focused(isEditing)
                    .multilineTextAlignment(.center)
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .noopField(isFocused: isEditing.wrappedValue)
                stepButton("plus", label: Text("Augmenter la quantité"), isEnabled: choice.canIncrease) {
                    choice.increase()
                }
            }

            Menu {
                Picker("Portion", selection: Binding(get: { choice.portion.label }, set: { choice.select($0) })) {
                    ForEach(choice.options, id: \.label) { portion in
                        Text(verbatim: ServingChoice.name(of: portion)).tag(portion.label)
                    }
                }
            } label: {
                FieldMenuLabel(text: ServingChoice.name(of: choice.portion))
            }
            .frame(maxWidth: .infinity)
            .accessibilityLabel(Text("Portion"))
            .accessibilityValue(Text(verbatim: ServingChoice.name(of: choice.portion)))

            if let problem = choice.problem {
                Text(verbatim: problem)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.recoveryYellow)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private func stepButton(
        _ symbol: String, label: Text, isEnabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

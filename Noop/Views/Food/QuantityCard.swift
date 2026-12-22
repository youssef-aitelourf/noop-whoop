import NoopCore
import SwiftUI

struct QuantityCard: View {
    @Binding var choice: ServingChoice
    var isEditing: FocusState<Bool>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quantité")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 12) {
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
                    .padding(8)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(NoopTheme.cardElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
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
                Text(verbatim: ServingChoice.name(of: choice.portion))
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.bordered)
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
                .frame(minWidth: 28, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}

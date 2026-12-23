import SwiftUI

/// The duration of a session, typed or changed by five minutes.
struct SessionDurationField: View {
    static let range = 5...600
    private static let step = 5

    @Binding var text: String
    var isTyping: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            stepButton("minus", label: "5 minutes de moins", offset: -Self.step)
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xxs) {
                TextField("Durée", text: $text)
                    .keyboardType(.numberPad)
                    .focused(isTyping)
                    .multilineTextAlignment(.trailing)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize()
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .accessibilityLabel("Durée en minutes")
                Text(verbatim: "min")
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .noopField(isFocused: isTyping.wrappedValue)
            .contentShape(Rectangle())
            .onTapGesture { isTyping.wrappedValue = true }
            stepButton("plus", label: "5 minutes de plus", offset: Self.step)
        }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, offset: Int) -> some View {
        Button {
            isTyping.wrappedValue = false
            let next = (Int(text) ?? 60) + offset
            text = String(min(Self.range.upperBound, max(Self.range.lowerBound, next)))
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .accessibilityLabel(label)
    }
}

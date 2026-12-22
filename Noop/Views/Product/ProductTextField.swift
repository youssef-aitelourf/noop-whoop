import SwiftUI

/// Labelled input of the product editor.
struct ProductTextField<Field: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var text: String
    let field: Field
    var focus: FocusState<Field?>.Binding
    var isDecimal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            TextField("", text: $text)
                .keyboardType(isDecimal ? .decimalPad : .default)
                .textInputAutocapitalization(.sentences)
                .autocorrectionDisabled()
                .focused(focus, equals: field)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .padding(10)
                .frame(minHeight: 44)
                .background(NoopTheme.cardElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel(Text(title))
        }
    }
}

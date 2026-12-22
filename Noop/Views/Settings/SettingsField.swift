import SwiftUI

/// Labelled text input. Secrets are always masked.
struct SettingsField: View {
    let title: LocalizedStringKey
    let prompt: String
    @Binding var text: String
    var isSecret = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
            input
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(NoopTheme.textPrimary)
                .padding(10)
                .frame(minHeight: 44)
                .background(NoopTheme.cardElevated)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private var input: some View {
        if isSecret {
            SecureField(prompt, text: $text)
        } else {
            TextField(prompt, text: $text)
        }
    }
}

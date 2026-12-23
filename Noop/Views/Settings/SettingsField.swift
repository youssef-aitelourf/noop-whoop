import SwiftUI

/// Labelled text input. Secrets are always masked.
struct SettingsField: View {
    let title: LocalizedStringKey
    let prompt: String
    @Binding var text: String
    var isSecret = false

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
            input
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(NoopTheme.textPrimary)
                .focused($isFocused)
                .noopField(isFocused: isFocused)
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

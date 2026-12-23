import SwiftUI

struct SettingsChoiceCard: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: NoopTheme.Space.s) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? NoopTheme.accent : NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .noopCard()
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: isSelected) { _, selected in selected }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

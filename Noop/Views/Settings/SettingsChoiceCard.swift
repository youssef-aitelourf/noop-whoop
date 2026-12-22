import SwiftUI

struct SettingsChoiceCard: View {
    let title: String
    let detail: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? NoopTheme.strainCyan : NoopTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .noopCard(padding: 14)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

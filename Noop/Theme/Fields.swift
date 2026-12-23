import SwiftUI

extension View {
    /// Field: soft fill, accent ring while focused. Directly on the background, fill it with `NoopTheme.card`.
    func noopField(isFocused: Bool = false, fill: Color = NoopTheme.cardElevated) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
        return self
            .padding(.horizontal, NoopTheme.Space.s)
            .padding(.vertical, NoopTheme.Space.xs)
            .frame(minHeight: 44)
            .background(fill, in: shape)
            .noopContrastOutline(shape)
            .overlay {
                if isFocused { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
            }
    }
}

/// Label of a menu that picks a value: looks like a field.
struct FieldMenuLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            Text(verbatim: text)
                .multilineTextAlignment(.leading)
            Image(systemName: "chevron.up.chevron.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
        }
        .foregroundStyle(NoopTheme.textPrimary)
        .noopField()
    }
}

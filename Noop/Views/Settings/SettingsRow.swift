import SwiftUI

struct SettingsRow: View {
    let title: LocalizedStringKey
    let value: String
    /// Icon of the row, in the side menu.
    var symbol: String?
    /// The value under the title, where the width is short.
    var alwaysStacks = false

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { alwaysStacks || dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        HStack(spacing: NoopTheme.Space.s) {
            if let symbol, !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: symbol)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            }
            layout {
                Text(title)
                    .foregroundStyle(NoopTheme.textPrimary)
                if !isStacked {
                    Spacer(minLength: 0)
                }
                // An empty line under the title would push it up.
                if !value.isEmpty {
                    Text(value)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)

            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textMuted)
                .accessibilityHidden(true)
        }
        .padding(.vertical, NoopTheme.Space.s)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var layout: AnyLayout {
        isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
    }
}

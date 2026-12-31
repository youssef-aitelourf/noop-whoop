import SwiftUI

struct DetailSection<Content: View>: View {
    let title: LocalizedStringKey
    /// The color of its page, for a card of a few figures; nil keeps the plain card.
    var tint: Tint?
    @ViewBuilder var content: Content

    var body: some View {
        let stack = VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(title)
                .font(NoopTheme.Fonts.sectionTitle)
                .foregroundStyle(tint?.ink ?? NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        if let tint {
            stack.noopTintedCard(tint)
        } else {
            stack.noopCard()
        }
    }
}

/// A named value, with an optional remark under the value and explanation under the name.
struct DetailRow: View {
    let name: String
    let value: String
    var remark: String?
    var remarkColor = NoopTheme.textSecondary
    var explanation: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                    nameText
                    Spacer(minLength: 0)
                    valueText
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    nameText
                    valueText
                }
            }
            if let remark {
                Text(verbatim: remark)
                    .font(NoopTheme.Fonts.note.weight(.semibold))
                    .foregroundStyle(remarkColor)
            }
            if let explanation {
                Text(verbatim: explanation)
                    .font(NoopTheme.Fonts.note)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var nameText: some View {
        Text(verbatim: name)
            .font(NoopTheme.Fonts.rowName)
            .foregroundStyle(NoopTheme.textPrimary)
    }

    private var valueText: some View {
        Text(verbatim: value)
            .font(NoopTheme.Fonts.rowValue)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textPrimary)
    }
}

struct DetailNote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(NoopTheme.Fonts.note)
            .foregroundStyle(NoopTheme.textSecondary)
    }
}

import SwiftUI

struct DetailSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(title)
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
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
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(remarkColor)
            }
            if let explanation {
                Text(verbatim: explanation)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var nameText: some View {
        Text(verbatim: name)
            .font(.body)
            .foregroundStyle(NoopTheme.textPrimary)
    }

    private var valueText: some View {
        Text(verbatim: value)
            .font(.body.weight(.semibold))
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
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
    }
}

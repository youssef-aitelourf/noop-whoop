import NoopCore
import SwiftUI

/// Three equal boxes, one under the other at accessibility sizes.
struct MacroBoxes: View {
    /// Nil while the quantity cannot be read.
    let nutrients: Nutrients?
    /// Adds the share of each macro in percent.
    var shares: MacroShares?

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        layout {
            ForEach(Macro.allCases) { macro in
                box(macro)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func box(_ macro: Macro) -> some View {
        let grams = nutrients.map { macro.grams(in: $0).gramsText } ?? "–"
        let percent = shares.map { "\(macro.share(in: $0))\u{00A0}%" }
        return VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
            Text(verbatim: grams)
                .font(.headline.monospacedDigit())
                .foregroundStyle(macro.color)
                .contentTransition(.numericText())
            Text(macro.title)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            if let percent {
                Text(verbatim: percent)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .padding(.horizontal, isStacked ? NoopTheme.Space.s : NoopTheme.Space.xxs)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [macro.title, grams, percent].compactMap { $0 }.joined(separator: ", ")))
    }
}

/// "30 g   P 2,5   G 18   L 0,5". One text, so that it wraps between two figures.
struct MacroText: View {
    let quantity: String
    let nutrients: Nutrients

    var body: some View {
        Text(details)
            .accessibilityLabel(Text(verbatim: ([quantity] + nutrients.spokenMacros).joined(separator: ", ")))
    }

    private var details: AttributedString {
        var text = AttributedString(quantity)
        for macro in Macro.allCases {
            var letter = AttributedString("   \(macro.letter)\u{00A0}")
            letter.foregroundColor = macro.color
            letter.font = .subheadline.weight(.semibold)
            text += letter + AttributedString(NutritionFigure.text(macro.grams(in: nutrients)))
        }
        // What has no color or font of its own.
        var base = AttributeContainer()
        base.foregroundColor = NoopTheme.textSecondary
        base.font = .subheadline.monospacedDigit()
        text.mergeAttributes(base, mergePolicy: .keepCurrent)
        return text
    }
}

extension Nutrients {
    /// "Protéines 2,5 g": the letters alone would not say which macro it is.
    var spokenMacros: [String] {
        Macro.allCases.map { "\($0.title) \($0.grams(in: self).gramsText)" }
    }
}

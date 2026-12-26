import SwiftUI

/// The icon of a card in its ink, on a rounded square of the page's background.
struct CardIcon: View {
    let symbol: String
    let tint: Tint

    @ScaledMetric(relativeTo: .subheadline) private var scaledSide = 30.0

    var body: some View {
        let side = min(scaledSide, 52)
        Group {
            if symbol == CoachLogo.symbol {
                CoachLogo()
                    .frame(width: side * 0.66, height: side * 0.66)
            } else {
                Image(systemName: symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side * 0.55, height: side * 0.55)
                    .foregroundStyle(tint.ink)
            }
        }
            .frame(width: side, height: side)
            .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Icon and title of a card. The title goes under the icon when it does not fit beside it.
struct CardHeader: View {
    let title: String
    let symbol: String
    let tint: Tint
    var font = Font.subheadline

    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            stacking
        } else {
            HStack(spacing: NoopTheme.Space.xs) {
                CardIcon(symbol: symbol, tint: tint)
                // A long title gets smaller: on a second line it would push the figure down.
                name
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
    }

    private var stacking: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: NoopTheme.Space.xs) {
                CardIcon(symbol: symbol, tint: tint)
                name.fixedSize()
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CardIcon(symbol: symbol, tint: tint)
                name.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var name: some View {
        Text(verbatim: title)
            .font(font.weight(options.figureStyle.labelWeight))
            .foregroundStyle(tint.ink)
    }
}

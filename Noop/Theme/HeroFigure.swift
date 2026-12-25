import SwiftUI

/// The big number of a screen or a tile, in the chosen figure style.
struct HeroFigure: View {
    enum Size { case hero, tile }

    let text: String
    let unit: String?
    var size: Size
    /// Nil follows the setting; set to show a style as a sample.
    var style: FigureStyle?

    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.legibilityWeight) private var legibilityWeight
    @ScaledMetric(relativeTo: .largeTitle) private var heroPoints = 56.0
    @ScaledMetric(relativeTo: .title) private var tilePoints = 32.0

    init(text: String, unit: String? = nil, size: Size = .hero, style: FigureStyle? = nil) {
        self.text = text
        self.unit = unit
        self.size = size
        self.style = style
    }

    var body: some View {
        let style = style ?? options.figureStyle
        let points = size == .hero ? heroPoints : tilePoints
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xxs) {
            Text(spaced(tracking: points * style.tracking, thousands: points * 0.06))
                // Bold Text of iOS wins over the lighter styles. No fixed-width digits: they leave
                // holes around the "1", and nothing shifts next to a figure that stands alone.
                .font(.system(size: points, weight: legibilityWeight == .bold ? .bold : style.weight))
                .fontWidth(style.width)
                .foregroundStyle(NoopTheme.textPrimary)
                .contentTransition(.numericText())
            if let unit {
                Text(verbatim: unit)
                    .font((size == .hero ? Font.title2 : .subheadline).weight(style.labelWeight))
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityElement(children: .combine)
    }

    /// Digits this close would swallow the narrow space of the thousands: it gets some room back.
    private func spaced(tracking: Double, thousands: Double) -> AttributedString {
        var figure = AttributedString(text)
        figure.tracking = tracking
        for index in figure.characters.indices where figure.characters[index] == "\u{202F}" {
            figure[index..<figure.characters.index(after: index)].tracking = thousands
        }
        return figure
    }
}

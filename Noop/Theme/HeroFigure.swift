import SwiftUI

/// The big number of a screen or a tile, in the expanded system font.
struct HeroFigure: View {
    enum Size { case hero, tile }

    let text: String
    let unit: String?
    var size: Size

    @ScaledMetric(relativeTo: .largeTitle) private var heroPoints = 56.0
    @ScaledMetric(relativeTo: .title) private var tilePoints = 32.0

    init(text: String, unit: String? = nil, size: Size = .hero) {
        self.text = text
        self.unit = unit
        self.size = size
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: text)
                .font(.system(size: size == .hero ? heroPoints : tilePoints, weight: .bold))
                .fontWidth(.expanded)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .contentTransition(.numericText())
            if let unit {
                Text(verbatim: unit)
                    .font(size == .hero ? .title2.weight(.semibold) : .subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .accessibilityElement(children: .combine)
    }
}

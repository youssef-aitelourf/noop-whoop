import SwiftUI

extension View {
    /// A card on half a row: as tall as it is wide. Taller only if larger texts need it, never cut.
    func squareCard(_ isSquare: Bool = true) -> some View {
        modifier(SquareCard(isSquare: isSquare))
    }

    /// The surface of such a card. Its margins above and under are a bit thinner than the ones of a full row.
    func noopSmallCard(_ tint: Tint) -> some View {
        self
            .padding(.horizontal, NoopTheme.Space.m)
            .padding(.vertical, NoopTheme.Space.s)
            .noopTintedCard(tint, padding: 0)
    }

    /// A line under the figure of a small card: one line, a bit smaller rather than two.
    func smallNote() -> some View { modifier(SmallNote()) }
}

private struct SquareCard: ViewModifier {
    let isSquare: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        // In one column the cards take the whole row.
        if isSquare && !typeSize.isAccessibilitySize {
            SquareLayout { content }
        } else {
            content
        }
    }
}

private struct SmallNote: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content
            .lineLimit(typeSize > .xLarge ? nil : 1)
            .minimumScaleFactor(0.75)
    }
}

private struct SquareLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let card = subviews.first else { return .zero }
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 160, height: 160)).width
        guard width.isFinite else { return CGSize(width: width, height: width) }
        let needed = card.sizeThatFits(ProposedViewSize(width: width, height: width)).height
        // The other card of the row may be taller: both stay alike.
        let row = proposal.height.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return CGSize(width: width, height: max(width, needed, row))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

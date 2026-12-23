import SwiftUI

extension View {
    /// Card: surface contrast only. Use `NoopTheme.Space.screen` as padding for a hero card.
    func noopCard(padding: CGFloat = NoopTheme.Space.m) -> some View {
        self
            .padding(padding)
            .background(
                NoopTheme.card,
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
            )
    }

    /// Floating bar or banner: glass on iOS 26, thin material before.
    @ViewBuilder
    func noopGlass(in shape: some Shape) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
        }
    }
}

/// Line between two rows of a same card.
struct Hairline: View {
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        Rectangle()
            .fill(NoopTheme.separator)
            .frame(height: 1 / displayScale)
    }
}

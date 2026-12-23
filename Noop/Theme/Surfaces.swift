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

extension View {
    /// Main action at the bottom of a screen.
    func noopActionBar() -> some View {
        self
            // Larger labels would take several lines and hide the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.bottom, NoopTheme.Space.xs)
            .noopFadeBackdrop()
    }

    /// Behind a bottom bar: what scrolls under it fades into the background, down to the screen edge.
    func noopFadeBackdrop(fade: CGFloat = NoopTheme.Space.l) -> some View {
        self
            .padding(.top, fade)
            .background {
                VStack(spacing: 0) {
                    LinearGradient(
                        colors: [NoopTheme.background.opacity(0), NoopTheme.background],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: fade)
                    // Opaque behind the bar: glass and disabled buttons are translucent.
                    NoopTheme.background
                }
                .ignoresSafeArea(edges: .bottom)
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

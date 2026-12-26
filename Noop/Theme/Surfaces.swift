import SwiftUI

extension View {
    /// Card: a fill, outlined with increased contrast only. Use `NoopTheme.Space.screen` as padding for a hero card.
    func noopCard(padding: CGFloat = NoopTheme.Space.m) -> some View {
        filledCard(NoopTheme.card, padding: padding)
    }

    /// Card in the color of what it is about. The empty part of its bars is the page's background.
    func noopTintedCard(_ tint: Tint, padding: CGFloat = NoopTheme.Space.m) -> some View {
        environment(\.barTrack, NoopTheme.background)
            .filledCard(tint.fill, padding: padding)
    }

    private func filledCard(_ fill: Color, padding: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        return self
            .padding(padding)
            .background(fill, in: shape)
            .noopContrastOutline(shape)
    }

    /// Outlined tile without fill. `outline` carries a state, such as the recovery color.
    func noopTile(outline: Color? = nil, padding: CGFloat = NoopTheme.Space.m) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        return self
            .padding(padding)
            .modifier(Outline(shape: shape, color: outline ?? NoopTheme.outline, onlyHighContrast: false))
            .contentShape(shape)
    }

    /// For a filled surface, which would blend into the background with increased contrast.
    func noopContrastOutline(_ shape: some Shape) -> some View {
        modifier(Outline(shape: shape, color: NoopTheme.outline, onlyHighContrast: true))
    }

    /// Floating bar or banner: glass on iOS 26, thin material before.
    func noopGlass(in shape: some Shape) -> some View {
        glass(in: shape).noopContrastOutline(shape)
    }

    @ViewBuilder
    private func glass(in shape: some Shape) -> some View {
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
            .accessibilityShowsLargeContentViewer()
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

private struct Outline<S: Shape>: ViewModifier {
    let shape: S
    let color: Color
    let onlyHighContrast: Bool

    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content.overlay {
            if !onlyHighContrast || contrast == .increased {
                // Twice the width, clipped: the line stays inside any shape.
                shape.stroke(color, lineWidth: NoopTheme.outlineWidth * 2)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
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

import SwiftUI

/// Slight shrink while touched, none with Reduce Motion.
private struct PressEffect: ViewModifier {
    let isPressed: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .animation(.easeOut(duration: 0.15), value: isPressed)
    }
}

/// Tappable card or pill: the label keeps its own look.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
            .modifier(PressEffect(isPressed: configuration.isPressed))
    }
}

/// Full-width capsule, 50 pt high at least.
struct NoopButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, destructive }

    let kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        Face(kind: kind, configuration: configuration)
    }

    private struct Face: View {
        let kind: Kind
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                .multilineTextAlignment(.center)
                .foregroundStyle(foreground)
                .tint(foreground)
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.xs)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(fill, in: Capsule())
                .contentShape(Capsule())
                .modifier(PressEffect(isPressed: configuration.isPressed))
        }

        private var foreground: Color {
            guard isEnabled else { return NoopTheme.textSecondary }
            return switch kind {
            case .primary: NoopTheme.onAccent
            case .secondary: NoopTheme.textPrimary
            case .destructive: NoopTheme.recoveryRed
            }
        }

        private var fill: Color {
            guard isEnabled else { return NoopTheme.track }
            return switch kind {
            case .primary: NoopTheme.accent
            case .secondary: NoopTheme.cardElevated
            case .destructive: NoopTheme.recoveryRed.opacity(0.12)
            }
        }
    }
}

/// Round 44 pt button around an SF Symbol.
struct NoopIconButtonStyle: ButtonStyle {
    var ink = NoopTheme.textPrimary
    var fill = NoopTheme.track

    func makeBody(configuration: Configuration) -> some View {
        Face(ink: ink, fill: fill, configuration: configuration)
    }

    private struct Face: View {
        let ink: Color
        let fill: Color
        let configuration: Configuration

        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.body.weight(.semibold))
                // Larger symbols would spill out of the circle.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .accessibilityShowsLargeContentViewer()
                .foregroundStyle(isEnabled ? ink : NoopTheme.textMuted.opacity(0.5))
                .frame(minWidth: 44, minHeight: 44)
                .background(fill, in: Circle())
                .noopContrastOutline(Circle())
                .contentShape(Circle())
                .modifier(PressEffect(isPressed: configuration.isPressed))
        }
    }
}

/// Compact capsule, as wide as its label.
struct NoopPillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(NoopTheme.textPrimary)
            .padding(.horizontal, NoopTheme.Space.m)
            .padding(.vertical, NoopTheme.Space.xs)
            .frame(minWidth: 44, minHeight: 44)
            .background(NoopTheme.cardElevated, in: Capsule())
            .noopContrastOutline(Capsule())
            .contentShape(Capsule())
            .modifier(PressEffect(isPressed: configuration.isPressed))
    }
}

extension ButtonStyle where Self == NoopPillButtonStyle {
    static var noopPill: NoopPillButtonStyle { NoopPillButtonStyle() }
}

extension ButtonStyle where Self == PressableButtonStyle {
    static var pressable: PressableButtonStyle { PressableButtonStyle() }
}

extension ButtonStyle where Self == NoopButtonStyle {
    static var noopPrimary: NoopButtonStyle { NoopButtonStyle(kind: .primary) }
    static var noopSecondary: NoopButtonStyle { NoopButtonStyle(kind: .secondary) }
    static var noopDestructive: NoopButtonStyle { NoopButtonStyle(kind: .destructive) }
}

extension ButtonStyle where Self == NoopIconButtonStyle {
    static var noopIcon: NoopIconButtonStyle { NoopIconButtonStyle() }

    static func noopIcon(ink: Color, fill: Color) -> NoopIconButtonStyle { NoopIconButtonStyle(ink: ink, fill: fill) }
}

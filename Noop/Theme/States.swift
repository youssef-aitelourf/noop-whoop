import SwiftUI

extension View {
    /// Loading placeholder: apply to content that has the shape of what is coming.
    func skeleton() -> some View { modifier(Skeleton()) }
}

private struct Skeleton: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isDimmed = false

    func body(content: Content) -> some View {
        content
            .redacted(reason: .placeholder)
            .opacity(isDimmed ? 0.4 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.8).repeatForever(autoreverses: true)) {
                    isDimmed = true
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chargement")
    }
}

struct EmptyStateView: View {
    let symbol: String
    let message: LocalizedStringKey
    var actionTitle: LocalizedStringKey?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: NoopTheme.Space.s) {
            Image(systemName: symbol)
                .font(.title)
                .foregroundStyle(NoopTheme.textMuted)
                .accessibilityHidden(true)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .buttonStyle(.noopSecondary)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

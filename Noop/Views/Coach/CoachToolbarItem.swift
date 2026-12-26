import SwiftUI

/// The way to the coach, at the top right of every page.
struct CoachToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                appState.showCoach = true
            } label: {
                HStack(spacing: 6) {
                    CoachLogo()
                        .frame(width: 22, height: 22)
                    Text("Coach")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                        .fixedSize()
                }
                .noopToolbarCapsule()
            }
            .accessibilityLabel("Ouvrir le coach")
        }
    }
}

extension View {
    /// A toolbar button with a word. iOS 26 draws the capsule itself.
    @ViewBuilder
    fileprivate func noopToolbarCapsule() -> some View {
        if #available(iOS 26, *) {
            padding(.horizontal, NoopTheme.Space.xxs)
        } else {
            padding(.horizontal, NoopTheme.Space.s)
                .frame(height: 44)
                .background(NoopTheme.card, in: Capsule())
                .noopContrastOutline(Capsule())
        }
    }

    /// A round toolbar button. iOS 26 draws the circle itself.
    @ViewBuilder
    func noopToolbarCircle() -> some View {
        if #available(iOS 26, *) {
            frame(minWidth: 28, minHeight: 28)
        } else {
            frame(width: 44, height: 44)
                .background(NoopTheme.card, in: Circle())
                .noopContrastOutline(Circle())
        }
    }
}

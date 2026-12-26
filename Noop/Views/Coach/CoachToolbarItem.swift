import SwiftUI

/// The way to the coach, at the top right of every page.
struct CoachToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                appState.showCoach = true
            } label: {
                Image(systemName: "sparkles")
                    .noopToolbarCircle()
            }
            .accessibilityLabel("Ouvrir le coach")
        }
    }
}

extension View {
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

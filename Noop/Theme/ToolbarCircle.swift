import SwiftUI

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

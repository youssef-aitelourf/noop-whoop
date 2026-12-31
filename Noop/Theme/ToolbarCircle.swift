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

extension View {
    /// A capsule behind a top-bar item before iOS 26. From iOS 26 the system already draws
    /// a glass pill around toolbar items, so a second capsule would double the background.
    @ViewBuilder
    func noopToolbarCapsule(_ fill: Color) -> some View {
        if #available(iOS 26, *) {
            self
        } else {
            background(fill, in: Capsule())
        }
    }
}

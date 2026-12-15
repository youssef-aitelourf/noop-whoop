import SwiftUI

@main
struct NoopApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .preferredColorScheme(.dark)
                .tint(NoopTheme.recoveryGreen)
        }
    }
}

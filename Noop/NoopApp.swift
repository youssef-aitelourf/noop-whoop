import NoopCore
import SwiftUI

@main
struct NoopApp: App {
    @State private var appState = AppState()

    init() {
        LanguagePreference.rememberLaunch()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(appState)
                .environment(\.locale, AppLocale.current)
                .preferredColorScheme(.dark)
                .tint(NoopTheme.recoveryGreen)
        }
    }
}

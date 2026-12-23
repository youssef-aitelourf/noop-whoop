import NoopCore
import SwiftUI

@main
struct NoopApp: App {
    @State private var appState = AppState()
    @State private var accessibility = AccessibilityOptions()

    init() {
        LanguagePreference.rememberLaunch()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                // The windows exist from here on.
                .onAppear { accessibility.applyContrast() }
                .environment(appState)
                .environment(accessibility)
                .environment(\.locale, AppLocale.current)
                .tint(NoopTheme.accent)
                .toggleStyle(.noop)
        }
    }
}

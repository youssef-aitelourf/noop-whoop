import NoopCore
import SwiftUI

@main
struct NoopApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()
    @State private var accessibility = AccessibilityOptions()

    init() {
        LanguagePreference.rememberLaunch()
        PointReminders.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                // The windows exist from here on.
                .onAppear {
                    accessibility.applyAppearance()
                    KeyboardDismissal.shared.install()
                    PointReminders.shared.onOpen = { [appState] in appState.openPointFromReminder() }
                }
                .environment(appState)
                .environment(accessibility)
                .environment(\.locale, AppLocale.current)
                .tint(NoopTheme.accent)
                .onChange(of: appState.nutrition.profile) { appState.profileChanged() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                appState.reloadIfBlocked()
            } else {
                // Saves are written in the background: they are on disk before the app can be suspended.
                NoopPersistence.shared.flush()
            }
        }
    }
}

import BackgroundTasks
import NoopCore
import SwiftUI

@main
struct NoopApp: App {
    private static let bgRefreshId = "com.youssefaitelourf.noop.refresh"

    @Environment(\.scenePhase) private var scenePhase
    @State private var appState = AppState()
    @State private var accessibility = AccessibilityOptions()

    init() {
        LanguagePreference.rememberLaunch()
        PointReminders.removeAll()
        Self.fillTopBars()
    }

    /// A solid top on every page: nothing shows through behind the time and the title.
    private static func fillTopBars() {
        let bar = UINavigationBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(NoopTheme.background)
        bar.shadowColor = .clear
        let proxy = UINavigationBar.appearance()
        proxy.standardAppearance = bar
        proxy.compactAppearance = bar
        proxy.scrollEdgeAppearance = bar
        proxy.compactScrollEdgeAppearance = bar
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                // The windows exist from here on.
                .onAppear {
                    accessibility.applyAppearance()
                    KeyboardDismissal.shared.install()
                }
                .environment(appState)
                .environment(accessibility)
                .environment(\.locale, AppLocale.current)
                .tint(NoopTheme.accent)
                .onChange(of: appState.nutrition.profile) { appState.profileChanged() }
                // A widget touched: its figures are those of the home page.
                .onOpenURL { url in
                    if url.scheme == "noop", url.host() == "home" { appState.selectedTab = .home }
                }
        }
        .backgroundTask(.appRefresh(Self.bgRefreshId)) {
            await MainActor.run {
                Self.scheduleBackgroundRefresh()
                appState.syncStrapIfDue()
                appState.syncStrapAlarms(force: false)
                NoopPersistence.shared.flush()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                appState.reloadIfBlocked()
                appState.syncStrapIfDue()
                appState.syncStrapAlarms(force: false)
                appState.refreshIntraday24h()
                // Back after midnight: the widgets leave yesterday's figures.
                appState.updateWidgets()
            } else {
                // Saves are written in the background: they are on disk before the app can be suspended.
                appState.liveWorkout.flushPersistence()
                NoopPersistence.shared.flush()
                Self.scheduleBackgroundRefresh()
            }
        }
    }

    private static func scheduleBackgroundRefresh() {
        let request = BGAppRefreshTaskRequest(identifier: bgRefreshId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}

import SwiftUI

/// The day that Accueil, Activité and Sommeil share.
struct SharedDaySwitcher: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        DaySwitcher(
            date: appState.selectedDay.date,
            canGoBack: appState.canGoToPreviousDay,
            canGoForward: appState.canGoToNextDay,
            goToToday: appState.goToToday
        ) { offset in
            if offset < 0 { appState.goToPreviousDay() } else { appState.goToNextDay() }
        }
    }
}

import NoopCore
import SwiftUI

/// The phases of the night, as on the Sleep page, which it opens.
struct NightCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let day = appState.daySummary(on: appState.selectedDay.date)
        if NightSummary(day: day, phone: appState.phoneDay(on: day.date)) == nil {
            // Without a night, the card has its own button to Apple Health.
            SleepNightCard(day: day)
        } else {
            Button {
                appState.selectedTab = .sleep
            } label: {
                SleepNightCard(day: day)
            }
            .buttonStyle(.pressable)
        }
    }
}

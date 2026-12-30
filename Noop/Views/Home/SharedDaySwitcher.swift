import NoopCore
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

/// Compact fixed date switcher placed in the top navigation bar (WHOOP style),
/// between the account/menu button on the left and the minimal battery indicator on the right.
struct ToolbarDaySwitcher: View {
    @Environment(AppState.self) private var appState
    @State private var taps = 0

    private var date: String { appState.selectedDay.date }
    private var isToday: Bool { !appState.canGoToNextDay }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                taps += 1
                appState.goToPreviousDay()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(appState.canGoToPreviousDay ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .disabled(!appState.canGoToPreviousDay)
            .accessibilityLabel("Jour précédent")

            Button {
                if !isToday {
                    taps += 1
                    appState.goToToday()
                }
            } label: {
                HStack(spacing: 4) {
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                        .lineLimit(1)
                    if !isToday {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(NoopTheme.accent)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(NoopTheme.cardElevated.opacity(0.85), in: Capsule())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(isToday ? DayKey.long(date) : "Revenir à aujourd'hui")

            Button {
                taps += 1
                appState.goToNextDay()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(appState.canGoToNextDay ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .disabled(!appState.canGoToNextDay)
            .accessibilityLabel("Jour suivant")
        }
        .noopFeedback(.selection, trigger: taps)
    }

    private var label: String {
        if date == LocalDay.today {
            return String(localized: "Aujourd'hui")
        }
        return DayKey.format(date, .dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

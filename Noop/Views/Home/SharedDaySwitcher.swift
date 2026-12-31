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

    var body: some View {
        TopBarDaySwitcher(
            date: appState.selectedDay.date,
            canGoBack: appState.canGoToPreviousDay,
            canGoForward: appState.canGoToNextDay,
            goBack: appState.goToPreviousDay,
            goForward: appState.goToNextDay,
            goToToday: appState.goToToday
        )
    }
}

/// Nutrition keeps its own day (meals of the account): same switcher, its own date.
struct NutritionToolbarDaySwitcher: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let nutrition = appState.nutrition
        TopBarDaySwitcher(
            date: nutrition.selectedDate,
            canGoBack: true,
            canGoForward: nutrition.canGoToNextDay,
            goBack: { nutrition.moveSelectedDay(by: -1) },
            goForward: { nutrition.moveSelectedDay(by: 1) },
            goToToday: nutrition.goToToday
        )
    }
}

/// The day in the middle of the top bar, the same on every page: previous, the day (back to today), next.
struct TopBarDaySwitcher: View {
    let date: String
    let canGoBack: Bool
    let canGoForward: Bool
    let goBack: () -> Void
    let goForward: () -> Void
    let goToToday: () -> Void

    @State private var taps = 0

    private var isToday: Bool { !canGoForward }

    var body: some View {
        HStack(spacing: 4) {
            Button {
                taps += 1
                goBack()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(canGoBack ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .disabled(!canGoBack)
            .accessibilityLabel("Jour précédent")

            Button {
                if !isToday {
                    taps += 1
                    goToToday()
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
                .noopToolbarCapsule(NoopTheme.cardElevated.opacity(0.85))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(isToday ? DayKey.long(date) : "Revenir à aujourd'hui")

            Button {
                taps += 1
                goForward()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(canGoForward ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .disabled(!canGoForward)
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

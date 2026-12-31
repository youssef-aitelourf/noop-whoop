import NoopCore
import SwiftUI

/// The day shared by Accueil, Activité and Sommeil, in the middle of the top bar (WHOOP style),
/// between the menu on the left and the page's own button on the right.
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
/// Each button keeps a 44 pt target: inside one toolbar item the system does not enlarge them.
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
        HStack(spacing: 0) {
            arrow("chevron.left", label: "Jour précédent", enabled: canGoBack) { goBack() }
            middle
            arrow("chevron.right", label: "Jour suivant", enabled: canGoForward) { goForward() }
        }
        // The bar is narrow: past this size the date would be cut. A long press shows it large.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .noopFeedback(.selection, trigger: taps)
    }

    @ViewBuilder
    private var middle: some View {
        if isToday {
            // Nothing to do on today: a plain text, not a button that does nothing.
            dayText
                .accessibilityShowsLargeContentViewer { Text(DayKey.long(date)) }
                .accessibilityLabel(DayKey.long(date))
        } else {
            Button {
                taps += 1
                goToToday()
            } label: {
                dayText
            }
            .buttonStyle(.pressable)
            .accessibilityShowsLargeContentViewer {
                Label("Revenir à aujourd'hui", systemImage: "arrow.uturn.backward")
            }
            .accessibilityLabel("Revenir à aujourd'hui")
            .accessibilityValue(DayKey.long(date))
        }
    }

    private var dayText: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if !isToday {
                Image(systemName: "arrow.uturn.backward")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(NoopTheme.accent)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .noopToolbarCapsule(NoopTheme.cardElevated.opacity(0.85))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private func arrow(
        _ symbol: String, label: LocalizedStringKey, enabled: Bool, action: @escaping () -> Void
    ) -> some View {
        Button {
            taps += 1
            action()
        } label: {
            Image(systemName: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(enabled ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .accessibilityLabel(label)
    }

    private var label: String {
        if date == LocalDay.today {
            return String(localized: "Aujourd'hui")
        }
        return DayKey.format(date, .dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }
}

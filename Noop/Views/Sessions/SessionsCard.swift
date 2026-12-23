import NoopCore
import SwiftUI

/// The week of the selected day. Opens the history.
struct SessionsCard: View {
    var showsChart = true

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let selected = appState.selectedDay.date
        let week = SessionHistory.week(containing: selected, in: appState.sessionEntries, today: LocalDay.today)
        NavigationLink {
            SessionsHistoryView()
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                HStack {
                    TileName(title: String(localized: "Séances"), symbol: "figure.run", color: NoopTheme.strainCyan)
                    Spacer(minLength: NoopTheme.Space.s)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(NoopTheme.textMuted)
                }
                if week.entries.isEmpty {
                    Text(emptyText(week))
                        .font(.body)
                        .foregroundStyle(NoopTheme.textSecondary)
                } else {
                    Text(verbatim: week.totals)
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                        .contentTransition(.numericText())
                    if showsChart && !dynamicTypeSize.isAccessibilitySize {
                        WeekBars(days: week.days, selected: selected)
                    }
                    if let latest = week.entries.first {
                        Text(verbatim: line(latest))
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .noopTile()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Séances")
        .accessibilityValue(spoken(week))
    }

    private func emptyText(_ week: SessionWeek) -> LocalizedStringKey {
        week.relation == .current ? "Aucune séance cette semaine." : "Aucune séance sur cette semaine."
    }

    private func line(_ entry: SessionEntry) -> String {
        let day = DayKey.format(entry.date, .dateTime.weekday(.abbreviated).day())
        return "\(entry.sport.localizedName) · \(day) · \(SessionTime.duration(entry.minutes))"
    }

    private func spoken(_ week: SessionWeek) -> String {
        guard !week.entries.isEmpty else {
            return week.relation == .current
                ? String(localized: "Aucune séance cette semaine.")
                : String(localized: "Aucune séance sur cette semaine.")
        }
        let active = week.days.filter { $0.minutes > 0 }.map {
            "\(DayKey.format($0.date, .dateTime.weekday(.wide))) \(SessionTime.duration($0.minutes))"
        }
        var parts = [week.title, week.totals, active.joined(separator: ", ")]
        if let latest = week.entries.first {
            parts.append(String(localized: "Dernière séance : \(line(latest))"))
        }
        return parts.joined(separator: ". ")
    }
}

/// Active minutes of each day, the selected one filled.
private struct WeekBars: View {
    let days: [(date: String, minutes: Int)]
    let selected: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 56

    var body: some View {
        let top = max(1, days.map(\.minutes).max() ?? 0)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
        HStack(alignment: .bottom, spacing: NoopTheme.Space.xs) {
            ForEach(days, id: \.date) { day in
                let isSelected = day.date == selected
                VStack(spacing: NoopTheme.Space.xxs) {
                    Color.clear
                        .frame(height: Self.height)
                        .overlay(alignment: .bottom) {
                            if day.minutes > 0 {
                                shape
                                    .fill(isSelected ? NoopTheme.strainCyan : .clear)
                                    .overlay { shape.strokeBorder(NoopTheme.strainCyan, lineWidth: NoopTheme.outlineWidth) }
                                    .frame(height: max(6, Self.height * CGFloat(day.minutes) / CGFloat(top)))
                            } else {
                                Capsule()
                                    .fill(NoopTheme.track)
                                    .frame(height: 4)
                            }
                        }
                        .frame(maxWidth: 14)
                    Text(verbatim: DayKey.format(day.date, .dateTime.weekday(.narrow)))
                        .font(.footnote.weight(isSelected ? .bold : .regular))
                        .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: selected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

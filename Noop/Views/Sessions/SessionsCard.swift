import NoopCore
import SwiftUI

/// Small: the time of the last 3 days. Large: the week of the selected day. Opens the history.
struct SessionsCard: View {
    var size = HomeCardSize.large
    var showsChart = true

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        if size == .small {
            small
        } else {
            week
        }
    }

    private var small: some View {
        let content = HomeCardContent(.sessions, .small, appState.selectedDay.date, appState)
        let tint = content.figure == nil ? NoopTheme.Tints.empty : NoopTheme.Tints.activity
        let empty = String(localized: "Aucune séance en 3 jours.")
        return NavigationLink {
            SessionsHistoryView()
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                CardHeader(title: String(localized: "Séances"), symbol: "figure.run", tint: tint)
                TileFigure(figure: content.figure.map { Figure(number: duration($0)) }, missing: empty)
                if content.hasDays {
                    DayBars(
                        days: content.days, selected: content.date, color: tint.ink,
                        // What the figure covers takes the place of the letters.
                        spacing: NoopTheme.Space.xxs, minHeight: 18, showsLetters: false
                    )
                    .smallChart(.small)
                    CardNote(String(localized: "en 3 jours")).smallNote()
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopSmallCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Séances")
        .accessibilityValue(
            content.figure.map {
                ["\(duration($0)) \(String(localized: "en 3 jours"))", content.spokenDays(duration)]
                    .compactMap { $0 }.joined(separator: ". ")
            } ?? empty
        )
    }

    private func duration(_ minutes: Double) -> String {
        SessionTime.duration(Int(minutes.rounded()))
    }

    @ViewBuilder
    private var week: some View {
        let selected = appState.selectedDay.date
        let week = SessionHistory.week(containing: selected, in: appState.sessionEntries, today: LocalDay.today)
        let tint = week.entries.isEmpty ? NoopTheme.Tints.empty : NoopTheme.Tints.activity
        NavigationLink {
            SessionsHistoryView()
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                HStack {
                    CardHeader(title: String(localized: "Séances"), symbol: "figure.run", tint: tint)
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
                        DayBars(
                            days: week.days.map { TrendPoint(date: $0.date, value: $0.minutes > 0 ? Double($0.minutes) : nil) },
                            selected: selected, color: tint.ink
                        )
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
            .frame(maxWidth: .infinity, minHeight: 44, maxHeight: .infinity, alignment: .topLeading)
            .noopTintedCard(tint)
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

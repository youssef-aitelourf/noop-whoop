import NoopCore
import SwiftUI

/// The active minutes per day, the day touched, then every session week by week.
struct SessionsHistoryView: View {
    @Environment(AppState.self) private var appState
    /// Set when the page opens, so that editing does not move it.
    @State private var opened: TrendBrowse?
    @State private var editing: SessionEditing?
    @State private var sessionToDelete: ManualSession?

    var body: some View {
        let entries = appState.sessionEntries
        let today = LocalDay.today
        let weeks = SessionHistory.weeks(entries, today: today)
        let browse = Binding(
            get: {
                opened ?? TrendBrowse(
                    opening: today, today: today, selected: SessionHistory.openingDay(entries, today: today)
                )
            },
            set: { opened = $0 }
        )
        let history = TrendHistory(SessionHistory.minutes(entries))
        let series = minutesStyle(history)
        let window = TrendWindow(browse.wrappedValue, series: series, history: history)
        let shown = entries.within(browse.wrappedValue.span)
        ScrollView {
            LazyVStack(spacing: NoopTheme.Space.m) {
                chart(window, browse: browse, history: history, totals: shown.totals)
                if window.grouping == .day {
                    let day = browse.wrappedValue.selected
                    daySection(day, entries: entries.filter { $0.date == day })
                } else {
                    let key = browse.wrappedValue.barKey
                    BarSummary(
                        window: window, key: key,
                        total: window.bar(key).map { shown.within($0.span).totals }
                    ) {
                        browse.wrappedValue.showDays(value: history.value)
                    }
                }
                if weeks.isEmpty {
                    EmptyStateView(symbol: "figure.run", message: "Aucune séance enregistrée.")
                        .padding(.vertical, NoopTheme.Space.xl)
                }
                ForEach(weeks) { week in
                    section(week)
                }
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .refreshable { await appState.refreshAll() }
        .onAppear {
            if opened == nil { opened = browse.wrappedValue }
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle("Séances")
        .navigationBarTitleDisplayMode(.inline)
        .sessionEditorSheet($editing)
        .sessionDeletionDialog($sessionToDelete)
    }

    private func minutesStyle(_ history: TrendHistory) -> TrendSeriesStyle {
        TrendSeriesStyle(
            title: String(localized: "Minutes actives"),
            color: NoopTheme.strainCyan,
            format: { SessionTime.duration(Int($0.rounded())) },
            startsAtZero: true,
            emptyText: String(localized: "Aucune séance"),
            showsAverage: false,
            summed: true,
            keepsEmptyDays: true,
            history: { history }
        )
    }

    private func chart(
        _ window: TrendWindow, browse: Binding<TrendBrowse>, history: TrendHistory, totals: String
    ) -> some View {
        var series = window.series
        series.spokenSummary = totals
        return VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            PeriodPicker(period: Binding(
                get: { browse.wrappedValue.period },
                set: { browse.wrappedValue.change(to: $0, today: LocalDay.today) }
            ))
            PeriodBrowser(browse: browse, history: history) {
                TrendChart(
                    points: window.points, series: series, grouping: window.grouping,
                    selection: TrendWindow.selection(browse)
                )
            }
            Text(verbatim: totals)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    private func daySection(_ day: String, entries: [SessionEntry]) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text(verbatim: DayKey.long(day))
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if entries.isEmpty {
                DetailNote("Aucune séance ce jour-là.")
            }
            ForEach(entries) { entry in
                if entry.id != entries.first?.id { Hairline() }
                row(entry)
            }
            Button("Ajouter une séance") {
                editing = SessionEditing(date: day, session: nil)
            }
            .buttonStyle(.noopSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private func section(_ week: SessionWeek) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: week.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(verbatim: week.totals)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            ForEach(week.entries) { entry in
                Hairline()
                row(entry)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private func row(_ entry: SessionEntry) -> some View {
        if entry.workout != nil {
            NavigationLink {
                WorkoutDetailView(id: entry.id)
            } label: {
                SessionEntryLabel(entry: entry)
            }
            .buttonStyle(.pressable)
        } else if let session = entry.sessions.first {
            HStack(alignment: .top, spacing: NoopTheme.Space.s) {
                Button {
                    editing = SessionEditing(date: session.date, session: session)
                } label: {
                    SessionEntryLabel(entry: entry)
                }
                .buttonStyle(.pressable)
                .accessibilityHint("Modifie la séance")
                SessionDeleteButton(session: session) { sessionToDelete = session }
            }
        }
    }
}

struct SessionEditing: Identifiable {
    let id = UUID()
    let date: String
    let session: ManualSession?
}

extension View {
    func sessionEditorSheet(_ editing: Binding<SessionEditing?>) -> some View {
        sheet(item: editing) { editing in
            SessionEditorView(date: editing.date, session: editing.session)
                .statusToast()
        }
    }
}

struct SessionDeleteButton: View {
    let session: ManualSession
    let action: () -> Void

    var body: some View {
        Button(role: .destructive, action: action) {
            Image(systemName: "trash")
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .tint(NoopTheme.recoveryRed)
        .accessibilityLabel("Supprimer la séance : \(WhoopSports.meta(for: session.sportId).localizedName), \(SessionTime.text(session.start))")
    }
}

/// Sport, time, duration, calories, exercises and source of one effort.
private struct SessionEntryLabel: View {
    let entry: SessionEntry

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .top, spacing: NoopTheme.Space.s) {
            // At the accessibility sizes the text needs the whole width.
            if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: entry.sport.sfSymbol)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.strainCyan)
                    .frame(width: 28)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                        name
                        Spacer(minLength: 0)
                        energy
                    }
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        name
                        energy
                    }
                }
                Text(verbatim: "\(day) · \(SessionTime.text(entry.start)) · \(SessionTime.duration(entry.minutes))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textSecondary)
                ForEach(entry.sessions) { session in
                    ExerciseList(session: session)
                }
                if let source = entry.source(isExample: appState.showsExamples) {
                    Text(verbatim: source)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textMuted)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var day: String {
        DayKey.format(entry.date, .dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private var name: some View {
        Text(verbatim: entry.sport.localizedName)
            .font(.body.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
    }

    @ViewBuilder
    private var energy: some View {
        if entry.isScorePending {
            Text("Score en attente.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        } else if let kilocalories = entry.kilocalories {
            Text(verbatim: kilocalories.wholeKcalText)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }
}

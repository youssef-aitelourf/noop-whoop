import NoopCore
import SwiftUI

/// The night of the shared day, the recovery it gave, and the nights over time.
struct SleepView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var browsed: TrendBrowse?
    @State private var showAlarms = false
    /// A nap touched on the home page while weeks were shown: the switch back to days opens the night, at the top.
    @State private var opensNight = false

    private static let page = "page"
    private static let trends = "trends"

    private var opening: String { appState.selectedDay.date }

    /// A night touched on the chart becomes the shared day, when it is one that can be opened.
    private var browse: Binding<TrendBrowse> {
        Binding(
            get: { browsed ?? TrendBrowse(opening: opening, today: LocalDay.today) },
            set: { next in
                browsed = next
                if next.period.grouping == .day { appState.selectDate(next.selected) }
            }
        )
    }

    var body: some View {
        let shown = browse.wrappedValue
        let isDay = shown.period.grouping == .day
        // An older night than the days that can be opened is still shown, under its own date.
        let day = appState.daySummary(on: isDay ? shown.selected : opening)
        let series = series
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing: NoopTheme.Space.m) {
                        if isDay {
                            SleepNightCard(day: day)
                            let naps = NapSummary.list(day.naps)
                            if !naps.isEmpty { SleepNapsCard(naps: naps) }
                            recovery(on: day.date)
                            if let score = day.sleep?.score {
                                SleepFigures(score: score, debtMilli: day.sleepDebtMilli, neededMilli: day.sleepNeededMilli)
                            }
                        } else {
                            PeriodHeader(series: series, browse: shown)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .noopTintedCard(NoopTheme.Tints.sleep)
                        }
                        TrendSection(
                            series: series, date: day.date,
                            missing: ScoreSummary(.sleep, appState: appState, date: day.date).missing,
                            browse: browse
                        )
                        .id(Self.trends)
                    }
                    .padding(.horizontal, NoopTheme.Space.screen)
                    .padding(.bottom, NoopTheme.Space.m)
                    .id(Self.page)
                }
                // The cards above the period change with it: the period just touched must not slide under the title.
                .onChange(of: isDay) { _, isDay in
                    let opens = opensNight
                    opensNight = false
                    reader.scrollTo(isDay && !opens ? Self.trends : Self.page, anchor: .top)
                }
                // A nap touched on the home page: back to the period of days, at the night and its naps.
                .onChange(of: appState.sleepNightRequest) {
                    opensNight = browsed.map { $0.period.grouping != .day } ?? false
                    browsed = nil
                    reader.scrollTo(Self.page, anchor: .top)
                }
            }
            .refreshable { await appState.refreshAll() }
            .background(DayMomentBackground(page: .sleep))
            // No title: the tab and the color of the page say where it is (#36).
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                // The day only means something for one night; the periods have their own header.
                if isDay {
                    ToolbarItem(placement: .principal) { ToolbarDaySwitcher() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showAlarms = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "alarm.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(NoopTheme.Tints.sleep.ink)
                            if let nextTime = nextAlarmShortTime {
                                Text(nextTime)
                                    .font(.footnote.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(NoopTheme.textPrimary)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .noopToolbarCapsule(NoopTheme.cardElevated.opacity(0.75))
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityShowsLargeContentViewer {
                        Label(nextAlarmShortTime ?? String(localized: "Alarmes WHOOP"), systemImage: "alarm.fill")
                    }
                    .accessibilityLabel("Alarmes WHOOP")
                    .accessibilityValue(nextAlarmShortTime ?? "")
                }
            }
            .noopTranslucentTopBar()
            .sheet(isPresented: $showAlarms) {
                NavigationStack {
                    SleepAlarmsPage(showsClose: true)
                }
                .statusToast()
            }
        }
        // A day chosen elsewhere keeps the length of the period.
        .onChange(of: opening) { _, date in
            guard var next = browsed, next.selected != date else { return }
            next.selected = date
            if !next.span.contains(date) { next.change(to: next.period, today: LocalDay.today) }
            browsed = next
        }
    }

    private var nextAlarmShortTime: String? {
        switch appState.strapAlarms.syncState {
        case .armed(let alarm, _), .pendingConnection(let alarm, _):
            alarm.formattedTime
        case .none:
            nil
        }
    }

    /// In share of the need. Without any sleep score, the time slept.
    private var series: TrendSeriesStyle {
        if appState.trend(for: .sleep, days: 30, ending: opening).allSatisfy({ $0.value == nil }) {
            return TrendSeriesStyle(
                title: String(localized: "Temps dormi"),
                color: VitalsMetric.sleep.tint,
                format: { NoopTheme.formatDuration(milli: Int($0 * 60_000)) },
                startsAtZero: true,
                keepsEmptyDays: true,
                history: { TrendHistory(appState.asleepMinutesByNight()) }
            )
        }
        var series = TrendSeriesStyle.score(.sleep, days: appState.snapshot.days) { appState.scoreHistory(.sleep) }
        // Every night can be touched, to see what is known of it.
        series.keepsEmptyDays = true
        return series
    }

    @ViewBuilder
    private func recovery(on date: String) -> some View {
        if appState.showsExamples || appState.hasWhoopData {
            LargeScoreTile(metric: .recovery, date: date)
        } else {
            StrapTile(title: "Récupération, avec le bracelet")
        }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.m))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.m))
        layout {
            DataTile(tile: .hrv, stepsAuthorized: false, date: date).squareCard()
            DataTile(tile: .rhr, stepsAuthorized: false, date: date).squareCard()
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

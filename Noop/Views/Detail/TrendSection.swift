import NoopCore
import SwiftUI

/// What a period chart, its table and its spoken summary show.
struct TrendSeriesStyle {
    let title: String
    var color: Color = NoopTheme.textPrimary
    let format: (Double) -> String
    /// The figure above a bar, without its unit. `format` when nil.
    var barText: ((Double) -> String)?
    /// Scores and totals start at zero; measures that barely move fit their own scale.
    var startsAtZero = false
    /// State of a day, when the measure has one: its shape is drawn and its word said.
    var state: (TrendPoint) -> VitalsState? = { _ in nil }
    /// Color of the bar of a day, when it follows its state.
    var barColor: ((TrendPoint) -> Color)?
    /// The day still under way, when its total only counts until now: averages leave it out.
    var unfinishedDay: String?
    /// What a day without a value says. "Pas de mesure" when nil.
    var emptyText: String?
    /// Off for totals that the caption adds up instead.
    var showsAverage = true
    /// What VoiceOver says of the period, instead of its lowest, highest and average.
    var spokenSummary: String?
    /// A bar of several days adds them up instead of averaging them.
    var summed = false
    /// A count of the day, whose average is "per day".
    var averagesPerDay = false
    /// Keeps a line over weeks and months, even when the values spread.
    var keepsLine = false
    /// Without any value, the days still show, to be touched.
    var keepsEmptyDays = false
    var history: () -> TrendHistory = { TrendHistory() }

    func text(_ value: Double?) -> String {
        value.map(format) ?? emptyText ?? String(localized: "Pas de mesure")
    }

    /// The value of a point, saying what an average is of over several days.
    func barText(of value: Double?, _ grouping: TrendPeriod.Grouping = .week) -> String {
        guard grouping != .day, !summed, let value else { return text(value) }
        let figure = format(value)
        return averagesPerDay
            ? String(localized: "\(figure) par jour")
            : String(localized: "\(figure) en moyenne")
    }
}

/// Period, chart, then "Écouter" and "Voir en tableau".
struct TrendSection: View {
    let series: TrendSeriesStyle
    /// The day of the page.
    let date: String
    /// Why that day has no value.
    var missing: String?
    @Binding var browse: TrendBrowse

    @State private var showTable = false

    var body: some View {
        let history = series.history()
        let window = TrendWindow(browse, series: series, history: history)
        let stats = PeriodStats(window.points)
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            PeriodPicker(period: Binding(
                get: { browse.period },
                set: { browse.change(to: $0, today: LocalDay.today) }
            ))
            PeriodBrowser(browse: $browse, history: history) {
                TrendChart(
                    points: window.points, series: window.series, grouping: window.grouping,
                    selection: TrendWindow.selection($browse), bars: window.bars
                )
            }
            caption(window)
            if window.grouping != .day {
                BarSummary(window: window, key: browse.barKey) { browse.showDays(value: history.value) }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.xs) { actions(window, stats) }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) { actions(window, stats) }
            }
        }
        .sheet(isPresented: $showTable) {
            TrendTable(window: window)
        }
    }

    @ViewBuilder
    private func caption(_ window: TrendWindow) -> some View {
        let leavesOutToday = browse.span.contains(series.unfinishedDay ?? "")
        if window.grouping == .day {
            if let finished = PeriodStats(window.points, unfinished: series.unfinishedDay), finished.count > 1,
               window.points.count <= 7, series.showsAverage {
                AverageCaption(
                    stats: finished, days: window.points.count, format: series.format,
                    leavesOutToday: leavesOutToday
                )
            }
        } else if series.showsAverage, let average = window.average {
            Text(verbatim: leavesOutToday
                ? String(localized: "Moyenne des jours terminés : \(series.format(average))")
                : String(localized: "Moyenne sur \(browse.period.spokenName) : \(series.format(average))"))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    @ViewBuilder
    private func actions(_ window: TrendWindow, _ stats: PeriodStats?) -> some View {
        ListenButton { spokenSummary(window, stats) }
        Button {
            showTable = true
        } label: {
            Label("Voir en tableau", systemImage: "tablecells")
        }
        .buttonStyle(.noopPill)
    }

    private func spokenSummary(_ window: TrendWindow, _ stats: PeriodStats?) -> String {
        window.grouping == .day ? spokenDays(window, stats) : spokenBars(window, stats)
    }

    private func spokenDays(_ window: TrendWindow, _ stats: PeriodStats?) -> String {
        let points = window.points
        let days = points.count
        let selected = browse.selected
        let day = DayKey.inSentence(selected)
        var sentences: [String] = []
        if let point = points.last(where: { $0.date == selected }), let value = point.value {
            let text = series.format(value)
            sentences.append(series.state(point).map {
                String(localized: "\(series.title), \(day) : \(text), \($0.word).")
            } ?? String(localized: "\(series.title), \(day) : \(text)."))
        } else {
            sentences.append(String(localized: "\(series.title), \(day) : pas de mesure."))
            if let missing, selected == date { sentences.append("\(missing).") }
        }
        guard let stats else {
            sentences.append(String(localized: "Aucune mesure sur \(days) jours."))
            return sentences.joined(separator: " ")
        }
        if stats.count == 1 {
            sentences.append(String(localized: "Sur \(days) jours, une seule mesure : \(series.format(stats.last))."))
        } else if let finished = PeriodStats(points, unfinished: series.unfinishedDay), finished.count > 1 {
            sentences.append(String(localized: "Sur \(days) jours : moyenne \(series.format(finished.average)), de \(series.format(finished.minimum)) à \(series.format(finished.maximum))."))
        }
        if stats.missing > 0 {
            sentences.append(String(localized: "Jours sans mesure : \(stats.missing)."))
        }
        return sentences.joined(separator: " ")
    }

    private func spokenBars(_ window: TrendWindow, _ stats: PeriodStats?) -> String {
        let key = browse.barKey
        let name = window.grouping.name(key)
        var sentences = [
            window.bar(key)?.value.map { value in
                String(localized: "\(series.title), \(name) : \(window.series.barText(of: value)).")
            } ?? String(localized: "\(series.title), \(name) : pas de mesure."),
        ]
        guard let stats, let average = window.average else {
            sentences.append(String(localized: "Aucune mesure sur \(browse.period.spokenName)."))
            return sentences.joined(separator: " ")
        }
        sentences.append(String(localized: "Sur \(browse.period.spokenName) : moyenne \(series.format(average))."))
        let low = series.format(stats.minimum)
        let high = series.format(stats.maximum)
        sentences.append(window.grouping == .week
            ? String(localized: "Par semaine, de \(low) à \(high).")
            : String(localized: "Par mois, de \(low) à \(high)."))
        if stats.missing > 0 {
            sentences.append(window.grouping == .week
                ? String(localized: "Semaines sans mesure : \(stats.missing).")
                : String(localized: "Mois sans mesure : \(stats.missing)."))
        }
        return sentences.joined(separator: " ")
    }
}

struct AverageCaption: View {
    let stats: PeriodStats
    let days: Int
    let format: (Double) -> String
    /// The mark of the line the chart draws.
    var showsLine = true
    /// Today is still under way and not part of the average.
    var leavesOutToday = false

    var body: some View {
        let average = format(stats.average)
        HStack(spacing: NoopTheme.Space.xs) {
            if showsLine {
                Capsule()
                    .fill(NoopTheme.textPrimary)
                    .frame(width: 22, height: 3)
                    .accessibilityHidden(true)
            }
            Text(leavesOutToday
                ? String(localized: "Moyenne des jours terminés : \(average)")
                : stats.missing == 0
                    ? String(localized: "Moyenne des \(days) jours : \(average)")
                    : String(localized: "Moyenne des \(stats.count) jours mesurés : \(average)"))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The days or bars of the chart as a list, latest first.
private struct TrendTable: View {
    let window: TrendWindow

    @Environment(\.dismiss) private var dismiss

    private var series: TrendSeriesStyle { window.series }

    var body: some View {
        NavigationStack {
            List(window.points.reversed()) { point in
                DetailRow(
                    name: window.grouping.name(point.date),
                    value: series.barText(of: point.value, window.grouping),
                    remark: series.state(point)?.word
                )
                .listRowBackground(NoopTheme.background)
                .listRowSeparatorTint(NoopTheme.separator)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(NoopTheme.background)
            .navigationTitle(series.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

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
    let points: (Int) -> [TrendPoint]

    func text(_ value: Double?) -> String {
        value.map(format) ?? emptyText ?? String(localized: "Pas de mesure")
    }
}

/// Period, chart, then "Écouter" and "Voir en tableau".
struct TrendSection: View {
    let series: TrendSeriesStyle
    /// The day of the page.
    let date: String
    /// Why that day has no value.
    var missing: String?
    /// See `TrendChart`. The page then shows the day touched.
    var selection: Binding<String>?

    @State private var days = 7
    @State private var showTable = false

    var body: some View {
        let points = series.points(days)
        let stats = PeriodStats(points)
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            PeriodPicker(days: $days)
            TrendChart(points: points, series: series, selection: selection)
            if let finished = PeriodStats(points, unfinished: series.unfinishedDay), finished.count > 1, days <= 7 {
                AverageCaption(
                    stats: finished, days: days, format: series.format,
                    leavesOutToday: points.contains { $0.date == series.unfinishedDay }
                )
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.xs) { actions(points, stats) }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) { actions(points, stats) }
            }
        }
        .sheet(isPresented: $showTable) {
            TrendTable(points: points, series: series)
        }
        // A shorter period may no longer hold the day touched.
        .onChange(of: days) {
            guard let selection else { return }
            selection.wrappedValue = TrendSeries.selection(selection.wrappedValue, in: series.points(days))
        }
    }

    @ViewBuilder
    private func actions(_ points: [TrendPoint], _ stats: PeriodStats?) -> some View {
        ListenButton { spokenSummary(points, stats) }
        Button {
            showTable = true
        } label: {
            Label("Voir en tableau", systemImage: "tablecells")
        }
        .buttonStyle(.noopPill)
    }

    private func spokenSummary(_ points: [TrendPoint], _ stats: PeriodStats?) -> String {
        let day = DayKey.inSentence(date)
        var sentences: [String] = []
        if let point = points.last(where: { $0.date == date }), let value = point.value {
            let text = series.format(value)
            sentences.append(series.state(point).map {
                String(localized: "\(series.title), \(day) : \(text), \($0.word).")
            } ?? String(localized: "\(series.title), \(day) : \(text)."))
        } else {
            sentences.append(String(localized: "\(series.title), \(day) : pas de mesure."))
            if let missing { sentences.append("\(missing).") }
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

/// The days of the chart as a list, latest first.
private struct TrendTable: View {
    let points: [TrendPoint]
    let series: TrendSeriesStyle

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(points.reversed()) { point in
                DetailRow(
                    name: DayKey.long(point.date),
                    value: point.value.map(series.format) ?? String(localized: "Pas de mesure"),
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

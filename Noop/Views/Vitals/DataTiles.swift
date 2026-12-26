import NoopCore
import SwiftUI

/// The page a data tile opens.
struct TileDestination: View {
    let tile: VitalsTile

    @Environment(AppState.self) private var appState

    var body: some View {
        switch tile {
        case .weight: WeightView()
        case .steps: StepsView()
        case .calories: EnergyView(date: appState.selectedDay.date)
        default: TileDetailView(tile: tile)
        }
    }
}

/// One measure. Small: the figure and at most 3 days. Large: 7 days and their average.
struct DataTile: View {
    let tile: VitalsTile
    var size = HomeCardSize.small
    let stepsAuthorized: Bool
    /// The day shown. The shared one when nil.
    var date: String?

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Weigh-ins are rare: 7 days would mostly be empty, so the large weight keeps its line of 30 days.
    private var isWideWeight: Bool { tile == .weight && size == .large }

    var body: some View {
        let shown = date ?? appState.selectedDay.date
        let summary = TileSummary(tile, appState: appState, date: shown, stepsAuthorized: stepsAuthorized)
        let content = HomeCardContent(HomeCard(tile), size, shown, appState)
        NavigationLink {
            TileDestination(tile: tile)
        } label: {
            if size == .small {
                framed(summary, content).noopSmallCard(tint(summary))
            } else {
                framed(summary, content).noopTintedCard(tint(summary))
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title(summary))
        .accessibilityValue(spoken(summary, content))
    }

    private func framed(_ summary: TileSummary, _ content: HomeCardContent) -> some View {
        body(summary, content)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func body(_ summary: TileSummary, _ content: HomeCardContent) -> some View {
        if isWideWeight && !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: NoopTheme.Space.m) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    header(summary)
                    TileFigure(figure: summary.figure, missing: summary.missing)
                }
                .layoutPriority(1)
                if let change = summary.change {
                    MiniLine(values: summary.line, color: tint(summary).ink)
                    Text(verbatim: change)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110, alignment: .trailing)
                } else {
                    Spacer(minLength: 0)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: size == .small ? NoopTheme.Space.xs : NoopTheme.Space.s) {
                header(summary)
                TileFigure(figure: figure(summary), missing: summary.missing)
                if let range = summary.range {
                    RangeBar(value: range.value, usual: range.usual, color: tint(summary).ink)
                    if let note = summary.note {
                        cardNote(note)
                    }
                }
                if let progress = progress(summary, content) {
                    NotchBar(fraction: progress, color: tint(summary).ink)
                } else if showsChart(summary, content) {
                    chart(content)
                        .smallChart(size)
                }
                if let note = note(content) {
                    cardNote(note)
                }
                if isWideWeight, let change = summary.change {
                    MiniLine(values: summary.line, color: tint(summary).ink)
                    CardNote(change)
                }
            }
        }
    }

    @ViewBuilder
    private func cardNote(_ note: String) -> some View {
        if size == .small { CardNote(note).smallNote() } else { CardNote(note) }
    }

    /// With a goal, the small steps card says how far it is: there is no room for the days as well.
    private func progress(_ summary: TileSummary, _ content: HomeCardContent) -> Double? {
        guard tile == .steps, size == .small, summary.figure != nil, let goal = content.goal, goal > 0 else { return nil }
        let steps = content.days.last { $0.date == content.date }?.value ?? 0
        return steps / goal
    }

    private func showsChart(_ summary: TileSummary, _ content: HomeCardContent) -> Bool {
        switch tile {
        case .weight: false
        case .calories, .steps: content.hasDays
        // A small card says where the day sits against the usual range, instead of a line.
        case .hrv, .rhr, .skinTemp, .spo2, .respiratory:
            (size == .large || summary.range == nil) && content.days.compactMap(\.value).count > 1
        }
    }

    @ViewBuilder
    private func chart(_ content: HomeCardContent) -> some View {
        if tile == .calories || tile == .steps {
            DayBars(
                days: content.days, selected: content.date, color: tile.tint.ink,
                spacing: size == .large ? NoopTheme.Space.xs : NoopTheme.Space.xxs,
                minHeight: size == .large ? 56 : 18
            )
        } else {
            DayLine(days: content.days, selected: content.date, color: tile.tint.ink)
        }
    }

    /// Under the chart: the goal, the average, or the day of the weigh-in.
    private func note(_ content: HomeCardContent) -> String? {
        var lines: [String] = []
        if let goal = content.goal, tile == .steps {
            let steps = tile.format(goal)
            lines.append(size == .small ? String(localized: "sur \(steps)") : String(localized: "Objectif : \(steps)"))
        }
        if tile == .weight, size == .small, let day = content.measuredOn, day != content.date {
            lines.append(String(localized: "Pesé le \(NoopTheme.formatShortDate(day))"))
        }
        if let average = content.averageText(dayText) {
            lines.append(average)
        }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    private func dayText(_ value: Double) -> String {
        tile == .calories ? value.wholeKcalText : tile.format(value)
    }

    private func spoken(_ summary: TileSummary, _ content: HomeCardContent) -> String {
        [
            summary.figure?.text ?? summary.missing,
            summary.note,
            progress(summary, content) == nil && showsChart(summary, content) ? content.spokenDays(dayText) : nil,
            note(content),
            isWideWeight ? summary.change : nil,
        ]
        .compactMap { $0 }.joined(separator: ". ")
    }

    /// Under its long title, the calories need the unit that is otherwise in the short one.
    private func figure(_ summary: TileSummary) -> Figure? {
        guard size == .large, tile == .calories, let figure = summary.figure else { return summary.figure }
        let isEstimated = summary.title != tile.title
        return Figure(number: figure.number, unit: isEstimated ? summary.title : "kcal")
    }

    private func title(_ summary: TileSummary) -> String {
        size == .large && tile == .calories ? String(localized: "Calories dépensées") : summary.title
    }

    private func header(_ summary: TileSummary) -> some View {
        CardHeader(title: title(summary), symbol: tile.symbol, tint: tint(summary))
    }

    private func tint(_ summary: TileSummary) -> Tint {
        summary.figure == nil ? NoopTheme.Tints.empty : tile.tint
    }
}

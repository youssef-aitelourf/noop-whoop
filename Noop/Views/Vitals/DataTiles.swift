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

struct DataTile: View {
    let tile: VitalsTile
    let stepsAuthorized: Bool
    /// The bars of the last 7 days, instead of the small line.
    var showsWeek = false
    /// Over the whole row. Only changes the weight, which then puts its line beside its figure.
    var isWide = true
    /// The day shown. The shared one when nil.
    var date: String?

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let summary = TileSummary(
            tile, appState: appState, date: shownDate, stepsAuthorized: stepsAuthorized
        )
        NavigationLink {
            TileDestination(tile: tile)
        } label: {
            content(summary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .noopTintedCard(tint(summary))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(summary.title)
        .accessibilityValue(summary.spoken)
    }

    @ViewBuilder
    private func content(_ summary: TileSummary) -> some View {
        if tile == .weight && isWide && !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: NoopTheme.Space.m) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    name(summary)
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
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                name(summary)
                TileFigure(figure: figure(summary), missing: summary.missing)
                if showsWeek {
                    week
                } else if let range = summary.range {
                    RangeBar(value: range.value, usual: range.usual, color: tint(summary).ink)
                } else if !summary.line.isEmpty {
                    MiniLine(values: summary.line, color: tint(summary).ink)
                }
                if let note = summary.note ?? summary.change {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
        }
    }

    /// Under its long title, the calories need the unit that is otherwise in the short one.
    private func figure(_ summary: TileSummary) -> Figure? {
        guard showsWeek, tile == .calories, let figure = summary.figure else { return summary.figure }
        let isEstimated = summary.title != tile.title
        return Figure(number: figure.number, unit: isEstimated ? summary.title : "kcal")
    }

    private var shownDate: String { date ?? appState.selectedDay.date }

    private var week: some View {
        let selected = shownDate
        let days = appState.trend(for: tile, days: 7, ending: selected).map { (date: $0.date, value: $0.value) }
        return DayBars(days: days, selected: selected, color: tile.tint.ink)
    }

    private func name(_ summary: TileSummary) -> some View {
        CardHeader(
            title: showsWeek && tile == .calories ? String(localized: "Calories dépensées") : summary.title,
            symbol: tile.symbol, tint: tint(summary)
        )
    }

    private func tint(_ summary: TileSummary) -> Tint {
        summary.figure == nil ? NoopTheme.Tints.empty : tile.tint
    }
}

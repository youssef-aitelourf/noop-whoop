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

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let summary = TileSummary(
            tile, appState: appState, date: appState.selectedDay.date, stepsAuthorized: stepsAuthorized
        )
        NavigationLink {
            TileDestination(tile: tile)
        } label: {
            content(summary)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .noopTile()
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(summary.title)
        .accessibilityValue(summary.spoken)
    }

    @ViewBuilder
    private func content(_ summary: TileSummary) -> some View {
        if tile == .weight && !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: NoopTheme.Space.m) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    name(summary)
                    TileFigure(figure: summary.figure, missing: summary.missing)
                }
                .layoutPriority(1)
                if let change = summary.change {
                    MiniLine(values: summary.line)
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
                TileFigure(figure: summary.figure, missing: summary.missing)
                if let range = summary.range {
                    RangeBar(value: range.value, usual: range.usual, color: NoopTheme.textPrimary)
                } else if !summary.line.isEmpty {
                    MiniLine(values: summary.line)
                }
                if let note = summary.note ?? summary.change {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
        }
    }

    private func name(_ summary: TileSummary) -> some View {
        TileName(title: summary.title, symbol: tile.symbol, color: tile.color)
    }
}

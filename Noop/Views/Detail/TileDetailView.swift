import NoopCore
import SwiftUI

struct TileDetailView: View {
    let tile: VitalsTile

    @Environment(AppState.self) private var appState

    var body: some View {
        let date = appState.selectedDay.date
        let title = TileSummary.title(tile, appState: appState, date: date)
        let value = appState.tileValue(tile, on: date)
        DetailPage(
            title: title,
            date: date,
            figure: value.map(tile.figure),
            missing: value == nil
                ? appState.missingReason(tile, on: date)?.label ?? String(localized: "Pas de données")
                : nil,
            sentence: value.flatMap { value in
                appState.usualRange(tile, ending: date).map { UsualPosition(value, in: $0).label }
            },
            series: TrendSeriesStyle(
                title: title,
                color: tile.color,
                format: tile.format,
                barText: { tile.figure($0).number },
                points: { appState.trend(for: tile, days: $0) }
            )
        ) {
            EmptyView()
        }
    }
}

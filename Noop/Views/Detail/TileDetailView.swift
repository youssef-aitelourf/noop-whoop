import NoopCore
import SwiftUI

struct TileDetailView: View {
    let tile: VitalsTile

    @Environment(AppState.self) private var appState

    var body: some View {
        let date = appState.selectedDay.date
        DetailPage(
            title: tile.title,
            date: date,
            value: appState.tileValue(tile, on: date).map(tile.format) ?? "–",
            color: color,
            format: tile.format,
            points: { appState.trend(for: tile, days: $0) }
        ) {
            EmptyView()
        }
    }

    private var color: Color {
        switch tile {
        case .calories, .steps: NoopTheme.strainCyan
        case .respiratory: NoopTheme.sleepLavender
        case .skinTemp, .weight, .hrv, .rhr, .spo2: NoopTheme.recoveryGreen
        }
    }
}

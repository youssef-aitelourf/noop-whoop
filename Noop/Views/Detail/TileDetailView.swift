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
            series: .tile(tile, title: title) { appState.tileHistory(tile, shown: date) },
            aboveTrend: {
                switch tile {
                case .rhr:
                    VStack(spacing: NoopTheme.Space.s) {
                        LiveHeartRateCard()
                        Intraday24hHRSection()
                    }
                case .hrv:
                    BiometricDetailRangeSection(kind: .hrv)
                case .skinTemp:
                    BiometricDetailRangeSection(kind: .skinTemp)
                case .respiratory:
                    BiometricDetailRangeSection(kind: .respiratory)
                case .spo2:
                    BiometricDetailRangeSection(kind: .spo2)
                default:
                    EmptyView()
                }
            }
        ) {
            EmptyView()
        }
        .onAppear {
            if tile == .rhr || tile == .hrv {
                appState.refreshIntraday24h()
            }
        }
    }
}

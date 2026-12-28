import NoopCore
import SwiftUI

struct StrainDetail: View {
    private enum IntradayTab: String, CaseIterable, Identifiable {
        case heartRate
        case motion

        var id: String { rawValue }

        var title: String {
            switch self {
            case .heartRate: String(localized: "FC")
            case .motion: String(localized: "Mouvement")
            }
        }
    }

    let day: DaySummary
    let context: CoachTelemetryContext
    let historyDays: Int

    @Environment(AppState.self) private var appState
    @State private var selectedIntradayTab: IntradayTab = .heartRate

    private var hasHRPoints: Bool {
        !appState.intraday24h.points.isEmpty
    }

    private var hasMotionPoints: Bool {
        appState.intraday24h.points.contains { $0.motionG != nil }
    }

    var body: some View {
        // Without a recovery score there is no target for the day.
        if day.recovery?.score != nil {
            DetailSection(title: "Cible du jour") {
                DetailRow(
                    name: String(localized: "Strain conseillé"),
                    value: day.strainTarget.rangeText,
                    explanation: String(localized: "Calculé à partir de ta récupération du jour.")
                )
            }
        }
        Intraday24hZonesSection()
        intradayChartBlock
        DetailSection(title: "Activités") {
            if day.workouts.isEmpty {
                DetailNote("Aucune séance enregistrée ce jour-là.")
            } else {
                DetailNote("Les zones vont de 0 (très léger) à 5 (maximal), selon ta fréquence cardiaque.")
                ForEach(day.workouts) { workout in
                    Hairline()
                    WorkoutSummary(workout: workout)
                }
            }
        }
        LoadVigilanceSection(context: context, historyDays: historyDays)
    }

    @ViewBuilder
    private var intradayChartBlock: some View {
        if hasHRPoints && hasMotionPoints {
            VStack(spacing: NoopTheme.Space.s) {
                Picker(String(localized: "Courbe 24 h"), selection: $selectedIntradayTab) {
                    ForEach(IntradayTab.allCases) { tab in
                        Text(verbatim: tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                switch selectedIntradayTab {
                case .heartRate:
                    Intraday24hHRSection()
                case .motion:
                    Intraday24hMotionSection()
                }
            }
        } else if hasHRPoints {
            Intraday24hHRSection()
        } else if hasMotionPoints {
            Intraday24hMotionSection()
        }
    }
}

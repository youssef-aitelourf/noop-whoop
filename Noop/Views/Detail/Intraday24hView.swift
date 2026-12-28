import NoopCore
import SwiftUI

/// Detailed rolling 24-hour real-time view reusing the shared intraday sections.
struct Intraday24hView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case heartRate
        case hrv
        case motion
        case zones

        var id: String { rawValue }

        var title: String {
            switch self {
            case .heartRate: String(localized: "FC")
            case .hrv: String(localized: "HRV")
            case .motion: String(localized: "Mouvement")
            case .zones: String(localized: "Zones")
            }
        }
    }

    @Environment(AppState.self) private var appState
    @State private var selectedTab: Tab = .heartRate

    private var summary: Intraday24hSummary { appState.intraday24h }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopTheme.Space.m) {
                Picker(String(localized: "Mesure"), selection: $selectedTab) {
                    ForEach(Tab.allCases) { tab in
                        Text(verbatim: tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)

                switch selectedTab {
                case .heartRate:
                    Intraday24hHRSection()
                    Intraday24hZonesSection()
                case .hrv:
                    Intraday24hHRVSection()
                    Intraday24hZonesSection()
                case .motion:
                    Intraday24hMotionSection()
                    Intraday24hZonesSection()
                case .zones:
                    Intraday24hZonesSection()
                }

                summaryCard
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(String(localized: "Dernières 24 h"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            appState.refreshIntraday24h()
        }
        .onAppear {
            appState.refreshIntraday24h()
        }
    }

    // MARK: - Numeric Summary Card

    private var summaryCard: some View {
        let minMaxValue: String = {
            if let minHR = summary.minHR, let maxHR = summary.maxHR {
                return "\(minHR) – \(maxHR) bpm"
            }
            return "—"
        }()

        return DetailSection(title: "Résumé (24 h)") {
            VStack(spacing: NoopTheme.Space.s) {
                DetailRow(
                    name: String(localized: "FC au repos (p05)"),
                    value: summary.restingHR.map { "\($0) bpm" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "FC min / max"),
                    value: minMaxValue
                )
                Hairline()
                DetailRow(
                    name: String(localized: "HRV (rMSSD)"),
                    value: summary.hrvRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "Temps au poignet"),
                    value: summary.onWristPercent.map { "\(Int($0.rounded())) %" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "Échantillons"),
                    value: summary.totalSamples.formatted()
                )
            }
        }
    }
}

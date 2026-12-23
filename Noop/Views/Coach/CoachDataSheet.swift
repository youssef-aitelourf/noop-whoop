import NoopCore
import SwiftUI
import UIKit

/// Everything the coach is given about the day.
struct CoachDataSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var jsonCopied = false

    private var context: CoachTelemetryContext {
        appState.telemetryContext
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    day
                    indicators
                    payload
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Télémétrie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        .presentationDragIndicator(.visible)
        // Only for the model's name: without it the row still says who answers.
        .task {
            if appState.coachUsesServer { try? await appState.loadCoachServer() }
        }
    }

    private var day: some View {
        let day = appState.coachDay
        let recovery = day.recovery?.score
        return DetailSection(title: "La journée") {
            row(String(localized: "Date"), NoopTheme.formatShortDate(day.date))
            row(VitalsMetric.recovery.title, recovery.map { VitalsMetric.recovery.format($0.recoveryScore) })
            row(String(localized: "Strain"), day.cycle?.score.map { VitalsMetric.strain.format($0.strain) })
            row(String(localized: "Sommeil"), day.sleep?.score.map { VitalsMetric.sleep.format($0.sleepPerformancePercentage) })
            row(String(localized: "VFC"), recovery.map { VitalsTile.hrv.format($0.hrvRmssdMilli) })
            row(VitalsTile.rhr.title, recovery.map { VitalsTile.rhr.format($0.restingHeartRate) })
            row(String(localized: "Source"), source)
            if let service {
                row(String(localized: "Service"), service)
            }
        }
    }

    /// Nil when the engine of the app answers.
    private var service: String? {
        let name: String
        let model: String?
        switch appState.coachSource {
        case .server:
            name = String(localized: "Ton serveur")
            model = appState.coachServerModelName
        case .ownKey(let provider):
            name = provider.displayName
            model = appState.aiModel.isEmpty ? nil : appState.aiModel
        case .local:
            return nil
        }
        return model.map { "\(name) · \($0)" } ?? name
    }

    private var indicators: some View {
        DetailSection(title: "Indicateurs") {
            row("ln(rMSSD)", context.lnRmssdToday.map { String(format: "%.2f", $0) })
            row("HRV z-score", context.hrvZScore.map { String(format: "%.2f", $0) })
            row(String(localized: "HRV CV 7j"), context.hrvCV7dPct.map { String(format: "%.1f%%", $0) })
            row(String(localized: "ACWR (7j/28j)"), String(format: "%.2f", context.acwr))
            row(String(localized: "Monotonie 7j"), String(format: "%.2f", context.monotonyIndex7d))
            row(
                String(localized: "Zones Z1–Z2"),
                String(format: "%.0f%%", context.zoneDistribution7d.polarizedLowIntensityPct)
            )
            row(
                String(localized: "Dérive circadienne"),
                context.circadianMidpointDriftMin.map { String(format: "%.0f min", $0) }
            )
            DetailRow(
                name: String(localized: "Risque maladie"),
                value: context.illnessRiskLevel.label,
                explanation: context.illnessTriggers.isEmpty
                    ? nil
                    : context.illnessTriggers.joined(separator: " · ")
            )
        }
    }

    private var payload: some View {
        DetailSection(title: "Payload JSON (prompt IA)") {
            ScrollView(.horizontal, showsIndicators: true) {
                Text(appState.telemetryJSON.isEmpty ? "{}" : appState.telemetryJSON)
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .textSelection(.enabled)
            }
            Button {
                UIPasteboard.general.string = appState.telemetryJSON
                jsonCopied = true
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    jsonCopied = false
                }
            } label: {
                Label(jsonCopied ? "Copié !" : "Copier le JSON", systemImage: jsonCopied ? "checkmark" : "doc.on.doc")
            }
            .buttonStyle(.noopSecondary)
            .sensoryFeedback(.success, trigger: jsonCopied) { _, copied in copied }
        }
    }

    private var source: String {
        switch appState.snapshot.mode {
        case .bluetooth: "BLE 4.0"
        case .synthetic, .live: appState.snapshot.mode.label
        }
    }

    private func row(_ name: String, _ value: String?) -> DetailRow {
        DetailRow(name: name, value: value ?? "–")
    }
}

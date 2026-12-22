import NoopCore
import SwiftUI

/// Training load, steadiness of heart rate variability and body warning signals.
struct LoadVigilanceSection: View {
    let context: CoachTelemetryContext
    let historyDays: Int

    var body: some View {
        DetailSection(title: "Charge et vigilance") {
            loadRow
            Divider().overlay(NoopTheme.border)
            steadinessRow
            Divider().overlay(NoopTheme.border)
            signalsRow
            DetailNote("Ce sont des repères d'entraînement, pas un avis médical.")
        }
    }

    private var loadRow: DetailRow {
        // Up to 7 days of history, the recent average is the long one: the ratio would say nothing.
        let ratio = historyDays > 7 && context.chronicLoad28d > 0.1 ? context.acwr : nil
        let status: (String, Color)? = ratio.map { ratio in
            if ratio > 1.5 {
                (String(localized: "Hausse brusque de l'effort"), NoopTheme.recoveryRed)
            } else if ratio > 1.3 {
                (String(localized: "Effort en hausse"), NoopTheme.recoveryYellow)
            } else if ratio >= 0.8 {
                (String(localized: "Effort équilibré"), NoopTheme.recoveryGreen)
            } else {
                (String(localized: "Plus léger que d'habitude"), NoopTheme.recoveryYellow)
            }
        }
        return DetailRow(
            name: String(localized: "Charge récente"),
            value: ratio?.appFormatted(decimals: 2) ?? "–",
            remark: status?.0 ?? String(localized: "Pas assez d'historique"),
            remarkColor: status?.1 ?? NoopTheme.textSecondary,
            explanation: String(localized: "Ton effort moyen des 7 derniers jours comparé à celui des 28 derniers. 1 veut dire comme d'habitude. Nom technique : ACWR.")
        )
    }

    private var steadinessRow: DetailRow {
        let variation = context.hrvCV7dPct
        let stable = variation.map { $0 < 8 }
        return DetailRow(
            name: String(localized: "Régularité de la variabilité cardiaque"),
            value: variation.map { "\($0.appFormatted(decimals: 1))\u{00A0}%" } ?? "–",
            remark: stable.map { $0 ? String(localized: "Stable") : String(localized: "Instable") }
                ?? String(localized: "Pas assez de mesures"),
            remarkColor: stable.map { $0 ? NoopTheme.recoveryGreen : NoopTheme.recoveryYellow }
                ?? NoopTheme.textSecondary,
            explanation: String(localized: "De combien ta VFC a varié sur 7 jours. Moins de 8 % est stable. Nom technique : coefficient de variation.")
        )
    }

    private var signalsRow: some View {
        // With no measurement at all, "nothing to report" would be a false reassurance.
        let measured = context.recoveryScore != nil || context.respiratoryRateRpm != nil
            || context.skinTempCelsius != nil || context.spo2Pct != nil
        let status: (String, Color) = if !measured {
            (String(localized: "Pas de mesures ce jour-là"), NoopTheme.textSecondary)
        } else {
            switch context.illnessRiskLevel {
            case .low: (String(localized: "Rien d'inhabituel"), NoopTheme.recoveryGreen)
            case .moderate: (String(localized: "Un signal inhabituel"), NoopTheme.recoveryYellow)
            case .elevated: (String(localized: "Plusieurs signaux inhabituels"), NoopTheme.recoveryRed)
            }
        }
        return VStack(alignment: .leading, spacing: 4) {
            DetailRow(
                name: String(localized: "Signaux du corps"),
                value: measured ? "\(context.illnessTriggers.count)" : "–",
                remark: status.0,
                remarkColor: status.1,
                explanation: String(localized: "Température, respiration, oxygène et cœur comparés à ta normale.")
            )
            ForEach(context.illnessTriggers, id: \.self) { trigger in
                Text(verbatim: "• \(trigger)")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            if context.illnessTriggers.contains(where: { $0.contains("z =") }) {
                DetailNote("« z » mesure l'écart à ta normale : au-delà de 1,5, il est net.")
            }
        }
    }
}

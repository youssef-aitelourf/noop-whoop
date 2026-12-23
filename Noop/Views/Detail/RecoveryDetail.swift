import NoopCore
import SwiftUI

/// Sensor values of the displayed day.
struct RecoveryDetail: View {
    let day: DaySummary
    let baselines: BaselineMetrics

    var body: some View {
        DetailSection(title: "Les mesures au repos") {
            row(.hrv, name: String(localized: "Variabilité cardiaque (VFC)"),
                explanation: String(localized: "L'écart de temps entre deux battements. Plus haut que d'habitude est bon signe."),
                baseline: baselines.avgHrv, higherIsBetter: true)
            Hairline()
            row(.rhr, name: String(localized: "Fréquence cardiaque au repos"),
                explanation: String(localized: "Plus basse que d'habitude est bon signe."),
                baseline: baselines.avgRhr, higherIsBetter: false)
            Hairline()
            row(.spo2, name: VitalsTile.spo2.title)
            Hairline()
            row(.respiratory, name: String(localized: "Respirations par minute"))
            Hairline()
            row(.skinTemp, name: String(localized: "Température de la peau"))
        }
    }

    private func row(
        _ tile: VitalsTile,
        name: String,
        explanation: String? = nil,
        baseline: Double = 0,
        higherIsBetter: Bool = true
    ) -> DetailRow {
        let value = VitalsReader.value(tile, in: day)
        // A baseline of 0 means there is no history to compare with.
        let delta = value.flatMap { baseline > 0 ? ($0 - baseline).rounded() : nil }
        return DetailRow(
            name: name,
            value: value.map(tile.format) ?? "–",
            remark: delta.map { comparison($0, tile: tile) },
            remarkColor: color(for: delta, higherIsBetter: higherIsBetter),
            explanation: explanation
        )
    }

    private func comparison(_ delta: Double, tile: VitalsTile) -> String {
        if delta == 0 { return String(localized: "Comme ta moyenne") }
        let amount = tile.format(abs(delta))
        return delta > 0
            ? String(localized: "\(amount) au-dessus de ta moyenne")
            : String(localized: "\(amount) sous ta moyenne")
    }

    private func color(for delta: Double?, higherIsBetter: Bool) -> Color {
        guard let delta, delta != 0 else { return NoopTheme.textSecondary }
        return (delta > 0) == higherIsBetter ? NoopTheme.recoveryGreen : NoopTheme.recoveryYellow
    }
}

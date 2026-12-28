import NoopCore
import SwiftUI

/// Sensor values of the displayed day, each against its usual range.
struct RecoveryDetail: View {
    let date: String

    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Les mesures au repos")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Hairline()
            row(.hrv, name: hrvName,
                explanation: String(localized: "L'écart de temps entre deux battements. Plus haut que d'habitude est bon signe."),
                higherIsBetter: true)
            row(.rhr, name: String(localized: "Fréquence cardiaque au repos"),
                explanation: String(localized: "Plus basse que d'habitude est bon signe."),
                higherIsBetter: false)
            row(.spo2, name: VitalsTile.spo2.title)
            row(.respiratory, name: String(localized: "Respirations par minute"))
            row(.skinTemp, name: String(localized: "Température de la peau"))
        }
        Intraday24hHRVSection()
    }

    private var hrvName: String {
        appState.tileSource(.hrv, on: date) == .appleHealth
            ? appState.hrvTitle(on: date)
            : String(localized: "Variabilité cardiaque (VFC)")
    }

    /// `higherIsBetter` is nil for measures where neither side is good.
    @ViewBuilder
    private func row(
        _ tile: VitalsTile, name: String, explanation: String? = nil, higherIsBetter: Bool? = nil
    ) -> some View {
        let value = appState.tileValue(tile, on: date)
        let usual = appState.usualRange(tile, ending: date)
        // The range is the mean and one deviation on each side.
        let delta = value.flatMap { value in usual.map { value - ($0.lowerBound + $0.upperBound) / 2 } }
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            DetailRow(
                name: name,
                value: value.map(tile.format) ?? appState.missingReason(tile, on: date)?.label ?? "",
                explanation: explanation
            )
            if let value, let usual, let delta {
                let bar = UsualPosition.barPositions(value, usual: usual)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: NoopTheme.Space.s) {
                        comparison(delta, tile: tile, higherIsBetter: higherIsBetter)
                        Spacer(minLength: 0)
                        RangeBar(value: bar.value, usual: bar.usual, color: NoopTheme.textPrimary)
                            .frame(width: 110)
                    }
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                        comparison(delta, tile: tile, higherIsBetter: higherIsBetter)
                        RangeBar(value: bar.value, usual: bar.usual, color: NoopTheme.textPrimary)
                    }
                }
            }
            Hairline()
        }
    }

    /// The shape says the direction, its color whether that is good.
    private func comparison(_ delta: Double, tile: VitalsTile, higherIsBetter: Bool?) -> some View {
        // Below what the figure shows, it is the same value.
        let shown = tile.format(abs(delta))
        let isSame = shown == tile.format(0)
        let text = isSame
            ? String(localized: "Comme ta moyenne")
            : delta > 0
                ? String(localized: "\(shown) au-dessus de ta moyenne")
                : String(localized: "\(shown) sous ta moyenne")
        let color = higherIsBetter.map { (delta > 0) == $0 ? NoopTheme.recoveryGreen : NoopTheme.recoveryYellow }
        return HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            Image(systemName: isSame ? "diamond.fill" : delta > 0 ? "arrowtriangle.up.fill" : "arrowtriangle.down.fill")
                .imageScale(.small)
                .foregroundStyle(isSame ? NoopTheme.textSecondary : color ?? NoopTheme.textSecondary)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

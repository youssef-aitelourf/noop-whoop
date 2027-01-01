import NoopCore
import SwiftUI

/// Under the rings, where the figures were computed: « Calculé à 13 h 12 » by Vigie, or in orange
/// « Calcul hors ligne » when they are the iPhone's own.
struct CalculationStampLine: View {
    let origin: DaysOrigin

    var body: some View {
        let stamp = CalculationStamp(origin: origin, now: Date(), language: AppLanguage.current)
        Text(verbatim: Self.text(stamp))
            .font(NoopTheme.Fonts.note)
            .foregroundStyle(stamp == .offline ? NoopTheme.offlineOrange : NoopTheme.textMuted)
            .frame(maxWidth: .infinity)
            .multilineTextAlignment(.center)
    }

    static func text(_ stamp: CalculationStamp) -> String {
        switch stamp {
        case .computed(nil, let time): String(localized: "Calculé à \(time)")
        case .computed(let day?, let time): String(localized: "Calculé le \(day) à \(time)")
        case .offline: String(localized: "Calcul hors ligne")
        }
    }
}

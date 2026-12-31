import NoopCore
import SwiftUI

/// The naps of the day, confirmed by the strap: when, and how long asleep. No phases for a nap.
struct SleepNapsCard: View {
    let naps: [NapSummary]

    var body: some View {
        let tint = NoopTheme.Tints.sleep
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            CardHeader(title: String(localized: "Siestes"), symbol: "moon.zzz.fill", tint: tint, font: .title3)
                .accessibilityAddTraits(.isHeader)
            ForEach(naps) { nap in
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: "\(Self.clock(nap.start)) → \(Self.clock(nap.end))")
                            .font(.title3.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textPrimary)
                        Spacer(minLength: 0)
                        Text(verbatim: NoopTheme.formatDuration(milli: nap.asleepMilli))
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                    Text("Confirmée par le bracelet. Elle compte dans ton besoin de la nuit suivante.")
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .accessibilityElement(children: .combine)
                if nap.id != naps.last?.id { Hairline() }
            }
            CardNote(String(localized: "Pas de phases pour une sieste : seulement la durée."))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopTintedCard(tint)
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}

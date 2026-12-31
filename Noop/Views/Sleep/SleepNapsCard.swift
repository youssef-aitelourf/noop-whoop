import NoopCore
import SwiftUI

/// The naps of the day, confirmed by the strap: when, and how long asleep. No phases for a nap.
struct SleepNapsCard: View {
    let naps: [NapSummary]

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let tint = NoopTheme.Tints.sleep
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            CardHeader(title: String(localized: "Siestes"), symbol: "moon.zzz.fill", tint: tint, font: NoopTheme.Fonts.cardTitle)
                .accessibilityAddTraits(.isHeader)
            ForEach(naps) { nap in
                row(nap)
                if nap.id != naps.last?.id { Hairline() }
            }
            CardNote(String(localized: "Pas de phases pour une sieste : seulement la durée."))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopTintedCard(tint)
    }

    private func row(_ nap: NapSummary) -> some View {
        let start = Self.clock(nap.start)
        let end = Self.clock(nap.end)
        let length = NoopTheme.formatDuration(milli: nap.asleepMilli)
        // Large text: the span and the length stack instead of squeezing into one line.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            layout {
                Text(verbatim: "\(start) → \(end)")
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(verbatim: length)
                    .font(.headline)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            Text("Confirmée par le bracelet. Elle compte dans ton besoin de la nuit suivante.")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        // The span names the nap; its length is the value VoiceOver reads after it.
        .accessibilityLabel(String(localized: "De \(start) à \(end)"))
        .accessibilityValue(String(localized: "\(length) endormi"))
        .accessibilityHint(String(localized: "Confirmée par le bracelet. Elle compte dans ton besoin de la nuit suivante."))
    }

    static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}

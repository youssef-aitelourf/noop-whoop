import NoopCore
import SwiftUI

/// The check-in of the home page: when it comes and where its figures go.
struct DayPointSettingsView: View {
    private static let moments: [(DayMoment, LocalizedStringKey, LocalizedStringKey)] = [
        (.wake, "Au réveil", "Ta nuit, et ce qui t'attend dans la journée."),
        (.lunch, "Après un repas", "Ce qu'il te reste à manger et à marcher."),
        (.session, "Après une séance", "Ce que tu viens de faire, et la suite."),
        (.steps, "Objectif de pas atteint", "Dès que tu y arrives."),
        (.end, "Fin de journée", "Le bilan, un peu avant ton heure de coucher habituelle."),
    ]

    var body: some View {
        SettingsPage("Check-in") {
            SettingsNote("Le check-in suit ta journée, sans heure fixe : la carte change quand il se passe quelque chose.")
            VStack(spacing: NoopTheme.Space.s) {
                ForEach(Self.moments, id: \.0) { moment, title, text in
                    row(moment, title: title, text: text)
                }
            }
            SettingsNote("Les chiffres sont calculés sur l'iPhone. Connecté à ton serveur, la phrase vient de lui, quatre fois par jour au plus : les chiffres du jour lui sont alors envoyés.")
        }
    }

    private func row(_ moment: DayMoment, title: LocalizedStringKey, text: LocalizedStringKey) -> some View {
        let tint = DayPointText.tint(moment)
        return HStack(spacing: NoopTheme.Space.s) {
            CardIcon(symbol: DayPointText.symbol(moment), tint: tint)
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(tint.ink)
                Text(text)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .noopTintedCard(tint)
        .accessibilityElement(children: .combine)
    }
}

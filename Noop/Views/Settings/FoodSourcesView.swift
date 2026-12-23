import NoopCore
import SwiftUI

struct FoodSourcesView: View {
    var body: some View {
        SettingsPage("Sources des aliments") {
            source(
                name: "Ciqual",
                credit: "Table de composition nutritionnelle des aliments Ciqual, Anses",
                license: "Licence Ouverte",
                address: "https://ciqual.anses.fr"
            )
            source(
                name: "Open Food Facts",
                credit: "© les contributeurs d'Open Food Facts",
                license: "Open Database License (ODbL)",
                address: "https://fr.openfoodfacts.org"
            )
            SettingsNote("Les valeurs nutritionnelles viennent de ces deux sources. Les calories dépensées sont des estimations.")
        }
    }

    private func source(
        name: String, credit: LocalizedStringKey, license: LocalizedStringKey, address: String
    ) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text(verbatim: name)
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(credit)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textPrimary)
            Text(license)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            if let url = URL(string: address) {
                Link(destination: url) {
                    Text(verbatim: url.host() ?? address)
                        .font(.subheadline)
                        // Actions are ink: only the line says it is a link.
                        .underline()
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }
}

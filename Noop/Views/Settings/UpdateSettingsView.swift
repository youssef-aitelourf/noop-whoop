import SwiftUI

struct UpdateSettingsView: View {
    private static let sourceURL =
        "https://github.com/youssef-aitelourf/noop-whoop/releases/download/latest/source.json"

    var body: some View {
        SettingsPage("Mise à jour SideStore") {
            SettingsNote("SideStore installe Vigie sur ton iPhone. Ajoute-lui cette adresse comme source pour installer les nouvelles versions.")
            CopyableValue(value: Self.sourceURL)
        }
    }
}

import NoopCore
import SwiftUI

struct NoopAccountSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingsPage("Compte Vigie") {
            if appState.backup.needsChoice {
                BackupChoiceCard(confirms: true)
            }
            if appState.nutrition.isUnreadable {
                SettingsNote("Déverrouille ton iPhone pour lire tes données.")
            } else if let account = appState.nutrition.account {
                NoopConnectedAccount(account: account)
            } else {
                SettingsNote("Le compte Vigie garde tes repas sur ton serveur, avec une copie des données de cet iPhone. L'accueil et le coach marchent sans compte.")
                NoopLoginForm(onConnected: connected)
            }
        }
    }

    private func connected() {
        appState.backup.scheduleSync(after: .zero)
    }
}

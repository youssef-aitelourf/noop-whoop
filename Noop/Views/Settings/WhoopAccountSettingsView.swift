import SwiftUI

struct WhoopAccountSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingsPage("Compte WHOOP") {
            SettingsNote("Facultatif. Il faut un abonnement WHOOP pour récupérer les données de ton compte.")
            WhoopConnectionCard()
            WhoopSetupSteps()
            WhoopCredentialsForm()
        }
    }
}

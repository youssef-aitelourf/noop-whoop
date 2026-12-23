import SwiftUI

struct WhoopCredentialsForm: View {
    @Environment(AppState.self) private var appState

    @State private var clientId = ""
    @State private var clientSecret = ""
    @State private var redirectUri = ""

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            SettingsField(title: "Client ID", prompt: "Client ID", text: $clientId)
            SettingsField(
                title: "Client Secret",
                prompt: appState.whoopHasClientSecret
                    ? String(localized: "Déjà enregistré")
                    : "Client Secret",
                text: $clientSecret,
                isSecret: true
            )
            SettingsField(title: "Redirect URI", prompt: "noop://callback", text: $redirectUri)

            SettingsButton(title: "Enregistrer les identifiants") {
                appState.saveWhoopCredentials(
                    clientId: clientId,
                    clientSecret: clientSecret.isEmpty ? nil : clientSecret,
                    redirectUri: redirectUri
                )
                clientSecret = ""
            }

            SettingsNote("Ils sont gardés dans le trousseau sécurisé de l'iPhone (Keychain).")
        }
        .noopCard()
        .onAppear {
            clientId = appState.whoopClientId
            redirectUri = appState.whoopRedirectUri
            clientSecret = ""
        }
    }
}

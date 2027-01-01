import SwiftUI

struct WhoopSetupSteps: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Comment faire")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            SettingsNote("1. Crée une application sur developer-dashboard.whoop.com.")
            SettingsNote("2. Colle dans son champ « Redirect URI » cette adresse, qui permet à WHOOP de te renvoyer vers Vigie.")
            CopyableValue(value: appState.whoopRedirectUri)
            SettingsNote("3. Recopie ci-dessous l'identifiant (Client ID) et le secret (Client Secret) donnés par WHOOP, puis enregistre.")
            SettingsNote("4. Touche « Connecter mon compte WHOOP » et autorise l'accès.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }
}

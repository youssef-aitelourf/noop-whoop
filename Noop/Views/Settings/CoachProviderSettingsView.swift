import NoopCore
import SwiftUI

struct CoachProviderSettingsView: View {
    @Environment(AppState.self) private var appState

    @State private var provider: AiProvider = .auto
    @State private var apiKey = ""
    @State private var model = ""

    var body: some View {
        SettingsPage("Modèle du coach") {
            SettingsNote("Sans clé, le coach répond avec son moteur intégré à l'app. Avec une clé, il utilise le service d'IA de ton choix.")
            keyStatus
            form
        }
        .onAppear {
            provider = appState.aiProvider
            model = appState.aiModel
            apiKey = ""
        }
    }

    private var keyStatus: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(appState.aiHasKey ? "Clé enregistrée" : "Aucune clé")
                .font(.headline)
                .foregroundStyle(appState.aiHasKey ? NoopTheme.recoveryGreen : NoopTheme.textPrimary)
            if let preview = appState.aiKeyPreview {
                Text(preview)
                    .font(.subheadline.monospaced())
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            if let detected = appState.aiDetectedProvider {
                SettingsNote("Service utilisé : \(detected.displayName)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
        .accessibilityElement(children: .combine)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            providerPicker
            SettingsField(title: "Clé d'accès (API)", prompt: "AIza… / sk-…", text: $apiKey, isSecret: true)
            SettingsField(
                title: "Modèle (facultatif)",
                prompt: provider == .openrouter
                    ? "google/gemini-2.5-pro"
                    : String(localized: "Modèle par défaut"),
                text: $model
            )

            SettingsButton(title: "Enregistrer", isProminent: true) {
                save(apiKey: apiKey.isEmpty ? nil : apiKey)
            }

            if appState.aiHasKey {
                SettingsButton(title: "Supprimer la clé", role: .destructive) {
                    save(apiKey: nil, clearKey: true)
                }
            }

            SettingsNote("La clé reste dans le trousseau sécurisé de l'iPhone (Keychain).")
        }
        .noopCard()
    }

    private var providerPicker: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text("Fournisseur")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
            Picker("Fournisseur", selection: $provider) {
                ForEach(AiProvider.allCases) { provider in
                    Text(provider.displayName).tag(provider)
                }
            }
            .labelsHidden()
            .frame(minHeight: 44)
        }
    }

    private func save(apiKey key: String?, clearKey: Bool = false) {
        appState.saveAiSettings(provider: provider, apiKey: key, model: model, clearKey: clearKey)
        apiKey = ""
    }
}

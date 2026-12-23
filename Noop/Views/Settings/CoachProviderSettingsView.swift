import NoopCore
import SwiftUI

struct CoachProviderSettingsView: View {
    @Environment(AppState.self) private var appState

    @State private var provider: AiProvider = .auto
    @State private var apiKey = ""
    @State private var model = ""
    @State private var loadError: String?
    @State private var saveError: String?
    @State private var savingModel: String?

    private var isConnected: Bool { appState.nutrition.isConnected }

    var body: some View {
        SettingsPage("Modèle du coach") {
            if isConnected {
                serverCard
                ownKeyToggle
            }
            if !isConnected || appState.usesOwnAiKey {
                SettingsNote("Sans clé, le coach répond avec son moteur intégré à l'app. Avec une clé, il utilise le service d'IA de ton choix.")
                keyStatus
                form
            }
        }
        .task { await load() }
        .onAppear {
            provider = appState.aiProvider
            model = appState.aiModel
            apiKey = ""
        }
    }

    // MARK: Server

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Ton serveur")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            SettingsNote(appState.usesOwnAiKey
                ? "Le coach utilise ta clé : ton serveur ne reçoit pas tes messages."
                : "La clé d'IA reste sur ton serveur. Tes mesures passent par lui jusqu'au modèle d'IA.")
            if appState.nutrition.needsPassword {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe dans Compte Noop.")
            } else if let server = appState.coachServer {
                modelList(server)
            } else if loadError == nil {
                modelsSkeleton
            }
            if !appState.nutrition.needsPassword {
                if let loadError {
                    errorText(loadError)
                    SettingsButton(title: "Réessayer") { Task { await load() } }
                }
                if let saveError {
                    errorText(saveError)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private func modelList(_ server: CoachServerState) -> some View {
        if !server.available {
            errorText(String(localized: "Ton serveur n'a pas de clé d'IA : le coach répond avec son moteur intégré."))
        }
        VStack(spacing: 0) {
            ForEach(server.models) { model in
                if model.id != server.models.first?.id {
                    Hairline()
                }
                modelRow(model, isSelected: model.id == server.model)
            }
        }
        .sensoryFeedback(.selection, trigger: server.model)
    }

    private func modelRow(_ model: CoachModel, isSelected: Bool) -> some View {
        Button {
            if !isSelected { choose(model.id) }
        } label: {
            HStack(spacing: NoopTheme.Space.s) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: model.name)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textPrimary)
                    if !model.note.isEmpty {
                        Text(verbatim: model.displayNote)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)

                if savingModel == model.id {
                    ProgressView()
                        .accessibilityLabel("Enregistrement…")
                } else {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.accent)
                        .opacity(isSelected ? 1 : 0)
                        .accessibilityHidden(true)
                }
            }
            .padding(.vertical, NoopTheme.Space.xs)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(savingModel != nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var modelsSkeleton: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(0..<3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    Text(verbatim: "Nom de ce modèle")
                    Text(verbatim: "Rapide et économique")
                        .font(.footnote)
                }
                .padding(.vertical, NoopTheme.Space.xs)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
        }
        .skeleton()
    }

    private func errorText(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.recoveryYellow)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var ownKeyToggle: some View {
        Toggle("Utiliser ma propre clé", isOn: Binding(
            get: { appState.usesOwnAiKey },
            set: { appState.setUsesOwnAiKey($0) }
        ))
        .tint(NoopTheme.accent)
        .foregroundStyle(NoopTheme.textPrimary)
        .frame(minHeight: 44)
        .noopCard()
    }

    private func load() async {
        guard isConnected, !appState.nutrition.needsPassword else { return }
        loadError = nil
        do {
            try await appState.loadCoachServer()
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func choose(_ id: String) {
        guard savingModel == nil else { return }
        savingModel = id
        saveError = nil
        Task {
            defer { savingModel = nil }
            do {
                try await appState.chooseCoachModel(id)
            } catch is CancellationError {
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    // MARK: Own key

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

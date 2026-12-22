import NoopCore
import SwiftUI

struct ProfileSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var draft = ProfileDraft()
    @State private var isSending = false
    @State private var errorText: String?

    private var canSave: Bool {
        !isSending && draft.profile != nil && draft.profile != appState.nutrition.profile
    }

    var body: some View {
        SettingsPage("Âge, taille et sexe") {
            if appState.nutrition.needsPassword {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe dans la page Compte Noop.")
            }
            ProfileFields(draft: $draft)
            SettingsNote("Ces informations servent à estimer les calories que tu dépenses.")
            if let errorText {
                FormMessage(text: errorText)
            }
            SettingsButton(title: "Enregistrer", isProminent: true, isBusy: isSending, action: save)
                .disabled(!canSave)
        }
        .onChange(of: appState.nutrition.profile, initial: true) {
            draft = ProfileDraft(appState.nutrition.profile)
        }
    }

    private func save() {
        guard canSave, let profile = draft.profile else { return }
        isSending = true
        errorText = nil
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.saveProfile(profile)
                appState.showStatus(String(localized: "Profil enregistré"))
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

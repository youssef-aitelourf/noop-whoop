import NoopCore
import SwiftUI

struct ProfileSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var draft = ProfileDraft()
    @State private var isSending = false
    @State private var errorText: String?

    private var profileChanged: Bool { draft.profile != appState.nutrition.profile }

    private var activityChanged: Bool { draft.activity != (appState.dayActivity ?? .seated) }

    private var canSave: Bool {
        !isSending && draft.profile != nil && (profileChanged || activityChanged)
    }

    var body: some View {
        SettingsPage("Âge, taille et sexe") {
            if appState.nutrition.needsPassword {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe dans la page Compte Vigie.")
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
            draft.activity = appState.dayActivity ?? .seated
        }
        .onChange(of: appState.dayActivity) {
            draft.activity = appState.dayActivity ?? .seated
        }
    }

    private func save() {
        guard canSave, let profile = draft.profile else { return }
        let sendsProfile = profileChanged
        errorText = nil
        // First, as it stays on the iPhone: the saved profile reloads the draft from what is stored.
        let removed = activityChanged && appState.setDayActivity(draft.activity)
        guard sendsProfile else { return showSaved(removed: removed) }
        isSending = true
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.saveProfile(profile)
                let dropped = appState.dropCalibration()
                showSaved(removed: removed || dropped)
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
                if removed { appState.showStatus(String(localized: "La correction du calibrage a été retirée.")) }
            }
        }
    }

    private func showSaved(removed: Bool) {
        appState.showStatus(
            removed
                ? String(localized: "Profil enregistré. La correction du calibrage a été retirée.")
                : String(localized: "Profil enregistré")
        )
    }
}

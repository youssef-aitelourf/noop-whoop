import NoopCore
import SwiftUI

struct GoalsSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var targets = MacroTargets.initial
    @State private var isSending = false
    @State private var errorText: String?

    private var saved: MacroTargets? { appState.nutrition.goal(on: LocalDay.today)?.targets }

    private var canSave: Bool { !isSending && targets.kcal > 0 && targets != saved }

    var body: some View {
        SettingsPage("Objectifs") {
            if appState.nutrition.needsPassword {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe dans la page Compte Noop.")
            }
            MacroGoalEditor(targets: $targets)
            SettingsNote("Le changement compte à partir d'aujourd'hui. Les jours passés gardent leur objectif.")
            if targets.kcal <= 0 {
                FormMessage(text: String(localized: "Choisis au moins quelques grammes."))
            }
            if let errorText {
                FormMessage(text: errorText)
            }
            SettingsButton(title: "Enregistrer", isProminent: true, isBusy: isSending, action: save)
                .disabled(!canSave)
        }
        .onChange(of: saved, initial: true) {
            if let saved { targets = saved }
        }
    }

    private func save() {
        guard canSave else { return }
        isSending = true
        errorText = nil
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.saveGoal(targets)
                appState.showStatus(String(localized: "Objectif enregistré"))
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

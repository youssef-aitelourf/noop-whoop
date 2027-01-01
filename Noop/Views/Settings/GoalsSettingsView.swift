import NoopCore
import SwiftUI

/// The steps of a day, kept on the iPhone, and the macros, kept by the server.
struct GoalsSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var targets = MacroTargets.initial
    @State private var stepsText = ""
    @State private var isSending = false
    @State private var errorText: String?
    @FocusState private var isTypingSteps: Bool

    private var saved: MacroTargets? { appState.nutrition.goal(on: LocalDay.today)?.targets }

    private var isConnected: Bool { appState.nutrition.isConnected }

    /// Nil: nothing typed, the usual steps stand.
    private var typedSteps: Int? {
        let digits = stepsText.filter { !$0.isWhitespace }
        return digits.isEmpty ? nil : Int(digits) ?? 0
    }

    private var areStepsValid: Bool { typedSteps.map(StepGoal.range.contains) ?? true }

    private var stepsChanged: Bool { typedSteps != appState.stepGoal }

    /// Before a first goal, the values shown can be saved as they are, unless only the steps were touched.
    private var macrosChanged: Bool {
        guard isConnected else { return false }
        if let saved { return targets != saved }
        return targets != .initial || !stepsChanged
    }

    private var canSave: Bool {
        !isSending && areStepsValid && (stepsChanged || macrosChanged) && (!macrosChanged || targets.kcal > 0)
    }

    var body: some View {
        SettingsPage("Objectifs") {
            StepGoalEditor(text: $stepsText, isFocused: $isTypingSteps)
            if !areStepsValid {
                FormMessage(text: String(localized: "Choisis entre 1 000 et 50 000 pas."))
            }
            if appState.stepGoal != nil {
                SettingsButton(title: "Revenir à mes pas habituels") {
                    isTypingSteps = false
                    appState.setStepGoal(nil)
                    stepsText = ""
                    appState.showStatus(String(localized: "Objectif enregistré"))
                }
            }

            if isConnected {
                if appState.nutrition.needsPassword {
                    SettingsNote("Ta session est terminée. Saisis ton mot de passe dans la page Compte Vigie.")
                }
                MacroGoalEditor(targets: $targets)
                SettingsNote("Le changement compte à partir d'aujourd'hui. Les jours passés gardent leur objectif.")
                if targets.kcal <= 0 {
                    FormMessage(text: String(localized: "Choisis au moins quelques grammes."))
                }
            } else {
                SettingsNote("Les objectifs de calories et de macros sont gardés dans ton compte Vigie.")
                SettingsGroup("Compte Vigie") {
                    NavigationLink {
                        NoopAccountSettingsView()
                    } label: {
                        SettingsRow(title: "Se connecter", value: "")
                    }
                }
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
        // Also when a copy of the account brings it.
        .onChange(of: appState.stepGoal, initial: true) {
            stepsText = appState.stepGoal.map(String.init) ?? ""
        }
    }

    private func save() {
        guard canSave else { return }
        isTypingSteps = false
        errorText = nil
        // Read before the steps are saved, which changes what counts as touched.
        let sendsMacros = macrosChanged
        if stepsChanged { appState.setStepGoal(typedSteps) }
        guard sendsMacros else {
            appState.showStatus(String(localized: "Objectif enregistré"))
            return
        }
        isSending = true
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

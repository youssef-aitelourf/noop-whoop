import SwiftUI

struct SetupStepsStep: View {
    @Environment(AppState.self) private var appState
    @State private var isAsking = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            SettingsNote("Vigie peut lire les pas comptés par ton iPhone, pour les afficher et estimer ta dépense. iOS va te demander ton accord.")
            if let errorText {
                FormMessage(text: errorText)
            }
            SettingsButton(title: "Autoriser", isProminent: true, isBusy: isAsking, action: allow)
                .disabled(isAsking)
            SettingsButton(title: "Passer") { appState.nutrition.markStepsAsked() }
                .disabled(isAsking)
        }
    }

    private func allow() {
        guard !isAsking else { return }
        isAsking = true
        errorText = nil
        Task {
            defer { isAsking = false }
            do {
                let week = try await StepCounter.lastWeek()
                appState.mergeSteps(week.steps, meters: week.meters)
                appState.nutrition.markStepsAsked()
            } catch {
                // A refusal is an answer: the question is not asked again.
                if StepCounter.isDenied {
                    appState.nutrition.markStepsAsked()
                } else {
                    errorText = String(localized: "Impossible de lire les pas. Réessaie, ou passe cette étape.")
                }
            }
        }
    }
}

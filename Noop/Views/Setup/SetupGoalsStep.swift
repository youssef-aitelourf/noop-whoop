import NoopCore
import SwiftUI

struct SetupGoalsStep: View {
    @Environment(AppState.self) private var appState
    @State private var targets = MacroTargets.initial
    @State private var isSending = false
    @State private var errorText: String?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            SettingsNote("Règle tes grammes par jour, les calories suivent. Tu pourras les changer dans les Réglages.")
            MacroGoalEditor(targets: $targets)
            if targets.kcal <= 0 {
                FormMessage(text: String(localized: "Choisis au moins quelques grammes."))
            }
            if let errorText {
                FormMessage(text: errorText)
            }
            SettingsButton(title: "Continuer", isProminent: true, isBusy: isSending, action: save)
                .disabled(isSending || targets.kcal <= 0)
        }
    }

    private func save() {
        guard !isSending, targets.kcal > 0 else { return }
        isSending = true
        errorText = nil
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.saveGoal(targets)
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

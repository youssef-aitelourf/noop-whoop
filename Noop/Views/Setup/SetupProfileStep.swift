import NoopCore
import SwiftUI

struct SetupProfileStep: View {
    @Environment(AppState.self) private var appState
    @State private var draft = ProfileDraft()
    @State private var weight = ""
    @State private var prefilledWeight: Double?
    @State private var isSending = false
    @State private var errorText: String?

    private var canSave: Bool {
        !isSending && draft.profile != nil && WeightLog.parse(weight) != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            SettingsNote("Ces informations servent à estimer les calories que tu dépenses.")
            ProfileFields(draft: $draft, weight: $weight)
            if let errorText {
                FormMessage(text: errorText)
            }
            SettingsButton(title: "Continuer", isProminent: true, isBusy: isSending, action: save)
                .disabled(!canSave)
        }
        .onAppear {
            draft.activity = appState.dayActivity ?? .seated
            guard weight.isEmpty, let entry = appState.weights.last else { return }
            weight = entry.kilograms.appFormatted(decimals: 1)
            prefilledWeight = WeightLog.parse(weight)
        }
    }

    private func save() {
        guard canSave, let profile = draft.profile, let kilograms = WeightLog.parse(weight) else { return }
        isSending = true
        errorText = nil
        if appState.setDayActivity(draft.activity) {
            appState.showStatus(String(localized: "La correction du calibrage a été retirée."))
        }
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.saveProfile(profile)
                if kilograms != prefilledWeight {
                    appState.saveWeight(kilograms, on: LocalDay.today)
                }
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

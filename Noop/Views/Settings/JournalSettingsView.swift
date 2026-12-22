import SwiftUI

struct JournalSettingsView: View {
    @Environment(AppState.self) private var appState

    @State private var showJournal = false

    var body: some View {
        SettingsPage("Journal") {
            SettingsGroup("Option") {
                Toggle("Activer le journal", isOn: isEnabled)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .tint(NoopTheme.recoveryGreen)
                    .padding(.vertical, 12)

                if appState.journalEnabled {
                    Divider()
                    Button {
                        showJournal = true
                    } label: {
                        SettingsRow(title: "Ouvrir le journal", value: "")
                    }
                }
            }
            SettingsNote("Le journal sert à noter tes habitudes du jour. Désactivé, le coach ne les reçoit pas, et tes entrées restent enregistrées.")
        }
        .sheet(isPresented: $showJournal) {
            JournalSheet()
                .statusToast()
        }
    }

    private var isEnabled: Binding<Bool> {
        Binding(get: { appState.journalEnabled }, set: { appState.setJournalEnabled($0) })
    }
}

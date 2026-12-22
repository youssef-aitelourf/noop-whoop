import NoopCore
import SwiftUI

struct SettingsHomeView: View {
    @Environment(AppState.self) private var appState

    @State private var showMemory = false

    var body: some View {
        NavigationStack {
            SettingsPage("Réglages", titleDisplayMode: .large) {
                SettingsGroup("Bracelet et données") {
                    link("Bracelet", value: appState.strapStatus.state.labelFr) { StrapSettingsView() }
                    Divider()
                    link("Source des données", value: dataSourceValue) { DataSourceSettingsView() }
                    Divider()
                    link("Compte WHOOP", value: whoopValue) { WhoopAccountSettingsView() }
                }
                SettingsGroup("Profil") {
                    link("Poids", value: weightValue) { WeightView(date: LocalDay.today) }
                }
                SettingsGroup("Coach") {
                    link("Fournisseur, modèle et clé", value: coachValue) { CoachProviderSettingsView() }
                    Divider()
                    Button {
                        showMemory = true
                    } label: {
                        SettingsRow(title: "Mémoire", value: memoryValue)
                    }
                }
                SettingsGroup("Application") {
                    link("Journal", value: journalValue) { JournalSettingsView() }
                    Divider()
                    link("Mise à jour SideStore", value: versionValue) { UpdateSettingsView() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { appState.showSettings = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: $showMemory) {
            CoachMemorySheet()
                .statusToast()
        }
    }

    private func link(
        _ title: LocalizedStringKey,
        value: String,
        @ViewBuilder destination: () -> some View
    ) -> some View {
        NavigationLink(destination: destination) {
            SettingsRow(title: title, value: value)
        }
    }

    private var dataSourceValue: String {
        switch appState.mode {
        case .bluetooth:
            appState.bluetoothDataset == nil
                ? String(localized: "Bracelet, en attente")
                : String(localized: "Bracelet")
        case .synthetic: String(localized: "Exemples")
        case .live: String(localized: "Compte WHOOP")
        }
    }

    private var whoopValue: String {
        appState.whoopConnected ? String(localized: "Connecté") : String(localized: "Non connecté")
    }

    private var weightValue: String {
        guard let entry = appState.weights.last else { return String(localized: "Non saisi") }
        return VitalsTile.weight.format(entry.kilograms)
    }

    private var coachValue: String {
        guard appState.aiHasKey, let provider = appState.aiDetectedProvider else {
            return String(localized: "Sans clé")
        }
        return provider.displayName
    }

    private var memoryValue: String {
        switch appState.coachMemory.count {
        case 0: String(localized: "Vide")
        case 1: String(localized: "1 note")
        case let count: String(localized: "\(count) notes")
        }
    }

    private var journalValue: String {
        appState.journalEnabled ? String(localized: "Activé") : String(localized: "Désactivé")
    }

    private var versionValue: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { String(localized: "Version \($0)") } ?? "–"
    }
}

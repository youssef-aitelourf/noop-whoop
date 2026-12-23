import NoopCore
import SwiftUI

struct DataSourceSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingsPage("Source des données") {
            sources
            storedData
            scenarios
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            SettingsNote("Choisis d'où viennent les chiffres affichés dans l'app.")
            sourceCard(
                .bluetooth,
                title: String(localized: "Bracelet"),
                detail: String(localized: "Les mesures de ta WHOOP 4.0, reçues en Bluetooth.")
            )
            sourceCard(
                .synthetic,
                title: String(localized: "Exemples"),
                detail: String(localized: "Des données inventées, pour découvrir l'app sans bracelet.")
            )
            sourceCard(
                .live,
                title: String(localized: "Compte WHOOP"),
                detail: String(localized: "Les données de ton compte WHOOP, avec un abonnement.")
            )
            .disabled(!appState.whoopConnected)
            .opacity(appState.whoopConnected ? 1 : 0.5)

            if !appState.whoopConnected {
                SettingsNote("Pour choisir le compte WHOOP, connecte-le d'abord depuis la page « Compte WHOOP ».")
            }
            if appState.mode == .bluetooth, appState.bluetoothDataset == nil {
                SettingsNote("En attendant les premières données du bracelet, l'app affiche des exemples.")
            }
        }
    }

    private func sourceCard(_ mode: DataMode, title: String, detail: String) -> some View {
        SettingsChoiceCard(title: title, detail: detail, isSelected: appState.mode == mode) {
            select(mode)
        }
    }

    private func select(_ mode: DataMode) {
        guard mode != appState.mode else { return }
        if mode == .live, !appState.whoopConnected { return }
        appState.setDataMode(mode)
    }

    private var storedData: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text("Enregistré sur cet iPhone")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            SettingsNote("Mesures du bracelet : \(appState.strapStatus.totalStoredSamples)")
            SettingsNote("Notes dans la mémoire du coach : \(appState.coachMemory.count)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private var scenarios: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Scénarios d'exemple")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            SettingsNote("Choisir un autre scénario ou en créer un nouveau affiche les exemples. Ton journal et ton poids ne changent pas.")

            ForEach(SyntheticScenario.allCases) { scenario in
                SettingsChoiceCard(
                    title: scenario.title,
                    detail: scenario.subtitle,
                    isSelected: appState.scenario == scenario
                ) {
                    appState.switchScenario(scenario, regenerate: false)
                }
            }

            SettingsButton(title: "Créer 30 nouveaux jours d'exemple") {
                appState.switchScenario(appState.scenario, regenerate: true)
            }
        }
    }
}

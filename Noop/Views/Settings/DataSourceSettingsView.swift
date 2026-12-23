import NoopCore
import SwiftUI

struct DataSourceSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingsPage("Source des données") {
            sources
            storedData
            if appState.showsExamples {
                scenarios
            }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            SettingsNote("Choisis d'où viennent les chiffres affichés dans l'app.")
            sourceCard(
                .phone,
                title: String(localized: "Mes données"),
                detail: String(localized: "Ton iPhone, Apple Santé et ton bracelet WHOOP. Ce qui manque est indiqué, jamais inventé.")
            )
            if !appState.showsExamples {
                myDataStatus
            }
            sourceCard(
                .synthetic,
                title: String(localized: "Exemples"),
                detail: String(localized: "Des données inventées, pour découvrir l'app sans bracelet.")
            )
        }
    }

    /// What each source gives today.
    private var myDataStatus: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            status("Apple Santé", healthStatus)
            if HealthKitService.isAvailable, !appState.healthKit.isEnabled {
                SettingsButton(title: "Activer Apple Santé", isBusy: appState.isSyncingHealthKit) {
                    Task { await appState.enableHealthKit() }
                }
                .disabled(appState.isSyncingHealthKit)
            }
            Hairline()
            status("Bracelet", strapStatus)
            Hairline()
            status("Compte WHOOP", accountStatus)
        }
        .noopCard()
    }

    private func status(_ name: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(name)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            Text(verbatim: value)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var healthStatus: String {
        if !HealthKitService.isAvailable { return String(localized: "Indisponible") }
        return appState.healthKit.isEnabled
            ? String(localized: "Activé : pas, poids, sommeil, cœur et énergie, selon ce qui s'y trouve.")
            : String(localized: "Désactivé")
    }

    private var strapStatus: String {
        appState.bluetoothDataset == nil
            ? String(localized: "Pas encore de mesures. La recovery et le strain viennent de lui.")
            : String(localized: "Mesures reçues : recovery, strain, sommeil et cœur.")
    }

    private var accountStatus: String {
        if !appState.whoopConnected { return String(localized: "Non connecté") }
        return appState.snapshot.mode == .bluetooth
            ? String(localized: "Connecté. Le bracelet passe en premier.")
            : String(localized: "Connecté")
    }

    private func sourceCard(_ mode: DataMode, title: String, detail: String) -> some View {
        SettingsChoiceCard(title: title, detail: detail, isSelected: appState.mode == mode) {
            if mode != appState.mode { appState.setDataMode(mode) }
        }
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

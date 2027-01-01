import NoopCore
import SwiftUI

struct SettingsHomeView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var accessibility

    @State private var showMemory = false
    @State private var language = LanguagePreference.stored

    var body: some View {
        NavigationStack {
            SettingsPage("Réglages", titleDisplayMode: .inlineLarge) {
                SettingsGroup("Compte Vigie") {
                    link("Connexion et copie", value: accountValue) { NoopAccountSettingsView() }
                }
                SettingsGroup("Bracelet et données") {
                    link("Bracelet", value: appState.strapStatus.state.label) { StrapSettingsView() }
                    Hairline()
                    link("Alarmes WHOOP", value: alarmValue) { SleepAlarmsPage() }
                    Hairline()
                    link("Données brutes", value: rawDataValue) { RawDataSettingsView() }
                    Hairline()
                    link("Source des données", value: dataSourceValue) { DataSourceSettingsView() }
                    Hairline()
                    link("Compte WHOOP", value: whoopValue) { WhoopAccountSettingsView() }
                    Hairline()
                    link("Apple Santé", value: appState.healthKitValue) { HealthKitSettingsView() }
                }
                SettingsGroup("Profil") {
                    link("Poids", value: weightValue) { WeightView(date: LocalDay.today) }
                    if appState.nutrition.isConnected {
                        Hairline()
                        link("Âge, taille et sexe", value: profileValue) { ProfileSettingsView() }
                    }
                    Hairline()
                    link("Objectifs", value: appState.goalValue) { GoalsSettingsView() }
                    Hairline()
                    link("Fréquence cardiaque max", value: maxHeartRateValue) { MaxHeartRateSettingsView() }
                    Hairline()
                    link("Calibrage", value: calibrationValue) { EnergyCalibrationView() }
                }
                SettingsGroup("Coach") {
                    link("Fournisseur, modèle et clé", value: coachValue) { CoachProviderSettingsView() }
                    Hairline()
                    link("Check-in", value: "") { DayPointSettingsView() }
                    Hairline()
                    Button {
                        showMemory = true
                    } label: {
                        SettingsRow(title: "Mémoire", value: memoryValue)
                    }
                }
                SettingsGroup("Application") {
                    link("Affichage et accessibilité", value: displayValue) { DisplaySettingsView() }
                    Hairline()
                    link("Langue", value: language.title) {
                        LanguageSettingsView().onDisappear { language = .stored }
                    }
                    Hairline()
                    link("Journal", value: appState.journalValue) { JournalSettingsView() }
                    Hairline()
                    link("Mise à jour SideStore", value: versionValue) { UpdateSettingsView() }
                    Hairline()
                    link("Sources des aliments", value: "") { FoodSourcesView() }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { appState.showSettings = false }
                        .fontWeight(.semibold)
                }
            }
        }
        .task {
            // The name of the model in use; without an answer the row says "Ton serveur".
            if appState.coachUsesServer, appState.coachServer == nil { try? await appState.loadCoachServer() }
        }
        .sheet(isPresented: $showMemory) {
            CoachMemorySheet()
                .statusToast()
        }
    }

    private var alarmValue: String {
        switch appState.strapAlarms.syncState {
        case .armed(let alarm, _), .pendingConnection(let alarm, _):
            alarm.formattedTime
        case .none:
            String(localized: "Aucune")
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

    private var displayValue: String {
        accessibility.appearance.title
    }

    private var accountValue: String {
        let nutrition = appState.nutrition
        if !nutrition.isConnected { return String(localized: "Non connecté") }
        return nutrition.needsPassword ? String(localized: "Mot de passe à saisir") : String(localized: "Connecté")
    }

    private var rawDataValue: String {
        guard let date = appState.rawData.lastSentAt else { return "" }
        return date.formatted(.relative(presentation: .named).locale(AppLocale.current))
    }

    private var profileValue: String {
        appState.nutrition.profile == nil ? String(localized: "À compléter") : ""
    }

    private var maxHeartRateValue: String {
        if let entered = appState.maxHeartRate { return "\(entered)\u{00A0}bpm" }
        guard appState.nutrition.profile != nil else { return "" }
        return String(localized: "\(MaxHeartRate.value(for: appState.strapBody, on: LocalDay.today)) bpm, estimée")
    }

    private var calibrationValue: String {
        appState.energyCorrection == nil ? String(localized: "Inactif") : String(localized: "Actif")
    }

    private var dataSourceValue: String {
        appState.showsExamples ? String(localized: "Exemples") : String(localized: "Mes données")
    }

    private var whoopValue: String {
        appState.whoopConnected ? String(localized: "Connecté") : String(localized: "Non connecté")
    }

    private var weightValue: String {
        guard let entry = appState.weights.last else { return String(localized: "Non saisi") }
        return VitalsTile.weight.format(entry.kilograms)
    }

    private var coachValue: String {
        switch appState.coachSource {
        case .server: appState.coachServerModelName ?? String(localized: "Ton serveur")
        case .ownKey(let provider): provider.displayName
        case .local:
            appState.coachUsesServer && appState.nutrition.needsPassword
                ? String(localized: "Mot de passe à saisir")
                : String(localized: "Sans clé")
        }
    }

    private var memoryValue: String {
        switch appState.coachMemory.count {
        case 0: String(localized: "Vide")
        case let count: String(localized: "\(count) notes")
        }
    }

    private var versionValue: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version.map { String(localized: "Version \($0)") } ?? "–"
    }
}

/// The values the settings and the side menu both show.
extension AppState {
    var goalValue: String {
        guard let goal = nutrition.goal(on: LocalDay.today) else { return String(localized: "À choisir") }
        return "\(goal.kcal.appFormatted(decimals: 0))\u{00A0}kcal"
    }

    var healthKitValue: String {
        if !HealthKitService.isAvailable { return String(localized: "Indisponible") }
        return healthKit.isEnabled ? String(localized: "Activé") : String(localized: "Désactivé")
    }

    var journalValue: String {
        journalEnabled ? String(localized: "Activé") : String(localized: "Désactivé")
    }
}

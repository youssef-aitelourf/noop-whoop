import NoopCore
import SwiftUI

struct HealthKitSettingsView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        SettingsPage("Apple Santé") {
            statusCard
            if HealthKitService.isAvailable {
                optionsGroup
            }
            if let error = appState.healthKitError {
                errorCard(error)
            }
            SettingsNote("Noop utilise Apple Santé pour compléter ton poids, tes pas, tes séances et leurs calories, ton sommeil, ton cœur et ta respiration (30 jours), et pour y enregistrer tes repas. Ton poids, tes pas et tes séances sont aussi copiés sur ton serveur Noop si tu y es connecté.")
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack {
                Text("Connexion")
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                Text(statusLabel)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(statusColor)
            }

            if let synced = appState.healthKit.lastSyncedAt {
                Text("Dernière synchro : \(synced.formatted(date: .abbreviated, time: .shortened))")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            if !HealthKitService.isAvailable {
                SettingsNote("Apple Santé n'est pas disponible sur cet appareil.")
            } else if appState.healthKit.isEnabled {
                SettingsButton(
                    title: "Synchroniser maintenant",
                    isProminent: true,
                    isBusy: appState.isSyncingHealthKit
                ) {
                    Task { await appState.syncHealthKit() }
                }
                .disabled(appState.isSyncingHealthKit)

                SettingsButton(title: "Désactiver Apple Santé", role: .destructive) {
                    appState.disableHealthKit()
                }
            } else {
                SettingsButton(
                    title: "Connecter Apple Santé",
                    isProminent: true,
                    isBusy: appState.isSyncingHealthKit
                ) {
                    Task { await appState.enableHealthKit() }
                }
                .disabled(appState.isSyncingHealthKit)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private var optionsGroup: some View {
        SettingsGroup("Données synchronisées") {
            toggle("Repas (calories et macros → Santé)", value: binding(\.syncNutrition))
            Hairline()
            toggle("Poids (lecture et écriture)", value: binding(\.syncWeight))
            Hairline()
            toggle("Pas et distance (30 jours)", value: binding(\.syncSteps))
            Hairline()
            toggle("Séances de sport et leurs calories (lecture)", value: binding(\.syncWorkouts))
            Hairline()
            toggle("Sommeil, cœur et respiration (lecture)", value: vitalsBinding)
        }
    }

    private func toggle(_ title: LocalizedStringKey, value: Binding<Bool>) -> some View {
        Toggle(title, isOn: value)
            .foregroundStyle(NoopTheme.textPrimary)
            .padding(.vertical, NoopTheme.Space.s)
    }

    private func errorCard(_ message: String) -> some View {
        HStack(alignment: .top, spacing: NoopTheme.Space.s) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(NoopTheme.recoveryYellow)
            Text(message)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .noopCard()
    }

    private func binding(_ keyPath: WritableKeyPath<HealthKitSyncPreferences, Bool>) -> Binding<Bool> {
        Binding(
            get: { appState.healthKit[keyPath: keyPath] },
            set: { newValue in
                appState.updateHealthKitPreference { $0[keyPath: keyPath] = newValue }
            }
        )
    }

    private var vitalsBinding: Binding<Bool> {
        Binding(
            get: { appState.healthKit.readsVitals },
            set: { newValue in appState.updateHealthKitPreference { $0.syncVitals = newValue } }
        )
    }

    private var statusLabel: String {
        if !HealthKitService.isAvailable { return String(localized: "Indisponible") }
        return appState.healthKit.isEnabled ? String(localized: "Activé") : String(localized: "Désactivé")
    }

    private var statusColor: Color {
        if !HealthKitService.isAvailable { return NoopTheme.textSecondary }
        return appState.healthKit.isEnabled ? NoopTheme.recoveryGreen : NoopTheme.textSecondary
    }
}

import SwiftUI

struct WhoopConnectionCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            if appState.whoopConnected {
                connected
            } else {
                disconnected
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private var connected: some View {
        Label("Compte connecté", systemImage: "checkmark.circle.fill")
            .font(.headline)
            .foregroundStyle(NoopTheme.recoveryGreen)

        if let synced = appState.whoopLastSyncedAt {
            SettingsNote("Dernière synchronisation : \(format(synced))")
        }

        SettingsButton(title: "Synchroniser maintenant", isProminent: true, isBusy: appState.isSyncingWhoop) {
            Task { await appState.syncWhoop() }
        }
        .disabled(appState.isSyncingWhoop)

        SettingsButton(title: "Déconnecter", role: .destructive) {
            appState.disconnectWhoop()
        }
    }

    @ViewBuilder
    private var disconnected: some View {
        SettingsButton(title: "Connecter mon compte WHOOP", isProminent: true, isBusy: appState.isSyncingWhoop) {
            Task { await appState.connectWhoop() }
        }
        .disabled(!hasCredentials)

        if !hasCredentials {
            SettingsNote("Enregistre d'abord ton identifiant et ton secret, plus bas sur cette page.")
        }
    }

    private var hasCredentials: Bool {
        !appState.whoopClientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && appState.whoopHasClientSecret
    }

    private func format(_ date: Date) -> String {
        date.formatted(.dateTime.day().month().hour().minute().locale(AppLocale.current))
    }
}

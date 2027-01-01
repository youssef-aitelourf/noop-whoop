import NoopCore
import SwiftUI

/// The account page once signed in: what it is, the copy of the data, and signing out.
struct NoopConnectedAccount: View {
    let account: NutritionStore.Account

    @Environment(AppState.self) private var appState
    @State private var showSetup = false
    @State private var confirmsLogout = false
    @State private var isExporting = false
    @State private var message: String?
    @State private var errorText: String?

    private var needsPassword: Bool { appState.nutrition.needsPassword }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            if needsPassword {
                NoopLoginForm { appState.backup.scheduleSync(after: .zero) }
            }

            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                DetailRow(name: String(localized: "Serveur"), value: account.serverURL.host() ?? "")
                Hairline()
                DetailRow(name: String(localized: "E-mail"), value: account.email)
                Hairline()
                DetailRow(name: String(localized: "Dernière copie"), value: lastCopy)
            }
            .noopCard()

            if !needsPassword, appState.nutrition.nextSetupStep != nil {
                SettingsGroup("Configuration") {
                    Button {
                        showSetup = true
                    } label: {
                        SettingsRow(title: "Terminer la configuration", value: "")
                    }
                }
            }

            copy

            SettingsButton(title: "Se déconnecter", role: .destructive) { confirmsLogout = true }
        }
        .fullScreenCover(isPresented: $showSetup) {
            SetupView()
                .statusToast()
        }
        .confirmationDialog("Se déconnecter ?", isPresented: $confirmsLogout, titleVisibility: .visible) {
            Button("Se déconnecter", role: .destructive) {
                appState.nutrition.logout()
            }
            Button("Annuler", role: .cancel) {}
        } message: {
            Text("Les repas gardés sur cet iPhone pour la lecture et la conversation du coach à l'écran sont effacés. Tout reste sur le serveur, et tes poids et tes séances restent sur cet iPhone.")
        }
    }

    private var copy: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            SettingsButton(title: "Copier maintenant", isBusy: appState.backup.isSyncing, action: sync)
                .disabled(appState.backup.isSyncing || appState.backup.needsChoice || needsPassword)
            SettingsButton(title: "Enregistrer une copie dans Fichiers", isBusy: isExporting, action: export)
                .disabled(isExporting || needsPassword)
            if let message {
                SettingsNote("\(message)")
            }
            if let errorText {
                FormMessage(text: errorText)
            }
        }
    }

    private var lastCopy: String {
        guard let date = appState.backup.lastSyncedAt else { return String(localized: "Jamais") }
        return date.formatted(.dateTime.day().month().hour().minute().locale(AppLocale.current))
    }

    private func sync() {
        guard !appState.backup.isSyncing else { return }
        message = nil
        errorText = nil
        Task {
            let before = appState.backup.lastSyncedAt
            await appState.backup.sync()
            // A failed copy only shows by its date not moving.
            guard appState.backup.lastSyncedAt == before, !appState.backup.needsChoice, !needsPassword,
                  appState.nutrition.isConnected
            else { return }
            errorText = String(localized: "La copie n'a pas pu se faire. Vérifie ta connexion, puis réessaie.")
        }
    }

    private func export() {
        guard !isExporting else { return }
        isExporting = true
        message = nil
        errorText = nil
        Task {
            defer { isExporting = false }
            do {
                try await appState.backup.export()
                message = String(localized: "Copie enregistrée dans Fichiers > Sur mon iPhone > Vigie.")
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

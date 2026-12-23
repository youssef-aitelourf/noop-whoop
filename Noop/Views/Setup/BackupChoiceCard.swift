import SwiftUI

/// The iPhone and the account both hold data: the user says which one to keep.
struct BackupChoiceCard: View {
    /// Each choice is confirmed: one tap must not wipe weights, sessions, the journal or the coach memory.
    var confirms = true
    var onFailure: () -> Void = {}

    @Environment(AppState.self) private var appState
    @State private var sending: Side?
    @State private var toConfirm: Side?
    @State private var errorText: String?

    private enum Side {
        case iPhone, account
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Group {
                if appState.backup.accountHasCopy {
                    Text("Cet iPhone et ton compte ont tous les deux des données.")
                } else {
                    Text("Cet iPhone a des données. Ce compte n'en a pas encore.")
                }
            }
            .font(.headline)
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            if appState.backup.accountHasCopy {
                SettingsNote("Choisis lesquelles garder. Les poids, les séances, le journal et la mémoire du coach de l'autre côté sont remplacés.")
            } else {
                SettingsNote("Tu peux les copier sur ce compte. Rien n'est effacé.")
            }

            SettingsButton(title: "Garder celles de cet iPhone", isBusy: sending == .iPhone) { select(.iPhone) }
                .disabled(sending != nil)
            if appState.backup.accountHasCopy {
                SettingsButton(title: "Reprendre celles du compte", isBusy: sending == .account) { select(.account) }
                    .disabled(sending != nil)
            }

            if let errorText {
                FormMessage(text: errorText)
            }
        }
        .noopCard()
        .alert(
            "Remplacer les données ?",
            isPresented: Binding(get: { toConfirm != nil }, set: { if !$0 { toConfirm = nil } }),
            presenting: toConfirm
        ) { side in
            Button("Remplacer", role: .destructive) { apply(side) }
            Button("Annuler", role: .cancel) {}
        } message: { side in
            switch side {
            case .iPhone:
                Text("Les poids, les séances, le journal et la mémoire du coach de ton compte sont remplacés par ceux de cet iPhone.")
            case .account:
                Text("Les poids, les séances, le journal et la mémoire du coach de cet iPhone sont remplacés par ceux de ton compte.")
            }
        }
    }

    private func select(_ side: Side) {
        if confirms {
            toConfirm = side
        } else {
            apply(side)
        }
    }

    private func apply(_ side: Side) {
        guard sending == nil else { return }
        sending = side
        errorText = nil
        Task {
            defer { sending = nil }
            do {
                switch side {
                case .iPhone: try await appState.backup.keepThisIPhone()
                case .account: try await appState.backup.useAccountCopy()
                }
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
                onFailure()
            }
        }
    }
}

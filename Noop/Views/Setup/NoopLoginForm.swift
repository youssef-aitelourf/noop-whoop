import NoopCore
import SwiftUI

/// Signs in to the Noop server. When the session has ended, only the password is asked again.
struct NoopLoginForm: View {
    /// Called in the same turn as the successful sign-in, before the screen updates.
    let onConnected: () -> Void

    @Environment(AppState.self) private var appState
    @State private var address = Self.defaultServerAddress
    @State private var email = ""
    @State private var password = ""
    @State private var isSending = false
    @State private var errorText: String?
    @FocusState private var focus: Field?

    private enum Field {
        case address, email, password
    }

    /// Optional server host injected at build time via `NOOP_SERVER_URL` so the repo stays public.
    private static var defaultServerAddress: String {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "NoopDefaultServerURL") as? String else { return "" }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return "" }
        return trimmed
    }

    private var expiredAccount: NutritionStore.Account? {
        appState.nutrition.needsPassword ? appState.nutrition.account : nil
    }

    private var canSend: Bool {
        !isSending && !password.isEmpty && (expiredAccount != nil || (!address.isEmpty && !email.isEmpty))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            if let account = expiredAccount {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe pour la reprendre : rien n'est effacé.")
                Text(verbatim: "\(account.email)\n\(account.serverURL.host() ?? "")")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textPrimary)
            } else {
                SettingsNote("Ton compte se crée sur le serveur, pas ici.")
                SettingsField(title: "Adresse du serveur", prompt: "noop.example.com", text: $address)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .focused($focus, equals: .address)
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
                SettingsField(title: "E-mail", prompt: String(localized: "E-mail"), text: $email)
                    .keyboardType(.emailAddress)
                    .textContentType(.username)
                    .focused($focus, equals: .email)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            SettingsField(
                title: "Mot de passe", prompt: String(localized: "Mot de passe"),
                text: $password, isSecret: true
            )
            .textContentType(.password)
            .focused($focus, equals: .password)
            .submitLabel(.go)
            .onSubmit(send)

            if let errorText {
                FormMessage(text: errorText)
            }

            SettingsButton(title: "Se connecter", isProminent: true, isBusy: isSending, action: send)
                .disabled(!canSend)
        }
        .noopCard()
        .onAppear {
            guard let account = appState.nutrition.account else { return }
            address = account.serverURL.absoluteString
            email = account.email
        }
    }

    private func send() {
        guard canSend else { return }
        let account = expiredAccount
        isSending = true
        errorText = nil
        focus = nil
        Task {
            defer { isSending = false }
            do {
                try await appState.nutrition.login(
                    address: account?.serverURL.absoluteString ?? address,
                    email: (account?.email ?? email).trimmingCharacters(in: .whitespacesAndNewlines),
                    password: password
                )
                password = ""
                onConnected()
            } catch is CancellationError {
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

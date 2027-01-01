import NoopCore
import SwiftUI

/// What the strap sent, and whether the server has it.
struct RawDataSettingsView: View {
    @Environment(AppState.self) private var appState

    private var raw: RawDataSync { appState.rawData }

    var body: some View {
        @Bindable var raw = appState.rawData
        SettingsPage("Données brutes") {
            SettingsNote("Vigie garde tout ce que ton bracelet envoie, sans rien trier, puis le copie sur ton serveur.")
            if !appState.nutrition.isConnected {
                SettingsNote("Connecte ton compte Vigie pour que ces données partent sur ton serveur.")
            }
            SettingsGroup("Copie") {
                RawDataLine(title: "État", value: stateValue)
                Hairline()
                RawDataLine(title: "Reçu du bracelet", value: date(raw.lastReceivedAt))
                Hairline()
                RawDataLine(title: "Dernier envoi", value: date(raw.lastSentAt))
                Hairline()
                RawDataLine(title: "Mesures en attente", value: size(raw.waitingLight))
                Hairline()
                RawDataLine(title: "Signal complet en attente", value: size(raw.waitingHeavy))
                if raw.refusedFiles > 0 {
                    Hairline()
                    RawDataLine(title: "Fichiers refusés, gardés ici", value: "\(raw.refusedFiles)")
                }
                Hairline()
                Button {
                    Task { await raw.sendNow() }
                } label: {
                    SettingsRow(title: "Envoyer maintenant", value: "")
                }
                .disabled(raw.isSending || !appState.nutrition.isConnected)
            }
            if let error = raw.lastError {
                SettingsNote("Dernière erreur : \(error)")
            }
            SettingsGroup("Signal complet") {
                Toggle("Enregistrer le signal complet", isOn: $raw.recordsFullSignal)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
                Hairline()
                Toggle("Envoyer aussi en 4G et 5G", isOn: $raw.sendsHeavyOnMobile)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
            }
            SettingsNote("Le signal optique et le mouvement, environ 100 fois par seconde. Il n'existe qu'en direct : garde l'iPhone près de toi et ne ferme pas Vigie. Il use plus la batterie du bracelet et prend environ 330 Mo par jour.")
            if !raw.hasRoom {
                SettingsNote("L'iPhone a moins de 3 Go libres : le signal complet est en pause. Les autres mesures continuent.")
            }
        }
    }

    private var stateValue: String {
        if !appState.nutrition.isConnected { return String(localized: "Compte à connecter") }
        if appState.nutrition.needsPassword { return String(localized: "Mot de passe à saisir") }
        if raw.isSending, raw.waitingLight.files + raw.waitingHeavy.files > 0 { return String(localized: "Envoi en cours") }
        if raw.waitingLight.files > 0 { return String(localized: "En attente") }
        if raw.waitingHeavy.files > 0 {
            return raw.isOnCheapNetwork || raw.sendsHeavyOnMobile
                ? String(localized: "En attente") : String(localized: "Attend le Wi-Fi")
        }
        return raw.lastSentAt == nil ? String(localized: "Rien à envoyer") : String(localized: "À jour")
    }

    private func date(_ date: Date?) -> String {
        guard let date else { return String(localized: "Jamais") }
        return date.formatted(
            Date.FormatStyle(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
                .locale(AppLocale.current)
        )
    }

    private func size(_ waiting: RawDataSync.Waiting) -> String {
        guard waiting.files > 0 else { return String(localized: "Rien") }
        return waiting.bytes.formatted(.byteCount(style: .file).locale(AppLocale.current))
    }
}

/// A line that only tells something, without an arrow.
private struct RawDataLine: View {
    let title: LocalizedStringKey
    let value: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        layout {
            Text(title)
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .padding(.vertical, NoopTheme.Space.s)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}

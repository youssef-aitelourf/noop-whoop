import NoopCore
import SwiftUI

struct MaxHeartRateSettingsView: View {
    @Environment(AppState.self) private var appState
    @State private var text = ""
    @FocusState private var isFocused: Bool

    private var typed: Int? {
        Int(text.trimmingCharacters(in: .whitespaces)).flatMap { MaxHeartRate.validRange.contains($0) ? $0 : nil }
    }

    private var estimate: Int {
        var body = appState.strapBody
        body.maxHeartRate = nil
        return MaxHeartRate.value(for: body, on: LocalDay.today)
    }

    var body: some View {
        SettingsPage("Fréquence cardiaque max") {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text("Ta valeur, en battements par minute")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
                TextField(String(estimate), text: $text)
                    .keyboardType(.numberPad)
                    .focused($isFocused)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .noopField(isFocused: isFocused)
                    .accessibilityLabel("Ta valeur, en battements par minute")
                if !text.isEmpty, typed == nil {
                    FormMessage(text: String(localized: "Entre une valeur entre 120 et 230."))
                }
            }
            .noopCard()
            if appState.strapBody.profile == nil {
                SettingsNote("Complète ton profil pour une estimation selon ton âge.")
            } else {
                SettingsNote("Estimée avec ton âge : \(estimate) bpm, à 10 battements près. Si tu connais la tienne, entre-la.")
            }
            SettingsNote("Elle sert aux zones, au strain et aux calories calculés avec le bracelet.")
            SettingsButton(title: "Enregistrer", isProminent: true) { save(typed) }
                .disabled(typed == nil || typed == appState.maxHeartRate)
            if appState.maxHeartRate != nil {
                SettingsButton(title: "Revenir à l'estimation") { save(nil) }
            }
        }
        .onAppear { text = appState.maxHeartRate.map(String.init) ?? "" }
    }

    private func save(_ beats: Int?) {
        isFocused = false
        appState.setMaxHeartRate(beats)
        text = beats.map(String.init) ?? ""
        appState.showStatus(String(localized: "Fréquence cardiaque max enregistrée"))
    }
}

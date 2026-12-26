import NoopCore
import SwiftUI

/// The points of the day: what they are and whether the iPhone says when one is ready.
struct DayPointSettingsView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var isDenied = false

    var body: some View {
        SettingsPage("Points du jour") {
            SettingsGroup("Rappels") {
                Toggle("Me prévenir", isOn: isOn)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
            }
            if isDenied {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    Text("Les notifications de Noop sont refusées. Autorise-les dans les réglages d'iOS.")
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textPrimary)
                    Button("Ouvrir les réglages") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(.noopSecondary)
                }
                .noopCard()
            }
            SettingsGroup("Les quatre points") {
                ForEach(DayMoment.allCases, id: \.self) { moment in
                    if moment != .morning { Hairline() }
                    MomentRow(moment: moment)
                }
            }
            SettingsNote("La carte Coach de l'accueil montre le dernier point. La notification dit seulement qu'il est prêt, sans chiffre.")
            SettingsNote("Les chiffres sont calculés sur l'iPhone. Connecté à ton serveur, la phrase vient de lui : les chiffres du jour lui sont alors envoyés.")
        }
        // Coming back from the settings of iOS.
        .task(id: scenePhase) { isDenied = await PointReminders.isDenied() }
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: { appState.pointReminders == true },
            set: { isOn in
                Task {
                    await appState.setPointReminders(isOn)
                    isDenied = await PointReminders.isDenied()
                }
            }
        )
    }
}

private struct MomentRow: View {
    let moment: DayMoment

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: DayPointText.time(moment))
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
            Text(explanation)
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, NoopTheme.Space.s)
        .accessibilityElement(children: .combine)
    }

    private var explanation: LocalizedStringKey {
        switch moment {
        case .morning: "Ta nuit, et ce qui t'attend dans la journée."
        case .midday, .afternoon: "Les pas, calories et protéines qu'il te reste."
        case .evening: "Le bilan de la journée."
        }
    }
}

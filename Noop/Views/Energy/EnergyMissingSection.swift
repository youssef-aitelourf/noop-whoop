import NoopCore
import SwiftUI

/// What is still needed to compute the real figure.
struct EnergyMissingSection: View {
    let date: String

    @Environment(AppState.self) private var appState
    @State private var showSetup = false

    private var needsProfile: Bool { appState.nutrition.profile == nil }
    private var needsWeight: Bool { appState.weights.isEmpty }

    var body: some View {
        if needsProfile || needsWeight {
            DetailSection(title: "Pour calculer ta dépense") {
                if needsProfile {
                    profile
                }
                if needsWeight {
                    weight
                }
            }
            .fullScreenCover(isPresented: $showSetup) {
                SetupView()
                    .statusToast()
            }
        }
    }

    @ViewBuilder
    private var profile: some View {
        Text("Il manque ton profil : âge, taille et sexe. Il est enregistré dans ton compte Noop.")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textSecondary)
        if let step = appState.nutrition.nextSetupStep, step == .login || step == .profile {
            Button {
                showSetup = true
            } label: {
                Text("Compléter mon profil")
                    .frame(maxWidth: .infinity, minHeight: 32)
                    .filledButtonLabel()
            }
            .buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder
    private var weight: some View {
        Text("Il manque ton poids.")
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textSecondary)
        NavigationLink {
            WeightView(date: date)
        } label: {
            Text("Ajouter mon poids")
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
    }
}

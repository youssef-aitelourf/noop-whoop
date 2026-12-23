import NoopCore
import SwiftUI

/// First run of the account: shows what is still missing and closes once nothing is.
struct SetupView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    /// Steps already left during this presentation.
    @State private var passed = 0
    /// Right after signing in, until the iPhone and the account have been compared.
    @State private var isComparing = false
    @State private var choiceFailed = false

    private var nutrition: NutritionStore { appState.nutrition }

    private var step: NutritionStore.SetupStep? {
        nutrition.needsPassword ? .login : nutrition.nextSetupStep
    }

    private var isDone: Bool {
        step == nil && !isComparing && !appState.backup.needsChoice
    }

    /// The steps still to do, as far as they are known before signing in.
    private var remaining: Int {
        var count = 0
        if !nutrition.isConnected { count += 1 }
        if nutrition.profile == nil { count += 1 }
        if nutrition.goals.isEmpty { count += 1 }
        if StepCounter.isAvailable, !StepCounter.isAuthorized, !StepCounter.isDenied { count += 1 }
        return count
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // The choice cannot be left, unless it could not be carried out.
                if !appState.backup.needsChoice || choiceFailed {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Plus tard") {
                            nutrition.postponeSetup()
                            dismiss()
                        }
                    }
                }
            }
        }
        .onChange(of: nutrition.nextSetupStep) { old, new in
            if old != nil, old != new { passed += 1 }
        }
        .onChange(of: isDone, initial: true) {
            if isDone { dismiss() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if appState.backup.needsChoice {
            BackupChoiceCard(confirms: true) { choiceFailed = true }
        } else if isComparing {
            Text("Récupération de tes données…")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: "Cet iPhone et ton compte")
                    .font(.title3.weight(.semibold))
                Text(verbatim: "Les poids, les séances et le journal sont comparés.")
                Capsule()
                    .frame(height: 50)
                    .foregroundStyle(NoopTheme.track)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
            .skeleton()
        } else if let step {
            header(step)
            switch step {
            case .login: NoopLoginForm(onConnected: compare)
            case .profile: SetupProfileStep()
            case .goals: SetupGoalsStep()
            case .steps: SetupStepsStep()
            }
        }
    }

    private func header(_ step: NutritionStore.SetupStep) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            if !nutrition.needsPassword, passed + remaining > 1 {
                Text("Étape \(passed + 1) sur \(max(passed + remaining, passed + 1))")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            title(step)
                .font(.largeTitle.weight(.bold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
        }
    }

    private func title(_ step: NutritionStore.SetupStep) -> Text {
        switch step {
        case .login: Text("Connexion")
        case .profile: Text("Ton profil")
        case .goals: Text("Tes objectifs")
        case .steps: Text("Tes pas")
        }
    }

    /// Waited for, so that the screen does not close before knowing whether there is a choice to make.
    private func compare() {
        isComparing = true
        Task {
            await appState.backup.sync()
            isComparing = false
        }
    }
}

import NoopCore
import SwiftUI

/// Figures of the calibration, rounded to 10 kcal: it is no more precise than that.
enum CalibrationFigure {
    static func text(_ kilocalories: Double) -> String {
        rounded(kilocalories).wholeKcalText
    }

    static func signed(_ kilocalories: Double) -> String {
        let amount = rounded(kilocalories).formatted(
            .number.precision(.fractionLength(0)).sign(strategy: .always(includingZero: false))
                .locale(AppLocale.current)
        )
        return "\(amount)\u{00A0}kcal"
    }

    static func rounded(_ kilocalories: Double) -> Double {
        (kilocalories / 10).rounded() * 10
    }
}

/// Compares the meals with the weight, to correct the estimated calories.
struct EnergyCalibrationView: View {
    @Environment(AppState.self) private var appState
    @State private var days: [NutritionDayTotals]?
    @State private var errorText: String?
    @State private var attempt = 0

    var body: some View {
        SettingsPage("Calibrage") {
            SettingsNote("Vigie compare ce que tu manges à l'évolution de ton poids pour trouver ce que tu dépenses vraiment.")
            SettingsNote("Des repas oubliés donnent un résultat trop bas. Rien n'est appliqué sans ton accord.")
            if let correction = appState.energyCorrection {
                applied(correction)
            }
            content
        }
        .task(id: attempt) { await load() }
    }

    private var isAvailable: Bool {
        !appState.showsExamples && appState.nutrition.isConnected && !appState.nutrition.needsPassword
    }

    @ViewBuilder
    private var content: some View {
        if appState.showsExamples {
            SettingsNote("Le calibrage n'utilise pas les données d'exemple. Choisis « Mes données » dans Source des données.")
        } else if !appState.nutrition.isConnected || appState.nutrition.needsPassword {
            if appState.nutrition.needsPassword {
                SettingsNote("Ta session est terminée. Saisis ton mot de passe dans la page Compte Vigie.")
            } else {
                SettingsNote("Le calibrage a besoin de tes repas, gardés sur ton compte Vigie.")
            }
            NavigationLink("Compte Vigie") { NoopAccountSettingsView() }
                .buttonStyle(.noopSecondary)
        } else if appState.nutrition.profile == nil {
            SettingsNote("Complète d'abord ton âge, ta taille et ton sexe.")
            NavigationLink("Âge, taille et sexe") { ProfileSettingsView() }
                .buttonStyle(.noopSecondary)
        } else if let days {
            result(EnergyCalibration.evaluate(
                today: LocalDay.today, weights: appState.weights, days: days,
                estimate: appState.uncorrectedEstimate
            ))
        } else if let errorText {
            FormMessage(text: errorText)
            SettingsButton(title: "Réessayer") {
                self.errorText = nil
                attempt += 1
            }
        } else {
            progress(weighIns: 0, span: 0, foodDays: 0, foodDaysNeeded: 12)
                .skeleton()
        }
    }

    private func load() async {
        guard isAvailable else { return }
        do {
            // The window, plus today, which the calculation leaves out.
            days = try await appState.nutrition.recentTotals(count: EnergyCalibration.windowDays + 1)
            errorText = nil
        } catch is CancellationError {
        } catch {
            errorText = error.localizedDescription
        }
    }

    @ViewBuilder
    private func result(_ result: EnergyCalibration) -> some View {
        switch result {
        case .collecting(let counts):
            progress(
                weighIns: counts.weighIns, span: counts.weighInSpan,
                foodDays: counts.foodDays, foodDaysNeeded: counts.foodDaysNeeded
            )
            nextStep(counts)
            SettingsNote("Seuls les 28 derniers jours comptent, sans aujourd'hui. Un jour sans pas reçus ou avec trop peu de calories notées n'est pas compté.")
        case .tooVariable(let margin):
            card(String(localized: "Ton poids varie trop pour conclure : le résultat serait à \(CalibrationFigure.text(margin)) près. Pèse-toi le matin, dans les mêmes conditions, et reviens dans quelques jours."))
        case .implausible(let measured, let estimate):
            card(String(localized: "Le résultat n'est pas crédible : \(CalibrationFigure.text(measured)) par jour d'après tes repas et ton poids, contre \(CalibrationFigure.text(estimate)) calculées. Des repas manquent sûrement, ou ton profil n'est pas exact."))
        case .ready(let proposal):
            ready(proposal)
        }
    }

    private func applied(_ correction: EnergyCorrection) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            DetailRow(
                name: String(localized: "Correction appliquée"),
                value: CalibrationFigure.signed(correction.kilocaloriesPerDay),
                explanation: String(localized: "Par jour, depuis le \(DayKey.withYear(correction.appliedOn)). Elle ne change pas les jours mesurés par le bracelet ou WHOOP.")
            )
            SettingsButton(title: "Retirer la correction") { appState.removeCalibration() }
        }
        .noopCard()
    }

    private func ready(_ proposal: EnergyCalibration.Proposal) -> some View {
        let measured = CalibrationFigure.text(proposal.measured)
        let margin = CalibrationFigure.text(max(10, proposal.margin))
        // The same figure again would change nothing.
        let isApplied = appState.energyCorrection.map {
            CalibrationFigure.rounded($0.kilocaloriesPerDay) == CalibrationFigure.rounded(proposal.correction)
        } ?? false
        return VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Ta dépense réelle : environ \(measured) par jour, à \(margin) près")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .monospacedDigit()
            DetailRow(name: String(localized: "Calcul de Vigie"), value: CalibrationFigure.text(proposal.estimate))
            DetailRow(name: String(localized: "Correction"), value: CalibrationFigure.signed(proposal.correction))
            if !isApplied {
                SettingsButton(title: "Appliquer la correction", isProminent: true) {
                    appState.applyCalibration(proposal.correction)
                }
            }
        }
        .noopCard()
    }

    private func card(_ text: String) -> some View {
        Text(verbatim: text)
            .foregroundStyle(NoopTheme.textPrimary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
    }

    private func progress(weighIns: Int, span: Int, foodDays: Int, foodDaysNeeded: Int) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            row(String(localized: "Pesées"), have: weighIns, need: EnergyCalibration.weighInsNeeded)
            row(String(localized: "Jours entre les pesées"), have: span, need: EnergyCalibration.weighInSpanNeeded)
            row(String(localized: "Jours de repas notés"), have: foodDays, need: foodDaysNeeded)
        }
        .noopCard()
    }

    private func row(_ name: String, have: Int, need: Int) -> some View {
        let shown = min(have, need)
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            DetailRow(name: name, value: "\(shown)/\(need)")
            NotchBar(fraction: Double(shown) / Double(need), color: NoopTheme.recoveryGreen)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "\(name) : \(shown) sur \(need)"))
    }

    @ViewBuilder
    private func nextStep(_ counts: EnergyCalibration.Progress) -> some View {
        if counts.weighIns < EnergyCalibration.weighInsNeeded {
            SettingsNote("À faire : pèse-toi le matin, deux à trois fois par semaine.")
        } else if counts.weighInSpan < EnergyCalibration.weighInSpanNeeded {
            SettingsNote("À faire : continue à te peser, il faut deux semaines entre la première et la dernière pesée.")
        } else {
            SettingsNote("À faire : note tous tes repas, chaque jour.")
        }
    }
}

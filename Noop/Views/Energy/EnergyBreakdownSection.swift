import NoopCore
import SwiftUI

/// Where the day's total comes from.
struct EnergyBreakdownSection: View {
    let date: String
    let energy: EnergyBurned

    @Environment(AppState.self) private var appState

    private struct Part: Identifiable {
        let name: String
        let kilocalories: Double
        let color: Color
        let explanation: String
        var isKnown = true

        var id: String { name }
    }

    var body: some View {
        let parts = parts
        let amounts = rounded(parts.map(\.kilocalories))
        DetailSection(title: "Détail") {
            SegmentBar(segments: zip(amounts, parts).map { ($0, $1.color) })
            ForEach(Array(zip(parts, amounts)), id: \.0.id) { part, amount in
                HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                    Circle()
                        .fill(part.color)
                        .frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    DetailRow(name: part.name, value: part.isKnown ? Double(amount).wholeKcalText : String(localized: "Inconnu"), explanation: part.explanation)
                }
            }
        }
    }

    private var parts: [Part] {
        switch energy {
        case .estimated(let resting, let steps, let sport):
            [
                Part(
                    name: String(localized: "Repos"), kilocalories: resting, color: NoopTheme.sleepLavender,
                    explanation: String(localized: "Formule de Mifflin-St Jeor, avec ton âge, ta taille, ton sexe et ton poids.")
                ),
                Part(
                    name: String(localized: "Pas"), kilocalories: steps, color: NoopTheme.recoveryGreen,
                    explanation: stepsExplanation, isKnown: knowsSteps
                ),
                Part(
                    name: String(localized: "Sport"), kilocalories: sport, color: NoopTheme.strainCyan,
                    explanation: String(localized: "Calculé par Noop avec ton poids, la durée et l'intensité habituelle du sport.")
                ),
            ]
        case .measured(let sport, let rest):
            [
                Part(
                    name: String(localized: "Sport"), kilocalories: sport, color: NoopTheme.strainCyan,
                    explanation: String(localized: "La part des entraînements dans le total du bracelet ou de WHOOP.")
                ),
                Part(
                    name: String(localized: "Reste de la journée"), kilocalories: rest, color: NoopTheme.sleepLavender,
                    explanation: String(localized: "Le total du bracelet ou de WHOOP comprend déjà tout : c'est ce total, moins le sport.")
                ),
            ]
        }
    }

    private var knowsSteps: Bool { appState.stepsByDay[date] != nil || appState.metersByDay[date] != nil }

    private var stepsExplanation: String {
        guard knowsSteps else { return String(localized: "Aucun pas reçu pour ce jour : le total ne les compte pas.") }
        return usesStepLength
            ? String(localized: "Distance estimée avec ton nombre de pas et ta taille, sans les pas faits pendant les séances.")
            : String(localized: "Distance mesurée par l'iPhone, sans les pas faits pendant les séances.")
    }

    /// Without a distance that covers the steps, the calculation falls back on the step count.
    private var usesStepLength: Bool {
        guard let steps = appState.stepsByDay[date] else { return false }
        guard let meters = appState.metersByDay[date], let height = appState.nutrition.profile?.heightCm else { return true }
        return !EnergyExpenditure.covers(meters: meters, steps: steps, heightCm: height)
    }

    /// Rounded so that the parts add up to the rounded total.
    private func rounded(_ values: [Double]) -> [Int] {
        var sum = 0.0
        return values.map { value in
            let before = sum.rounded()
            sum += value
            return Int(sum.rounded() - before)
        }
    }
}

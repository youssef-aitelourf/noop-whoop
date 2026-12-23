import Foundation

public struct CoachProposal: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, accepted, refused
    }

    public let id: String
    public var action: CoachAction
    public var status: Status

    public init(id: String = UUID().uuidString, action: CoachAction, status: Status = .pending) {
        self.id = id
        self.action = action
        self.status = status
    }

    /// Reminds the coach of what it suggested and what the user decided.
    var historyNote: String {
        let decision = switch status {
        case .pending: coreText("sans réponse")
        case .accepted: coreText("acceptée")
        case .refused: coreText("refusée")
        }
        return coreText("[Proposition \(decision) : \(action.summary)]")
    }
}

/// What the coach knows about food and energy. Built only for a connected account.
public struct CoachNutritionContext: Sendable {
    public let today: String
    public let targets: MacroTargets?
    /// Oldest first, today included.
    public let days: [NutritionDayTotals]
    public let todayEntries: [NutritionEntry]
    public let burnedToday: EnergyBurned?
    public let weightKilograms: Double?

    public init(
        today: String, targets: MacroTargets?, days: [NutritionDayTotals], todayEntries: [NutritionEntry],
        burnedToday: EnergyBurned?, weightKilograms: Double?
    ) {
        self.today = today
        self.targets = targets
        self.days = days
        self.todayEntries = todayEntries
        self.burnedToday = burnedToday
        self.weightKilograms = weightKilograms
    }

    var promptBlock: String {
        var lines = [coreText("=== NUTRITION (AUJOURD'HUI : \(today), JOURNÉE EN COURS) ===")]
        if let targets {
            lines.append(coreText("Objectif quotidien : \(Self.macros(targets.kcal, targets.protein, targets.netCarbs, targets.fat))"))
        } else {
            lines.append(coreText("Objectif quotidien : non défini"))
        }
        if let burnedToday {
            let kind = burnedToday.isEstimated ? coreText("estimées") : coreText("mesurées")
            lines.append(coreText("Calories dépensées jusqu'à maintenant : \(String(Int(burnedToday.total))) kcal (\(kind))"))
        }
        if let weightKilograms { lines.append(coreText("Dernier poids saisi : \(String(weightKilograms)) kg")) }
        for day in days {
            let name = day.date == today ? coreText("Aujourd'hui, noté jusqu'ici") : day.date
            let totals = day.totals
            lines.append(
                day.entryCount == 0
                    ? coreText("- \(name) : rien de noté (ne pas en conclure que rien n'a été mangé)")
                    : "- \(name) : \(Self.macros(totals.kcal, totals.protein, totals.netCarbs, totals.fat))"
            )
        }
        return lines.joined(separator: "\n")
    }

    private static func macros(_ kcal: Double, _ protein: Double, _ netCarbs: Double, _ fat: Double) -> String {
        func figure(_ value: Double) -> String { NutritionFigure.text(value, grouping: false) }
        return coreText("\(figure(kcal)) kcal, protéines \(figure(protein)) g, glucides nets \(figure(netCarbs)) g, lipides \(figure(fat)) g")
    }
}

extension Meal {
    var promptName: String {
        switch self {
        case .breakfast: coreText("petit-déjeuner")
        case .lunch: coreText("déjeuner")
        case .dinner: coreText("dîner")
        case .snack: "snack"
        }
    }
}

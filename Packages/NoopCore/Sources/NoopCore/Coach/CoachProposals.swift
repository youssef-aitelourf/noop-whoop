import Foundation

/// A change the coach suggests. Nothing happens until the user accepts it.
public enum CoachAction: Codable, Equatable, Sendable {
    case goals(MacroTargets)
    case weight(Double)
    /// What was eaten, in words. The food base gives the values, never the coach.
    case food(String)
}

public struct CoachProposal: Codable, Equatable, Identifiable, Sendable {
    public enum Status: String, Codable, Sendable {
        case pending, accepted, refused
    }

    public let id: String
    public let action: CoachAction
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
        let content = switch action {
        case .goals(let targets):
            coreText("objectif \(String(Int(targets.protein))) g de protéines, \(String(Int(targets.netCarbs))) g de glucides nets, \(String(Int(targets.fat))) g de lipides")
        case .weight(let kilograms): coreText("poids \(String(kilograms)) kg")
        case .food(let text): coreText("aliments « \(text) »")
        }
        return coreText("[Proposition \(decision) : \(content)]")
    }
}

public enum CoachActionParser {
    private static let limit = 3

    private struct Raw: Decodable {
        let type: String
        let protein: Double?
        let net_carbs: Double?
        let fat: Double?
        let kilograms: Double?
        let foods: String?
    }

    /// Separates the text to show from the changes it suggests. An unusable suggestion is dropped.
    public static func split(_ reply: String) -> (text: String, actions: [CoachAction]) {
        var actions: [CoachAction] = []
        for match in reply.matches(of: /(?s)<action>(.*?)<\/action>/) {
            guard let action = action(from: String(match.output.1)), !actions.contains(action) else { continue }
            actions.append(action)
        }
        let text = reply
            .replacing(/(?s)<action>.*?<\/action>/, with: "")
            // An answer cut short can leave a tag open.
            .replacing(/(?s)<action>.*$/, with: "")
            .replacing("</action>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, Array(actions.prefix(limit)))
    }

    private static func action(from json: String) -> CoachAction? {
        guard let raw = try? JSONDecoder().decode(Raw.self, from: Data(json.utf8)) else { return nil }
        switch raw.type {
        case "goals":
            guard let protein = raw.protein, let netCarbs = raw.net_carbs, let fat = raw.fat,
                  (0...1000).contains(protein), (0...1500).contains(netCarbs), (0...1000).contains(fat)
            else { return nil }
            let targets = MacroTargets(protein: protein.rounded(), netCarbs: netCarbs.rounded(), fat: fat.rounded())
            return targets.kcal > 0 ? .goals(targets) : nil
        case "weight":
            guard let kilograms = raw.kilograms, WeightLog.validRange.contains(kilograms) else { return nil }
            return .weight((kilograms * 10).rounded() / 10)
        case "food":
            let text = raw.foods?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return text.isEmpty ? nil : .food(String(text.prefix(500)))
        default:
            return nil
        }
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
        if !todayEntries.isEmpty {
            let foods = todayEntries.prefix(30).map { "\($0.foodName) \(Int($0.grams.rounded())) g (\($0.meal.promptName))" }
            lines.append(coreText("Aliments d'aujourd'hui : \(foods.joined(separator: " ; "))"))
        }
        lines.append("")
        lines.append(Self.actionInstructions)
        return lines.joined(separator: "\n")
    }

    private static func macros(_ kcal: Double, _ protein: Double, _ netCarbs: Double, _ fat: Double) -> String {
        func figure(_ value: Double) -> String { NutritionFigure.text(value, grouping: false) }
        return coreText("\(figure(kcal)) kcal, protéines \(figure(protein)) g, glucides nets \(figure(netCarbs)) g, lipides \(figure(fat)) g")
    }

    private static var actionInstructions: String {
        coreText("""
    === PROPOSITIONS ===
    Tu ne peux rien modifier toi-même. Tu peux proposer un changement, que l'athlète accepte ou refuse avec un bouton. \
    Propose seulement s'il le demande, ou s'il dit ce qu'il a mangé ou combien il pèse aujourd'hui. \
    Écris d'abord une phrase d'explication, puis à la fin, sur sa propre ligne :
    <action>{"type":"goals","protein":160,"net_carbs":200,"fat":70}</action> pour un nouvel objectif, toujours avec les trois macros en grammes ;
    <action>{"type":"weight","kilograms":74.8}</action> pour le poids d'aujourd'hui ;
    <action>{"type":"food","foods":"2 œufs et une tranche de pain complet au petit-déjeuner"}</action> pour des aliments mangés aujourd'hui, avec ses mots.
    Calories = 4 x protéines + 4 x glucides nets + 9 x lipides. \
    Ne donne pas de valeurs nutritionnelles inventées pour un aliment : l'app les cherche dans sa base. \
    Ne dis jamais que c'est enregistré : c'est l'athlète qui décide. Ne parle pas de ces balises.
    """)
    }
}

private extension Meal {
    var promptName: String {
        switch self {
        case .breakfast: coreText("petit-déjeuner")
        case .lunch: coreText("déjeuner")
        case .dinner: coreText("dîner")
        case .snack: "snack"
        }
    }
}

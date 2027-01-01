import Foundation

/// Asks the coach on the server for the sentence of a moment, in the app's language.
public struct DayPointPrompt: Equatable, Sendable {
    public static let sentenceLimit = 200

    public let instructions: String
    /// The one message sent: the figures of the moment.
    public let turn: String

    public init(_ facts: DayPointFacts) {
        let french = AppLanguage.current == .french
        instructions = french ? Self.frenchRules : Self.englishRules
        turn = Self.describe(facts, french: french)
    }

    private static let frenchRules = """
        Tu es le coach de l'app Vigie. On te donne les chiffres d'un moment de la journée de la personne. \
        Écris le point de ce moment, en français.
        Règles :
        - Une ou deux phrases courtes, 25 mots au plus.
        - Tutoie.
        - Une synthèse de ce qu'il reste à faire ou de ce qui a été fait, pas un classement ni une note.
        - Aucun chiffre : ils sont écrits juste en dessous de ta phrase.
        - Rien qui ne soit pas dans les faits donnés.
        - Aucun avis médical, aucune culpabilisation.
        - Aucun emoji, aucun markdown. Réponds avec la phrase seule.
        """

    private static let englishRules = """
        You are the coach of the Vigie app. You are given the figures of one moment of the person's day. \
        Write the check-in for that moment, in English.
        Rules:
        - One or two short sentences, 25 words at most.
        - Speak to the person as "you".
        - Sum up what is left to do or what was done, never a ranking or a score.
        - No digits: the figures are written right below your sentence.
        - Nothing that is not in the facts given.
        - No medical advice, no guilt.
        - No emoji, no markdown. Answer with the sentence alone.
        """

    private static func describe(_ facts: DayPointFacts, french: Bool) -> String {
        func say(_ fr: String, _ en: String) -> String { french ? fr : en }
        let moment = switch facts.moment {
        case .wake: say("au réveil", "waking up")
        case .breakfast: say("juste après le petit-déjeuner", "just after breakfast")
        case .lunch: say("juste après le déjeuner", "just after lunch")
        case .snack: say("juste après un en-cas", "just after a snack")
        case .dinner: say("juste après le dîner", "just after dinner")
        case .session: say("juste après une séance de sport", "just after a workout")
        case .steps: say("l'objectif de pas vient d'être atteint", "the step goal was just reached")
        case .end: say("la fin de la journée, avant de dormir : un bilan", "the end of the day, before sleeping: a summary")
        case .morning: say("le matin", "morning")
        case .midday: say("la mi-journée", "midday")
        case .afternoon: say("la fin d'après-midi", "late afternoon")
        case .evening: say("le soir, bilan de la journée", "evening, summary of the day")
        }
        var lines = [say("Moment : \(moment).", "Moment: \(moment).")]
        for row in facts.rows {
            let name = switch row.kind {
            case .night: say("Minutes dormies cette nuit", "Minutes slept last night")
            case .stepsLeft: say("Pas restants", "Steps left")
            case .kcalLeft: row.isOver
                ? say("Calories au-dessus de l'objectif", "Calories over the goal")
                : say("Calories restantes", "Calories left")
            case .proteinLeft: say("Grammes de protéines restants", "Grams of protein left")
            case .steps: say("Pas faits", "Steps taken")
            case .kcalEaten: say("Calories mangées", "Calories eaten")
            case .proteinEaten: say("Grammes de protéines mangés", "Grams of protein eaten")
            case .kcalBurned: say("Calories brûlées", "Calories burned")
            case .sessions: say("Minutes de séance", "Minutes of exercise")
            }
            var value = "\(row.value)"
            if let total = row.total { value += say(" sur \(total)", " of \(total)") }
            if row.isDone { value += say(" (objectif atteint)", " (goal reached)") }
            lines.append(say("\(name) : \(value).", "\(name): \(value)."))
        }
        let verdict = facts.verdict
        switch verdict.night {
        case .short: lines.append(say("La nuit a été courte.", "It was a short night."))
        case .normal: lines.append(say("La nuit n'a pas été courte.", "It was not a short night."))
        case .unknown: break
        }
        switch verdict.steps {
        case .done: lines.append(say("L'objectif de pas est atteint.", "The step goal is reached."))
        // The day is over: nothing is left to walk.
        case .left where facts.moment.isEnd: lines.append(say(
            "L'objectif de pas n'est pas atteint aujourd'hui.", "The step goal was not reached today."
        ))
        case .left(let minutes): lines.append(say(
            "Il reste environ \(minutes) minutes de marche pour l'objectif de pas.",
            "About \(minutes) minutes of walking are left to reach the step goal."
        ))
        case .unknown: break
        }
        switch verdict.food {
        case .nothingLogged: lines.append(say("Aucun repas noté pour l'instant.", "No meal logged so far."))
        case .meal: lines.append(say("Il reste de quoi faire un vrai repas.", "There is room left for a proper meal."))
        case .light: lines.append(say("Il reste de quoi faire un repas léger.", "There is room left for a light meal."))
        case .none: lines.append(say("Il ne reste presque rien à manger sur l'objectif.", "There is almost nothing left of the food goal."))
        case .over: lines.append(say("L'objectif de calories est dépassé.", "The calorie goal is passed."))
        case .unknown: break
        }
        return lines.joined(separator: "\n")
    }

    /// The sentence as it can be shown. Nil when the rules were not followed.
    public static func clean(_ reply: String) -> String? {
        let lines = reply.components(separatedBy: .newlines).map { line in
            var line = line.trimmingCharacters(in: .whitespaces)
            // A title or a list mark in front of the sentence.
            while let first = line.first, "#>-•".contains(first) {
                line = String(line.dropFirst()).trimmingCharacters(in: .whitespaces)
            }
            return line
        }
        var text = lines.filter { !$0.isEmpty }.joined(separator: " ")
        text.removeAll { "*_`".contains($0) }
        let quotes: Set<Character> = ["\"", "«", "»", "“", "”"]
        let isPadding: (Character) -> Bool = { quotes.contains($0) || $0.isWhitespace }
        while let first = text.first, isPadding(first) { text.removeFirst() }
        while let last = text.last, isPadding(last) { text.removeLast() }
        guard !text.isEmpty, text.count <= sentenceLimit,
              !text.contains(where: \.isNumber),
              !text.unicodeScalars.contains(where: \.properties.isEmojiPresentation)
        else { return nil }
        return text
    }
}

import Foundation

extension CoachAction {
    /// The change in one line, for the history and for the coach.
    public var summary: String {
        switch self {
        case .goals(let targets):
            return coreText("Objectif : \(String(Int(targets.protein))) g de protéines, \(String(Int(targets.netCarbs))) g de glucides nets, \(String(Int(targets.fat))) g de lipides")
        case .weight(let kilograms, let date):
            return Self.dated(coreText("Poids \(String(kilograms)) kg"), date)
        case .food(let text, let date, let meal):
            let content = Self.dated(coreText("Aliments « \(text) »"), date)
            return meal.map { content + ", " + $0.promptName } ?? content
        case .editFoods(let entries, let change):
            var head = Self.dated(Self.count(entries), change.date)
            if let meal = change.meal { head += ", " + meal.promptName }
            if let grams = change.grams { head += ", " + Self.figure(grams) + " g" }
            return head + " : " + Self.names(entries)
        case .deleteFoods(let entries):
            let dates = Set(entries.map(\.date))
            let content = Self.dated(Self.count(entries), dates.count == 1 ? dates.first : nil)
            return coreText("Supprimer : \(content)") + " : " + Self.names(entries)
        case .deleteWeight(let entry):
            let content = Self.dated(coreText("Poids \(Self.figure(entry.kilograms)) kg"), entry.date)
            return coreText("Supprimer : \(content)")
        case .addSession(let session, _):
            return Self.line(session)
        case .editSession(_, let after):
            return coreText("Modifier : \(Self.line(after))")
        case .deleteSession(let session):
            return coreText("Supprimer : \(Self.line(session))")
        case .journal(let date, let habits, let notes):
            var parts = HabitKey.allCases.compactMap { key in
                habits[key].map { "\(key.label) \($0 ? coreText("oui") : coreText("non"))" }
            }
            if let notes { parts.append(coreText("note « \(notes) »")) }
            return Self.dated(coreText("Journal"), date) + " : " + parts.joined(separator: ", ")
        case .remember(_, let content):
            return coreText("Retenir : \(content)")
        case .forget(let item):
            return coreText("Oublier : \(item.content)")
        case .addAlarm(let alarm):
            let name = alarm.label.isEmpty ? alarm.formattedTime : "\(alarm.formattedTime) (\(alarm.label))"
            return coreText("Alarme WHOOP : \(name), \(alarm.repeatSummaryFR)")
        case .toggleAlarm(let alarm, let isEnabled):
            return isEnabled
                ? coreText("Activer alarme : \(alarm.formattedTime)")
                : coreText("Désactiver alarme : \(alarm.formattedTime)")
        case .deleteAlarm(let alarm):
            return coreText("Supprimer alarme : \(alarm.formattedTime)")
        case .stepGoal(let steps):
            if let steps {
                return AppLanguage.current == .english
                    ? "Step goal: \(steps) steps/day"
                    : "Objectif de pas : \(steps) pas/jour"
            }
            return AppLanguage.current == .english
                ? "Step goal: usual steps"
                : "Objectif de pas : pas habituels"
        }
    }

    private static func line(_ session: ManualSession) -> String {
        var parts = [
            WhoopSports.meta(for: session.sportId).localizedName,
            coreText("\(String(session.minutes)) min"),
        ]
        if let count = session.exercises?.count, count > 0 {
            parts.append(count == 1 ? coreText("1 exercice") : coreText("\(String(count)) exercices"))
        }
        return dated(parts.joined(separator: ", "), session.date)
    }

    private static func count(_ entries: [NutritionEntry]) -> String {
        entries.count == 1 ? coreText("1 aliment") : coreText("\(String(entries.count)) aliments")
    }

    private static func names(_ entries: [NutritionEntry]) -> String {
        entries.map(\.foodName).joined(separator: ", ")
    }

    private static func figure(_ value: Double) -> String {
        NutritionFigure.text(value, grouping: false)
    }

    /// Adds the day, as "22/12", when there is one.
    private static func dated(_ text: String, _ date: String?) -> String {
        guard let date, let day = try? Date(date, strategy: .iso8601.year().month().day()) else { return text }
        var style = Date.FormatStyle(locale: AppLanguage.current.locale, timeZone: .gmt).day(.twoDigits).month(.twoDigits)
        style.calendar = Calendar(identifier: .gregorian)
        return coreText("\(text) le \(day.formatted(style))")
    }
}

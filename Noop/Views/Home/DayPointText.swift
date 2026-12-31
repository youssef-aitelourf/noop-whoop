import NoopCore
import SwiftUI

/// The words and figures of a point of the day.
enum DayPointText {
    /// The hour of the first version's moments: "17 h" and "9 h 30" in French, "5 PM" and "9:30 AM" in English.
    static func fixedTime(_ moment: DayMoment) -> String {
        guard let minutes = moment.fixedMinutes else { return "" }
        let hour = minutes / 60
        let minute = minutes % 60
        if AppLanguage.current == .french {
            return minute == 0 ? "\(hour)\u{00A0}h" : "\(hour)\u{00A0}h\u{00A0}\(minute)"
        }
        guard let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute))
        else { return "" }
        let style: Date.FormatStyle = minute == 0 ? .dateTime.hour() : .dateTime.hour().minute()
        return date.formatted(style.locale(AppLocale.current))
    }

    static func title(_ moment: DayMoment) -> String {
        switch moment {
        case .wake: String(localized: "Au réveil")
        case .breakfast: String(localized: "Après le petit-déjeuner")
        case .lunch: String(localized: "Après le déjeuner")
        case .snack: String(localized: "Après l'en-cas")
        case .dinner: String(localized: "Après le dîner")
        case .session: String(localized: "Après ta séance")
        case .steps: String(localized: "Objectif de pas atteint")
        case .end: String(localized: "Fin de journée")
        // The nonbreaking space keeps the time with its word.
        case .morning, .midday, .afternoon, .evening: String(localized: "Le point de\u{00A0}\(fixedTime(moment))")
        }
    }

    /// One word, for the row under the card. Nil: its hour is enough.
    static func name(_ moment: DayMoment) -> String? {
        switch moment {
        case .wake: String(localized: "Réveil")
        case .breakfast, .lunch, .snack, .dinner: moment.meal?.title
        case .session: String(localized: "Séance")
        case .steps: String(localized: "Pas")
        case .end: String(localized: "Soir")
        case .morning, .midday, .afternoon, .evening: nil
        }
    }

    /// The card of where the day stands now.
    static func liveTitle(_ period: DayPeriod) -> String {
        switch period {
        case .morning: String(localized: "Ce matin")
        case .day: String(localized: "Cet après-midi")
        case .evening: String(localized: "Ce soir")
        }
    }

    static func liveTint(_ period: DayPeriod) -> Tint {
        switch period {
        case .morning: NoopTheme.Tints.breakfast
        case .day: NoopTheme.Tints.activity
        case .evening: NoopTheme.Tints.sleep
        }
    }

    static func liveSymbol(_ period: DayPeriod) -> String {
        switch period {
        case .morning: "sun.max.fill"
        case .day: "sun.min.fill"
        case .evening: "moon.fill"
        }
    }

    static func tint(_ moment: DayMoment) -> Tint {
        switch moment {
        case .wake: NoopTheme.Tints.sleep
        case .breakfast, .lunch, .snack, .dinner: moment.meal?.tint ?? NoopTheme.Tints.neutral
        case .session, .steps: NoopTheme.Tints.activity
        case .end: NoopTheme.Tints.dinner
        case .morning: NoopTheme.Tints.sleep
        case .midday: NoopTheme.Tints.lunch
        case .afternoon: NoopTheme.Tints.activity
        case .evening: NoopTheme.Tints.dinner
        }
    }

    static func symbol(_ moment: DayMoment) -> String {
        switch moment {
        case .wake: "bed.double.fill"
        case .breakfast, .lunch, .snack, .dinner: moment.meal?.symbol ?? "fork.knife"
        case .session: "figure.run"
        case .steps: "figure.walk"
        case .end: "moon.stars.fill"
        case .morning, .midday, .afternoon, .evening: "clock"
        }
    }

    static func count(_ value: Int) -> String {
        Double(value).appFormatted(decimals: 0)
    }

    static func duration(minutes: Int) -> String {
        NoopTheme.formatDuration(milli: minutes * 60_000)
    }

    static func grams(_ value: Int) -> String {
        "\(count(value))\u{00A0}g"
    }

    static func label(_ row: DayPointFacts.Row) -> String {
        switch row.kind {
        case .night: String(localized: "Temps dormi")
        case .stepsLeft: String(localized: "Pas restants")
        case .kcalLeft: String(localized: "Calories restantes")
        case .proteinLeft: String(localized: "Protéines restantes")
        case .steps: String(localized: "Pas")
        case .kcalEaten: String(localized: "Calories mangées")
        case .proteinEaten: String(localized: "Protéines mangées")
        case .kcalBurned: String(localized: "Calories brûlées")
        case .sessions: String(localized: "Séances")
        }
    }

    static func value(_ row: DayPointFacts.Row) -> String {
        switch row.kind {
        case .night, .sessions:
            return duration(minutes: row.value)
        case .stepsLeft, .proteinLeft, .kcalLeft:
            if row.isDone { return String(localized: "Objectif atteint") }
            if row.isOver { return String(localized: "\(count(row.value)) kcal au-dessus") }
            return of(row.kind == .proteinLeft ? grams(row.value) : count(row.value), row.total)
        case .steps, .kcalEaten:
            return of(count(row.value), row.total)
        case .proteinEaten:
            return of(grams(row.value), row.total)
        case .kcalBurned:
            return "\(count(row.value))\u{00A0}kcal"
        }
    }

    private static func of(_ value: String, _ total: Int?) -> String {
        guard let total else { return value }
        return String(localized: "\(value) sur \(count(total))")
    }

    /// The sentence worked out on the iPhone, when the coach has none that still holds.
    static func sentence(_ facts: DayPointFacts) -> String {
        let verdict = facts.verdict
        switch facts.moment {
        case .wake, .morning: return morning(verdict)
        case .breakfast, .midday: return daytime(verdict, isLunch: true)
        case .lunch, .afternoon: return daytime(verdict, isLunch: false)
        case .snack: return daytime(verdict, isLunch: nil)
        case .dinner: return dinner(verdict)
        case .session: return String(localized: "Séance faite.") + " " + daytime(verdict, isLunch: nil)
        case .steps:
            // The title says it already.
            let food = food(verdict)
            return food.isEmpty ? String(localized: "Tes pas du jour sont faits.") : food
        case .end, .evening: return evening(verdict)
        }
    }

    private static func morning(_ verdict: DayPointFacts.Verdict) -> String {
        switch verdict.night {
        case .short: String(localized: "Ta nuit a été courte : vas-y à ton rythme aujourd'hui.")
        case .normal, .unknown: String(localized: "La journée commence. Voici ce qui t'attend.")
        }
    }

    /// What comes next. Nil for `isLunch`: whichever meal it is.
    private static func daytime(_ verdict: DayPointFacts.Verdict, isLunch: Bool?) -> String {
        let meal: String? = switch verdict.food {
        case .meal: isLunch == false ? String(localized: "un vrai dîner") : String(localized: "de quoi bien manger")
        case .light: isLunch == false ? String(localized: "un dîner léger") : String(localized: "un repas léger")
        case .unknown, .nothingLogged, .none, .over: nil
        }
        var steps: String?
        switch verdict.steps {
        case .left(let minutes):
            let walk = walk(minutes)
            if let meal { return String(localized: "Il te reste \(walk) et \(meal).") }
            steps = String(localized: "Il te reste \(walk).")
        case .done:
            if let meal { return String(localized: "Tes pas sont faits. Il te reste \(meal).") }
            steps = String(localized: "Tes pas sont faits.")
        case .unknown:
            if let meal { return String(localized: "Il te reste \(meal).") }
        }
        let parts = [steps ?? "", food(verdict)].filter { !$0.isEmpty }
        return parts.isEmpty ? String(localized: "Voici où tu en es.") : parts.joined(separator: " ")
    }

    private static func food(_ verdict: DayPointFacts.Verdict) -> String {
        switch verdict.food {
        case .nothingLogged: String(localized: "Aucun repas noté pour l'instant.")
        case .none: String(localized: "Côté calories, tu es à ton objectif.")
        case .over: String(localized: "Tu es au-dessus de ton objectif calorique.")
        case .meal: String(localized: "Il te reste \(String(localized: "de quoi bien manger")).")
        case .light: String(localized: "Il te reste \(String(localized: "un repas léger")).")
        case .unknown: ""
        }
    }

    /// The last meal: nothing more to eat, but still time for a walk.
    private static func dinner(_ verdict: DayPointFacts.Verdict) -> String {
        let food: String? = switch verdict.food {
        case .meal, .light: String(localized: "Tes repas du jour restent sous l'objectif.")
        case .none: String(localized: "Côté calories, tu es à ton objectif.")
        case .over: String(localized: "Tu es au-dessus de ton objectif calorique.")
        case .unknown, .nothingLogged: nil
        }
        let steps: String? = switch verdict.steps {
        case .done: String(localized: "Tes pas sont faits.")
        case .left(let minutes) where minutes <= 45: String(localized: "Il te reste \(walk(minutes)).")
        case .left, .unknown: nil
        }
        let parts = [food, steps].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Voici où tu en es.") : parts.joined(separator: " ")
    }

    /// Above three quarters of an hour, it is spread over the day rather than one walk.
    private static func walk(_ minutes: Int) -> String {
        minutes <= 45
            ? String(localized: "une marche de \(minutes) minutes")
            : String(localized: "environ \(duration(minutes: minutes)) de marche")
    }

    private static func evening(_ verdict: DayPointFacts.Verdict) -> String {
        let steps: String? = switch verdict.steps {
        case .done: String(localized: "Ton objectif de pas est atteint.")
        case .left: String(localized: "Ton objectif de pas n'est pas atteint aujourd'hui.")
        case .unknown: nil
        }
        let food: String? = switch verdict.food {
        case .nothingLogged: String(localized: "Aucun repas noté aujourd'hui.")
        case .meal, .light: String(localized: "Tes calories sont restées sous l'objectif.")
        case .none: String(localized: "Tes calories sont à l'objectif.")
        case .over: String(localized: "Tes calories dépassent l'objectif.")
        case .unknown: nil
        }
        let parts = [steps, food].compactMap { $0 }
        return parts.isEmpty ? String(localized: "Voici le bilan de ta journée.") : parts.joined(separator: " ")
    }
}

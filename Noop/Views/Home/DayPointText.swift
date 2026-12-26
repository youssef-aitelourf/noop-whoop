import NoopCore
import SwiftUI

/// The words and figures of a point of the day.
enum DayPointText {
    /// "17 h" and "9 h 30" in French, "5 PM" and "9:30 AM" in English.
    static func time(_ moment: DayMoment) -> String {
        let hour = moment.minutes / 60
        let minute = moment.minutes % 60
        if AppLanguage.current == .french {
            return minute == 0 ? "\(hour)\u{00A0}h" : "\(hour)\u{00A0}h\u{00A0}\(minute)"
        }
        guard let date = Calendar.current.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: hour, minute: minute))
        else { return "" }
        let style: Date.FormatStyle = minute == 0 ? .dateTime.hour() : .dateTime.hour().minute()
        return date.formatted(style.locale(AppLocale.current))
    }

    /// The nonbreaking space keeps the time with its word, and tells this text from the coach's "as of".
    static func title(_ moment: DayMoment) -> String {
        String(localized: "Le point de\u{00A0}\(time(moment))")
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
        case .morning: return morning(verdict)
        case .midday, .afternoon: return daytime(verdict, isLunch: facts.moment == .midday)
        case .evening: return evening(verdict)
        }
    }

    private static func morning(_ verdict: DayPointFacts.Verdict) -> String {
        switch verdict.night {
        case .short: String(localized: "Ta nuit a été courte : vas-y à ton rythme aujourd'hui.")
        case .normal, .unknown: String(localized: "La journée commence. Voici ce qui t'attend.")
        }
    }

    private static func daytime(_ verdict: DayPointFacts.Verdict, isLunch: Bool) -> String {
        let meal: String? = switch verdict.food {
        case .meal: isLunch ? String(localized: "de quoi bien manger") : String(localized: "un vrai dîner")
        case .light: isLunch ? String(localized: "un repas léger") : String(localized: "un dîner léger")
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
        let food: String? = switch verdict.food {
        case .nothingLogged: String(localized: "Aucun repas noté pour l'instant.")
        case .none: String(localized: "Côté calories, tu es à ton objectif.")
        case .over: String(localized: "Tu es au-dessus de ton objectif calorique.")
        case .unknown, .meal, .light: nil
        }
        let parts = [steps, food].compactMap { $0 }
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

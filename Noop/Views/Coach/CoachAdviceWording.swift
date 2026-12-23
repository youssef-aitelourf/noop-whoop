import NoopCore
import SwiftUI

extension AppState {
    /// What the advice may rest on, for the day the coach talks about.
    var coachAdviceInput: CoachAdvice.Input {
        let day = coachDay
        let date = day.date
        var input = CoachAdvice.Input()
        input.isPast = date < LocalDay.today
        input.hour = Calendar.current.component(.hour, from: Date())
        input.recovery = day.recovery?.score?.recoveryScore
        input.strain = day.cycle?.score?.strain
        input.target = day.recovery?.score == nil ? nil : day.strainTarget
        input.asleepMinutes = asleepMinutes(on: date)
        input.sleepPercent = day.sleep?.score?.sleepPerformancePercentage
        input.steps = tileValue(.steps, on: date).map { Int($0) }
        input.usualSteps = usualRange(.steps, ending: date)
        input.burnedKcal = energyBurned(on: date)?.total
        let meals = nutrition.days[date]
        input.eatenKcal = meals.flatMap { $0.entries.isEmpty ? nil : $0.totals.kcal }
        input.goalKcal = nutrition.goal(on: date)?.targets.kcal
        input.journalEnabled = journalEnabled
        return input
    }
}

/// The words of an advice: a title, and one line of reasons.
struct CoachAdviceWording {
    let title: String
    let reason: String

    init(advice: CoachAdvice, input: CoachAdvice.Input, healthEnabled: Bool) {
        let shortNight = input.isShortNight ? String(localized: "Ta nuit a été courte.") : nil
        let targetText = input.target.map {
            String(localized: "Vise un strain entre \(VitalsMetric.strain.format($0.min)) et \(VitalsMetric.strain.format($0.max)).")
        }
        func join(_ parts: String?...) -> String { parts.compactMap { $0 }.joined(separator: " ") }
        func steps() -> String { VitalsTile.steps.format(Double(input.steps ?? 0)) }

        switch advice.kind {
        case .noData:
            title = input.isPast
                ? String(localized: "Rien de mesuré ce jour-là.")
                : String(localized: "Je n'ai pas encore de mesures.")
            reason = healthEnabled
                ? String(localized: "Apple Santé n'a rien pour ce jour. Le bracelet ajoute la récupération et le strain.")
                : String(localized: "Active Apple Santé ou connecte ton bracelet : je te conseillerai avec tes mesures.")
        case .pastDay:
            title = String(localized: "Voici le bilan de cette journée.")
            let strain: String? = input.strain.flatMap { value in
                guard input.recovery != nil, let target = input.target else { return nil }
                if value > target.max { return String(localized: "Tu as dépassé ta cible de strain.") }
                if value >= target.min { return String(localized: "Tu as atteint ta cible de strain.") }
                return String(localized: "Tu n'as pas atteint ta cible de strain.")
            }
            let parts = join(strain, shortNight)
            reason = parts.isEmpty ? String(localized: "Ce qui a été mesuré est juste en dessous.") : parts
        case .lowRecovery:
            title = String(localized: "Aujourd'hui, vas-y doucement.")
            reason = join(
                String(localized: "Ta récupération est basse."), shortNight,
                shortNight.map { _ in String(localized: "Couche-toi plus tôt ce soir.") }
            )
        case .overTarget:
            title = String(localized: "Tu en as assez fait aujourd'hui.")
            reason = join(String(localized: "Tu as dépassé ta cible de strain."), shortNight)
        case .targetReached:
            title = String(localized: "Tu es dans ta cible.")
            reason = join(String(localized: "Pas besoin d'en faire plus."), shortNight)
        case .underTarget:
            title = input.isShortNight
                ? String(localized: "Bouge sans forcer aujourd'hui.")
                : String(localized: "Tu as encore de la marge aujourd'hui.")
            let missing = max(0, (input.target?.min ?? 0) - (input.strain ?? 0))
            reason = join(
                String(localized: "Il te manque \(VitalsMetric.strain.format(missing)) de strain pour atteindre ta cible."),
                shortNight
            )
        case .lateUnderTarget:
            title = String(localized: "Garde une soirée calme.")
            reason = join(String(localized: "Tu es sous ta cible, mais il est tard pour forcer."), shortNight)
        case .readyHigh:
            title = input.isShortNight
                ? String(localized: "Entraîne-toi, sans chercher le record.")
                : String(localized: "Bonne journée pour t'entraîner.")
            reason = join(String(localized: "Ta récupération est haute."), shortNight, targetText)
        case .readyModerate:
            title = String(localized: "Entraîne-toi sans forcer.")
            reason = join(String(localized: "Ta récupération est moyenne."), shortNight, targetText)
        case .shortNight:
            title = String(localized: "Couche-toi plus tôt ce soir.")
            let slept = NoopTheme.formatDuration(milli: Int((input.asleepMinutes ?? 0) * 60_000))
            reason = String(localized: "Tu as dormi \(slept).")
        case .fewerSteps:
            title = String(localized: "Une marche ce soir ?")
            reason = String(localized: "Tu as fait \(steps()) pas, moins que d'habitude.")
        case .usualSteps:
            title = String(localized: "Tu bouges comme d'habitude.")
            reason = String(localized: "Tu as fait \(steps()) pas jusqu'ici.")
        case .caloriesLeft:
            let eaten = input.eatenKcal ?? 0
            let goal = input.goalKcal ?? 0
            title = String(localized: "Il te reste \((goal - eaten).wholeKcalText) aujourd'hui.")
            reason = String(localized: "Tu as noté \(eaten.wholeKcalText) sur \(goal.wholeKcalText).")
        case .measuresOnly:
            title = String(localized: "Voici ta journée jusqu'ici.")
            reason = String(localized: "Pose une question pour aller plus loin.")
        }
    }
}

extension CoachAdvice.Question {
    /// What is sent to the coach, so it must make sense on its own.
    func text(on date: String) -> String {
        switch self {
        case .dinner: String(localized: "Quoi manger ce soir ?")
        case .todaySession: String(localized: "Quelle séance me conseilles-tu aujourd'hui ?")
        case .tomorrowSession: String(localized: "Prépare ma séance de demain")
        case .explainSleep: String(localized: "Explique mon sommeil")
        case .improveRecovery: String(localized: "Comment améliorer ma récupération ?")
        case .moveMore: String(localized: "Comment bouger un peu plus aujourd'hui ?")
        case .calories: String(localized: "Où en sont mes calories aujourd'hui ?")
        case .macroGoals: String(localized: "Mes objectifs de macros sont-ils adaptés ?")
        case .journalHabits: String(localized: "Quelles habitudes de mon journal jouent le plus sur ma récupération ?")
        case .daySummary: String(localized: "Résume ma journée en 3 points")
        case .reviewDay: String(localized: "Fais le bilan du \(NoopTheme.formatShortDate(date))")
        case .bedtime: String(localized: "À quelle heure me coucher ce soir ?")
        case .capabilities: String(localized: "Qu'est-ce que tu peux faire pour moi ?")
        case .trackSleep: String(localized: "Comment suivre mon sommeil ?")
        case .anySession: String(localized: "Propose-moi une séance")
        }
    }
}

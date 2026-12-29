import Foundation
import NoopCore

extension AppState {
    /// What the coach can draw: the figures of the measure cards and of Nutrition, up to the day it talks about.
    func coachVisualData(nutrition context: CoachNutritionContext?, ending explicitDate: String? = nil) -> CoachVisualData {
        let date = explicitDate ?? coachDay.date
        var meals: [String: Nutrients] = [:]
        for day in context?.days ?? [] where day.entryCount > 0 {
            meals[day.date] = day.totals
        }
        if let context, !context.todayEntries.isEmpty {
            meals[context.today] = NutritionDay(date: context.today, entries: context.todayEntries).totals
        }

        var data = CoachVisualData(date: date)
        for metric in CoachMetric.allCases {
            if let score = metric.score {
                data.series[metric] = trend(for: score, days: 30, ending: date)
            } else if let tile = metric.tile {
                data.series[metric] = trend(for: tile, days: 30, ending: date)
                if tileValue(tile, on: date) != nil {
                    data.ranges[metric] = usualRange(tile, ending: date)
                }
            } else {
                data.series[metric] = TrendSeries.points(ending: date, count: 30) { day in
                    meals[day].map(metric.amount(in:))
                }
            }
        }
        if hasDailyTarget(on: date) {
            let targetDay = snapshot.days.first(where: { $0.date == date }) ?? coachDay
            data.ranges[.strain] = targetDay.strainTarget.min ... targetDay.strainTarget.max
        }
        // Looking back at a past day, today's meals are not its own.
        if let context, date >= context.today {
            data.eatenToday = meals[context.today]
            data.targets = context.targets
        }
        return data
    }

    #if DEBUG
    /// One message per visual, shown without the AI and never saved, when NOOP_COACH_SAMPLE is set.
    func coachSamples() async -> [CoachMessage] {
        guard ProcessInfo.processInfo.environment["NOOP_COACH_SAMPLE"] != nil else { return [] }
        let data = coachVisualData(nutrition: await coachNutritionContext())

        let trend: [CoachVisual.Series] = [CoachMetric.recovery, .steps].compactMap { metric in
            let points = Array((data.series[metric] ?? []).suffix(7))
            return points.compactMap(\.value).count > 1 ? .init(metric: metric, points: points) : nil
        }
        let figures: [CoachVisual.Reading] = [CoachMetric.strain, .sleep, .hrv, .steps].compactMap { metric in
            data.series[metric]?.last?.value.map { .init(metric: metric, value: $0, range: data.ranges[metric]) }
        }
        var visuals: [CoachVisual] = []
        if !trend.isEmpty { visuals.append(.trend(trend)) }
        if !figures.isEmpty { visuals.append(.figures(figures)) }
        // The examples have no meals.
        let example = showsExamples ? Nutrients(kcal: 1340, protein: 92, netCarbs: 138, fat: 41) : nil
        if let eaten = data.eatenToday ?? example {
            visuals.append(.macros(eaten: eaten, targets: data.targets ?? (showsExamples ? .initial : nil)))
        }
        visuals.append(.plan(title: String(localized: "Séance du jour"), steps: [
            CoachPlanStep(label: "Échauffement", detail: "10 min, tranquille"),
            CoachPlanStep(label: "Bloc principal", detail: "4 × 5 min soutenues, 2 min de récupération"),
            CoachPlanStep(label: "Retour au calme", detail: "8 min faciles"),
        ]))
        return visuals.map {
            CoachMessage(
                role: .assistant, content: "Voici un exemple de réponse.\nLe texte court vient sous le visuel.",
                visuals: [$0]
            )
        } + CoachProposalSamples.messages()
    }
    #endif
}

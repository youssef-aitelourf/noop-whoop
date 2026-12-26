import Foundation
import NoopCore

/// What the card can show for the day on screen: its moments, and which one stands by default.
struct DayPointBoard {
    let date: String
    let isToday: Bool
    /// Today's moment, whose figures are live.
    let current: DayMoment?
    let available: [DayMoment]
    let standard: DayMoment

    /// Nil when the card keeps the advice of the day.
    @MainActor
    init?(_ appState: AppState) {
        guard !appState.showsExamples else { return nil }
        let date = appState.selectedDay.date
        let isToday = date == LocalDay.today
        let current = isToday ? DayMoment.current(at: max(AppClock.now, appState.pointClock)) : nil
        var available = DayMoment.allCases.filter { moment in
            guard let point = appState.dayPoints.point(moment, on: date), point.takenAt != nil else { return false }
            return DayPointFacts(point)?.rows.isEmpty == false
        }
        if isToday {
            // Today starts with its first moment, and shows nothing without a figure for the current one.
            guard let current, !appState.pointFacts(on: date, moment: current).rows.isEmpty else { return nil }
            available = available.filter { $0.minutes < current.minutes } + [current]
        }
        guard let standard = current ?? available.last else { return nil }
        self.date = date
        self.isToday = isToday
        self.current = current
        self.available = available
        self.standard = standard
    }

    /// One moment, ready to be written.
    @MainActor
    func page(_ moment: DayMoment, _ appState: AppState) -> DayPointPage {
        let point = appState.dayPoints.point(moment, on: date)
        let facts = moment == current
            ? appState.pointFacts(on: date, moment: moment)
            : point.flatMap(DayPointFacts.init) ?? DayPointFacts(moment: moment)
        let written = point.flatMap { $0.sentenceBasis == facts.basis ? $0.sentence : nil }
        return DayPointPage(
            facts: facts,
            takenAt: point?.takenAt,
            sentence: written ?? DayPointText.sentence(facts),
            footnote: footnote(moment, facts: facts, point: point, appState)
        )
    }

    @MainActor
    private func footnote(_ moment: DayMoment, facts: DayPointFacts, point: DayPoint?, _ appState: AppState) -> String? {
        if point?.takenAt != nil, let steps = point?.steps,
           let usual = appState.dayPoints.usualSteps(at: moment, before: date) {
            let usualText = DayPointText.count(usual)
            let stepsText = DayPointText.count(steps)
            // Names the time: the card stays on screen for hours after it.
            let time = DayPointText.time(moment)
            return String(localized: "À \(time), tu as d'habitude \(usualText) pas. Tu en avais \(stepsText).")
        }
        let showsGoal = facts.rows.contains { ($0.kind == .stepsLeft || $0.kind == .steps) && $0.total != nil }
        guard showsGoal, appState.stepGoal == nil else { return nil }
        return String(localized: "L'objectif de pas, ce sont tes pas habituels.")
    }
}

struct DayPointPage {
    let facts: DayPointFacts
    let takenAt: Date?
    let sentence: String
    let footnote: String?

    var takenText: String? {
        takenAt.map { $0.formatted(.dateTime.hour().minute().locale(AppLocale.current)) }
    }
}

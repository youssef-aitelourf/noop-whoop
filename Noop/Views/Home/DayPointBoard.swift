import Foundation
import NoopCore

/// What the card can show for the day on screen: the moments that happened, and the last one by default.
struct DayPointBoard {
    let date: String
    /// Today's moment, whose figures are live.
    let current: DayMoment?
    /// In the order they happened.
    let moments: [DayMoment]
    let standard: DayMoment
    /// Naps of the day, confirmed by the strap, in the order they happened.
    let naps: [NapSummary]

    /// Nil when nothing happened yet: the card keeps the advice of the day.
    @MainActor
    init?(_ appState: AppState) {
        guard !appState.showsExamples else { return nil }
        let date = appState.selectedDay.date
        let points = appState.dayPoints
        let hasFigures: (DayMoment) -> Bool = { moment in
            guard let point = points.point(moment, on: date), point.takenAt != nil else { return false }
            return DayPointFacts(point)?.rows.isEmpty == false
        }
        if date == LocalDay.today {
            guard let current = appState.todayEvents.last?.moment,
                  !appState.pointFacts(on: date, moment: current).rows.isEmpty
            else { return nil }
            self.current = current
            moments = appState.todayEvents.dropLast().map(\.moment).filter(hasFigures) + [current]
        } else {
            current = nil
            moments = points.moments(on: date).filter(hasFigures)
        }
        guard let last = moments.last else { return nil }
        self.date = date
        standard = last
        naps = NapSummary.list(appState.daySummary(on: date).naps)
    }

    /// One moment, ready to be written.
    @MainActor
    func page(_ moment: DayMoment, _ appState: AppState) -> DayPointPage {
        let point = appState.dayPoints.point(moment, on: date)
        let facts = moment == current
            ? appState.pointFacts(on: date, moment: moment)
            : point.flatMap(DayPointFacts.init) ?? DayPointFacts(moment: moment)
        let written = point.flatMap { $0.sentenceBasis == facts.basis ? $0.sentence : nil }
        let showsGoal = facts.rows.contains { ($0.kind == .stepsLeft || $0.kind == .steps) && $0.total != nil }
        return DayPointPage(
            facts: facts,
            time: time(moment, appState),
            sentence: written ?? DayPointText.sentence(facts),
            footnote: showsGoal && appState.stepGoal == nil
                ? String(localized: "L'objectif de pas, ce sont tes pas habituels.") : nil
        )
    }

    /// When it happened.
    @MainActor
    func time(_ moment: DayMoment, _ appState: AppState) -> String {
        if moment.fixedMinutes != nil { return DayPointText.fixedTime(moment) }
        let at = moment == current
            ? appState.todayEvents.last?.at
            : appState.dayPoints.point(moment, on: date)?.happenedAt
        return at.map { $0.formatted(.dateTime.hour().minute().locale(AppLocale.current)) } ?? ""
    }

    /// When it happened: its fixed time on this day, else when it happened, else when it was taken.
    @MainActor
    func at(_ moment: DayMoment, _ appState: AppState) -> Date? {
        if let minutes = moment.fixedMinutes { return LocalDay.date(date, minutes: minutes) }
        if moment == current { return appState.todayEvents.last?.at }
        let point = appState.dayPoints.point(moment, on: date)
        return point?.happenedAt ?? point?.takenAt
    }
}

struct DayPointPage {
    let facts: DayPointFacts
    let time: String
    let sentence: String
    let footnote: String?
}

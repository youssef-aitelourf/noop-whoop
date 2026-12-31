import Foundation
import NoopCore

/// What the card can show for the day on screen: the moments that happened, and the last one by default.
struct DayPointBoard {
    let date: String
    /// Today's moment, whose figures are live.
    let current: DayMoment?
    /// In the order they happened.
    private(set) var moments: [DayMoment]
    let standard: DayMoment
    /// Naps of the day, confirmed by the strap, in the order they happened.
    let naps: [NapSummary]
    /// Today, once the last moment is over 3 hours old: where the day stands now, shown last.
    let live: DayPeriod?

    /// Nil when nothing happened yet: the card keeps the advice of the day.
    @MainActor
    init?(_ appState: AppState, now: Date = AppClock.now) {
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
        guard var last = moments.last else { return nil }
        self.date = date
        let choice = InsightTiming.choose(
            lastMoment: last, happenedAt: current == nil ? nil : appState.todayEvents.last?.at,
            now: now, isToday: current != nil, timeZone: .current,
            hasFigures: { !appState.pointFacts(on: date, moment: $0).rows.isEmpty }
        )
        if case .live(let period) = choice, !moments.contains(period.factsMoment) {
            live = period
            last = period.factsMoment
            moments.append(last)
        } else {
            live = nil
        }
        standard = last
        naps = NapSummary.list(appState.daySummary(on: date).naps)
    }

    private func isLive(_ moment: DayMoment) -> Bool { live?.factsMoment == moment }

    func title(_ moment: DayMoment) -> String {
        guard isLive(moment), let live else { return DayPointText.title(moment) }
        return DayPointText.liveTitle(live)
    }

    func name(_ moment: DayMoment) -> String? {
        guard isLive(moment), let live else { return DayPointText.name(moment) }
        return DayPointText.liveTitle(live)
    }

    func tint(_ moment: DayMoment) -> Tint {
        guard isLive(moment), let live else { return DayPointText.tint(moment) }
        return DayPointText.liveTint(live)
    }

    func symbol(_ moment: DayMoment) -> String {
        guard isLive(moment), let live else { return DayPointText.symbol(moment) }
        return DayPointText.liveSymbol(live)
    }

    /// One moment, ready to be written.
    @MainActor
    func page(_ moment: DayMoment, _ appState: AppState) -> DayPointPage {
        let live = isLive(moment)
        let point = live ? nil : appState.dayPoints.point(moment, on: date)
        let facts = moment == current || live
            ? appState.pointFacts(on: date, moment: moment)
            : point.flatMap(DayPointFacts.init) ?? DayPointFacts(moment: moment)
        // The live card has fixed sentences for now: the coach's own ones come with phase 4 (#35).
        let written = point.flatMap { $0.sentenceBasis == facts.basis ? $0.sentence : nil }
        let showsGoal = facts.rows.contains { ($0.kind == .stepsLeft || $0.kind == .steps) && $0.total != nil }
        return DayPointPage(
            facts: facts,
            title: title(moment),
            tint: tint(moment),
            symbol: symbol(moment),
            showsTime: live || moment.fixedMinutes == nil,
            time: time(moment, appState),
            sentence: written ?? DayPointText.sentence(facts),
            footnote: showsGoal && appState.stepGoal == nil
                ? String(localized: "L'objectif de pas, ce sont tes pas habituels.") : nil
        )
    }

    /// When it happened.
    @MainActor
    func time(_ moment: DayMoment, _ appState: AppState) -> String {
        if isLive(moment) { return String(localized: "maintenant") }
        if moment.fixedMinutes != nil { return DayPointText.fixedTime(moment) }
        let at = moment == current
            ? appState.todayEvents.last?.at
            : appState.dayPoints.point(moment, on: date)?.happenedAt
        return at.map { $0.formatted(.dateTime.hour().minute().locale(AppLocale.current)) } ?? ""
    }

    /// When it happened: its fixed time on this day, else when it happened, else when it was taken.
    @MainActor
    func at(_ moment: DayMoment, _ appState: AppState) -> Date? {
        // After every moment and nap of the day.
        if isLive(moment) { return .distantFuture }
        if let minutes = moment.fixedMinutes { return LocalDay.date(date, minutes: minutes) }
        if moment == current { return appState.todayEvents.last?.at }
        let point = appState.dayPoints.point(moment, on: date)
        return point?.happenedAt ?? point?.takenAt
    }
}

struct DayPointPage {
    let facts: DayPointFacts
    let title: String
    let tint: Tint
    let symbol: String
    /// The title of a fixed hour says the time already.
    let showsTime: Bool
    let time: String
    let sentence: String
    let footnote: String?
}

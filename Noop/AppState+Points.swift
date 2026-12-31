import Foundation
import NoopCore

/// The check-in of the day. Its moments follow from what happened: a night, a meal, a session, the step goal, the
/// evening. Each keeps its figures once the next one comes.
extension AppState {
    // MARK: What happened

    /// The moments of today, in order. The last one is the check-in of now.
    var todayEvents: [DayEvent] { todayTraces().events }

    /// Moves when something happens, never with a mere figure.
    var checkInKey: [String] {
        todayEvents.map { "\($0.moment.rawValue) \($0.at.timeIntervalSince1970)" } + [LocalDay.today, "\(isStepGoalReached)"]
    }

    private func todayTraces(now: Date = AppClock.now) -> DayTraces {
        let day = LocalDay.today
        var traces = DayTraces(day: day, now: max(now, pointClock))
        guard !showsExamples else { return traces }
        traces.firstOpening = dayPoints.point(.wake, on: day)?.happenedAt
        traces.wokeAt = phoneDays[day]?.wokeAt
        // Logged on another day, a food only has the time it was given.
        traces.foods = (nutrition.days[day]?.entries ?? []).map { entry in
            let logged = entry.createdAt.flatMap { LocalDay.key(for: $0) == day ? $0 : nil }
            return (entry.meal, logged ?? entry.eatenAt)
        }
        traces.sessionEnds = sessionEntries.filter { $0.date == day }.map { $0.start.addingTimeInterval(Double($0.minutes) * 60) }
        traces.stepGoalReachedAt = dayPoints.point(.steps, on: day)?.happenedAt
        traces.bedtime = usualBedtime
        traces.endedAt = dayPoints.point(.end, on: day)?.happenedAt
        return traces
    }

    /// Of the last two weeks.
    private var usualBedtime: Int? {
        let days = TrendSeries.points(ending: LocalDay.today, count: 14, value: { _ in nil })
        return DayTraces.usualBedtime(days.compactMap { phoneDays[$0.date]?.asleepAt })
    }

    private var isStepGoalReached: Bool {
        guard !showsExamples, let goal = stepGoalInUse?.steps, let steps = tileValue(.steps, on: LocalDay.today)
        else { return false }
        return Int(steps) >= goal
    }

    // MARK: Following the day

    /// Runs while the app is on screen, and starts again each time something happens.
    func followMoments() async {
        while !Task.isCancelled {
            pointClock = AppClock.now
            await noticeStepGoal()
            let next = noticeMoments()
            // With nothing in sight, a look now and then: the day changes at midnight.
            let wait = min(900, max(1, next?.timeIntervalSince(AppClock.now) ?? 900))
            do { try await Task.sleep(for: .seconds(wait)) } catch { return }
        }
    }

    /// The app is often opened long after: the pedometer tells when the goal was reached.
    private func noticeStepGoal() async {
        let day = LocalDay.today
        guard !showsExamples, !isStorageBlocked, dayPoints.point(.steps, on: day) == nil,
              isStepGoalReached, let goal = stepGoalInUse?.steps
        else { return }
        let now = AppClock.now
        // Unknown, it is now, or just before the end of a day already over.
        var reached = min(now, todayEvents.last { $0.moment == .end }?.at ?? now)
        if StepCounter.isAuthorized {
            var low = Calendar.current.startOfDay(for: now), high = now
            while high.timeIntervalSince(low) > 120, !Task.isCancelled {
                let middle = low.addingTimeInterval(high.timeIntervalSince(low) / 2)
                guard let steps = try? await StepCounter.steps(until: middle) else { break }
                if steps >= goal { high = middle } else { low = middle }
            }
            if high.timeIntervalSince(low) <= 120, high < now { reached = high }
        }
        guard !Task.isCancelled, LocalDay.today == day, isStepGoalReached else { return }
        dayPoints.insert(pointFacts(on: day, moment: .steps).point(happenedAt: reached, takenAt: now), on: day)
    }

    /// Writes down what just happened. Returns when to look again.
    private func noticeMoments() -> Date? {
        guard !showsExamples, !isStorageBlocked else { return nil }
        let now = AppClock.now
        let day = LocalDay.today
        let before = dayPoints
        if dayPoints.point(.wake, on: day) == nil, DayTraces.isMorning(now) {
            dayPoints.insert(pointFacts(on: day, moment: .wake).point(happenedAt: now, takenAt: now), on: day)
        }
        let traces = todayTraces(now: now)
        let events = traces.events
        for event in events {
            let known = dayPoints.point(event.moment, on: day)
            // The one of now follows the figures; the others keep theirs.
            guard known == nil || event == events.last else { continue }
            let facts = pointFacts(on: day, moment: event.moment)
            var point = facts.point(
                happenedAt: event.at, takenAt: known?.takenAt ?? now
            )
            // Keep the AI sentence only while its verdict still matches the live facts.
            if known?.sentenceBasis == facts.basis {
                point.sentence = known?.sentence
                point.sentenceBasis = known?.sentenceBasis
            }
            dayPoints.insert(point, on: day)
        }
        if dayPoints != before {
            dayPoints = dayPoints.pruned(today: day)
            persist()
        }
        let asksAt = events.last.flatMap { askSentence(for: $0, on: day, now: now) }
        return [asksAt, traces.nextChange].compactMap { $0 }.min()
    }

    /// The figures of a day as they are now, seen from a moment.
    func pointFacts(on day: String, moment: DayMoment) -> DayPointFacts {
        var facts = DayPointFacts(moment: moment)
        facts.steps = tileValue(.steps, on: day).map { Int($0) }
        facts.stepGoal = stepGoalInUse?.steps
        // A day never read is unknown; a day read without a meal is zero.
        if let meals = nutrition.days[day] {
            facts.eatenKcal = Int(meals.totals.kcal.rounded())
            facts.protein = Int(meals.totals.protein.rounded())
        }
        if let goal = nutrition.goal(on: day) {
            facts.goalKcal = Int(goal.kcal.rounded())
            facts.proteinGoal = Int(goal.protein.rounded())
        }
        facts.burnedKcal = energyBurned(on: day).map { Int($0.total.rounded()) }
        facts.asleepMinutes = asleepMinutes(on: day).map { Int($0.rounded()) }
        facts.sleepPercent = (daySummary(on: day).sleep?.score?.sleepPerformancePercentage).map { Int($0.rounded()) }
        let minutes = sessionEntries.filter { $0.date == day }.minutes
        facts.sessionMinutes = minutes > 0 ? minutes : nil
        return facts
    }

    var stepGoalInUse: StepGoal? {
        StepGoal.resolved(chosen: stepGoal, steps: stepsByDay, before: LocalDay.today)
    }

    /// Updates today's check-in points immediately when the user changes their daily step goal.
    func refreshTodayStepGoalPoints() {
        let day = LocalDay.today
        guard var points = dayPoints[day], !points.isEmpty else { return }
        let goal = stepGoalInUse?.steps
        for index in points.indices {
            points[index].stepGoal = goal
            if let facts = DayPointFacts(points[index]), points[index].sentenceBasis != facts.basis {
                points[index].sentence = nil
                points[index].sentenceBasis = nil
            }
        }
        if !isStepGoalReached {
            points.removeAll { $0.moment == DayMoment.steps.rawValue }
        }
        dayPoints[day] = points
    }

    // MARK: The sentence of the coach

    private static let sentencesPerDay = 4

    /// Only for the home card, and only to the user's server. Once per moment, outside of the conversation.
    /// Returns when to come back while a meal may still be added to, or while the data of an opening arrives.
    private func askSentence(for event: DayEvent, on day: String, now: Date) -> Date? {
        guard homeCards.contains(.coach), coachSource == .server, let account = nutrition.account,
              var point = dayPoints.point(event.moment, on: day), point.sentenceBasis == nil,
              (dayPoints[day] ?? []).filter({ $0.sentenceBasis != nil }).count < Self.sentencesPerDay
        else { return nil }
        let settled = event.moment.meal == nil
            ? (point.takenAt ?? now).addingTimeInterval(10)
            : event.at.addingTimeInterval(60)
        guard settled <= now else { return settled }
        let facts = pointFacts(on: day, moment: event.moment)
        guard !facts.rows.isEmpty else { return nil }
        let basis = facts.basis
        point.sentenceBasis = basis
        dayPoints.insert(point, on: day)
        persist()

        let prompt = DayPointPrompt(facts)
        Task {
            // A failure says nothing: the card has its own sentence.
            guard nutrition.account == account,
                  let reply = try? await nutrition.call({
                      try await $0.coachReply(
                          instructions: prompt.instructions, messages: [CoachTurn(role: .user, content: prompt.turn)]
                      )
                  }),
                  nutrition.account == account, LocalDay.today == day, !showsExamples, !isStorageBlocked,
                  let sentence = DayPointPrompt.clean(reply.text),
                  var point = dayPoints.point(event.moment, on: day), point.sentenceBasis == basis
            else { return }
            point.sentence = sentence
            dayPoints.insert(point, on: day)
            persist()
        }
        return nil
    }
}

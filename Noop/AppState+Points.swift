import Foundation
import NoopCore

/// The points of the day: taken when the app is opened after a moment, while it stays open, and read back
/// for the moments missed.
extension AppState {
    /// Runs while the app is on screen.
    func followMoments() async {
        while !Task.isCancelled {
            let started = AppClock.now
            pointClock = started
            await takePoint()
            let wait = DayMoment.next(after: started).timeIntervalSince(AppClock.now) + 1
            do { try await Task.sleep(for: .seconds(max(1, wait))) } catch { return }
        }
    }

    /// One at a time: two readings would ask the coach twice.
    func takePoint() async {
        // The one under way may be for the moment before.
        while let running = pointTask { await running.value }
        // Its own task: leaving the screen must not stop it halfway.
        let task = Task {
            await readMissedPoints()
            await takeCurrentPoint()
            // Cleared by the task itself, so that nobody waits twice for a finished one.
            pointTask = nil
        }
        pointTask = task
        await task.value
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

    // MARK: Reminders

    /// Asks iOS the first time. Off again when iOS says no.
    func setPointReminders(_ isOn: Bool) async {
        let granted = isOn ? await PointReminders.requestAuthorization() : false
        pointReminders = granted
        persist()
        if granted {
            await PointReminders.schedule()
        } else {
            PointReminders.cancel()
        }
    }

    /// A reminder was touched: the home page, on today.
    func openPointFromReminder() {
        showCoach = false
        showMenu = false
        showSettings = false
        selectedTab = .home
        goToToday()
        reminderTaps += 1
    }

    // MARK: Private

    private var canTakePoints: Bool { !showsExamples && !isStorageBlocked }

    private func takeCurrentPoint() async {
        let now = AppClock.now
        let day = LocalDay.key(for: now)
        guard canTakePoints, let moment = DayMoment.current(at: now),
              dayPoints.point(moment, on: day)?.takenAt == nil
        else { return }
        let account = nutrition.account
        await refreshForPoint(day)
        let atMoment = await steps(at: moment, on: day)
        // The day, the data or the account changed while reading.
        guard canTakePoints, nutrition.account == account, LocalDay.today == day else { return }

        let live = pointFacts(on: day, moment: moment)
        var saved = live
        saved.steps = atMoment
        guard !saved.rows.isEmpty else { return }
        dayPoints.insert(saved.point(takenAt: now), on: day)
        dayPoints = dayPoints.pruned(today: day)
        persist()
        askSentence(for: live, on: day)
    }

    /// Steps, Apple Health, then the meals. Nothing here may hold the point back for long.
    private func refreshForPoint(_ day: String) async {
        if StepCounter.isAuthorized, let week = try? await StepCounter.lastWeek() {
            mergeSteps(week.steps, meters: week.meters)
        }
        if healthKit.isEnabled {
            let wasRunning = isSyncingHealthKit
            await waitAtMost(seconds: 5) {
                if wasRunning {
                    while self.isSyncingHealthKit, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
                } else {
                    await self.syncHealthKit(silent: true)
                }
            }
        }
        if nutrition.isConnected, !nutrition.needsPassword {
            await waitAtMost(seconds: 5) { try? await self.nutrition.loadDay(day) }
        }
    }

    /// Gives up waiting, not the work.
    private func waitAtMost(seconds: Double, _ work: @escaping @MainActor () async -> Void) async {
        let (finished, signal) = AsyncStream<Void>.makeStream()
        Task {
            await work()
            signal.yield()
        }
        let timeout = Task {
            try? await Task.sleep(for: .seconds(seconds))
            signal.yield()
        }
        for await _ in finished { break }
        timeout.cancel()
    }

    /// The steps at the moment itself. Without a pedometer, the count of now only stands for it for an hour.
    private func steps(at moment: DayMoment, on day: String) async -> Int? {
        guard let time = moment.date(on: day) else { return nil }
        if StepCounter.isAuthorized, let steps = try? await StepCounter.steps(until: time) { return steps }
        guard AppClock.now.timeIntervalSince(time) < 3600 else { return nil }
        return tileValue(.steps, on: day).map { Int($0) }
    }

    /// The moments of the last week the app was not opened for: the pedometer still knows their steps.
    private func readMissedPoints() async {
        guard canTakePoints, StepCounter.isAuthorized else { return }
        let now = AppClock.now
        let today = LocalDay.key(for: now)
        let current = DayMoment.current(at: now)
        var changed = false
        for day in TrendSeries.points(ending: today, count: 7, value: { _ in nil }).map(\.date) {
            for moment in DayMoment.allCases where day != today || moment != current {
                guard dayPoints.point(moment, on: day) == nil, let time = moment.date(on: day), time < now
                else { continue }
                // A failed reading is tried again next time; nothing recorded is kept as such.
                let steps: Int?
                do { steps = try await StepCounter.steps(until: time) } catch { continue }
                guard canTakePoints else { return }
                dayPoints.insert(DayPoint(moment: moment, steps: steps), on: day)
                changed = true
            }
        }
        if changed { persist() }
    }

    /// Only for the home card, and only to the user's server. Once per moment, outside of the conversation.
    private func askSentence(for facts: DayPointFacts, on day: String) {
        guard homeCards.contains(.coach), coachSource == .server, let account = nutrition.account,
              var point = dayPoints.point(facts.moment, on: day), point.sentenceBasis == nil
        else { return }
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
                  nutrition.account == account, LocalDay.today == day, canTakePoints,
                  let sentence = DayPointPrompt.clean(reply.text),
                  var point = dayPoints.point(facts.moment, on: day), point.sentenceBasis == basis
            else { return }
            point.sentence = sentence
            dayPoints.insert(point, on: day)
            persist()
        }
    }
}

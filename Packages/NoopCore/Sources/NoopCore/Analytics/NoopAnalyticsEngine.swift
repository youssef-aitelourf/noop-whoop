import Foundation

public enum NoopAnalyticsEngine {

    // MARK: - Public Entry Points

    public static func recoveryZone(for score: Double) -> RecoveryZone {
        if score >= 67.0 {
            return .green
        } else if score >= 34.0 {
            return .yellow
        } else {
            return .red
        }
    }

    public static func strainTarget(for recoveryScore: Double) -> StrainTarget {
        if recoveryScore >= 85.0 {
            return StrainTarget(min: 13.0, max: 16.0, labelFr: "All Out / Pic")
        } else if recoveryScore >= 67.0 {
            return StrainTarget(min: 11.0, max: 14.0, labelFr: "Optimal élevé")
        } else if recoveryScore >= 50.0 {
            return StrainTarget(min: 9.5, max: 12.5, labelFr: "Maintien actif")
        } else if recoveryScore >= 34.0 {
            return StrainTarget(min: 7.5, max: 10.5, labelFr: "Modéré")
        } else {
            return StrainTarget(min: 0.0, max: 7.5, labelFr: "Récupération active")
        }
    }

    public static func buildSnapshot(
        dataset: WhoopDataset,
        journal: [String: JournalEntry],
        scenario: SyntheticScenario
    ) -> DashboardSnapshot {
        buildSnapshot(
            days: buildDaySummaries(dataset: dataset, journal: journal),
            dataset: dataset, journal: journal, scenario: scenario
        )
    }

    /// The same from days computed elsewhere (Vigie): baselines, health monitor and habits are computed on
    /// these days exactly as on the iPhone's own. `dataset` gives the profile and the body; `mode` replaces its
    /// source when the days do not come from it.
    public static func buildSnapshot(
        days: [DaySummary],
        dataset: WhoopDataset,
        journal: [String: JournalEntry],
        scenario: SyntheticScenario,
        mode: DataMode? = nil
    ) -> DashboardSnapshot {
        let latestDay = days.last ?? emptyDay(date: LocalDay.today, journal: journal)
        let baselines = computeBaselines(days: days)
        let healthMonitor = computeHealthMonitor(days: days, latestDay: latestDay, baselines: baselines)
        let habitImpacts = computeHabitImpacts(days: days, journal: journal)

        return DashboardSnapshot(
            mode: mode ?? dataset.source,
            scenario: dataset.scenario ?? scenario,
            profile: dataset.profile,
            bodyMeasurement: dataset.bodyMeasurement,
            days: days,
            latestDay: latestDay,
            baselines: baselines,
            healthMonitor: healthMonitor,
            habitImpacts: habitImpacts
        )
    }

    // MARK: - Day Grouping (Synthetic + Live WHOOP API v2)

    private struct DayAccumulator {
        var date: String
        var cycleId: Int = 0
        var cycle: WhoopCycle?
        var recovery: WhoopRecovery?
        var primarySleep: WhoopSleep?
        var naps: [WhoopSleep] = []
        var workouts: [WhoopWorkout] = []
    }

    private static func buildDaySummaries(
        dataset: WhoopDataset,
        journal: [String: JournalEntry]
    ) -> [DaySummary] {
        var recoveryByCycleId: [Int: WhoopRecovery] = [:]
        for rec in dataset.recoveries {
            recoveryByCycleId[rec.cycleId] = rec
        }

        var sleepsByCycleId: [Int: [WhoopSleep]] = [:]
        var sleepById: [String: WhoopSleep] = [:]
        var orphanSleeps: [WhoopSleep] = []
        for sleep in dataset.sleeps {
            sleepById[sleep.id] = sleep
            if let cid = sleep.cycleId {
                sleepsByCycleId[cid, default: []].append(sleep)
            } else {
                orphanSleeps.append(sleep)
            }
        }

        var buckets: [String: DayAccumulator] = [:]
        var consumedRecoveryCycles = Set<Int>()
        var consumedSleepIds = Set<String>()

        // 1. Anchor around physiological cycles
        for cycle in dataset.cycles {
            let rec = recoveryByCycleId[cycle.id]
            if rec != nil {
                consumedRecoveryCycles.insert(cycle.id)
            }

            var cycleSleeps = sleepsByCycleId[cycle.id] ?? []
            if let recSleepId = rec?.sleepId,
               let linkedSleep = sleepById[recSleepId],
               !cycleSleeps.contains(where: { $0.id == linkedSleep.id }) {
                cycleSleeps.append(linkedSleep)
            }

            for s in cycleSleeps {
                consumedSleepIds.insert(s.id)
            }

            let primarySleep = cycleSleeps
                .filter { !$0.nap }
                .max(by: { sleepDurationEstimate($0) < sleepDurationEstimate($1) })
            let cycleNaps = cycleSleeps.filter { $0.nap }

            let dayDate = resolveCycleDate(cycle: cycle, primarySleep: primarySleep, recovery: rec)
            var bucket = buckets[dayDate] ?? DayAccumulator(date: dayDate, cycleId: cycle.id)

            // If multiple cycles land on the same calendar day, prefer the one with a scored recovery or later start
            if let existingCycle = bucket.cycle {
                let preferNew = (bucket.recovery?.score == nil && rec?.score != nil)
                    || (existingCycle.start < cycle.start && rec?.score != nil)
                if preferNew {
                    bucket.cycle = cycle
                    bucket.cycleId = cycle.id
                    if let rec { bucket.recovery = rec }
                    if let primarySleep { bucket.primarySleep = primarySleep }
                } else {
                    if bucket.recovery == nil, let rec { bucket.recovery = rec }
                    if bucket.primarySleep == nil, let primarySleep { bucket.primarySleep = primarySleep }
                }
            } else {
                bucket.cycle = cycle
                bucket.cycleId = cycle.id
                bucket.recovery = rec
                bucket.primarySleep = primarySleep
            }

            for nap in cycleNaps where !bucket.naps.contains(where: { $0.id == nap.id }) {
                bucket.naps.append(nap)
            }

            buckets[dayDate] = bucket
        }

        // 2. Attach any recoveries whose cycle wasn't in dataset.cycles
        for rec in dataset.recoveries where !consumedRecoveryCycles.contains(rec.cycleId) {
            let linkedSleep = sleepById[rec.sleepId]
            if let linkedSleep { consumedSleepIds.insert(linkedSleep.id) }
            let dateStr = linkedSleep.map { localDateString(iso: $0.end, timezoneOffset: $0.timezoneOffset) }
                ?? localDateString(iso: rec.createdAt, timezoneOffset: nil)
            var bucket = buckets[dateStr] ?? DayAccumulator(date: dateStr, cycleId: rec.cycleId)
            if bucket.cycleId == 0 { bucket.cycleId = rec.cycleId }
            if bucket.recovery == nil { bucket.recovery = rec }
            if bucket.primarySleep == nil, let linkedSleep, !linkedSleep.nap {
                bucket.primarySleep = linkedSleep
            }
            buckets[dateStr] = bucket
        }

        // 3. Attach any remaining sleeps (orphan sleeps or sleeps without cycle in list)
        let remainingSleeps = dataset.sleeps.filter { !consumedSleepIds.contains($0.id) } + orphanSleeps.filter { !consumedSleepIds.contains($0.id) }
        var seenRemaining = Set<String>()
        for sleep in remainingSleeps where seenRemaining.insert(sleep.id).inserted {
            let dateStr = localDateString(iso: sleep.end, timezoneOffset: sleep.timezoneOffset)
            var bucket = buckets[dateStr] ?? DayAccumulator(date: dateStr, cycleId: sleep.cycleId ?? 0)
            if sleep.nap {
                if !bucket.naps.contains(where: { $0.id == sleep.id }) {
                    bucket.naps.append(sleep)
                }
            } else if bucket.primarySleep == nil || sleepDurationEstimate(sleep) > sleepDurationEstimate(bucket.primarySleep!) {
                bucket.primarySleep = sleep
            }
            buckets[dateStr] = bucket
        }

        // 4. Attach workouts by their local start calendar date
        for workout in dataset.workouts {
            let dateStr = localDateString(iso: workout.start, timezoneOffset: workout.timezoneOffset)
            var bucket = buckets[dateStr] ?? DayAccumulator(date: dateStr, cycleId: 0)
            bucket.workouts.append(workout)
            buckets[dateStr] = bucket
        }

        // Without WHOOP data there is no day to list, only today's empty one.
        if buckets.isEmpty {
            return dataset.source == .phone ? [] : [emptyDay(date: LocalDay.today, journal: journal)]
        }

        let sortedDates = buckets.keys.sorted()
        var summaries: [DaySummary] = []
        summaries.reserveCapacity(sortedDates.count)

        for (idx, dateStr) in sortedDates.enumerated() {
            guard let bucket = buckets[dateStr] else { continue }
            // Without a score there is no target; the zone is only a placeholder.
            let recScore = bucket.recovery?.score?.recoveryScore
            let zone = recScore.map(recoveryZone(for:)) ?? .yellow
            let target = recScore.map(strainTarget(for:)) ?? noTarget

            let sleepDurationMilli = bucket.primarySleep.map { sleepAsleepMilli($0) } ?? 0
            let sleepNeededMilli = bucket.primarySleep?.score?.sleepNeeded.totalNeededMilli ?? 0
            let sleepDebtMilli: Int
            if let explicitDebt = bucket.primarySleep?.score?.sleepNeeded.needFromSleepDebtMilli {
                sleepDebtMilli = max(0, explicitDebt)
            } else {
                sleepDebtMilli = max(0, sleepNeededMilli - sleepDurationMilli)
            }

            let workoutKj = bucket.workouts.compactMap { $0.score?.kilojoules }.reduce(0.0, +)
            let totalKj = bucket.cycle?.score?.kilojoules ?? workoutKj
            let caloriesBurned = max(0, Int((totalKj / 4.184).rounded()))

            let sortedWorkouts = bucket.workouts.sorted { $0.start < $1.start }
            let sortedNaps = bucket.naps.sorted { $0.start < $1.start }

            summaries.append(
                DaySummary(
                    date: dateStr,
                    cycleId: bucket.cycleId != 0 ? bucket.cycleId : (idx + 1),
                    recovery: bucket.recovery,
                    cycle: bucket.cycle,
                    sleep: bucket.primarySleep,
                    naps: sortedNaps,
                    workouts: sortedWorkouts,
                    journal: journal[dateStr],
                    recoveryZone: zone,
                    strainTarget: target,
                    sleepDurationMilli: sleepDurationMilli,
                    sleepNeededMilli: sleepNeededMilli,
                    sleepDebtMilli: sleepDebtMilli,
                    caloriesBurned: caloriesBurned
                )
            )
        }

        return summaries
    }

    private static func resolveCycleDate(
        cycle: WhoopCycle,
        primarySleep: WhoopSleep?,
        recovery: WhoopRecovery?
    ) -> String {
        if let primarySleep {
            return localDateString(iso: primarySleep.end, timezoneOffset: primarySleep.timezoneOffset)
        }
        if let recovery {
            return localDateString(iso: recovery.createdAt, timezoneOffset: cycle.timezoneOffset)
        }
        if let startDate = parseISODate(cycle.start) {
            let tz = parseTimezoneOffset(cycle.timezoneOffset)
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let hour = cal.component(.hour, from: startDate)
            // In WHOOP API v2, cycles typically begin at evening sleep onset (>= 18:00 local time)
            // for the upcoming wake day.
            if hour >= 18, let nextDay = cal.date(byAdding: .day, value: 1, to: startDate) {
                let endSameNight = cycle.end.flatMap(parseISODate).map { cal.isDate($0, inSameDayAs: startDate) } ?? false
                if !endSameNight {
                    return formatDate(nextDay, calendar: cal)
                }
            }
            return formatDate(startDate, calendar: cal)
        }
        return String(cycle.start.prefix(10))
    }

    private static let noTarget = StrainTarget(min: 0, max: 0, labelFr: "")

    /// A day the sensors know nothing about.
    public static func emptyDay(date: String, journal: [String: JournalEntry] = [:]) -> DaySummary {
        DaySummary(
            date: date,
            cycleId: 0,
            recovery: nil,
            cycle: nil,
            sleep: nil,
            naps: [],
            workouts: [],
            journal: journal[date],
            recoveryZone: .yellow,
            strainTarget: noTarget,
            sleepDurationMilli: 0,
            sleepNeededMilli: 0,
            sleepDebtMilli: 0,
            caloriesBurned: 0
        )
    }

    // MARK: - 30-Day Baselines

    private static func computeBaselines(days: [DaySummary]) -> BaselineMetrics {
        let window = Array(days.suffix(30))
        let recScores = window.compactMap { $0.recovery?.score }
        let cycleScores = window.compactMap { $0.cycle?.score }
        let sleepScores = window.compactMap { $0.sleep?.score }

        let recoveries = recScores.map(\.recoveryScore)
        let strains = cycleScores.map(\.strain)
        let hrvs = recScores.compactMap(\.hrvRmssdMilli)
        let rhrs = recScores.map(\.restingHeartRate)
        let spo2s = recScores.compactMap(\.validatedSpo2Percentage)
        let skinTemps = recScores.compactMap(\.skinTempCelsius)
        let sleepPerfs = sleepScores.map(\.sleepPerformancePercentage)
        let sleepHours = sleepScores.map { Double($0.stageSummary.totalAsleepMilli) / 3_600_000.0 }
        let respRates = sleepScores.compactMap(\.respiratoryRate)

        return BaselineMetrics(
            avgRecovery: roundTo(mean(recoveries, fallback: 0.0), places: 1),
            avgStrain: roundTo(mean(strains, fallback: 0.0), places: 1),
            avgHrv: roundTo(mean(hrvs, fallback: 0.0), places: 1),
            avgRhr: roundTo(mean(rhrs, fallback: 0.0), places: 1),
            avgSleepPerformance: roundTo(mean(sleepPerfs, fallback: 0.0), places: 1),
            avgSleepHours: roundTo(mean(sleepHours, fallback: 0.0), places: 2),
            avgRespiratoryRate: roundTo(mean(respRates, fallback: 0.0), places: 1),
            avgSpo2: roundTo(mean(spo2s, fallback: 0.0), places: 1),
            avgSkinTemp: roundTo(mean(skinTemps, fallback: 0.0), places: 2),
            hrvStdDev: roundTo(standardDeviation(hrvs), places: 2),
            rhrStdDev: roundTo(standardDeviation(rhrs), places: 2)
        )
    }

    // MARK: - WHOOP 4.0 Health Monitor (5 Metrics)

    private static func computeHealthMonitor(
        days: [DaySummary],
        latestDay: DaySummary,
        baselines: BaselineMetrics
    ) -> [HealthMonitorMetric] {
        let latestRec = latestDay.recovery?.score
            ?? days.reversed().compactMap({ $0.recovery?.score }).first
        let latestSleep = latestDay.sleep?.score
            ?? days.reversed().compactMap({ $0.sleep?.score }).first

        var metrics: [HealthMonitorMetric] = []

        // 1. Resting Heart Rate (RHR)
        if let rhrValue = latestRec?.restingHeartRate {
            let rhrBase = baselines.avgRhr > 0 ? baselines.avgRhr : rhrValue
            let rhrSpread = max(2.5, baselines.rhrStdDev * 1.5)
            let rhrMin = roundTo(max(35.0, rhrBase - rhrSpread), places: 1)
            let rhrMax = roundTo(rhrBase + rhrSpread, places: 1)
            let rhrDelta = roundTo(rhrValue - rhrBase, places: 1)
            let rhrStatus: HealthMetricStatus
            if rhrValue > rhrMax + max(2.0, baselines.rhrStdDev) || rhrValue < rhrMin - 4.0 {
                rhrStatus = .alert
            } else if rhrValue > rhrMax || rhrValue < rhrMin {
                rhrStatus = .warning
            } else {
                rhrStatus = .optimal
            }
            metrics.append(HealthMonitorMetric(
                kind: .rhr,
                labelFr: "Fréquence cardiaque au repos",
                shortLabel: "FC Repos",
                value: roundTo(rhrValue, places: 0),
                unit: "bpm",
                baseline: rhrBase,
                minNormal: rhrMin,
                maxNormal: rhrMax,
                delta: rhrDelta,
                status: rhrStatus,
                higherIsBetter: false
            ))
        }

        // 2. Heart Rate Variability (HRV RMSSD)
        if let hrvValue = latestRec?.hrvRmssdMilli {
            let hrvBase = baselines.avgHrv > 0 ? baselines.avgHrv : hrvValue
            let hrvSpread = max(6.0, baselines.hrvStdDev * 1.5)
            let hrvMin = roundTo(max(15.0, hrvBase - hrvSpread), places: 1)
            let hrvMax = roundTo(hrvBase + hrvSpread * 1.3, places: 1)
            let hrvDelta = roundTo(hrvValue - hrvBase, places: 1)
            let hrvStatus: HealthMetricStatus
            if hrvValue < hrvMin - max(5.0, baselines.hrvStdDev) {
                hrvStatus = .alert
            } else if hrvValue < hrvMin {
                hrvStatus = .warning
            } else {
                hrvStatus = .optimal
            }
            metrics.append(HealthMonitorMetric(
                kind: .hrv,
                labelFr: "Variabilité FC (RMSSD)",
                shortLabel: "VFC",
                value: roundTo(hrvValue, places: 1),
                unit: "ms",
                baseline: hrvBase,
                minNormal: hrvMin,
                maxNormal: hrvMax,
                delta: hrvDelta,
                status: hrvStatus,
                higherIsBetter: true
            ))
        }

        // 3. Respiratory Rate
        if let respValue = latestSleep?.respiratoryRate {
            let respBase = baselines.avgRespiratoryRate > 0 ? baselines.avgRespiratoryRate : respValue
            let respMin = roundTo(max(10.0, respBase - 1.1), places: 1)
            let respMax = roundTo(respBase + 1.1, places: 1)
            let respDelta = roundTo(respValue - respBase, places: 1)
            let respStatus: HealthMetricStatus
            if abs(respDelta) > 1.8 {
                respStatus = .alert
            } else if respValue < respMin || respValue > respMax {
                respStatus = .warning
            } else {
                respStatus = .optimal
            }
            metrics.append(HealthMonitorMetric(
                kind: .respiratoryRate,
                labelFr: "Fréquence respiratoire",
                shortLabel: "Resp.",
                value: roundTo(respValue, places: 1),
                unit: "rpm",
                baseline: respBase,
                minNormal: respMin,
                maxNormal: respMax,
                delta: respDelta,
                status: respStatus,
                higherIsBetter: false
            ))
        }

        // 4. Blood Oxygen (SpO2) — validated sources only; never alert on unvalidated strap candidates
        if let spo2Value = latestRec?.validatedSpo2Percentage {
            let spo2Base = baselines.avgSpo2 > 0 ? baselines.avgSpo2 : spo2Value
            let spo2Min = roundTo(max(95.0, spo2Base - 1.8), places: 1)
            let spo2Max = 100.0
            let spo2Delta = roundTo(spo2Value - spo2Base, places: 1)
            let spo2Status: HealthMetricStatus
            if spo2Value < 93.5 {
                spo2Status = .alert
            } else if spo2Value < spo2Min {
                spo2Status = .warning
            } else {
                spo2Status = .optimal
            }
            metrics.append(HealthMonitorMetric(
                kind: .spo2,
                labelFr: "Oxygène sanguin (SpO2)",
                shortLabel: "SpO2",
                value: roundTo(spo2Value, places: 1),
                unit: "%",
                baseline: spo2Base,
                minNormal: spo2Min,
                maxNormal: spo2Max,
                delta: spo2Delta,
                status: spo2Status,
                higherIsBetter: true
            ))
        }

        // 5. Skin Temperature
        if let tempValue = latestRec?.skinTempCelsius {
            let tempBase = baselines.avgSkinTemp > 0 ? baselines.avgSkinTemp : tempValue
            let tempMin = roundTo(tempBase - 0.55, places: 2)
            let tempMax = roundTo(tempBase + 0.55, places: 2)
            let tempDelta = roundTo(tempValue - tempBase, places: 2)
            let tempStatus: HealthMetricStatus
            if abs(tempDelta) > 0.95 {
                tempStatus = .alert
            } else if tempValue < tempMin || tempValue > tempMax {
                tempStatus = .warning
            } else {
                tempStatus = .optimal
            }
            metrics.append(HealthMonitorMetric(
                kind: .skinTemp,
                labelFr: "Température cutanée",
                shortLabel: "Temp.",
                value: roundTo(tempValue, places: 2),
                unit: "°C",
                baseline: tempBase,
                minNormal: tempMin,
                maxNormal: tempMax,
                delta: tempDelta,
                status: tempStatus,
                higherIsBetter: false
            ))
        }

        return metrics
    }

    // MARK: - Journal Habit Next-Day Impact Correlations

    private static func computeHabitImpacts(
        days: [DaySummary],
        journal: [String: JournalEntry]
    ) -> [HabitImpact] {
        var dayByDate: [String: DaySummary] = [:]
        for day in days {
            dayByDate[day.date] = day
        }

        var impacts: [HabitImpact] = []
        impacts.reserveCapacity(NoopHabits.definitions.count)

        for definition in NoopHabits.definitions {
            var withRec: [Double] = []
            var withoutRec: [Double] = []
            var withHrv: [Double] = []
            var withoutHrv: [Double] = []
            var totalTrueLogged = 0

            for day in days {
                guard let entry = journal[day.date] ?? day.journal else { continue }
                let didHabit = entry.habits[definition.key] ?? false
                if didHabit {
                    totalTrueLogged += 1
                }

                // Compare against strictly next calendar day's recovery & HRV
                guard let nextDateStr = addDays(1, toDateString: day.date),
                      let nextDay = dayByDate[nextDateStr],
                      let nextScore = nextDay.recovery?.score else {
                    continue
                }

                if didHabit {
                    withRec.append(nextScore.recoveryScore)
                    if let hrv = nextScore.hrvRmssdMilli { withHrv.append(hrv) }
                } else {
                    withoutRec.append(nextScore.recoveryScore)
                    if let hrv = nextScore.hrvRmssdMilli { withoutHrv.append(hrv) }
                }
            }

            let hasEnoughSamples = withRec.count >= 2 && !withoutRec.isEmpty
            let avgWith = hasEnoughSamples ? roundTo(mean(withRec, fallback: 0), places: 1) : nil
            let avgWithout = hasEnoughSamples ? roundTo(mean(withoutRec, fallback: 0), places: 1) : nil
            let deltaRec: Double?
            let deltaHrvVal: Double?
            if let avgWith, let avgWithout {
                deltaRec = roundTo(avgWith - avgWithout, places: 1)
                deltaHrvVal = withHrv.count >= 2 && !withoutHrv.isEmpty
                    ? roundTo(mean(withHrv, fallback: 0) - mean(withoutHrv, fallback: 0), places: 1)
                    : nil
            } else {
                deltaRec = nil
                deltaHrvVal = nil
            }

            impacts.append(
                HabitImpact(
                    key: definition.key,
                    labelFr: definition.labelFr,
                    category: definition.category,
                    avgRecoveryWith: avgWith,
                    avgRecoveryWithout: avgWithout,
                    deltaRecovery: deltaRec,
                    deltaHrv: deltaHrvVal,
                    occurrences: max(withRec.count, totalTrueLogged)
                )
            )
        }

        // Sort measurable impacts first by magnitude (descending) while keeping deterministic ordering
        return impacts.sorted { lhs, rhs in
            switch (lhs.deltaRecovery, rhs.deltaRecovery) {
            case let (l?, r?):
                if abs(l) != abs(r) {
                    return abs(l) > abs(r)
                }
                return lhs.key.rawValue < rhs.key.rawValue
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.key.rawValue < rhs.key.rawValue
            }
        }
    }

    // MARK: - Date & Math Helpers

    private static func sleepAsleepMilli(_ sleep: WhoopSleep) -> Int {
        if let stage = sleep.score?.stageSummary {
            return stage.totalAsleepMilli
        }
        return sleepDurationEstimate(sleep)
    }

    private static func sleepDurationEstimate(_ sleep: WhoopSleep) -> Int {
        if let stage = sleep.score?.stageSummary {
            return stage.totalInBedTimeMilli
        }
        if let s = parseISODate(sleep.start), let e = parseISODate(sleep.end) {
            return max(0, Int((e.timeIntervalSince(s) * 1000.0).rounded()))
        }
        return 0
    }

    private static func localDateString(iso: String, timezoneOffset: String?) -> String {
        guard let date = parseISODate(iso) else {
            return String(iso.prefix(10))
        }
        let tz = parseTimezoneOffset(timezoneOffset)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return formatDate(date, calendar: cal)
    }

    private static func parseTimezoneOffset(_ offset: String?) -> TimeZone {
        guard let raw = offset?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return TimeZone(secondsFromGMT: 0)!
        }
        if raw == "Z" || raw == "+00:00" || raw == "-00:00" {
            return TimeZone(secondsFromGMT: 0)!
        }
        let sign: Int
        var body = raw
        if body.hasPrefix("+") {
            sign = 1
            body.removeFirst()
        } else if body.hasPrefix("-") {
            sign = -1
            body.removeFirst()
        } else {
            sign = 1
        }
        let parts = body.split(separator: ":")
        let hours = parts.first.flatMap { Int($0) } ?? 0
        let mins = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        let totalSeconds = sign * (hours * 3600 + mins * 60)
        return TimeZone(secondsFromGMT: totalSeconds) ?? TimeZone(secondsFromGMT: 0)!
    }

    private static func parseISODate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = formatter.date(from: string) {
            return d
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    private static func formatDate(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    private static func addDays(_ delta: Int, toDateString dateStr: String) -> String? {
        let parts = dateStr.split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]),
              let m = Int(parts[1]),
              let d = Int(parts[2]) else {
            return nil
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        guard let base = cal.date(from: DateComponents(year: y, month: m, day: d)),
              let shifted = cal.date(byAdding: .day, value: delta, to: base) else {
            return nil
        }
        return formatDate(shifted, calendar: cal)
    }

    private static func mean(_ values: [Double], fallback: Double) -> Double {
        guard !values.isEmpty else { return fallback }
        return values.reduce(0.0, +) / Double(values.count)
    }

    private static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0.0 }
        let avg = mean(values, fallback: 0.0)
        let variance = values.reduce(0.0) { acc, val in
            let diff = val - avg
            return acc + diff * diff
        } / Double(values.count)
        return sqrt(max(0.0, variance))
    }

    private static func roundTo(_ value: Double, places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (value * factor).rounded() / factor
    }
}

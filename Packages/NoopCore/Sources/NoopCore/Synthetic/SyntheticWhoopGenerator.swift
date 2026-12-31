import Foundation

public enum SyntheticWhoopGenerator {

    // MARK: - Deterministic SplitMix64 PRNG

    private struct SplitMix64: Sendable {
        private var state: UInt64

        init(seed: UInt64) {
            self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
        }

        mutating func next() -> UInt64 {
            state &+= 0x9E3779B97F4A7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
            z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return z ^ (z >> 31)
        }

        mutating func nextUnit() -> Double {
            Double(next() >> 11) * (1.0 / 9007199254740992.0)
        }

        mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
            range.lowerBound + nextUnit() * (range.upperBound - range.lowerBound)
        }

        mutating func nextInt(in range: ClosedRange<Int>) -> Int {
            let span = UInt64(range.upperBound - range.lowerBound + 1)
            return range.lowerBound + Int(next() % span)
        }

        mutating func nextBool(probability: Double) -> Bool {
            nextUnit() < probability
        }

        mutating func nextGaussian() -> Double {
            var sum = 0.0
            for _ in 0..<6 {
                sum += nextUnit()
            }
            return (sum - 3.0) * 1.41421356237
        }
    }

    private static func scenarioHash(_ scenario: SyntheticScenario) -> UInt64 {
        switch scenario {
        case .balanced:
            return 0x517CC1B727220A95
        case .peakTraining:
            return 0xBF58476D1CE4E5B9
        case .overreaching:
            return 0x94D049BB133111EB
        case .recoveryWeek:
            return 0xD6E8FEB86659FD93
        }
    }

    // MARK: - Freshness

    /// Whether data ending on `latestDay` is older than the generator's current day (+01:00, as in `generate`).
    public static func isStale(latestDay: String, now: Date = Date()) -> Bool {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 3600)!
        return latestDay < formatLocalDate(now, calendar: calendar)
    }

    // MARK: - Public Generator

    public static func generate(
        scenario: SyntheticScenario,
        seed: UInt64 = 42,
        referenceDate: Date = Date()
    ) -> (dataset: WhoopDataset, journal: [String: JournalEntry]) {
        var rng = SplitMix64(seed: seed ^ scenarioHash(scenario))

        let userId = 404040
        let profile = WhoopProfile(
            userId: userId,
            email: "youssef@local.dev",
            firstName: "Youssef",
            lastName: "Athlete"
        )
        let bodyMeasurement = WhoopBodyMeasurement(
            heightMeter: 1.79,
            weightKilogram: 75.4,
            maxHeartRate: 193
        )

        let timezoneSeconds = 3600 // +01:00 (Paris)
        let timezoneOffset = "+01:00"
        let localTimeZone = TimeZone(secondsFromGMT: timezoneSeconds)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = localTimeZone

        let refStartOfDay = calendar.startOfDay(for: referenceDate)
        let dayCount = 30

        // Build 30 local dates ending at referenceDate (chronological: index 0 = oldest, 29 = referenceDate)
        var dayStarts: [Date] = []
        var dateStrings: [String] = []
        dayStarts.reserveCapacity(dayCount)
        dateStrings.reserveCapacity(dayCount)

        for offset in stride(from: -(dayCount - 1), through: 0, by: 1) {
            let dayDate = calendar.date(byAdding: .day, value: offset, to: refStartOfDay)!
            dayStarts.append(dayDate)
            dateStrings.append(formatLocalDate(dayDate, calendar: calendar))
        }

        // Pre-generate 31 days of habits (index 0 = day before dayStarts[0], indices 1...30 = days 0..<30)
        // so day d's recovery/sleep is biologically driven by day (d - 1)'s evening/daily habits.
        var allHabits: [[HabitKey: Bool]] = (0...dayCount).map { idx in
            generateHabitsForDay(scenario: scenario, dayIndex: max(0, idx - 1), rng: &rng)
        }
        enforceHabitVariance(&allHabits, rng: &rng)

        var journal: [String: JournalEntry] = [:]
        var cycles: [WhoopCycle] = []
        var recoveries: [WhoopRecovery] = []
        var sleeps: [WhoopSleep] = []
        var workouts: [WhoopWorkout] = []

        var rollingSleepDebtMilli = scenario == .overreaching ? 1_800_000 : 600_000
        var previousStrain: Double = scenario == .peakTraining ? 15.8 : (scenario == .recoveryWeek ? 8.2 : 12.4)
        var previousNapMilli: Int = 0

        // Pre-compute sleep onset times for each night (night leading into day i, plus night after day 29)
        var nightSleepStarts: [Date] = []
        nightSleepStarts.reserveCapacity(dayCount + 1)
        for i in 0...dayCount {
            let anchorDay: Date
            if i < dayCount {
                anchorDay = dayStarts[i]
            } else {
                anchorDay = calendar.date(byAdding: .day, value: 1, to: dayStarts[dayCount - 1])!
            }
            // Bedtime around 22:35 to 00:05 local time (expressed relative to startOfDay of wake day)
            let bedtimeOffsetMinutes: Int
            switch scenario {
            case .overreaching:
                bedtimeOffsetMinutes = rng.nextInt(in: -35...45) // 23:25 to 00:45
            case .recoveryWeek:
                bedtimeOffsetMinutes = rng.nextInt(in: -115 ... -55) // 22:05 to 23:05
            case .peakTraining:
                bedtimeOffsetMinutes = rng.nextInt(in: -100 ... -35) // 22:20 to 23:25
            case .balanced:
                bedtimeOffsetMinutes = rng.nextInt(in: -85 ... -10) // 22:35 to 23:50
            }
            let onset = anchorDay.addingTimeInterval(Double(bedtimeOffsetMinutes * 60))
            nightSleepStarts.append(onset)
        }

        for i in 0..<dayCount {
            let dateStr = dateStrings[i]
            let dayStart = dayStarts[i]
            let cycleId = 2026_000 + i + 1
            let progress = Double(i) / Double(dayCount - 1)

            let priorHabits = allHabits[i]      // yesterday's habits -> drive today's sleep & recovery
            let todayHabits = allHabits[i + 1]  // today's habits -> recorded in today's journal

            // 1. Compute Habit Biological Modifiers from prior day
            var recHabitDelta = 0.0
            var hrvHabitDelta = 0.0
            var rhrHabitDelta = 0.0
            var deepRemShareDelta = 0.0
            var respDelta = 0.0
            var skinTempDelta = 0.0
            var extraDisturbances = 0

            if priorHabits[.alcohol] == true {
                recHabitDelta -= rng.nextDouble(in: 10.5...14.0)
                hrvHabitDelta -= rng.nextDouble(in: 9.5...13.5)
                rhrHabitDelta += rng.nextDouble(in: 2.8...4.0)
                deepRemShareDelta -= 0.045
                respDelta += 0.45
                skinTempDelta += 0.24
                extraDisturbances += 4
            }
            if priorHabits[.lateCaffeine] == true {
                recHabitDelta -= rng.nextDouble(in: 6.0...9.0)
                hrvHabitDelta -= rng.nextDouble(in: 4.5...7.5)
                rhrHabitDelta += rng.nextDouble(in: 2.0...2.8)
                deepRemShareDelta -= 0.024
                extraDisturbances += 2
            }
            if priorHabits[.lateMeal] == true {
                recHabitDelta -= rng.nextDouble(in: 6.0...8.5)
                hrvHabitDelta -= rng.nextDouble(in: 4.0...6.8)
                rhrHabitDelta += rng.nextDouble(in: 2.0...3.0)
                deepRemShareDelta -= 0.020
                extraDisturbances += 2
            }
            if priorHabits[.lateScreens] == true {
                recHabitDelta -= rng.nextDouble(in: 6.0...8.0)
                hrvHabitDelta -= rng.nextDouble(in: 3.8...6.2)
                rhrHabitDelta += rng.nextDouble(in: 2.0...2.6)
                deepRemShareDelta -= 0.016
                extraDisturbances += 1
            }
            if priorHabits[.highStress] == true {
                recHabitDelta -= rng.nextDouble(in: 7.0...10.5)
                hrvHabitDelta -= rng.nextDouble(in: 5.5...9.0)
                rhrHabitDelta += rng.nextDouble(in: 2.1...3.4)
                deepRemShareDelta -= 0.020
                respDelta += 0.25
                extraDisturbances += 2
            }

            if priorHabits[.magnesium] == true {
                recHabitDelta += rng.nextDouble(in: 4.0...7.0)
                hrvHabitDelta += rng.nextDouble(in: 3.5...6.0)
                rhrHabitDelta -= rng.nextDouble(in: 0.9...1.6)
                deepRemShareDelta += 0.028
            }
            if priorHabits[.hydration] == true {
                recHabitDelta += rng.nextDouble(in: 3.2...5.8)
                hrvHabitDelta += rng.nextDouble(in: 2.8...4.8)
                rhrHabitDelta -= rng.nextDouble(in: 0.7...1.4)
                deepRemShareDelta += 0.012
            }
            if priorHabits[.sauna] == true {
                recHabitDelta += rng.nextDouble(in: 4.0...7.0)
                hrvHabitDelta += rng.nextDouble(in: 3.8...6.5)
                rhrHabitDelta -= rng.nextDouble(in: 1.0...1.8)
                deepRemShareDelta += 0.026
            }
            if priorHabits[.meditation] == true {
                recHabitDelta += rng.nextDouble(in: 3.0...6.0)
                hrvHabitDelta += rng.nextDouble(in: 3.0...5.2)
                rhrHabitDelta -= rng.nextDouble(in: 0.8...1.4)
                deepRemShareDelta += 0.020
            }

            // Cap extreme stacked habit swings so individual days remain physiologically plausible
            recHabitDelta = clamp(recHabitDelta, min: -28.0, max: 18.0)
            hrvHabitDelta = clamp(hrvHabitDelta, min: -24.0, max: 16.0)
            rhrHabitDelta = clamp(rhrHabitDelta, min: -4.0, max: 8.0)

            // 2. Scenario Baseline Dynamics
            let baseRec: Double
            let baseHrv: Double
            let baseRhr: Double
            let baseResp: Double
            let baseSpo2: Double
            let baseSkinTemp: Double
            let targetAsleepHours: Double

            switch scenario {
            case .balanced:
                baseRec = 69.0
                baseHrv = 75.0
                baseRhr = 52.0
                baseResp = 14.5
                baseSpo2 = 97.4
                baseSkinTemp = 33.40
                targetAsleepHours = 7.45 + rng.nextDouble(in: -0.45...0.50)

            case .peakTraining:
                baseRec = 74.5 + 3.5 * progress
                baseHrv = 83.0 + 6.0 * progress
                baseRhr = 49.5 - 1.2 * progress
                baseResp = 14.4
                baseSpo2 = 97.8
                baseSkinTemp = 33.38
                targetAsleepHours = 7.95 + rng.nextDouble(in: -0.35...0.45)

            case .overreaching:
                baseRec = 62.0 - 32.0 * progress
                baseHrv = 72.0 - 26.0 * progress
                baseRhr = 52.5 + 10.5 * progress
                baseResp = 14.6 + 1.5 * progress
                baseSpo2 = 97.1 - 1.4 * progress
                let lateSpike = progress > 0.65 ? (progress - 0.65) * 2.2 : 0.0
                baseSkinTemp = 33.40 + 0.15 * progress + lateSpike
                targetAsleepHours = 6.70 - 1.05 * progress + rng.nextDouble(in: -0.35...0.25)

            case .recoveryWeek:
                baseRec = 82.0 + 6.0 * progress
                baseHrv = 87.0 + 9.0 * progress
                baseRhr = 48.5 - 1.8 * progress
                baseResp = 14.1
                baseSpo2 = 98.1
                baseSkinTemp = 33.32
                targetAsleepHours = 8.15 + rng.nextDouble(in: -0.25...0.45)
            }

            // 3. Primary Night Sleep Generation
            let baselineSleepMilli = 27_360_000 // 7h 36m physiological baseline
            let needFromStrainMilli = Int(max(0.0, (previousStrain - 8.0) * 180_000.0)) // up to ~38m for high strain
            // Same rule as real naps (LocalBiometricScorer): time asleep, capped at half the baseline.
            let needFromNapMilli = LocalBiometricScorer.napNeedReductionMilli(
                napAsleepMilli: [previousNapMilli], baselineMilli: baselineSleepMilli
            )
            let sleepNeeded = WhoopSleepNeeded(
                baselineMilli: baselineSleepMilli,
                needFromSleepDebtMilli: rollingSleepDebtMilli,
                needFromRecentStrainMilli: needFromStrainMilli,
                needFromRecentNapMilli: needFromNapMilli
            )

            let alcoholSleepPenalty = priorHabits[.alcohol] == true ? -0.35 : 0.0
            let actualAsleepHours = clamp(targetAsleepHours + alcoholSleepPenalty, min: 4.8, max: 9.3)
            let totalAsleepMilli = Int((actualAsleepHours * 3_600_000.0).rounded())

            let baseEfficiency: Double
            switch scenario {
            case .recoveryWeek: baseEfficiency = rng.nextDouble(in: 0.90...0.95)
            case .peakTraining: baseEfficiency = rng.nextDouble(in: 0.88...0.94)
            case .balanced: baseEfficiency = rng.nextDouble(in: 0.86...0.93)
            case .overreaching: baseEfficiency = rng.nextDouble(in: 0.80...0.88)
            }
            let adjustedEfficiency = clamp(
                baseEfficiency - (priorHabits[.alcohol] == true ? 0.04 : 0.0) + (priorHabits[.magnesium] == true ? 0.015 : 0.0),
                min: 0.76,
                max: 0.96
            )
            let totalInBedTimeMilli = Int((Double(totalAsleepMilli) / adjustedEfficiency).rounded())
            let totalNoDataTimeMilli = 0
            let totalAwakeTimeMilli = max(300_000, totalInBedTimeMilli - totalAsleepMilli - totalNoDataTimeMilli)
            let exactInBedMilli = totalAsleepMilli + totalAwakeTimeMilli + totalNoDataTimeMilli

            let swsShare = clamp(0.19 + deepRemShareDelta * 0.55 + rng.nextDouble(in: -0.02...0.02), min: 0.12, max: 0.27)
            let remShare = clamp(0.22 + deepRemShareDelta * 0.45 + rng.nextDouble(in: -0.02...0.025), min: 0.13, max: 0.29)
            let swsMilli = Int((Double(totalAsleepMilli) * swsShare).rounded())
            let remMilli = Int((Double(totalAsleepMilli) * remShare).rounded())
            let lightMilli = max(0, totalAsleepMilli - swsMilli - remMilli)

            let sleepCycleCount = max(3, min(7, Int((Double(totalAsleepMilli) / 5_400_000.0).rounded())))
            let disturbanceCount = max(2, rng.nextInt(in: 4...9) + extraDisturbances)

            let stageSummary = WhoopSleepStageSummary(
                totalInBedTimeMilli: exactInBedMilli,
                totalAwakeTimeMilli: totalAwakeTimeMilli,
                totalNoDataTimeMilli: totalNoDataTimeMilli,
                totalLightSleepTimeMilli: lightMilli,
                totalSlowWaveSleepTimeMilli: swsMilli,
                totalRemSleepTimeMilli: remMilli,
                sleepCycleCount: sleepCycleCount,
                disturbanceCount: disturbanceCount
            )

            let sleepPerf = clamp(
                (Double(totalAsleepMilli) / Double(max(1, sleepNeeded.totalNeededMilli))) * 100.0,
                min: 45.0,
                max: 100.0
            )
            let sleepEff = clamp(
                (Double(totalAsleepMilli) / Double(exactInBedMilli)) * 100.0,
                min: 70.0,
                max: 99.0
            )
            let sleepConsistency = clamp(
                (scenario == .overreaching ? 68.0 : 84.0) + rng.nextDouble(in: -7.0...8.0),
                min: 52.0,
                max: 97.0
            )
            let respiratoryRate = roundTo(
                clamp(baseResp + respDelta + rng.nextGaussian() * 0.22, min: 12.6, max: 18.8),
                places: 1
            )

            let sleepStart = nightSleepStarts[i]
            let sleepEnd = sleepStart.addingTimeInterval(Double(exactInBedMilli) / 1000.0)
            let mainSleepId = String(format: "00000000-0000-4000-8000-%012d", i + 1)

            let mainSleep = WhoopSleep(
                id: mainSleepId,
                cycleId: cycleId,
                userId: userId,
                createdAt: formatISO(sleepEnd),
                updatedAt: formatISO(sleepEnd),
                start: formatISO(sleepStart),
                end: formatISO(sleepEnd),
                timezoneOffset: timezoneOffset,
                nap: false,
                scoreState: .scored,
                score: WhoopSleepScore(
                    stageSummary: stageSummary,
                    sleepNeeded: sleepNeeded,
                    respiratoryRate: respiratoryRate,
                    sleepPerformancePercentage: roundTo(sleepPerf, places: 0),
                    sleepConsistencyPercentage: roundTo(sleepConsistency, places: 0),
                    sleepEfficiencyPercentage: roundTo(sleepEff, places: 1)
                )
            )
            sleeps.append(mainSleep)

            // Update rolling sleep debt for tomorrow
            let shortfall = sleepNeeded.totalNeededMilli - totalAsleepMilli
            rollingSleepDebtMilli = Int(clamp(Double(rollingSleepDebtMilli) * 0.55 + Double(max(0, shortfall)) * 0.75, min: 0.0, max: 7_200_000.0))

            // 4. Recovery Score Calculation (driven by HRV, RHR, Sleep Performance & Habits)
            let sleepPerfInfluence = (sleepPerf - 85.0) * 0.25
            let rawRecovery = baseRec + recHabitDelta + sleepPerfInfluence + rng.nextGaussian() * 2.8
            let minRecBound: Double = (scenario == .recoveryWeek && priorHabits[.alcohol] != true) ? 74.0 : 12.0
            let maxRecBound: Double = scenario == .overreaching && i > 18 ? 58.0 : 98.0
            let recoveryScore = roundTo(clamp(rawRecovery, min: minRecBound, max: maxRecBound), places: 0)

            let hrvScore = roundTo(clamp(baseHrv + hrvHabitDelta + rng.nextGaussian() * 3.2, min: 28.0, max: 145.0), places: 1)
            let rhrScore = roundTo(clamp(baseRhr + rhrHabitDelta + rng.nextGaussian() * 1.1, min: 42.0, max: 76.0), places: 0)
            let spo2Score = roundTo(clamp(baseSpo2 + rng.nextDouble(in: -0.7...0.7), min: 94.0, max: 99.5), places: 1)
            let skinTempScore = roundTo(clamp(baseSkinTemp + skinTempDelta + rng.nextGaussian() * 0.12, min: 32.5, max: 34.9), places: 2)

            let recoveryTimestamp = sleepEnd.addingTimeInterval(45)
            let recovery = WhoopRecovery(
                cycleId: cycleId,
                sleepId: mainSleepId,
                userId: userId,
                createdAt: formatISO(recoveryTimestamp),
                updatedAt: formatISO(recoveryTimestamp),
                scoreState: .scored,
                score: WhoopRecoveryScore(
                    userCalibrating: false,
                    recoveryScore: recoveryScore,
                    restingHeartRate: rhrScore,
                    hrvRmssdMilli: hrvScore,
                    spo2Percentage: spo2Score,
                    skinTempCelsius: skinTempScore
                )
            )
            recoveries.append(recovery)

            // 5. Occasional Afternoon Nap (~18% of days)
            previousNapMilli = 0
            let napProb: Double = scenario == .recoveryWeek ? 0.25 : 0.16
            if rng.nextBool(probability: napProb) {
                let napAsleepMinutes = rng.nextInt(in: 24...42)
                let napAsleepMilli = napAsleepMinutes * 60_000
                let napAwakeMilli = rng.nextInt(in: 3...7) * 60_000
                let napInBedMilli = napAsleepMilli + napAwakeMilli
                let napLightMilli = Int(Double(napAsleepMilli) * 0.72)
                let napSwsMilli = Int(Double(napAsleepMilli) * 0.16)
                let napRemMilli = max(0, napAsleepMilli - napLightMilli - napSwsMilli)

                let napStart = dayStart.addingTimeInterval(Double(rng.nextInt(in: 13...15) * 3600 + rng.nextInt(in: 0...40) * 60))
                let napEnd = napStart.addingTimeInterval(Double(napInBedMilli) / 1000.0)
                let napId = String(format: "00000000-0000-4000-8100-%012d", i + 1)

                let napSleep = WhoopSleep(
                    id: napId,
                    cycleId: cycleId,
                    userId: userId,
                    createdAt: formatISO(napEnd),
                    updatedAt: formatISO(napEnd),
                    start: formatISO(napStart),
                    end: formatISO(napEnd),
                    timezoneOffset: timezoneOffset,
                    nap: true,
                    scoreState: .scored,
                    score: WhoopSleepScore(
                        stageSummary: WhoopSleepStageSummary(
                            totalInBedTimeMilli: napInBedMilli,
                            totalAwakeTimeMilli: napAwakeMilli,
                            totalNoDataTimeMilli: 0,
                            totalLightSleepTimeMilli: napLightMilli,
                            totalSlowWaveSleepTimeMilli: napSwsMilli,
                            totalRemSleepTimeMilli: napRemMilli,
                            sleepCycleCount: 1,
                            disturbanceCount: 1
                        ),
                        sleepNeeded: sleepNeeded,
                        respiratoryRate: respiratoryRate,
                        sleepPerformancePercentage: roundTo((Double(napAsleepMilli) / Double(napInBedMilli)) * 100.0, places: 0),
                        sleepConsistencyPercentage: nil,
                        sleepEfficiencyPercentage: roundTo((Double(napAsleepMilli) / Double(napInBedMilli)) * 100.0, places: 1)
                    )
                )
                sleeps.append(napSleep)
                previousNapMilli = napAsleepMilli
            }

            // 6. Daily Workouts Generation
            let dayWorkouts = generateWorkoutsForDay(
                scenario: scenario,
                dayIndex: i,
                dayStart: dayStart,
                userId: userId,
                maxUserHR: bodyMeasurement.maxHeartRate,
                todayHabits: todayHabits,
                timezoneOffset: timezoneOffset,
                rng: &rng
            )
            workouts.append(contentsOf: dayWorkouts)

            // 7. Daily Cycle Score (logarithmic combination of workouts + daily living strain)
            let workoutKjSum = dayWorkouts.compactMap { $0.score?.kilojoules }.reduce(0.0, +)
            let maxWorkoutHR = dayWorkouts.compactMap { $0.score?.maxHeartRate }.max() ?? rng.nextInt(in: 112...128)
            let cycleStrain = computeCycleStrain(
                scenario: scenario,
                workouts: dayWorkouts,
                rng: &rng
            )
            previousStrain = cycleStrain

            let basalAndNeatKj = 7_350.0 + rng.nextDouble(in: 650.0...1_450.0)
            let totalCycleKj = roundTo(basalAndNeatKj + workoutKjSum, places: 1)
            let cycleAvgHR = Int(clamp(rhrScore + 14.0 + cycleStrain * 0.85, min: 56.0, max: 92.0).rounded())
            let cycleMaxHR = max(maxWorkoutHR, cycleAvgHR + 32)

            let cycleStart = sleepStart
            let cycleEnd: String? = (i == dayCount - 1) ? nil : formatISO(nightSleepStarts[i + 1])
            let cycleUpdated = (i == dayCount - 1)
                ? formatISO(max(referenceDate, dayWorkouts.last.flatMap { parseISO($0.end) } ?? recoveryTimestamp))
                : (cycleEnd ?? formatISO(recoveryTimestamp))

            let cycle = WhoopCycle(
                id: cycleId,
                userId: userId,
                createdAt: formatISO(cycleStart),
                updatedAt: cycleUpdated,
                start: formatISO(cycleStart),
                end: cycleEnd,
                timezoneOffset: timezoneOffset,
                scoreState: .scored,
                score: WhoopCycleScore(
                    strain: cycleStrain,
                    kilojoules: totalCycleKj,
                    averageHeartRate: cycleAvgHR,
                    maxHeartRate: min(bodyMeasurement.maxHeartRate, cycleMaxHR)
                )
            )
            cycles.append(cycle)

            // 8. Daily Journal Entry
            let note = syntheticJournalNote(
                scenario: scenario,
                habits: todayHabits,
                workouts: dayWorkouts,
                dayIndex: i
            )
            let journalTimestamp = dayStart.addingTimeInterval(21 * 3600 + 15 * 60)
            journal[dateStr] = JournalEntry(
                date: dateStr,
                habits: todayHabits,
                notes: note,
                updatedAt: formatISO(journalTimestamp)
            )
        }

        let dataset = WhoopDataset(
            source: .synthetic,
            scenario: scenario,
            generatedAt: formatISO(referenceDate),
            profile: profile,
            bodyMeasurement: bodyMeasurement,
            cycles: cycles,
            recoveries: recoveries,
            sleeps: sleeps,
            workouts: workouts
        )

        return (dataset: dataset, journal: journal)
    }

    // MARK: - Habits & Variance Helpers

    private static func generateHabitsForDay(
        scenario: SyntheticScenario,
        dayIndex: Int,
        rng: inout SplitMix64
    ) -> [HabitKey: Bool] {
        let isWeekend = (dayIndex % 7 == 4) || (dayIndex % 7 == 5)

        let pHydration: Double
        let pMagnesium: Double
        let pSauna: Double
        let pMeditation: Double
        let pLateCaffeine: Double
        let pAlcohol: Double
        let pLateMeal: Double
        let pLateScreens: Double
        let pHighStress: Double

        switch scenario {
        case .balanced:
            pHydration = 0.64
            pMagnesium = 0.50
            pSauna = 0.24
            pMeditation = 0.36
            pLateCaffeine = 0.25
            pAlcohol = isWeekend ? 0.34 : 0.10
            pLateMeal = isWeekend ? 0.36 : 0.18
            pLateScreens = 0.34
            pHighStress = 0.24

        case .peakTraining:
            pHydration = 0.76
            pMagnesium = 0.65
            pSauna = 0.35
            pMeditation = 0.44
            pLateCaffeine = 0.22
            pAlcohol = isWeekend ? 0.24 : 0.07
            pLateMeal = 0.18
            pLateScreens = 0.24
            pHighStress = 0.22

        case .overreaching:
            pHydration = 0.36
            pMagnesium = 0.24
            pSauna = 0.16
            pMeditation = 0.18
            pLateCaffeine = 0.52
            pAlcohol = isWeekend ? 0.38 : 0.16
            pLateMeal = 0.44
            pLateScreens = 0.58
            pHighStress = 0.60

        case .recoveryWeek:
            pHydration = 0.78
            pMagnesium = 0.70
            pSauna = 0.42
            pMeditation = 0.56
            pLateCaffeine = 0.14
            pAlcohol = isWeekend ? 0.20 : 0.06
            pLateMeal = 0.15
            pLateScreens = 0.20
            pHighStress = 0.15
        }

        return [
            .hydration: rng.nextBool(probability: pHydration),
            .magnesium: rng.nextBool(probability: pMagnesium),
            .sauna: rng.nextBool(probability: pSauna),
            .meditation: rng.nextBool(probability: pMeditation),
            .lateCaffeine: rng.nextBool(probability: pLateCaffeine),
            .alcohol: rng.nextBool(probability: pAlcohol),
            .lateMeal: rng.nextBool(probability: pLateMeal),
            .lateScreens: rng.nextBool(probability: pLateScreens),
            .highStress: rng.nextBool(probability: pHighStress),
        ]
    }

    /// Ensures every habit has at least 3 true and 3 false occurrences across indices 1...29
    /// (which correspond to journal days 0...28 that have a next-day recovery in days 1...29).
    private static func enforceHabitVariance(
        _ allHabits: inout [[HabitKey: Bool]],
        rng: inout SplitMix64
    ) {
        let transitionIndices = Array(1...29)
        for key in HabitKey.allCases {
            var trueIndices = transitionIndices.filter { allHabits[$0][key] == true }
            var falseIndices = transitionIndices.filter { allHabits[$0][key] != true }

            while trueIndices.count < 3, !falseIndices.isEmpty {
                let pick = rng.nextInt(in: 0...(falseIndices.count - 1))
                let dayIdx = falseIndices.remove(at: pick)
                allHabits[dayIdx][key] = true
                trueIndices.append(dayIdx)
            }

            while falseIndices.count < 3, !trueIndices.isEmpty {
                let pick = rng.nextInt(in: 0...(trueIndices.count - 1))
                let dayIdx = trueIndices.remove(at: pick)
                allHabits[dayIdx][key] = false
                falseIndices.append(dayIdx)
            }
        }
    }

    // MARK: - Workouts & Strain Helpers

    private static func generateWorkoutsForDay(
        scenario: SyntheticScenario,
        dayIndex: Int,
        dayStart: Date,
        userId: Int,
        maxUserHR: Int,
        todayHabits: [HabitKey: Bool],
        timezoneOffset: String,
        rng: inout SplitMix64
    ) -> [WhoopWorkout] {
        var result: [WhoopWorkout] = []

        // Primary sports rotation: Running (0), Cycling (1), Weightlifting (45), HIIT (96), Padel (84), Yoga (44), Walking (63)
        let primarySport: Int?
        switch scenario {
        case .peakTraining:
            let rotation: [Int?] = [0, 45, 96, 1, 84, 0, 44]
            primarySport = rotation[dayIndex % rotation.count]
        case .overreaching:
            let rotation: [Int?] = [96, 0, 45, 84, 1, 96, 0]
            primarySport = (dayIndex % 9 == 8) ? 63 : rotation[dayIndex % rotation.count]
        case .recoveryWeek:
            let rotation: [Int?] = [44, 63, nil, 1, 44, 63, 0]
            primarySport = rotation[dayIndex % rotation.count]
        case .balanced:
            let rotation: [Int?] = [0, 45, nil, 84, 1, 96, 63]
            primarySport = rotation[dayIndex % rotation.count]
        }

        if let sportId = primarySport {
            let startHour = (dayIndex % 2 == 0) ? rng.nextInt(in: 17...18) : rng.nextInt(in: 8...11)
            let startMin = rng.nextInt(in: 5...45)
            let start = dayStart.addingTimeInterval(Double(startHour * 3600 + startMin * 60))
            let workout = buildSingleWorkout(
                id: String(format: "00000000-0000-4000-8200-%012d", dayIndex * 2 + 1),
                sportId: sportId,
                scenario: scenario,
                start: start,
                userId: userId,
                maxUserHR: maxUserHR,
                timezoneOffset: timezoneOffset,
                rng: &rng
            )
            result.append(workout)
        }

        // Secondary Sauna (233) session when sauna habit is active
        if todayHabits[.sauna] == true {
            let saunaStart = dayStart.addingTimeInterval(Double(19 * 3600 + rng.nextInt(in: 15...45) * 60))
            let sauna = buildSingleWorkout(
                id: String(format: "00000000-0000-4000-8200-%012d", dayIndex * 2 + 2),
                sportId: 233,
                scenario: scenario,
                start: saunaStart,
                userId: userId,
                maxUserHR: maxUserHR,
                timezoneOffset: timezoneOffset,
                rng: &rng
            )
            result.append(sauna)
        }

        return result
    }

    private static func buildSingleWorkout(
        id: String,
        sportId: Int,
        scenario: SyntheticScenario,
        start: Date,
        userId: Int,
        maxUserHR: Int,
        timezoneOffset: String,
        rng: inout SplitMix64
    ) -> WhoopWorkout {
        let intenseBoost = (scenario == .peakTraining || scenario == .overreaching)

        let durationMinutes: Int
        let strainRange: ClosedRange<Double>
        let avgHrRange: ClosedRange<Int>
        let maxHrRange: ClosedRange<Int>
        let zoneShares: [Double] // [z0, z1, z2, z3, z4, z5]
        var distanceMeter: Double? = nil
        var altitudeGainMeter: Double? = nil

        switch sportId {
        case 0: // Running
            durationMinutes = intenseBoost ? rng.nextInt(in: 45...68) : rng.nextInt(in: 32...52)
            strainRange = intenseBoost ? 14.5...17.6 : (scenario == .recoveryWeek ? 9.5...12.0 : 12.2...15.8)
            avgHrRange = intenseBoost ? 152...166 : 140...154
            maxHrRange = intenseBoost ? 178...190 : 166...180
            zoneShares = intenseBoost ? [0.02, 0.08, 0.24, 0.36, 0.22, 0.08] : [0.04, 0.14, 0.38, 0.30, 0.12, 0.02]
            let paceMetersPerMin = intenseBoost ? rng.nextDouble(in: 215...240) : rng.nextDouble(in: 185...215)
            distanceMeter = roundTo(Double(durationMinutes) * paceMetersPerMin, places: 0)
            altitudeGainMeter = roundTo(rng.nextDouble(in: 35...140), places: 0)

        case 1: // Cycling
            durationMinutes = intenseBoost ? rng.nextInt(in: 55...85) : rng.nextInt(in: 40...65)
            strainRange = intenseBoost ? 14.2...17.4 : (scenario == .recoveryWeek ? 8.8...11.5 : 11.8...15.2)
            avgHrRange = intenseBoost ? 146...160 : 132...148
            maxHrRange = intenseBoost ? 174...186 : 158...174
            zoneShares = [0.04, 0.14, 0.36, 0.28, 0.14, 0.04]
            distanceMeter = roundTo(Double(durationMinutes) * rng.nextDouble(in: 450...560), places: 0)
            altitudeGainMeter = roundTo(rng.nextDouble(in: 120...480), places: 0)

        case 45: // Weightlifting
            durationMinutes = rng.nextInt(in: 50...72)
            strainRange = intenseBoost ? 11.2...14.2 : 9.2...12.4
            avgHrRange = 122...138
            maxHrRange = 156...172
            zoneShares = [0.10, 0.30, 0.34, 0.18, 0.07, 0.01]

        case 96: // HIIT
            durationMinutes = rng.nextInt(in: 32...48)
            strainRange = intenseBoost ? 15.2...18.2 : 13.5...16.5
            avgHrRange = 154...168
            maxHrRange = 180...192
            zoneShares = [0.02, 0.08, 0.18, 0.30, 0.28, 0.14]

        case 84: // Padel
            durationMinutes = rng.nextInt(in: 60...90)
            strainRange = intenseBoost ? 13.8...16.8 : 11.8...14.8
            avgHrRange = 136...152
            maxHrRange = 168...183
            zoneShares = [0.05, 0.18, 0.32, 0.27, 0.14, 0.04]

        case 44: // Yoga
            durationMinutes = rng.nextInt(in: 30...48)
            strainRange = 4.2...6.4
            avgHrRange = 88...104
            maxHrRange = 116...130
            zoneShares = [0.38, 0.46, 0.14, 0.02, 0.0, 0.0]

        case 63: // Walking
            durationMinutes = rng.nextInt(in: 32...55)
            strainRange = 4.8...7.4
            avgHrRange = 96...112
            maxHrRange = 120...134
            zoneShares = [0.28, 0.50, 0.20, 0.02, 0.0, 0.0]
            distanceMeter = roundTo(Double(durationMinutes) * rng.nextDouble(in: 82...96), places: 0)
            altitudeGainMeter = roundTo(rng.nextDouble(in: 15...65), places: 0)

        default: // 233 Sauna
            durationMinutes = rng.nextInt(in: 20...28)
            strainRange = 4.4...6.5
            avgHrRange = 104...120
            maxHrRange = 128...142
            zoneShares = [0.20, 0.48, 0.28, 0.04, 0.0, 0.0]
        }

        let durationMilli = durationMinutes * 60_000
        let end = start.addingTimeInterval(Double(durationMilli) / 1000.0)

        let z0 = Int((Double(durationMilli) * zoneShares[0]).rounded())
        let z2 = Int((Double(durationMilli) * zoneShares[2]).rounded())
        let z3 = Int((Double(durationMilli) * zoneShares[3]).rounded())
        let z4 = Int((Double(durationMilli) * zoneShares[4]).rounded())
        let z5 = Int((Double(durationMilli) * zoneShares[5]).rounded())
        let z1 = max(0, durationMilli - (z0 + z2 + z3 + z4 + z5))

        let zones = WhoopZoneDurations(
            zoneZeroMilli: z0,
            zoneOneMilli: z1,
            zoneTwoMilli: z2,
            zoneThreeMilli: z3,
            zoneFourMilli: z4,
            zoneFiveMilli: z5
        )

        let avgHR = rng.nextInt(in: avgHrRange)
        let maxHR = min(maxUserHR, max(avgHR + 16, rng.nextInt(in: maxHrRange)))
        let strain = roundTo(rng.nextDouble(in: strainRange), places: 1)
        let kjPerMin = Double(max(60, avgHR - 55)) * 0.46
        let kilojoules = roundTo(Double(durationMinutes) * kjPerMin, places: 1)
        let sportMeta = WhoopSports.meta(for: sportId)

        return WhoopWorkout(
            id: id,
            userId: userId,
            createdAt: formatISO(end),
            updatedAt: formatISO(end),
            start: formatISO(start),
            end: formatISO(end),
            timezoneOffset: timezoneOffset,
            sportId: sportId,
            sportName: sportMeta.name,
            scoreState: .scored,
            score: WhoopWorkoutScore(
                strain: strain,
                averageHeartRate: avgHR,
                maxHeartRate: maxHR,
                kilojoules: kilojoules,
                percentRecorded: roundTo(rng.nextDouble(in: 98.8...100.0), places: 1),
                distanceMeter: distanceMeter,
                altitudeGainMeter: altitudeGainMeter,
                altitudeChangeMeter: altitudeGainMeter != nil ? 0.0 : nil,
                zoneDurations: zones
            )
        )
    }

    private static func computeCycleStrain(
        scenario: SyntheticScenario,
        workouts: [WhoopWorkout],
        rng: inout SplitMix64
    ) -> Double {
        let workoutStrains = workouts.compactMap { $0.score?.strain }
        if workoutStrains.isEmpty {
            let restStrain: Double
            switch scenario {
            case .recoveryWeek: restStrain = rng.nextDouble(in: 4.8...6.8)
            case .balanced: restStrain = rng.nextDouble(in: 5.5...7.8)
            case .peakTraining: restStrain = rng.nextDouble(in: 7.5...10.2)
            case .overreaching: restStrain = rng.nextDouble(in: 8.5...11.5)
            }
            return roundTo(restStrain, places: 1)
        }

        // Logarithmic WHOOP-like strain aggregation
        let maxS = workoutStrains.max() ?? 8.0
        let extraWorkoutsLoad = workoutStrains.dropFirst().reduce(0.0) { $0 + $1 * 0.14 }
        let dailyLivingAdd: Double
        switch scenario {
        case .peakTraining: dailyLivingAdd = rng.nextDouble(in: 1.4...2.4)
        case .overreaching: dailyLivingAdd = rng.nextDouble(in: 1.6...2.6)
        case .recoveryWeek: dailyLivingAdd = rng.nextDouble(in: 0.7...1.3)
        case .balanced: dailyLivingAdd = rng.nextDouble(in: 1.0...1.8)
        }

        var combined = maxS + extraWorkoutsLoad + dailyLivingAdd * (1.0 - maxS / 24.0)
        if scenario == .peakTraining && maxS >= 11.0 {
            combined = max(combined, rng.nextDouble(in: 15.1...18.9))
        } else if scenario == .overreaching && maxS >= 11.0 {
            combined = max(combined, rng.nextDouble(in: 15.4...19.3))
        }
        return roundTo(clamp(combined, min: maxS, max: 20.5), places: 1)
    }

    private static func syntheticJournalNote(
        scenario: SyntheticScenario,
        habits: [HabitKey: Bool],
        workouts: [WhoopWorkout],
        dayIndex: Int
    ) -> String {
        if habits[.alcohol] == true {
            return coreText("Soirée tardive, hydratation à surveiller demain.")
        }
        if habits[.sauna] == true && habits[.magnesium] == true {
            return coreText("Protocole récupération complet : sauna + magnésium avant le coucher.")
        }
        if scenario == .overreaching && dayIndex > 20 {
            return coreText("Jambes lourdes et fatigue nerveuse accumulée en fin de bloc.")
        }
        if scenario == .peakTraining, let first = workouts.first {
            let sport = WhoopSports.meta(for: first.sportId, fallbackName: first.sportName).localizedName.lowercased()
            return coreText("Bonne séance de \(sport), sensations solides malgré la charge.")
        }
        if scenario == .recoveryWeek && habits[.meditation] == true {
            return coreText("Journée calme orientée mobilité et cohérence cardiaque.")
        }
        return ""
    }

    // MARK: - Formatting & Math Utilities

    private static func formatLocalDate(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 2026, comps.month ?? 1, comps.day ?? 1)
    }

    private static func formatISO(_ date: Date) -> String {
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = utcCal.dateComponents([.year, .month, .day, .hour, .minute, .second, .nanosecond], from: date)
        let ms = (c.nanosecond ?? 0) / 1_000_000
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02d.%03dZ",
            c.year ?? 2026,
            c.month ?? 1,
            c.day ?? 1,
            c.hour ?? 0,
            c.minute ?? 0,
            c.second ?? 0,
            ms
        )
    }

    private static func parseISO(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = formatter.date(from: string) { return d }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func roundTo(_ value: Double, places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (value * factor).rounded() / factor
    }
}

import Foundation

// MARK: - On-Device Physiological Biometric Scoring Engine (WHOOP 4.0 BLE -> WhoopDataset)

public enum LocalBiometricScorer {

    // MARK: - 1. HRV rMSSD (Task Force 1996 / Malik / Kubios Artifact Rejection)

    /// Computes heart rate variability rMSSD (ms) from raw beat-to-beat RR intervals:
    /// 1. Keeps physiologically plausible RR intervals within `300...2000` ms (30–200 bpm).
    /// 2. Rejects ectopic/artifact beat transitions where `|RR[i] - RR[i-1]| > 0.20 * RR[i-1]`.
    /// 3. Requires at least 10 valid normal-to-normal (NN) successive differences.
    public static func computeRMSSD(rrIntervalsMs: [Int]) -> Double? {
        let plausible = rrIntervalsMs.filter { (300...2_000).contains($0) }
        guard plausible.count >= 11 else { return nil }

        var validSquaredDiffs: [Double] = []
        validSquaredDiffs.reserveCapacity(plausible.count - 1)

        for i in 1..<plausible.count {
            let prev = Double(plausible[i - 1])
            let curr = Double(plausible[i])
            let diff = curr - prev
            if abs(diff) <= 0.20 * prev {
                validSquaredDiffs.append(diff * diff)
            }
        }

        guard validSquaredDiffs.count >= 10 else { return nil }
        let meanSq = validSquaredDiffs.reduce(0.0, +) / Double(validSquaredDiffs.count)
        let rmssd = meanSq.squareRoot()
        return rmssd.isFinite ? rmssd : nil
    }

    // MARK: - 2. Cardiovascular Strain & HR Zones (Edwards / Banister -> WHOOP 0–21 Scale)

    /// Computes HR zone durations, metabolic kilojoules, and logarithmic WHOOP Cardiovascular Strain (`0.0...21.0`).
    /// Zones relative to `maxHeartRate`:
    /// - Z0: `< 50%`
    /// - Z1: `50% – <60%`
    /// - Z2: `60% – <70%`
    /// - Z3: `70% – <80%`
    /// - Z4: `80% – <90%`
    /// - Z5: `>= 90%`
    public static func computeStrain(
        heartRates: [Int],
        maxHeartRate: Int,
        sampleIntervalSeconds: Double = 1.0
    ) -> (strain: Double, zones: WhoopZoneDurations, kilojoules: Double) {
        let validHRs = heartRates.filter { $0 > 0 && $0 <= 260 }
        let dtSec = (sampleIntervalSeconds.isFinite && sampleIntervalSeconds > 0) ? sampleIntervalSeconds : 1.0

        guard !validHRs.isEmpty else {
            return (
                strain: 0.0,
                zones: WhoopZoneDurations(
                    zoneZeroMilli: 0,
                    zoneOneMilli: 0,
                    zoneTwoMilli: 0,
                    zoneThreeMilli: 0,
                    zoneFourMilli: 0,
                    zoneFiveMilli: 0
                ),
                kilojoules: 0.0
            )
        }

        let maxHR = Double(max(120, maxHeartRate))
        let dtMin = dtSec / 60.0

        var z0Sec = 0.0
        var z1Sec = 0.0
        var z2Sec = 0.0
        var z3Sec = 0.0
        var z4Sec = 0.0
        var z5Sec = 0.0

        var impulseLoad = 0.0
        var totalKilojoules = 0.0

        for hr in validHRs {
            let pct = Double(hr) / maxHR

            if pct < 0.50 {
                z0Sec += dtSec
            } else if pct < 0.60 {
                z1Sec += dtSec
            } else if pct < 0.70 {
                z2Sec += dtSec
            } else if pct < 0.80 {
                z3Sec += dtSec
            } else if pct < 0.90 {
                z4Sec += dtSec
            } else {
                z5Sec += dtSec
            }

            impulseLoad += impulseWeightPerMinute(hrFraction: pct) * dtMin
            totalKilojoules += kilojoulesPerMinute(hrFraction: pct) * dtMin
        }

        let strain = mapImpulseToWhoopStrain(impulseLoad)
        let zones = WhoopZoneDurations(
            zoneZeroMilli: Int((z0Sec * 1_000.0).rounded()),
            zoneOneMilli: Int((z1Sec * 1_000.0).rounded()),
            zoneTwoMilli: Int((z2Sec * 1_000.0).rounded()),
            zoneThreeMilli: Int((z3Sec * 1_000.0).rounded()),
            zoneFourMilli: Int((z4Sec * 1_000.0).rounded()),
            zoneFiveMilli: Int((z5Sec * 1_000.0).rounded())
        )

        return (
            strain: strain,
            zones: zones,
            kilojoules: max(0.0, totalKilojoules.isFinite ? totalKilojoules : 0.0)
        )
    }

    // MARK: - 3. Multi-Day Raw BLE -> Complete WhoopDataset Reconstruction

    public static func buildDataset(
        from samples: [BleSensorSample],
        profile: WhoopProfile,
        bodyMeasurement: WhoopBodyMeasurement,
        referenceDate: Date = Date()
    ) -> WhoopDataset {
        let timeZone = TimeZone.current
        let timezoneOffset = formatTimezoneOffset(timeZone, at: referenceDate)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone

        // Filter out off-wrist or non-physiological samples & sort ascending with timestamp deduplication
        let cleaned = sanitizeAndSort(samples)
        guard !cleaned.isEmpty else {
            return WhoopDataset(
                source: .bluetooth,
                scenario: nil,
                generatedAt: formatISO(referenceDate, timeZone: timeZone),
                profile: profile,
                bodyMeasurement: bodyMeasurement,
                cycles: [],
                recoveries: [],
                sleeps: [],
                workouts: []
            )
        }

        let maxUserHR = max(120, bodyMeasurement.maxHeartRate)
        let typicalStepSec = estimateMedianStepSeconds(cleaned)

        // Enumerate local calendar dates spanned by the samples
        let firstDate = Date(timeIntervalSince1970: TimeInterval(cleaned.first!.timestamp))
        let lastDate = Date(timeIntervalSince1970: TimeInterval(cleaned.last!.timestamp))
        let firstDayStart = calendar.startOfDay(for: firstDate)
        let lastDayStart = calendar.startOfDay(for: lastDate)

        var dayStarts: [Date] = []
        var cursorDay = firstDayStart
        while cursorDay <= lastDayStart {
            dayStarts.append(cursorDay)
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursorDay) else { break }
            cursorDay = next
        }

        // Pass 1: Detect all primary nocturnal sleep windows (20:00 prior evening -> 12:00 noon) FIRST
        // so pre-midnight bedtime samples (e.g. 22:45..23:59) are claimed by their wake day's cycle
        // and never create a phantom daytime-only cycle on the prior evening.
        var detectedSleepByDayIndex: [Int: DetectedSleepResult] = [:]
        var consumedSleepRanges: [ClosedRange<Int64>] = []

        for (dayIdx, dayStart) in dayStarts.enumerated() {
            let dayStartUnix = Int64(dayStart.timeIntervalSince1970)
            let sleepWindowStartUnix = dayStartUnix - 4 * 3_600
            let sleepWindowEndUnix = dayStartUnix + 12 * 3_600

            let nocturnalCandidates = sliceSamples(
                cleaned,
                from: sleepWindowStartUnix,
                to: sleepWindowEndUnix
            ).filter { sample in
                !consumedSleepRanges.contains(where: { $0.contains(sample.timestamp) })
            }

            if let detected = detectPrimarySleep(
                in: nocturnalCandidates,
                dayStartUnix: dayStartUnix,
                maxUserHR: maxUserHR,
                typicalStepSec: typicalStepSec
            ) {
                detectedSleepByDayIndex[dayIdx] = detected
                consumedSleepRanges.append(detected.startUnix...detected.endUnix)
            }
        }

        var cycles: [WhoopCycle] = []
        var recoveries: [WhoopRecovery] = []
        var sleeps: [WhoopSleep] = []
        var workouts: [WhoopWorkout] = []

        // Rolling history for 21-day personalized ln(rMSSD) & RHR z-score calibration and sleep debt
        struct PriorAutonomicPoint {
            let lnRmssd: Double
            let rhr: Double
        }
        var autonomicHistory: [PriorAutonomicPoint] = []
        var rollingSleepDebtMilli = 0
        var previousCycleStrain = 8.0

        // Pass 2: Assemble chronological daily WHOOP cycles, sleeps, recoveries, and workouts
        for (dayIdx, dayStart) in dayStarts.enumerated() {
            let nextDayStart = calendar.date(byAdding: .day, value: 1, to: dayStart)
                ?? dayStart.addingTimeInterval(86_400)
            let dayStartUnix = Int64(dayStart.timeIntervalSince1970)
            let dayEndUnix = Int64(nextDayStart.timeIntervalSince1970)
            let dateStr = formatLocalDate(dayStart, calendar: calendar)
            let cycleId = cycleIdentifier(for: dayStart, calendar: calendar, fallbackIndex: dayIdx + 1)

            let detectedSleep = detectedSleepByDayIndex[dayIdx]
            var mainSleep: WhoopSleep?
            var sleepRangeUnix: ClosedRange<Int64>?

            if let detected = detectedSleep {
                sleepRangeUnix = detected.startUnix...detected.endUnix

                let baselineSleepMilli = 27_360_000 // 7h 36m physiological adult baseline
                let needFromStrainMilli = Int(max(0.0, (previousCycleStrain - 8.0) * 180_000.0))
                let sleepNeeded = WhoopSleepNeeded(
                    baselineMilli: baselineSleepMilli,
                    needFromSleepDebtMilli: rollingSleepDebtMilli,
                    needFromRecentStrainMilli: needFromStrainMilli,
                    needFromRecentNapMilli: 0
                )

                let totalAsleepMilli = detected.stageSummary.totalAsleepMilli
                let totalInBedMilli = max(1, detected.stageSummary.totalInBedTimeMilli)
                let sleepPerf = clamp(
                    (Double(totalAsleepMilli) / Double(max(1, sleepNeeded.totalNeededMilli))) * 100.0,
                    min: 10.0,
                    max: 100.0
                )
                let sleepEff = clamp(
                    (Double(totalAsleepMilli) / Double(totalInBedMilli)) * 100.0,
                    min: 40.0,
                    max: 100.0
                )

                let sleepStartDate = Date(timeIntervalSince1970: TimeInterval(detected.startUnix))
                let sleepEndDate = Date(timeIntervalSince1970: TimeInterval(detected.endUnix))
                let sleepId = "ble-sleep-\(dateStr)"

                let builtSleep = WhoopSleep(
                    id: sleepId,
                    cycleId: cycleId,
                    userId: profile.userId,
                    createdAt: formatISO(sleepEndDate, timeZone: timeZone),
                    updatedAt: formatISO(sleepEndDate, timeZone: timeZone),
                    start: formatISO(sleepStartDate, timeZone: timeZone),
                    end: formatISO(sleepEndDate, timeZone: timeZone),
                    timezoneOffset: timezoneOffset,
                    nap: false,
                    scoreState: .scored,
                    score: WhoopSleepScore(
                        stageSummary: detected.stageSummary,
                        sleepNeeded: sleepNeeded,
                        respiratoryRate: detected.respiratoryRate,
                        sleepPerformancePercentage: roundTo(sleepPerf, places: 0),
                        sleepConsistencyPercentage: nil,
                        sleepEfficiencyPercentage: roundTo(sleepEff, places: 1)
                    )
                )
                sleeps.append(builtSleep)
                mainSleep = builtSleep

                let shortfall = sleepNeeded.totalNeededMilli - totalAsleepMilli
                rollingSleepDebtMilli = Int(
                    clamp(
                        Double(rollingSleepDebtMilli) * 0.55 + Double(max(0, shortfall)) * 0.75,
                        min: 0.0,
                        max: 7_200_000.0
                    )
                )

                // 2. Overnight Recovery (Personalized 21-day rolling ln(rMSSD) + RHR z-score)
                let prior21 = Array(autonomicHistory.suffix(21))
                let isCalibrating = prior21.count < 4
                let lnToday = log(max(5.0, detected.rmssdMilli))

                let recoveryPct = computePersonalizedRecovery(
                    lnRmssdToday: lnToday,
                    rhrToday: detected.restingHeartRate,
                    sleepPerformancePct: sleepPerf,
                    priorHistory: prior21.map { ($0.lnRmssd, $0.rhr) }
                )

                autonomicHistory.append(
                    PriorAutonomicPoint(lnRmssd: lnToday, rhr: detected.restingHeartRate)
                )

                let recDate = sleepEndDate.addingTimeInterval(30)
                let builtRecovery = WhoopRecovery(
                    cycleId: cycleId,
                    sleepId: sleepId,
                    userId: profile.userId,
                    createdAt: formatISO(recDate, timeZone: timeZone),
                    updatedAt: formatISO(recDate, timeZone: timeZone),
                    scoreState: .scored,
                    score: WhoopRecoveryScore(
                        userCalibrating: isCalibrating,
                        recoveryScore: recoveryPct,
                        restingHeartRate: roundTo(detected.restingHeartRate, places: 0),
                        hrvRmssdMilli: roundTo(detected.rmssdMilli, places: 1),
                        spo2Percentage: detected.spo2Percentage,
                        skinTempCelsius: detected.skinTempCelsius
                    )
                )
                recoveries.append(builtRecovery)
            }

            // 3. Calendar-Day Waking Samples & Sustained Workout Detection
            let calendarDaySamples = sliceSamples(cleaned, from: dayStartUnix, to: dayEndUnix - 1)
            let wakingDaySamples = calendarDaySamples.filter { sample in
                !consumedSleepRanges.contains(where: { $0.contains(sample.timestamp) })
            }

            // Skip calendar days whose only samples were pre-midnight sleep belonging to tomorrow's cycle
            if mainSleep == nil && wakingDaySamples.isEmpty {
                continue
            }

            // Sparse daytime-only fallback recovery if athlete streamed resting RR data without overnight sleep
            if mainSleep == nil, !wakingDaySamples.isEmpty {
                let restingSamples = wakingDaySamples.filter {
                    Double($0.heartRate) <= Double(maxUserHR) * 0.55
                }
                let restingRRs = restingSamples.flatMap(\.rrIntervalsMs)
                if restingSamples.count >= 10, let daytimeRmssd = computeRMSSD(rrIntervalsMs: restingRRs) {
                    let sortedHRs = restingSamples.map { Double($0.heartRate) }.sorted()
                    let p05Idx = max(0, min(sortedHRs.count - 1, Int(Double(sortedHRs.count) * 0.05)))
                    let rhrEst = sortedHRs[p05Idx]
                    let lnToday = log(max(5.0, daytimeRmssd))
                    let prior21 = Array(autonomicHistory.suffix(21))
                    let recPct = computePersonalizedRecovery(
                        lnRmssdToday: lnToday,
                        rhrToday: rhrEst,
                        sleepPerformancePct: 85.0,
                        priorHistory: prior21.map { ($0.lnRmssd, $0.rhr) }
                    )
                    autonomicHistory.append(PriorAutonomicPoint(lnRmssd: lnToday, rhr: rhrEst))

                    let recTimestamp = Date(timeIntervalSince1970: TimeInterval(restingSamples.last!.timestamp))
                    recoveries.append(
                        WhoopRecovery(
                            cycleId: cycleId,
                            sleepId: "ble-rest-\(dateStr)",
                            userId: profile.userId,
                            createdAt: formatISO(recTimestamp, timeZone: timeZone),
                            updatedAt: formatISO(recTimestamp, timeZone: timeZone),
                            scoreState: .scored,
                            score: WhoopRecoveryScore(
                                userCalibrating: true,
                                recoveryScore: recPct,
                                restingHeartRate: roundTo(rhrEst, places: 0),
                                hrvRmssdMilli: roundTo(daytimeRmssd, places: 1),
                                spo2Percentage: estimateSpo2(from: restingSamples),
                                skinTempCelsius: estimateSkinTemp(from: restingSamples)
                            )
                        )
                    )
                }
            }

            // 4. Sustained Workout Bouts (HR >= 62% HRmax for >= 10 minutes)
            let dayWorkouts = detectWorkouts(
                in: wakingDaySamples,
                dateStr: dateStr,
                userId: profile.userId,
                maxUserHR: maxUserHR,
                typicalStepSec: typicalStepSec,
                timeZone: timeZone,
                timezoneOffset: timezoneOffset
            )
            workouts.append(contentsOf: dayWorkouts)

            // 5. Daily Physiological Cycle & Cycle Score
            let cycleSamples: [BleSensorSample]
            if let sleepRange = sleepRangeUnix {
                let sleepSlice = sliceSamples(cleaned, from: sleepRange.lowerBound, to: sleepRange.upperBound)
                cycleSamples = sleepSlice + wakingDaySamples
            } else {
                cycleSamples = calendarDaySamples
            }

            let cycleScore = buildCycleScore(
                cycleSamples: cycleSamples,
                wakingSamples: wakingDaySamples,
                dayWorkouts: dayWorkouts,
                maxUserHR: maxUserHR,
                weightKg: bodyMeasurement.weightKilogram,
                typicalStepSec: typicalStepSec
            )
            previousCycleStrain = cycleScore.strain

            // Anchor cycle start to sleep onset when nocturnal sleep exists; otherwise anchor to start of local day
            // so evening-only sparse workouts stay mapped to their exact local calendar date.
            let cycleStartDate: Date
            if let sleepRange = sleepRangeUnix {
                cycleStartDate = Date(timeIntervalSince1970: TimeInterval(sleepRange.lowerBound))
            } else {
                cycleStartDate = dayStart
            }

            let isLastDay = (dayIdx == dayStarts.count - 1)
            let lastSampleUnix = cycleSamples.last?.timestamp ?? dayStartUnix
            let lastSampleDate = Date(timeIntervalSince1970: TimeInterval(lastSampleUnix))
            let cycleEndStr: String? = isLastDay ? nil : formatISO(nextDayStart, timeZone: timeZone)
            let updatedStr = formatISO(max(cycleStartDate, lastSampleDate), timeZone: timeZone)

            cycles.append(
                WhoopCycle(
                    id: cycleId,
                    userId: profile.userId,
                    createdAt: formatISO(cycleStartDate, timeZone: timeZone),
                    updatedAt: updatedStr,
                    start: formatISO(cycleStartDate, timeZone: timeZone),
                    end: cycleEndStr,
                    timezoneOffset: timezoneOffset,
                    scoreState: .scored,
                    score: cycleScore
                )
            )
        }

        return WhoopDataset(
            source: .bluetooth,
            scenario: nil,
            generatedAt: formatISO(referenceDate, timeZone: timeZone),
            profile: profile,
            bodyMeasurement: bodyMeasurement,
            cycles: cycles,
            recoveries: recoveries,
            sleeps: sleeps,
            workouts: workouts
        )
    }

    // MARK: - Sleep Detection & Staging Internals

    private struct DetectedSleepResult {
        let startUnix: Int64
        let endUnix: Int64
        let stageSummary: WhoopSleepStageSummary
        let restingHeartRate: Double
        let rmssdMilli: Double
        let respiratoryRate: Double
        let spo2Percentage: Double?
        let skinTempCelsius: Double?
    }

    private struct SleepEpoch {
        let startUnix: Int64
        let endUnix: Int64
        let durationSec: Double
        let meanHR: Double
        let movementIndex: Double
        let samples: [BleSensorSample]
        let isQuiescent: Bool
    }

    private static func detectPrimarySleep(
        in candidates: [BleSensorSample],
        dayStartUnix: Int64,
        maxUserHR: Int,
        typicalStepSec: Double
    ) -> DetectedSleepResult? {
        guard candidates.count >= 12 else { return nil }

        let sortedHRs = candidates.map { Double($0.heartRate) }.sorted()
        let p20HR = percentile(sortedHRs, p: 0.20)
        let sleepHRThreshold = min(Double(maxUserHR) * 0.58, max(66.0, p20HR + 16.0))

        // Group nocturnal samples into 5-minute (300 s) epochs
        let epochSpan: Int64 = 300
        let firstBucket = (candidates.first!.timestamp / epochSpan) * epochSpan
        let lastBucket = (candidates.last!.timestamp / epochSpan) * epochSpan

        var buckets: [Int64: [BleSensorSample]] = [:]
        for sample in candidates {
            let key = (sample.timestamp / epochSpan) * epochSpan
            buckets[key, default: []].append(sample)
        }

        var epochs: [SleepEpoch] = []
        var bucketUnix = firstBucket
        while bucketUnix <= lastBucket {
            if let slice = buckets[bucketUnix], !slice.isEmpty {
                let meanHR = slice.reduce(0.0) { $0 + Double($1.heartRate) } / Double(slice.count)
                let movement = computeMovementIndex(slice)
                let spanSec = max(
                    typicalStepSec,
                    min(
                        Double(epochSpan),
                        Double(slice.last!.timestamp - slice.first!.timestamp) + typicalStepSec
                    )
                )
                let quiescent = (meanHR <= sleepHRThreshold) && (movement < 0.16)
                epochs.append(
                    SleepEpoch(
                        startUnix: slice.first!.timestamp,
                        endUnix: slice.last!.timestamp,
                        durationSec: spanSec,
                        meanHR: meanHR,
                        movementIndex: movement,
                        samples: slice,
                        isQuiescent: quiescent
                    )
                )
            }
            bucketUnix += epochSpan
        }

        guard !epochs.isEmpty else { return nil }

        // Bridge brief nocturnal awakenings up to 25 minutes (1_500 s) between quiescent sleep blocks
        var bestRange: ClosedRange<Int>?
        var bestQuiescentDuration = 0.0

        var i = 0
        while i < epochs.count {
            guard epochs[i].isQuiescent else {
                i += 1
                continue
            }
            var lastQuiescentIdx = i
            var quiescentSec = epochs[i].durationSec
            var j = i + 1
            while j < epochs.count {
                let gapFromLastQuiescent = epochs[j].startUnix - epochs[lastQuiescentIdx].endUnix
                if gapFromLastQuiescent > 1_800 {
                    break
                }
                if epochs[j].isQuiescent {
                    quiescentSec += epochs[j].durationSec
                    lastQuiescentIdx = j
                }
                j += 1
            }

            if quiescentSec > bestQuiescentDuration {
                bestQuiescentDuration = quiescentSec
                bestRange = i...lastQuiescentIdx
            }
            i = lastQuiescentIdx + 1
        }

        guard let range = bestRange else { return nil }
        let sleepEpochs = Array(epochs[range])
        guard let firstEpoch = sleepEpochs.first, let lastEpoch = sleepEpochs.last else { return nil }

        let startUnix = firstEpoch.startUnix
        let endUnix = max(startUnix + Int64(typicalStepSec.rounded()), lastEpoch.endUnix + Int64(typicalStepSec.rounded()))
        let wallDurationSec = Double(endUnix - startUnix)

        // Require >= 90 min of quiescent sleep, and if completely before midnight require >= 3 hours
        guard bestQuiescentDuration >= 5_400, wallDurationSec >= 5_400 else { return nil }
        if endUnix < dayStartUnix && bestQuiescentDuration < 10_800 {
            return nil
        }

        // Overnight RHR: lowest / 5th percentile of 5-minute quiescent epoch mean HRs
        let quiescentEpochHRs = sleepEpochs.filter(\.isQuiescent).map(\.meanHR).sorted()
        let rhr = percentile(quiescentEpochHRs, p: 0.05)
        let nadirHR = quiescentEpochHRs.first ?? rhr

        // Overnight rMSSD across quiescent sleep samples
        let sleepSamples = sleepEpochs.flatMap(\.samples)
        let quiescentSamples = sleepEpochs.filter(\.isQuiescent).flatMap(\.samples)
        let allRRs = quiescentSamples.flatMap(\.rrIntervalsMs)
        let rmssd = computeRMSSD(rrIntervalsMs: allRRs)
            ?? clamp(112.0 - 1.05 * rhr, min: 22.0, max: 96.0)

        // Sleep staging across epochs (Awake, SWS, REM, Light)
        var awakeSec = 0.0
        var swsSec = 0.0
        var remSec = 0.0
        var lightSec = 0.0
        var disturbances = 0
        var wasAwake = false

        let totalEpochSec = max(1.0, sleepEpochs.reduce(0.0) { $0 + $1.durationSec })
        var elapsedSec = 0.0

        for ep in sleepEpochs {
            let progress = elapsedSec / totalEpochSec
            let ultradianPhase = (elapsedSec.truncatingRemainder(dividingBy: 5_400.0)) / 5_400.0
            elapsedSec += ep.durationSec

            let hrAboveNadir = ep.meanHR - nadirHR
            let isAwakeEpoch = !ep.isQuiescent || ep.movementIndex >= 0.09 || hrAboveNadir > 13.5

            if isAwakeEpoch {
                awakeSec += ep.durationSec
                if !wasAwake {
                    disturbances += 1
                }
                wasAwake = true
                continue
            }
            wasAwake = false

            let epRmssd = computeRMSSD(rrIntervalsMs: ep.samples.flatMap(\.rrIntervalsMs))
            let highParasympathetic = (epRmssd ?? rmssd) >= rmssd * 1.03

            // SWS: low HR near nadir, deep stillness, concentrated in earlier cycles & first half of 90-min cycle
            let swsEligible = hrAboveNadir <= 4.2
                && ep.movementIndex < 0.03
                && ((progress < 0.62 && ultradianPhase < 0.42) || (hrAboveNadir <= 1.8 && ultradianPhase < 0.30))

            // REM: muscle atonia (low movement) with autonomic fluctuation in latter phase of 90-min ultradian cycle
            let remEligible = ep.movementIndex < 0.04
                && ((ultradianPhase >= 0.62 && progress >= 0.18) || (highParasympathetic && hrAboveNadir >= 3.2 && ultradianPhase >= 0.50))

            if swsEligible {
                swsSec += ep.durationSec
            } else if remEligible {
                remSec += ep.durationSec
            } else {
                lightSec += ep.durationSec
            }
        }

        let recordedSec = awakeSec + swsSec + remSec + lightSec
        let noDataSec = max(0.0, wallDurationSec - recordedSec)
        let asleepSec = swsSec + remSec + lightSec
        guard asleepSec >= 3_600 else { return nil }

        let totalInBedMilli = Int((wallDurationSec * 1_000.0).rounded())
        let awakeMilli = Int((awakeSec * 1_000.0).rounded())
        let noDataMilli = max(0, Int((noDataSec * 1_000.0).rounded()))
        let swsMilli = Int((swsSec * 1_000.0).rounded())
        let remMilli = Int((remSec * 1_000.0).rounded())
        let lightMilli = max(0, totalInBedMilli - awakeMilli - noDataMilli - swsMilli - remMilli)

        let cycleCount = max(1, min(8, Int((asleepSec / 5_400.0).rounded())))

        let stageSummary = WhoopSleepStageSummary(
            totalInBedTimeMilli: totalInBedMilli,
            totalAwakeTimeMilli: awakeMilli,
            totalNoDataTimeMilli: noDataMilli,
            totalLightSleepTimeMilli: lightMilli,
            totalSlowWaveSleepTimeMilli: swsMilli,
            totalRemSleepTimeMilli: remMilli,
            sleepCycleCount: cycleCount,
            disturbanceCount: disturbances
        )

        let respRate = estimateRespiratoryRate(from: quiescentSamples, fallbackRhr: rhr)
        let spo2 = estimateSpo2(from: sleepSamples)
        let skinTemp = estimateSkinTemp(from: sleepSamples)

        return DetectedSleepResult(
            startUnix: startUnix,
            endUnix: endUnix,
            stageSummary: stageSummary,
            restingHeartRate: rhr,
            rmssdMilli: rmssd,
            respiratoryRate: respRate,
            spo2Percentage: spo2,
            skinTempCelsius: skinTemp
        )
    }

    // MARK: - Personalized Rolling 21-Day Recovery Scoring

    private static func computePersonalizedRecovery(
        lnRmssdToday: Double,
        rhrToday: Double,
        sleepPerformancePct: Double,
        priorHistory: [(lnRmssd: Double, rhr: Double)]
    ) -> Double {
        let lnMean: Double
        let lnSD: Double
        let rhrMean: Double
        let rhrSD: Double

        if priorHistory.count >= 3 {
            let lnVals = priorHistory.map(\.lnRmssd)
            let rhrVals = priorHistory.map(\.rhr)
            lnMean = mean(lnVals)
            lnSD = max(0.08, standardDeviation(lnVals))
            rhrMean = mean(rhrVals)
            rhrSD = max(1.5, standardDeviation(rhrVals))
        } else {
            // Early calibration window (<3 prior days): blend available history with physiological adult athletic prior
            let priorLn = [log(65.0)] + priorHistory.map(\.lnRmssd)
            let priorRhr = [56.0] + priorHistory.map(\.rhr)
            lnMean = mean(priorLn)
            lnSD = 0.24
            rhrMean = mean(priorRhr)
            rhrSD = 4.0
        }

        let zHrv = (lnRmssdToday - lnMean) / lnSD
        let zRhr = (rhrMean - rhrToday) / rhrSD
        let zAutonomic = 0.65 * zHrv + 0.35 * zRhr

        // Smooth logistic mapping onto 0..100% centered so baseline ANS + solid sleep lands at ~67-70% (Green threshold)
        let autonomicBase = 100.0 / (1.0 + exp(-0.85 * (zAutonomic + 0.65)))
        let sleepAdjustment = clamp((sleepPerformancePct - 85.0) * 0.25, min: -12.0, max: 5.0)
        let raw = autonomicBase + sleepAdjustment
        let clamped = clamp(raw.isFinite ? raw : 55.0, min: 1.0, max: 99.0)
        return roundTo(clamped, places: 0)
    }

    // MARK: - Sustained Workout Detection (HR >= 62% HRmax for >= 10 min)

    private static func detectWorkouts(
        in samples: [BleSensorSample],
        dateStr: String,
        userId: Int,
        maxUserHR: Int,
        typicalStepSec: Double,
        timeZone: TimeZone,
        timezoneOffset: String
    ) -> [WhoopWorkout] {
        guard samples.count >= 2 else { return [] }
        let thresholdHR = Double(maxUserHR) * 0.62
        let minBoutSeconds = 600.0 // 10 minutes
        let maxRecoveryDipSeconds: Int64 = 120
        let maxStreamGapSeconds: Int64 = 300

        var bouts: [[BleSensorSample]] = []
        var idx = 0

        while idx < samples.count {
            guard Double(samples[idx].heartRate) >= thresholdHR else {
                idx += 1
                continue
            }

            var endIdx = idx
            var lastAboveIdx = idx
            var cursor = idx + 1

            while cursor < samples.count {
                let gap = samples[cursor].timestamp - samples[cursor - 1].timestamp
                if gap > maxStreamGapSeconds {
                    break
                }

                if Double(samples[cursor].heartRate) >= thresholdHR {
                    lastAboveIdx = cursor
                    endIdx = cursor
                    cursor += 1
                } else {
                    let dipElapsed = samples[cursor].timestamp - samples[lastAboveIdx].timestamp
                    if dipElapsed <= maxRecoveryDipSeconds {
                        endIdx = cursor
                        cursor += 1
                    } else {
                        break
                    }
                }
            }

            let boutSlice = Array(samples[idx...lastAboveIdx])
            if let first = boutSlice.first, let last = boutSlice.last {
                let step = min(120.0, max(1.0, typicalStepSec))
                let wallDurationSec = Double(last.timestamp - first.timestamp) + step
                if wallDurationSec >= minBoutSeconds {
                    bouts.append(boutSlice)
                }
            }

            idx = max(endIdx + 1, lastAboveIdx + 1)
        }

        var detectedWorkouts: [WhoopWorkout] = []
        for (wIdx, bout) in bouts.enumerated() {
            guard let first = bout.first, let last = bout.last else { continue }
            let step = min(120.0, max(1.0, typicalStepSec))
            let durationSec = max(minBoutSeconds, Double(last.timestamp - first.timestamp) + step)
            let effectiveInterval = durationSec / Double(max(1, bout.count))

            let hrs = bout.map(\.heartRate)
            let strainResult = computeStrain(
                heartRates: hrs,
                maxHeartRate: maxUserHR,
                sampleIntervalSeconds: effectiveInterval
            )

            let avgHR = Int((Double(hrs.reduce(0, +)) / Double(hrs.count)).rounded())
            let peakHR = hrs.max() ?? avgHR
            let recordedSec = Double(bout.count) * min(effectiveInterval, step * 1.5)
            let pctRecorded = roundTo(clamp((recordedSec / durationSec) * 100.0, min: 50.0, max: 100.0), places: 1)

            let movement = computeMovementIndex(bout)
            let sportId: Int
            let sportName: String
            if movement >= 0.25 {
                sportId = 0
                sportName = "Running"
            } else if Double(avgHR) >= Double(maxUserHR) * 0.80 {
                sportId = 96
                sportName = "HIIT"
            } else {
                sportId = -1
                sportName = "Activity"
            }

            let startDate = Date(timeIntervalSince1970: TimeInterval(first.timestamp))
            let endDate = Date(timeIntervalSince1970: TimeInterval(last.timestamp) + step)

            let score = WhoopWorkoutScore(
                strain: roundTo(strainResult.strain, places: 1),
                averageHeartRate: avgHR,
                maxHeartRate: peakHR,
                kilojoules: roundTo(strainResult.kilojoules, places: 1),
                percentRecorded: pctRecorded,
                zoneDurations: strainResult.zones
            )

            detectedWorkouts.append(
                WhoopWorkout(
                    id: "ble-workout-\(dateStr)-\(wIdx + 1)",
                    userId: userId,
                    createdAt: formatISO(endDate, timeZone: timeZone),
                    updatedAt: formatISO(endDate, timeZone: timeZone),
                    start: formatISO(startDate, timeZone: timeZone),
                    end: formatISO(endDate, timeZone: timeZone),
                    timezoneOffset: timezoneOffset,
                    sportId: sportId,
                    sportName: sportName,
                    scoreState: .scored,
                    score: score
                )
            )
        }

        return detectedWorkouts
    }

    // MARK: - Daily Cycle Score Construction

    private static func buildCycleScore(
        cycleSamples: [BleSensorSample],
        wakingSamples: [BleSensorSample],
        dayWorkouts: [WhoopWorkout],
        maxUserHR: Int,
        weightKg: Double,
        typicalStepSec: Double
    ) -> WhoopCycleScore {
        guard !cycleSamples.isEmpty else {
            return WhoopCycleScore(strain: 0.0, kilojoules: 0.0, averageHeartRate: 60, maxHeartRate: 60)
        }

        let maxHR = Double(max(120, maxUserHR))
        let defaultStep = min(180.0, max(1.0, typicalStepSec))

        var totalImpulse = 0.0
        var activeKj = 0.0
        var activeDurationSec = 0.0
        var weightedHRSum = 0.0
        var totalWeightSec = 0.0
        var peakHR = 0

        for i in 0..<cycleSamples.count {
            let s = cycleSamples[i]
            let dtSec: Double
            if i + 1 < cycleSamples.count {
                let rawGap = Double(cycleSamples[i + 1].timestamp - s.timestamp)
                dtSec = (rawGap > 0 && rawGap <= 300.0) ? rawGap : defaultStep
            } else {
                dtSec = defaultStep
            }

            let pct = Double(s.heartRate) / maxHR
            let dtMin = dtSec / 60.0
            totalImpulse += impulseWeightPerMinute(hrFraction: pct) * dtMin
            activeKj += kilojoulesPerMinute(hrFraction: pct) * dtMin
            activeDurationSec += dtSec
            weightedHRSum += Double(s.heartRate) * dtSec
            totalWeightSec += dtSec
            if s.heartRate > peakHR {
                peakHR = s.heartRate
            }
        }

        var strain = roundTo(mapImpulseToWhoopStrain(totalImpulse), places: 1)
        if let maxWorkoutStrain = dayWorkouts.compactMap({ $0.score?.strain }).max() {
            strain = max(strain, maxWorkoutStrain)
        }

        // Supplement unrecorded portion of the 24h cycle with resting BMR (~4.3 kJ/kg/hour) only if partially recorded
        let hasWeight = weightKg.isFinite && weightKg > 25.0
        let basalPerSec = (weightKg * 100.0) / 86_400.0 // ~7,500 kJ/day for 75 kg
        let unrecordedSec = max(0.0, min(86_400.0 - activeDurationSec, activeDurationSec > 3_600 ? (86_400.0 - activeDurationSec) : 0.0))
        // Calories depend on the weight: without one there are none.
        let totalKj = hasWeight ? roundTo(max(activeKj, activeKj + unrecordedSec * basalPerSec), places: 1) : 0

        let avgHR = totalWeightSec > 0
            ? Int((weightedHRSum / totalWeightSec).rounded())
            : cycleSamples[0].heartRate
        let maxObservedHR = max(peakHR, dayWorkouts.compactMap({ $0.score?.maxHeartRate }).max() ?? peakHR)

        return WhoopCycleScore(
            strain: clamp(strain, min: 0.0, max: 21.0),
            kilojoules: max(0.0, totalKj),
            averageHeartRate: max(30, avgHR),
            maxHeartRate: max(avgHR, maxObservedHR)
        )
    }

    // MARK: - Biometric Raw Sensor Calibrations & Impulse Physics

    private static func impulseWeightPerMinute(hrFraction pct: Double) -> Double {
        guard pct.isFinite, pct > 0.45 else { return 0.0 }
        if pct < 0.50 {
            return ((pct - 0.45) / 0.05) * 0.25
        } else if pct < 0.60 {
            return 0.25 + ((pct - 0.50) / 0.10) * 0.90
        } else if pct < 0.70 {
            return 1.15 + ((pct - 0.60) / 0.10) * 1.25
        } else if pct < 0.80 {
            return 2.40 + ((pct - 0.70) / 0.10) * 1.80
        } else if pct < 0.90 {
            return 4.20 + ((pct - 0.80) / 0.10) * 3.00
        } else {
            let excess = min(0.15, pct - 0.90)
            return 7.20 + (excess / 0.10) * 4.80
        }
    }

    private static func mapImpulseToWhoopStrain(_ impulseLoad: Double) -> Double {
        guard impulseLoad.isFinite, impulseLoad > 0 else { return 0.0 }
        let raw = 5.15 * log(1.0 + impulseLoad / 14.0)
        return clamp(raw, min: 0.0, max: 21.0)
    }

    private static func kilojoulesPerMinute(hrFraction pct: Double) -> Double {
        guard pct.isFinite, pct > 0 else { return 0.0 }
        if pct < 0.50 {
            return 5.2 + max(0.0, pct - 0.30) * 25.0
        }
        let norm = min(1.2, (pct - 0.50) / 0.50)
        return 10.2 + pow(norm, 1.25) * 62.0
    }

    private static func computeMovementIndex(_ samples: [BleSensorSample]) -> Double {
        let accels = samples.compactMap(\.accelMagnitudeG).filter(\.isFinite)
        guard !accels.isEmpty else { return 0.0 }
        let sd = standardDeviation(accels)
        let meanDeviationFrom1G = accels.reduce(0.0) { $0 + abs($1 - 1.0) } / Double(accels.count)
        return max(sd, meanDeviationFrom1G * 0.65)
    }

    private static func estimateRespiratoryRate(from samples: [BleSensorSample], fallbackRhr: Double) -> Double {
        let raws = samples.compactMap(\.respirationRaw).filter { $0 > 0 }
        if !raws.isEmpty {
            let avgRaw = Double(raws.reduce(0, +)) / Double(raws.count)
            let scaled: Double
            if (100.0...250.0).contains(avgRaw) {
                scaled = avgRaw / 10.0
            } else if (1_000.0...2_500.0).contains(avgRaw) {
                scaled = avgRaw / 100.0
            } else if (10.0...25.0).contains(avgRaw) {
                scaled = avgRaw
            } else {
                scaled = 13.8 + (fallbackRhr - 50.0) * 0.08
            }
            return roundTo(clamp(scaled, min: 11.0, max: 22.0), places: 1)
        }
        return roundTo(clamp(13.8 + (fallbackRhr - 50.0) * 0.08, min: 11.5, max: 20.0), places: 1)
    }

    private static func estimateSpo2(from samples: [BleSensorSample]) -> Double? {
        var ratios: [Double] = []
        for s in samples {
            if let red = s.spo2RawRed, let ir = s.spo2RawIr, red > 0, ir > 0 {
                let ratio = Double(red) / Double(ir)
                if ratio.isFinite && ratio > 0.2 && ratio < 2.5 {
                    ratios.append(ratio)
                }
            }
        }
        guard !ratios.isEmpty else { return nil }
        let avgR = mean(ratios)
        let spo2 = clamp(110.0 - 13.0 * avgR, min: 91.0, max: 100.0)
        return roundTo(spo2, places: 1)
    }

    private static func estimateSkinTemp(from samples: [BleSensorSample]) -> Double? {
        let raws = samples.compactMap(\.skinTempRaw).filter { $0 > 0 }
        guard !raws.isEmpty else { return nil }
        let avgRaw = Double(raws.reduce(0, +)) / Double(raws.count)
        let celsius: Double
        if (3_000.0...3_800.0).contains(avgRaw) {
            celsius = avgRaw / 100.0
        } else if (300.0...380.0).contains(avgRaw) {
            celsius = avgRaw / 10.0
        } else {
            celsius = 33.4 + (avgRaw - 20_000.0) * 0.0001
        }
        return roundTo(clamp(celsius, min: 31.0, max: 37.5), places: 2)
    }

    // MARK: - Array, Math & Date Utilities

    private static func sanitizeAndSort(_ samples: [BleSensorSample]) -> [BleSensorSample] {
        var byTimestamp: [Int64: BleSensorSample] = [:]
        byTimestamp.reserveCapacity(samples.count)

        for s in samples {
            guard s.timestamp > 0, s.skinContact, (25...250).contains(s.heartRate) else {
                continue
            }
            if let existing = byTimestamp[s.timestamp] {
                if s.source == .historical || (existing.rrIntervalsMs.isEmpty && !s.rrIntervalsMs.isEmpty) {
                    byTimestamp[s.timestamp] = s
                }
            } else {
                byTimestamp[s.timestamp] = s
            }
        }

        return byTimestamp.values.sorted { $0.timestamp < $1.timestamp }
    }

    private static func estimateMedianStepSeconds(_ sorted: [BleSensorSample]) -> Double {
        guard sorted.count >= 2 else { return 1.0 }
        var steps: [Double] = []
        let limit = min(sorted.count - 1, 500)
        steps.reserveCapacity(limit)

        for i in 0..<limit {
            let diff = Double(sorted[i + 1].timestamp - sorted[i].timestamp)
            if diff > 0 && diff <= 300.0 {
                steps.append(diff)
            }
        }
        guard !steps.isEmpty else { return 1.0 }
        steps.sort()
        return steps[steps.count / 2]
    }

    private static func sliceSamples(
        _ sorted: [BleSensorSample],
        from minUnix: Int64,
        to maxUnix: Int64
    ) -> [BleSensorSample] {
        guard minUnix <= maxUnix, !sorted.isEmpty else { return [] }
        // Binary search lower bound
        var lo = 0
        var hi = sorted.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid].timestamp < minUnix {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var out: [BleSensorSample] = []
        var idx = lo
        while idx < sorted.count && sorted[idx].timestamp <= maxUnix {
            out.append(sorted[idx])
            idx += 1
        }
        return out
    }

    private static func cycleIdentifier(for dayStart: Date, calendar: Calendar, fallbackIndex: Int) -> Int {
        let comps = calendar.dateComponents([.year, .month, .day], from: dayStart)
        if let y = comps.year, let m = comps.month, let d = comps.day {
            return y * 10_000 + m * 100 + d
        }
        return 4_000_000 + fallbackIndex
    }

    private static func formatLocalDate(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(
            format: "%04d-%02d-%02d",
            comps.year ?? 2026,
            comps.month ?? 1,
            comps.day ?? 1
        )
    }

    private static func formatTimezoneOffset(_ timeZone: TimeZone, at date: Date) -> String {
        let seconds = timeZone.secondsFromGMT(for: date)
        let sign = seconds >= 0 ? "+" : "-"
        let absSec = abs(seconds)
        let hours = absSec / 3_600
        let mins = (absSec % 3_600) / 60
        return String(format: "%@%02d:%02d", sign, hours, mins)
    }

    private static func formatISO(_ date: Date, timeZone: TimeZone) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = timeZone
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func percentile(_ sortedValues: [Double], p: Double) -> Double {
        guard !sortedValues.isEmpty else { return 0.0 }
        let clampedP = clamp(p, min: 0.0, max: 1.0)
        let pos = clampedP * Double(sortedValues.count - 1)
        let lower = Int(floor(pos))
        let upper = Int(ceil(pos))
        if lower == upper {
            return sortedValues[lower]
        }
        let weight = pos - Double(lower)
        return sortedValues[lower] * (1.0 - weight) + sortedValues[upper] * weight
    }

    private static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0.0 }
        return values.reduce(0.0, +) / Double(values.count)
    }

    private static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0.0 }
        let avg = mean(values)
        let variance = values.reduce(0.0) { acc, val in
            let d = val - avg
            return acc + d * d
        } / Double(values.count)
        return max(0.0, variance).squareRoot()
    }

    private static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        Swift.min(upper, Swift.max(lower, value))
    }

    private static func roundTo(_ value: Double, places: Int) -> Double {
        guard value.isFinite else { return 0.0 }
        let factor = pow(10.0, Double(places))
        return (value * factor).rounded() / factor
    }
}

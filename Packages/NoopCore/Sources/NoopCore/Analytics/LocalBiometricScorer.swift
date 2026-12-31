import Foundation

// MARK: - On-Device Physiological Biometric Scoring Engine (WHOOP 4.0 BLE -> WhoopDataset)

public enum LocalBiometricScorer {

    // MARK: - 1. HRV rMSSD (Task Force 1996 / Malik / Kubios Artifact Rejection)

    /// Computes heart rate variability rMSSD (ms) from raw beat-to-beat RR intervals:
    /// 1. Requires both adjacent RR intervals to be physiologically plausible (`300...2000` ms, 30–200 bpm);
    ///    an out-of-range RR breaks the pair instead of bridging non-consecutive beats.
    /// 2. Rejects ectopic/artifact beat transitions where `|RR[i] - RR[i-1]| > 0.20 * RR[i-1]`.
    /// 3. Requires at least 10 valid normal-to-normal (NN) successive differences.
    public static func computeRMSSD(rrIntervalsMs: [Int]) -> Double? {
        guard rrIntervalsMs.count >= 11 else { return nil }

        let plausibleRange = 300...2_000
        var validSquaredDiffs: [Double] = []
        validSquaredDiffs.reserveCapacity(rrIntervalsMs.count - 1)

        for i in 1..<rrIntervalsMs.count {
            let prevRaw = rrIntervalsMs[i - 1]
            let currRaw = rrIntervalsMs[i]
            guard plausibleRange.contains(prevRaw), plausibleRange.contains(currRaw) else {
                continue
            }
            let prev = Double(prevRaw)
            let curr = Double(currRaw)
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

    /// Computes HR zone durations, kilojoules (none without `energy`), and logarithmic WHOOP Cardiovascular Strain (`0.0...21.0`).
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
        sampleIntervalSeconds: Double = 1.0,
        energy: HeartRateEnergy? = nil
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
            totalKilojoules += (energy?.kilojoulesPerMinute(heartRate: hr) ?? 0) * dtMin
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
        energy: HeartRateEnergy? = nil,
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

            let detected: DetectedSleepResult?
            if SleepStagerV2Port.hasSufficient3DGravity(nocturnalCandidates) {
                detected = SleepStagerV2Port.detectPrimarySleep(
                    in: nocturnalCandidates,
                    dayStartUnix: dayStartUnix,
                    maxUserHR: maxUserHR
                ).map { v2 in
                    DetectedSleepResult(
                        startUnix: v2.startUnix,
                        endUnix: v2.endUnix,
                        stageSummary: v2.stageSummary,
                        stageSegments: v2.stageSegments,
                        restingHeartRate: v2.restingHeartRate,
                        rmssdMilli: v2.rmssdMilli
                    )
                }
            } else {
                detected = detectPrimarySleep(
                    in: nocturnalCandidates,
                    dayStartUnix: dayStartUnix,
                    maxUserHR: maxUserHR,
                    typicalStepSec: typicalStepSec
                )
            }

            if let detected {
                detectedSleepByDayIndex[dayIdx] = detected
                consumedSleepRanges.append(detected.startUnix...detected.endUnix)
            }
        }

        // Pass 1b: naps in each waking stretch between main sleeps (bounded memory), >= 30 min away from them.
        let detectedNaps = detectNapsBetweenNights(
            cleaned,
            nights: detectedSleepByDayIndex.values.sorted { $0.startUnix < $1.startUnix },
            maxUserHR: maxUserHR
        )
        var lastMainSleepEndUnix: Int64?

        var cycles: [WhoopCycle] = []
        var recoveries: [WhoopRecovery] = []
        var sleeps: [WhoopSleep] = []
        var workouts: [WhoopWorkout] = []

        // Rolling history for 21-day personalized ln(rMSSD) & RHR z-score calibration and sleep debt
        struct PriorAutonomicPoint {
            let lnRmssd: Double?
            let rhr: Double
        }
        var autonomicHistory: [PriorAutonomicPoint] = []
        var rollingSleepDebtMilli = 0
        var previousCycleStrain = 8.0
        let skinTempAnchor = Whoop4SkinTempEstimator.deviceAnchorRaw(from: cleaned)
            ?? Whoop4SkinTempEstimator.defaultAnchorRaw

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
                // Naps since the previous main sleep ended (or in the 24 h before this one) lower the need.
                let napWindowStart = napWindowStart(lastMainSleepEnd: lastMainSleepEndUnix, sleepStart: detected.startUnix)
                let recentNapMilli = detectedNaps
                    .filter { $0.startUnix >= napWindowStart && $0.endUnix <= detected.startUnix }
                    .map(\.asleepMilli)
                let sleepNeeded = WhoopSleepNeeded(
                    baselineMilli: baselineSleepMilli,
                    needFromSleepDebtMilli: rollingSleepDebtMilli,
                    needFromRecentStrainMilli: needFromStrainMilli,
                    needFromRecentNapMilli: napNeedReductionMilli(
                        napAsleepMilli: recentNapMilli,
                        baselineMilli: baselineSleepMilli
                    )
                )
                lastMainSleepEndUnix = detected.endUnix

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
                let nocturnalResp = RespiratoryRateEstimator.estimateNocturnalRPM(
                    from: cleaned,
                    startUnix: detected.startUnix,
                    endUnix: detected.endUnix
                )
                let nocturnalSkinTemp = Whoop4SkinTempEstimator.estimateNocturnalCelsius(
                    from: cleaned,
                    startUnix: detected.startUnix,
                    endUnix: detected.endUnix,
                    anchorRaw: skinTempAnchor
                )
                let nocturnalSpo2 = Whoop4SpO2Estimator.estimateNocturnalPct(
                    from: cleaned,
                    startUnix: detected.startUnix,
                    endUnix: detected.endUnix
                )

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
                        respiratoryRate: nocturnalResp,
                        sleepPerformancePercentage: roundTo(sleepPerf, places: 0),
                        sleepConsistencyPercentage: nil,
                        sleepEfficiencyPercentage: roundTo(sleepEff, places: 1),
                        stages: detected.stageSegments
                    )
                )
                sleeps.append(builtSleep)
                mainSleep = builtSleep

                // The nap is part of the need: sleeping the lowered need leaves no debt.
                let baseNeedMilli = max(0, baselineSleepMilli + needFromStrainMilli + sleepNeeded.needFromRecentNapMilli)
                let shortfall = baseNeedMilli - totalAsleepMilli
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
                let lnToday = detected.rmssdMilli.map { log(max(5.0, $0)) }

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
                        hrvRmssdMilli: detected.rmssdMilli.map { roundTo($0, places: 1) },
                        spo2Percentage: nocturnalSpo2,
                        skinTempCelsius: nocturnalSkinTemp,
                        spo2IsCandidateEstimate: nocturnalSpo2 != nil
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

            // Naps starting on this calendar day belong to its cycle (no staging: time asleep only).
            for nap in detectedNaps where nap.startUnix >= dayStartUnix && nap.startUnix < dayEndUnix {
                sleeps.append(buildNapSleep(
                    nap,
                    cycleId: cycleId,
                    userId: profile.userId,
                    dateStr: dateStr,
                    calendar: calendar,
                    timeZone: timeZone,
                    timezoneOffset: timezoneOffset
                ))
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
                    // Daytime fallback reads the 21-day nocturnal baseline without polluting it.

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
                                spo2Percentage: nil,
                                skinTempCelsius: nil
                            )
                        )
                    )
                }
            }

            // 4. Sustained Workout Bouts (Hybrid 3D gravity + HR when 3D axes present, HR-only fallback otherwise)
            let dayRHR = detectedSleep?.restingHeartRate ?? 56.0
            let dayWorkouts = detectWorkouts(
                in: wakingDaySamples,
                dateStr: dateStr,
                userId: profile.userId,
                maxUserHR: maxUserHR,
                restingHR: dayRHR,
                energy: energy,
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
                restingHR: dayRHR,
                energy: energy,
                // Today only counts up to now, as in the estimate without a strap.
                daySeconds: max(0, min(nextDayStart, referenceDate).timeIntervalSince(dayStart)),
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

    struct DetectedSleepResult {
        let startUnix: Int64
        let endUnix: Int64
        let stageSummary: WhoopSleepStageSummary
        let stageSegments: [WhoopSleepStageSegment]
        let restingHeartRate: Double
        let rmssdMilli: Double?
    }

    private struct SleepEpoch {
        let startUnix: Int64
        let endUnix: Int64
        let durationSec: Double
        let meanHR: Double
        let maxHR: Double
        let sdHR: Double
        let movementSD: Double
        let samples: [BleSensorSample]
        let isQuiescent: Bool
    }

    /// Runs nap detection stretch by stretch: from the end of one main sleep to the start of the next
    /// (chunks of at most 24 h when no night is known), with the previous night's resting HR.
    /// Longer than any nap (3 h at most), with room for the trim at its edges.
    static let napOverreach = Int64(SleepStagerV2Port.maxNapSec + 3_600)

    static func detectNapsBetweenNights(
        _ cleaned: [BleSensorSample],
        nights: [DetectedSleepResult],
        maxUserHR: Int
    ) -> [SleepStagerV2Port.NapResult] {
        guard let first = cleaned.first?.timestamp, let last = cleaned.last?.timestamp else { return [] }
        var stretches: [(from: Int64, to: Int64, previous: DetectedSleepResult?, next: DetectedSleepResult?)] = []
        var cursor = first
        var previous: DetectedSleepResult?
        for night in nights {
            if night.startUnix > cursor { stretches.append((cursor, night.startUnix - 1, previous, night)) }
            cursor = max(cursor, night.endUnix + 1)
            previous = night
        }
        if last >= cursor { stretches.append((cursor, last, previous, nil)) }

        var naps: [SleepStagerV2Port.NapResult] = []
        for stretch in stretches {
            var from = stretch.from
            while from <= stretch.to {
                let to = min(stretch.to, from + 86_400 - 1)
                let neighbours = [stretch.previous, stretch.next].compactMap { $0 }.map { $0.startUnix...$0.endUnix }
                // A slice reads past its limit by the longest nap, so a nap across it is seen whole; it
                // belongs to the slice it starts in, and the next slice starts after it.
                let found = SleepStagerV2Port.detectNaps(
                    in: sliceSamples(cleaned, from: from, to: min(stretch.to, to + napOverreach)),
                    excluding: neighbours,
                    maxUserHR: maxUserHR,
                    restingHR: stretch.previous?.restingHeartRate
                ).filter { $0.startUnix <= to }
                naps += found
                from = max(to, found.map(\.endUnix).max() ?? to) + 1
            }
        }
        return naps
    }

    /// Start of the window whose naps lower the need of a night starting at `sleepStart`.
    static func napWindowStart(lastMainSleepEnd: Int64?, sleepStart: Int64) -> Int64 {
        max(lastMainSleepEnd ?? .min, sleepStart - 86_400)
    }

    /// Next-night need reduction from recent naps: their time asleep, capped at half the baseline.
    static func napNeedReductionMilli(napAsleepMilli: [Int], baselineMilli: Int) -> Int {
        let total = napAsleepMilli.reduce(0) { $0 + max(0, $1) }
        return -min(total, baselineMilli / 2)
    }

    /// A nap as a `WhoopSleep` (`nap: true`). Not staged: SleepStagerV2 is tuned for full nights, so
    /// the time asleep is reported as light sleep and no stage timeline is invented.
    static func buildNapSleep(
        _ nap: SleepStagerV2Port.NapResult,
        cycleId: Int,
        userId: Int,
        dateStr: String,
        calendar: Calendar,
        timeZone: TimeZone,
        timezoneOffset: String
    ) -> WhoopSleep {
        let startDate = Date(timeIntervalSince1970: TimeInterval(nap.startUnix))
        let endDate = Date(timeIntervalSince1970: TimeInterval(nap.endUnix))
        let inBedMilli = max(1, Int(nap.endUnix - nap.startUnix) * 1_000)
        let asleepMilli = min(nap.asleepMilli, inBedMilli)
        let ratio = Double(asleepMilli) / Double(inBedMilli) * 100.0
        return WhoopSleep(
            // The start instant, not the wall clock: 2:30 happens twice the night the clocks go back.
            id: "ble-nap-\(nap.startUnix)",
            cycleId: cycleId,
            userId: userId,
            createdAt: formatISO(endDate, timeZone: timeZone),
            updatedAt: formatISO(endDate, timeZone: timeZone),
            start: formatISO(startDate, timeZone: timeZone),
            end: formatISO(endDate, timeZone: timeZone),
            timezoneOffset: timezoneOffset,
            nap: true,
            scoreState: .scored,
            score: WhoopSleepScore(
                stageSummary: WhoopSleepStageSummary(
                    totalInBedTimeMilli: inBedMilli,
                    totalAwakeTimeMilli: inBedMilli - asleepMilli,
                    totalNoDataTimeMilli: 0,
                    totalLightSleepTimeMilli: asleepMilli,
                    totalSlowWaveSleepTimeMilli: 0,
                    totalRemSleepTimeMilli: 0,
                    sleepCycleCount: 1,
                    disturbanceCount: 0
                ),
                sleepNeeded: WhoopSleepNeeded(
                    baselineMilli: 0,
                    needFromSleepDebtMilli: 0,
                    needFromRecentStrainMilli: 0,
                    needFromRecentNapMilli: 0
                ),
                respiratoryRate: nil,
                sleepPerformancePercentage: roundTo(ratio, places: 0),
                sleepConsistencyPercentage: nil,
                sleepEfficiencyPercentage: roundTo(ratio, places: 1),
                stages: nil
            )
        )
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

        // Group nocturnal samples into 1-minute (60 s) epochs so brief awakenings (1–4 min)
        // and stage transitions are preserved instead of averaged away.
        let epochSpan: Int64 = 60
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
                let hrs = slice.map { Double($0.heartRate) }
                let meanHR = hrs.reduce(0.0, +) / Double(hrs.count)
                let maxHR = hrs.max() ?? meanHR
                let sdHR = standardDeviation(hrs)
                // Use accel magnitude SD (immune to WHOOP 4.0 ~0.046g static gravity offset).
                let movementSD = computeMovementSD(slice)
                let spanSec = max(
                    typicalStepSec,
                    min(
                        Double(epochSpan),
                        Double(slice.last!.timestamp - slice.first!.timestamp) + typicalStepSec
                    )
                )
                let quiescent = (meanHR <= sleepHRThreshold) && (movementSD < 0.08)
                epochs.append(
                    SleepEpoch(
                        startUnix: slice.first!.timestamp,
                        endUnix: slice.last!.timestamp,
                        durationSec: spanSec,
                        meanHR: meanHR,
                        maxHR: maxHR,
                        sdHR: sdHR,
                        movementSD: movementSD,
                        samples: slice,
                        isQuiescent: quiescent
                    )
                )
            }
            bucketUnix += epochSpan
        }

        guard !epochs.isEmpty else { return nil }

        // Require sustained sleep onset (>= 8 quiescent epochs in a 10-epoch window) so brief
        // evening sitting after a walk never anchors a false nap, and bridge awakenings up to 20 min (1_200 s).
        var bestRange: ClosedRange<Int>?
        var bestQuiescentDuration = 0.0

        var i = 0
        while i < epochs.count {
            guard epochs[i].isQuiescent else {
                i += 1
                continue
            }
            let winEnd = min(epochs.count, i + 10)
            let winCount = winEnd - i
            let winQuiescent = epochs[i..<winEnd].filter(\.isQuiescent).count
            let requiredQuiescent = winCount >= 10 ? 8 : max(4, Int(ceil(Double(winCount) * 0.8)))
            guard winQuiescent >= requiredQuiescent else {
                i += 1
                continue
            }
            var lastQuiescentIdx = i
            var quiescentSec = epochs[i].durationSec
            var j = i + 1
            while j < epochs.count {
                let gapFromLastQuiescent = epochs[j].startUnix - epochs[lastQuiescentIdx].endUnix
                if gapFromLastQuiescent > 1_200 {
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
        var sleepEpochs = Array(epochs[range])
        guard let firstEpoch = sleepEpochs.first, let lastEpoch = sleepEpochs.last else { return nil }

        let rawStartUnix = firstEpoch.startUnix
        let rawEndUnix = max(rawStartUnix + Int64(typicalStepSec.rounded()), lastEpoch.endUnix + Int64(typicalStepSec.rounded()))
        let rawWallDurationSec = Double(rawEndUnix - rawStartUnix)

        // Require >= 90 min of quiescent sleep, and if completely before midnight require >= 3 hours
        guard bestQuiescentDuration >= 5_400, rawWallDurationSec >= 5_400 else { return nil }
        if rawEndUnix < dayStartUnix && bestQuiescentDuration < 10_800 {
            return nil
        }

        // Overnight RHR: 5th percentile of quiescent 1-minute epoch mean HRs; nadir at 10th percentile for robust baseline
        let quiescentEpochHRs = sleepEpochs.filter(\.isQuiescent).map(\.meanHR).sorted()
        let rhr = percentile(quiescentEpochHRs, p: 0.05)
        let nadirHR = percentile(quiescentEpochHRs, p: 0.10)

        // Overnight rMSSD across quiescent sleep samples
        let quiescentSamples = sleepEpochs.filter(\.isQuiescent).flatMap(\.samples)
        let allRRs = quiescentSamples.flatMap(\.rrIntervalsMs)
        let rmssd = computeRMSSD(rrIntervalsMs: allRRs)

        // Pass A: classify each 1-minute epoch (Awake, Deep, REM, Light)
        let totalEpochSec = max(1.0, sleepEpochs.reduce(0.0) { $0 + $1.durationSec })
        var elapsedSec = 0.0
        var rawStages: [WhoopSleepStage] = []
        rawStages.reserveCapacity(sleepEpochs.count)

        for ep in sleepEpochs {
            let progress = elapsedSec / totalEpochSec
            let ultradianPhase = (elapsedSec.truncatingRemainder(dividingBy: 5_400.0)) / 5_400.0
            elapsedSec += ep.durationSec

            let hrAboveNadir = ep.meanHR - nadirHR
            // Motionless REM (movementSD < 0.012) is never flagged as Awake unless HR is extremely elevated.
            let isAwakeEpoch = !ep.isQuiescent
                || ep.movementSD >= 0.045
                || (hrAboveNadir >= 14.0 && ep.movementSD >= 0.012)
                || hrAboveNadir >= 22.0

            if isAwakeEpoch {
                rawStages.append(.awake)
                continue
            }

            let epRmssd = computeRMSSD(rrIntervalsMs: ep.samples.flatMap(\.rrIntervalsMs))
            let parasympatheticWithdrawal = epRmssd.flatMap { epoch in rmssd.map { epoch <= $0 * 0.97 } } ?? false

            // Deep (SWS): HR close to nadir, low HR variability, stillness, favored in earlier cycles & first half of 90-min cycle
            let swsEligible = hrAboveNadir <= 4.5
                && ep.movementSD < 0.012
                && ep.sdHR <= 3.0
                && ((progress < 0.65 && ultradianPhase < 0.45) || (hrAboveNadir <= 2.2 && ultradianPhase < 0.35))

            // REM: stillness with autonomic fluctuation (higher sdHR, parasympathetic withdrawal, or elevated motionless HR)
            let remEligible = ep.movementSD < 0.015
                && (
                    (ultradianPhase >= 0.56 && progress >= 0.14 && (ep.sdHR >= 1.5 || hrAboveNadir >= 1.8 || parasympatheticWithdrawal))
                    || (parasympatheticWithdrawal && hrAboveNadir >= 2.8 && ultradianPhase >= 0.46)
                    || (hrAboveNadir >= 6.0 && ep.movementSD < 0.006)
                )

            if swsEligible {
                rawStages.append(.deep)
            } else if remEligible {
                rawStages.append(.rem)
            } else {
                rawStages.append(.light)
            }
        }

        // Pass B: smooth isolated 1-minute sleep stage blips and isolated 1-minute weak wake blips
        var smoothedStages = rawStages
        if rawStages.count >= 3 {
            for idx in 1..<(rawStages.count - 1) {
                if rawStages[idx] == .awake {
                    if rawStages[idx - 1] != .awake && rawStages[idx + 1] != .awake {
                        let ep = sleepEpochs[idx]
                        if ep.movementSD < 0.045 && (ep.meanHR - nadirHR) < 22.0 {
                            smoothedStages[idx] = .light
                        }
                    }
                } else {
                    let prev = rawStages[idx - 1]
                    let next = rawStages[idx + 1]
                    if prev == next && prev != .awake && rawStages[idx] != prev {
                        smoothedStages[idx] = prev
                    }
                }
            }
        }

        // Trim leading and trailing awake epochs so sleep starts/ends at actual sleep onset/offset.
        var trimLo = 0
        while trimLo < smoothedStages.count && smoothedStages[trimLo] == .awake {
            trimLo += 1
        }
        var trimHi = smoothedStages.count - 1
        while trimHi >= trimLo && smoothedStages[trimHi] == .awake {
            trimHi -= 1
        }
        guard trimLo <= trimHi else { return nil }
        sleepEpochs = Array(sleepEpochs[trimLo...trimHi])
        smoothedStages = Array(smoothedStages[trimLo...trimHi])

        let startUnix = sleepEpochs.first!.startUnix
        let endUnix = max(startUnix + Int64(typicalStepSec.rounded()), sleepEpochs.last!.endUnix + Int64(typicalStepSec.rounded()))
        let wallDurationSec = Double(endUnix - startUnix)

        // Pass C: build chronological hypnogram segments and exact stage totals
        var awakeSec = 0.0
        var swsSec = 0.0
        var remSec = 0.0
        var lightSec = 0.0
        var disturbances = 0
        var wasAwake = false
        var segments: [WhoopSleepStageSegment] = []

        for (idx, ep) in sleepEpochs.enumerated() {
            let stage = smoothedStages[idx]
            switch stage {
            case .awake:
                awakeSec += ep.durationSec
                if !wasAwake { disturbances += 1 }
                wasAwake = true
            case .deep:
                swsSec += ep.durationSec
                wasAwake = false
            case .rem:
                remSec += ep.durationSec
                wasAwake = false
            case .light:
                lightSec += ep.durationSec
                wasAwake = false
            }

            let segEnd = max(ep.startUnix + 1, ep.endUnix + Int64(max(1.0, typicalStepSec).rounded()))
            if let last = segments.last, last.stage == stage, ep.startUnix - last.endUnix <= 120 {
                segments[segments.count - 1] = WhoopSleepStageSegment(
                    startUnix: last.startUnix,
                    endUnix: max(last.endUnix, segEnd),
                    stage: stage
                )
            } else {
                segments.append(WhoopSleepStageSegment(startUnix: ep.startUnix, endUnix: segEnd, stage: stage))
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

        return DetectedSleepResult(
            startUnix: startUnix,
            endUnix: endUnix,
            stageSummary: stageSummary,
            stageSegments: segments,
            restingHeartRate: rhr,
            rmssdMilli: rmssd
        )
    }

    // MARK: - Personalized Rolling 21-Day Recovery Scoring

    /// Without HRV, the resting heart rate and the sleep alone give the score.
    private static func computePersonalizedRecovery(
        lnRmssdToday: Double?,
        rhrToday: Double,
        sleepPerformancePct: Double,
        priorHistory: [(lnRmssd: Double?, rhr: Double)]
    ) -> Double {
        let lnMean: Double
        let lnSD: Double
        let rhrMean: Double
        let rhrSD: Double

        // Early calibration window (<3 prior days): blend available history with physiological adult athletic prior
        let lnVals = priorHistory.compactMap(\.lnRmssd)
        if lnVals.count >= 3 {
            lnMean = mean(lnVals)
            lnSD = max(0.08, standardDeviation(lnVals))
        } else {
            lnMean = mean([log(65.0)] + lnVals)
            lnSD = 0.24
        }
        let rhrVals = priorHistory.map(\.rhr)
        if rhrVals.count >= 3 {
            rhrMean = mean(rhrVals)
            rhrSD = max(1.5, standardDeviation(rhrVals))
        } else {
            rhrMean = mean([56.0] + rhrVals)
            rhrSD = 4.0
        }

        let zRhr = (rhrMean - rhrToday) / rhrSD
        let zAutonomic = lnRmssdToday.map { 0.65 * ($0 - lnMean) / lnSD + 0.35 * zRhr } ?? zRhr

        // Smooth logistic mapping onto 0..100% centered so baseline ANS + solid sleep lands at ~67-70% (Green threshold)
        let autonomicBase = 100.0 / (1.0 + exp(-0.85 * (zAutonomic + 0.65)))
        let sleepAdjustment = clamp((sleepPerformancePct - 85.0) * 0.25, min: -12.0, max: 5.0)
        let raw = autonomicBase + sleepAdjustment
        let clamped = clamp(raw.isFinite ? raw : 55.0, min: 1.0, max: 99.0)
        return roundTo(clamped, places: 0)
    }

    // MARK: - Sustained Workout Detection (Hybrid 3D Gravity + HR, with 1D HR fallback)

    private static func detectWorkouts(
        in samples: [BleSensorSample],
        dateStr: String,
        userId: Int,
        maxUserHR: Int,
        restingHR: Double,
        energy: HeartRateEnergy?,
        typicalStepSec: Double,
        timeZone: TimeZone,
        timezoneOffset: String
    ) -> [WhoopWorkout] {
        guard samples.count >= 2 else { return [] }

        let count3D = samples.reduce(0) { acc, s in
            acc + ((s.accelX != nil && s.accelY != nil && s.accelZ != nil) ? 1 : 0)
        }
        let useHybrid3D = count3D >= 60 && Double(count3D) >= Double(samples.count) * 0.5

        let minBoutSeconds = 600.0 // 10 minutes
        var bouts: [(samples: [BleSensorSample], meanGD: Double?, pctZ1: Double?)] = []

        if useHybrid3D {
            // Audited hybrid detector: 1-min buckets with 3D gravity delta, calibrated above sedentary office noise.
            let maxHRD = Double(maxUserHR)
            let activeHRFloor = max(restingHR + 35.0, 0.55 * maxHRD)
            let highHRNoMotion = 0.65 * maxHRD
            let bridgeHRFloor = max(restingHR + 30.0, 0.50 * maxHRD)

            struct MinBucket {
                let minuteTs: Int64
                let samples: [BleSensorSample]
                let meanHR: Double
                let maxHR: Int
                let meanGD: Double
                let active: Bool
                let bridgeable: Bool
            }

            var byMin: [Int64: (samples: [BleSensorSample], gds: [Double])] = [:]
            var prevG: (Double, Double, Double)?
            var prevTs: Int64?
            for s in samples {
                var gd = 0.0
                if let x = s.accelX, let y = s.accelY, let z = s.accelZ, x.isFinite, y.isFinite, z.isFinite {
                    if let (px, py, pz) = prevG, let pt = prevTs, s.timestamp - pt <= 5 {
                        let dx = x - px, dy = y - py, dz = z - pz
                        gd = (dx * dx + dy * dy + dz * dz).squareRoot()
                    }
                    prevG = (x, y, z)
                    prevTs = s.timestamp
                }
                let key = (s.timestamp / 60) * 60
                byMin[key, default: ([], [])].samples.append(s)
                byMin[key, default: ([], [])].gds.append(gd)
            }

            let mins: [MinBucket] = byMin.keys.sorted().map { key in
                let entry = byMin[key]!
                let mHR = Double(entry.samples.reduce(0) { $0 + $1.heartRate }) / Double(entry.samples.count)
                let mxHR = entry.samples.map(\.heartRate).max() ?? 0
                let mGD = entry.gds.reduce(0.0, +) / Double(max(1, entry.gds.count))
                let isActive = (mHR >= activeHRFloor && mGD >= 0.10) || (mHR >= highHRNoMotion)
                let isBridge = (mHR >= bridgeHRFloor && mGD >= 0.06) || (mHR >= activeHRFloor)
                return MinBucket(
                    minuteTs: key,
                    samples: entry.samples,
                    meanHR: mHR,
                    maxHR: mxHR,
                    meanGD: mGD,
                    active: isActive,
                    bridgeable: isBridge
                )
            }

            var i = 0
            while i < mins.count {
                guard mins[i].active else { i += 1; continue }
                var lastActive = i
                var j = i + 1
                while j < mins.count {
                    let gapSec = mins[j].minuteTs - mins[lastActive].minuteTs
                    if gapSec > 300 { break } // max 5-min rest dip
                    if mins[j].active {
                        let nonBridge = mins[(lastActive + 1)..<j].filter { !$0.bridgeable }.count
                        if nonBridge <= 1 {
                            lastActive = j
                        } else {
                            break
                        }
                    }
                    j += 1
                }

                let seg = Array(mins[i...lastActive])
                let durSec = Double((seg.last!.minuteTs + 60) - seg.first!.minuteTs)
                let peakHR = seg.map(\.maxHR).max() ?? 0
                let pctZ1 = Double(seg.filter { $0.meanHR >= activeHRFloor }.count) / Double(seg.count) * 100.0
                let meanGD = seg.reduce(0.0) { $0 + $1.meanGD } / Double(seg.count)
                if durSec >= minBoutSeconds && (pctZ1 >= 45.0 || Double(peakHR) >= 0.72 * maxHRD) {
                    let flat = seg.flatMap(\.samples)
                    bouts.append((flat, meanGD, pctZ1))
                }
                i = lastActive + 1
            }
        } else {
            // 1D fallback for legacy rows without 3D gravity axes
            let thresholdHR = Double(maxUserHR) * 0.62
            let maxRecoveryDipSeconds: Int64 = 300
            let maxStreamGapSeconds: Int64 = 300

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
                    if gap > maxStreamGapSeconds { break }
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
                        bouts.append((boutSlice, nil, nil))
                    }
                }
                idx = max(endIdx + 1, lastAboveIdx + 1)
            }
        }

        var detectedWorkouts: [WhoopWorkout] = []
        for (wIdx, item) in bouts.enumerated() {
            let bout = item.samples
            guard let first = bout.first, let last = bout.last else { continue }
            let step = min(120.0, max(1.0, typicalStepSec))
            let durationSec = max(minBoutSeconds, Double(last.timestamp - first.timestamp) + step)
            let effectiveInterval = durationSec / Double(max(1, bout.count))

            let hrs = bout.map(\.heartRate)
            let strainResult = computeStrain(
                heartRates: hrs,
                maxHeartRate: maxUserHR,
                sampleIntervalSeconds: effectiveInterval,
                energy: energy
            )

            let avgHR = Int((Double(hrs.reduce(0, +)) / Double(hrs.count)).rounded())
            let peakHR = hrs.max() ?? avgHR
            let recordedSec = Double(bout.count) * min(effectiveInterval, step * 1.5)
            let pctRecorded = roundTo(clamp((recordedSec / durationSec) * 100.0, min: 50.0, max: 100.0), places: 1)

            let sportId: Int
            let sportName: String
            if let meanGD = item.meanGD {
                if meanGD >= 0.25 && avgHR >= 135 {
                    sportId = 0
                    sportName = "Running"
                } else if Double(avgHR) >= Double(maxUserHR) * 0.80 {
                    sportId = 96
                    sportName = "HIIT"
                } else if peakHR < 132 {
                    sportId = 63
                    sportName = "Walking"
                } else {
                    // Keep generic "Activity" (sportId -1) for strength/mixed bouts so SessionHistory
                    // lets user-logged Strength workouts preserve their exact sport and duration.
                    sportId = -1
                    sportName = "Activity"
                }
            } else {
                let movement = computeMovementIndex(bout)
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
            }

            let startDate = Date(timeIntervalSince1970: TimeInterval(first.timestamp))
            let endDate = Date(timeIntervalSince1970: TimeInterval(last.timestamp) + step)

            // Score workout strain on the exact same Banister TRIMP scale as daily cycle strain
            // so `max(cycleStrain, maxWorkoutStrain)` never mixes two incompatible strain scales.
            let banisterWorkoutStrain = BanisterStrain.computeWhoopScale(
                samples: bout,
                maxHeartRate: Double(maxUserHR),
                restingHeartRate: restingHR
            )
            let workoutStrain = banisterWorkoutStrain ?? roundTo(strainResult.strain, places: 1)

            let score = WhoopWorkoutScore(
                strain: workoutStrain,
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
        restingHR: Double,
        energy: HeartRateEnergy?,
        daySeconds: Double,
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
            activeKj += (energy?.kilojoulesPerMinute(heartRate: s.heartRate) ?? 0) * dtMin
            activeDurationSec += dtSec
            weightedHRSum += Double(s.heartRate) * dtSec
            totalWeightSec += dtSec
            if s.heartRate > peakHR {
                peakHR = s.heartRate
            }
        }

        let banisterStrain = BanisterStrain.computeWhoopScale(
            samples: cycleSamples,
            maxHeartRate: maxHR,
            restingHeartRate: restingHR
        )
        var strain = banisterStrain ?? roundTo(mapImpulseToWhoopStrain(totalImpulse), places: 1)
        if let maxWorkoutStrain = dayWorkouts.compactMap({ $0.score?.strain }).max() {
            strain = max(strain, maxWorkoutStrain)
        }

        // The time without a measurement counts as rest and daily life, once an hour has been recorded.
        let unrecordedSec = activeDurationSec > 3_600 ? max(0, daySeconds - activeDurationSec) : 0
        let totalKj = roundTo(activeKj + unrecordedSec / 60 * (energy?.baseKilojoulesPerMinute ?? 0), places: 1)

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

    private static func computeMovementSD(_ samples: [BleSensorSample]) -> Double {
        let deviations = samples.compactMap(\.accelMagnitudeG).filter(\.isFinite).map { abs($0 - 1.0) }
        guard deviations.count > 1 else { return 0.0 }
        return standardDeviation(deviations)
    }

    private static func computeMovementIndex(_ samples: [BleSensorSample]) -> Double {
        let accels = samples.compactMap(\.accelMagnitudeG).filter(\.isFinite)
        guard !accels.isEmpty else { return 0.0 }
        let sd = standardDeviation(accels)
        let meanDeviationFrom1G = accels.reduce(0.0) { $0 + abs($1 - 1.0) } / Double(accels.count)
        return max(sd, meanDeviationFrom1G * 0.65)
    }

    // MARK: - Array, Math & Date Utilities

    private static func sanitizeAndSort(_ samples: [BleSensorSample]) -> [BleSensorSample] {
        var byTimestamp: [Int64: BleSensorSample] = [:]
        byTimestamp.reserveCapacity(samples.count)

        for s in samples {
            guard s.timestamp > 0, s.isWorn, (25...250).contains(s.heartRate) else {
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

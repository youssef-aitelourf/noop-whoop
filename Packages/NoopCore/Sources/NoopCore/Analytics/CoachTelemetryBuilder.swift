import Foundation

public enum CoachTelemetryBuilder {

    // MARK: - Public API

    public static func build(
        snapshot: DashboardSnapshot,
        selectedDate: String,
        athleteMemory: [CoachMemoryItem],
        phone: PhoneHealthDay? = nil
    ) -> CoachTelemetryContext {
        let sortedDays = snapshot.days.sorted { $0.date < $1.date }
        let day = selectedDay(snapshot: snapshot, selectedDate: selectedDate)
        let prefixDays = sortedDays.filter { $0.date < day.date } + [day]
        let window7 = Array(prefixDays.suffix(7))
        let window28 = Array(prefixDays.suffix(28))
        let prior28 = Array(prefixDays.dropLast().suffix(28))

        // 1. Autonomic Nervous System (Plews & Buchheit ln(rMSSD))
        let recoveryScore = day.recovery?.score?.recoveryScore
        let hrvToday = day.recovery?.score?.hrvRmssdMilli
        let lnRmssdToday: Double? = (hrvToday ?? 0) > 0 ? log(hrvToday!) : nil

        let lnHrv7 = window7.compactMap { $0.recovery?.score?.hrvRmssdMilli }.filter { $0 > 0 }.map { log($0) }
        let lnHrv28 = window28.compactMap { $0.recovery?.score?.hrvRmssdMilli }.filter { $0 > 0 }.map { log($0) }

        let lnRmssd7dAvg = lnHrv7.isEmpty ? nil : mean(lnHrv7)
        let lnRmssd28dBaseline = lnHrv28.isEmpty ? nil : mean(lnHrv28)
        let lnRmssd28dStdDev = standardDeviation(lnHrv28)

        let hrvZScore: Double?
        if let lnToday = lnRmssdToday, let lnBase = lnRmssd28dBaseline {
            hrvZScore = (lnToday - lnBase) / max(0.05, lnRmssd28dStdDev)
        } else {
            hrvZScore = nil
        }

        let hrvCV7dPct: Double?
        if lnHrv7.count >= 2, let m7 = lnRmssd7dAvg, m7 > 0 {
            hrvCV7dPct = (standardDeviation(lnHrv7) / m7) * 100.0
        } else {
            hrvCV7dPct = nil
        }

        let rhrToday = day.recovery?.score?.restingHeartRate
        let rhrValues28 = window28.compactMap { $0.recovery?.score?.restingHeartRate }.filter { $0 > 0 }
        let rhr28dBaselineBpm: Double?
        if !rhrValues28.isEmpty {
            rhr28dBaselineBpm = mean(rhrValues28)
        } else if snapshot.baselines.avgRhr > 0 {
            rhr28dBaselineBpm = snapshot.baselines.avgRhr
        } else {
            rhr28dBaselineBpm = nil
        }

        let rhr28dStdDev = rhrValues28.count > 1 ? standardDeviation(rhrValues28) : snapshot.baselines.rhrStdDev
        let rhrZScore: Double?
        if let rhrToday, let rhrBase = rhr28dBaselineBpm {
            rhrZScore = (rhrToday - rhrBase) / max(1.0, rhr28dStdDev)
        } else {
            rhrZScore = nil
        }

        // 2. Training Load & Adaptation (Gabbett ACWR + Foster Monotony + Seiler 80/20)
        let strainToday = day.cycle?.score?.strain
        // A day without a measured strain is unknown, not a rest day.
        let strains7 = window7.compactMap(dailyStrain)
        let strains28 = window28.compactMap(dailyStrain)

        let acuteLoad7d: Double? = strains7.isEmpty ? nil : mean(strains7)
        let chronicLoad28d: Double? = strains28.isEmpty ? nil : mean(strains28)
        let acwr: Double? = if let acuteLoad7d, let chronicLoad28d {
            chronicLoad28d > 0.1 ? acuteLoad7d / chronicLoad28d : 1.0
        } else {
            nil
        }
        let monotonyIndex7d = acuteLoad7d.map { $0 / max(0.5, standardDeviation(strains7)) }

        let workouts7 = window7.flatMap(\.workouts)
        let zoneDistribution7d = strains7.isEmpty && workouts7.isEmpty
            ? nil
            : computeZoneDistribution(workouts: workouts7)

        // 3. Sleep & Circadian Architecture
        let hasSleep = day.sleep != nil || day.sleepDurationMilli > 0
        let sleepDurationHours: Double? = hasSleep ? Double(day.sleepDurationMilli) / 3_600_000.0 : nil
        let sleepNeedHours: Double? = day.sleepNeededMilli > 0 ? Double(day.sleepNeededMilli) / 3_600_000.0 : nil
        let sleepDebtHours: Double? = day.sleep?.score != nil ? Double(day.sleepDebtMilli) / 3_600_000.0 : nil
        let sleepEfficiencyPct = day.sleep?.score?.sleepEfficiencyPercentage
        let sleepConsistencyPct = day.sleep?.score?.sleepConsistencyPercentage

        let swsDeepPct: Double?
        let remPct: Double?
        let disturbancesPerHour: Double?
        if let stage = day.sleep?.score?.stageSummary {
            let asleepMilli = stage.totalAsleepMilli
            if asleepMilli > 0 {
                swsDeepPct = (Double(stage.totalSlowWaveSleepTimeMilli) / Double(asleepMilli)) * 100.0
                remPct = (Double(stage.totalRemSleepTimeMilli) / Double(asleepMilli)) * 100.0
            } else {
                swsDeepPct = nil
                remPct = nil
            }
            if let durationHours = sleepDurationHours, durationHours > 0 {
                disturbancesPerHour = Double(stage.disturbanceCount) / durationHours
            } else {
                disturbancesPerHour = nil
            }
        } else {
            swsDeepPct = nil
            remPct = nil
            disturbancesPerHour = nil
        }

        let circadianMidpointDriftMin = computeCircadianMidpointDriftMinutes(days: window7)

        // 4. Biometric Illness & Stress Early-Warning
        let skinTempCelsius = day.recovery?.score?.skinTempCelsius
        let priorSkinTemps = prior28.compactMap { $0.recovery?.score?.skinTempCelsius }
        let windowSkinTemps = window28.compactMap { $0.recovery?.score?.skinTempCelsius }
        let skinTempBaseline: Double?
        if !priorSkinTemps.isEmpty {
            skinTempBaseline = mean(priorSkinTemps)
        } else if !windowSkinTemps.isEmpty {
            skinTempBaseline = mean(windowSkinTemps)
        } else if snapshot.baselines.avgSkinTemp > 0 {
            skinTempBaseline = snapshot.baselines.avgSkinTemp
        } else {
            skinTempBaseline = nil
        }
        let skinTempDeltaC: Double? = if let skinTempCelsius, let skinTempBaseline {
            skinTempCelsius - skinTempBaseline
        } else {
            nil
        }

        let respiratoryRateRpm = day.sleep?.score?.respiratoryRate
        let priorRespRates = prior28.compactMap { $0.sleep?.score?.respiratoryRate }
        let windowRespRates = window28.compactMap { $0.sleep?.score?.respiratoryRate }
        let respRateBaseline: Double?
        if !priorRespRates.isEmpty {
            respRateBaseline = mean(priorRespRates)
        } else if !windowRespRates.isEmpty {
            respRateBaseline = mean(windowRespRates)
        } else if snapshot.baselines.avgRespiratoryRate > 0 {
            respRateBaseline = snapshot.baselines.avgRespiratoryRate
        } else {
            respRateBaseline = nil
        }
        let respiratoryRateDeltaRpm: Double? = if let respiratoryRateRpm, let respRateBaseline {
            respiratoryRateRpm - respRateBaseline
        } else {
            nil
        }

        let spo2Pct = day.recovery?.score?.validatedSpo2Percentage

        var illnessTriggers: [String] = []
        if let tempDelta = skinTempDeltaC, tempDelta >= 0.5 {
            illnessTriggers.append(coreText("Température cutanée plus haute que d'habitude (+\(decimal(tempDelta)) °C)"))
        }
        if let respDelta = respiratoryRateDeltaRpm, respDelta >= 1.5 {
            illnessTriggers.append(coreText("Fréquence respiratoire plus haute que d'habitude (+\(decimal(respDelta)) par minute)"))
        }
        if let spo2 = spo2Pct, spo2 < 95.0 {
            illnessTriggers.append(coreText("Oxygène du sang (SpO2) bas : \(decimal(spo2)) %"))
        }
        if let rhrZScore, rhrZScore >= 1.5 {
            illnessTriggers.append(coreText("FC au repos nettement plus haute que d'habitude"))
        }
        if let hrvZScore, hrvZScore <= -1.5 {
            illnessTriggers.append(coreText("VFC nettement plus basse que d'habitude"))
        }

        // With no measure at all, "low" would be a false reassurance.
        let hasSignals = recoveryScore != nil || respiratoryRateRpm != nil || skinTempCelsius != nil || spo2Pct != nil
        let illnessRiskLevel: IllnessRiskLevel?
        if !hasSignals {
            illnessRiskLevel = nil
        } else if illnessTriggers.count >= 2 {
            illnessRiskLevel = .elevated
        } else if illnessTriggers.count == 1 {
            illnessRiskLevel = .moderate
        } else {
            illnessRiskLevel = .low
        }

        // 5. Behavioral Correlations & Long-Term Athlete Memory
        let topPositiveHabits = snapshot.habitImpacts
            .filter { ($0.deltaRecovery ?? 0) > 0 }
            .sorted { ($0.deltaRecovery ?? 0) > ($1.deltaRecovery ?? 0) }
            .prefix(3)
            .map(formatHabitSummary)

        let topNegativeHabits = snapshot.habitImpacts
            .filter { ($0.deltaRecovery ?? 0) < 0 }
            .sorted { ($0.deltaRecovery ?? 0) < ($1.deltaRecovery ?? 0) }
            .prefix(3)
            .map(formatHabitSummary)

        let generatedFormatter = ISO8601DateFormatter()
        generatedFormatter.formatOptions = [.withInternetDateTime]

        return CoachTelemetryContext(
            generatedAt: generatedFormatter.string(from: Date()),
            selectedDate: day.date,
            dataMode: snapshot.mode,
            recoveryScore: recoveryScore,
            recoveryZone: recoveryScore == nil ? nil : day.recoveryZone,
            hrvRmssdTodayMs: hrvToday,
            lnRmssdToday: lnRmssdToday,
            lnRmssd7dAvg: lnRmssd7dAvg,
            lnRmssd28dBaseline: lnRmssd28dBaseline,
            hrvZScore: hrvZScore,
            hrvCV7dPct: hrvCV7dPct,
            rhrTodayBpm: rhrToday,
            rhr28dBaselineBpm: rhr28dBaselineBpm,
            rhrZScore: rhrZScore,
            strainToday: strainToday,
            strainTargetMin: recoveryScore == nil ? nil : day.strainTarget.min,
            strainTargetMax: recoveryScore == nil ? nil : day.strainTarget.max,
            acuteLoad7d: acuteLoad7d,
            chronicLoad28d: chronicLoad28d,
            acwr: acwr,
            monotonyIndex7d: monotonyIndex7d,
            workoutsLast7dCount: zoneDistribution7d == nil ? nil : workouts7.count,
            zoneDistribution7d: zoneDistribution7d,
            sleepDurationHours: sleepDurationHours,
            sleepNeedHours: sleepNeedHours,
            sleepDebtHours: sleepDebtHours,
            sleepEfficiencyPct: sleepEfficiencyPct,
            swsDeepPct: swsDeepPct,
            remPct: remPct,
            sleepConsistencyPct: sleepConsistencyPct,
            circadianMidpointDriftMin: circadianMidpointDriftMin,
            disturbancesPerHour: disturbancesPerHour,
            skinTempCelsius: skinTempCelsius,
            skinTempDeltaC: skinTempDeltaC,
            respiratoryRateRpm: respiratoryRateRpm,
            respiratoryRateDeltaRpm: respiratoryRateDeltaRpm,
            spo2Pct: spo2Pct,
            illnessRiskLevel: illnessRiskLevel,
            illnessTriggers: illnessTriggers,
            topPositiveHabits: topPositiveHabits,
            topNegativeHabits: topNegativeHabits,
            athleteMemory: athleteMemory,
            appleHealth: snapshot.mode == .synthetic ? nil : phone?.filling(day)
        )
    }

    /// The day the coach talks about. With My data, a day without WHOOP data stays itself; examples only
    /// have their own days.
    static func selectedDay(snapshot: DashboardSnapshot, selectedDate: String) -> DaySummary {
        if let day = snapshot.days.first(where: { $0.date == selectedDate }) { return day }
        if snapshot.mode == .synthetic { return snapshot.latestDay }
        let journal = snapshot.latestDay.date == selectedDate ? snapshot.latestDay.journal : nil
        return NoopAnalyticsEngine.emptyDay(date: selectedDate, journal: journal.map { [selectedDate: $0] } ?? [:])
    }

    public static func prettyJSON(_ context: CoachTelemetryContext) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(context),
              let json = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return json
    }

    // MARK: - Calculations

    private static func dailyStrain(for day: DaySummary) -> Double? {
        day.cycle?.score?.strain ?? day.workouts.compactMap { $0.score?.strain }.max()
    }

    private static func computeZoneDistribution(workouts: [WhoopWorkout]) -> ZoneDistribution {
        var z1Milli = 0
        var z2Milli = 0
        var z3Milli = 0
        var z4Milli = 0
        var z5Milli = 0

        for workout in workouts {
            guard let zd = workout.score?.zoneDurations else { continue }
            z1Milli += max(0, zd.zoneOneMilli)
            z2Milli += max(0, zd.zoneTwoMilli)
            z3Milli += max(0, zd.zoneThreeMilli)
            z4Milli += max(0, zd.zoneFourMilli)
            z5Milli += max(0, zd.zoneFiveMilli)
        }

        let totalActiveMilli = z1Milli + z2Milli + z3Milli + z4Milli + z5Milli
        let polarizedLowPct: Double = totalActiveMilli > 0
            ? (Double(z1Milli + z2Milli) / Double(totalActiveMilli)) * 100.0
            : 0.0

        return ZoneDistribution(
            z1Minutes: Int((Double(z1Milli) / 60_000.0).rounded()),
            z2Minutes: Int((Double(z2Milli) / 60_000.0).rounded()),
            z3Minutes: Int((Double(z3Milli) / 60_000.0).rounded()),
            z4Minutes: Int((Double(z4Milli) / 60_000.0).rounded()),
            z5Minutes: Int((Double(z5Milli) / 60_000.0).rounded()),
            polarizedLowIntensityPct: polarizedLowPct
        )
    }

    /// Circular standard deviation (in minutes) of sleep midpoints over the 7-day window.
    /// Uses circular mean on the 24-hour clock to handle midnight wrap cleanly without discontinuity.
    private static func computeCircadianMidpointDriftMinutes(days: [DaySummary]) -> Double? {
        var angles: [Double] = []
        angles.reserveCapacity(days.count)

        for day in days {
            guard let sleep = day.sleep,
                  !sleep.nap,
                  let startDate = parseISODate(sleep.start),
                  let endDate = parseISODate(sleep.end),
                  endDate >= startDate else {
                continue
            }

            let midpoint = startDate.addingTimeInterval(endDate.timeIntervalSince(startDate) / 2.0)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = parseTimezoneOffset(sleep.timezoneOffset)
            let comps = calendar.dateComponents([.hour, .minute, .second], from: midpoint)
            let minutesFromMidnight = Double(comps.hour ?? 0) * 60.0
                + Double(comps.minute ?? 0)
                + Double(comps.second ?? 0) / 60.0
            let wrappedMinutes = minutesFromMidnight.truncatingRemainder(dividingBy: 1440.0)
            let angle = (wrappedMinutes / 1440.0) * (2.0 * .pi)
            angles.append(angle)
        }

        guard angles.count >= 2 else { return nil }

        let sinSum = angles.reduce(0.0) { $0 + sin($1) }
        let cosSum = angles.reduce(0.0) { $0 + cos($1) }
        let meanAngle = atan2(sinSum, cosSum)

        let minuteDeviations = angles.map { angle -> Double in
            let diffRad = atan2(sin(angle - meanAngle), cos(angle - meanAngle))
            return (diffRad / (2.0 * .pi)) * 1440.0
        }

        let variance = minuteDeviations.reduce(0.0) { $0 + $1 * $1 } / Double(minuteDeviations.count)
        return sqrt(max(0.0, variance))
    }

    private static func formatHabitSummary(_ impact: HabitImpact) -> String {
        let dRec = impact.deltaRecovery ?? 0.0
        let recText = formatSigned(dRec)
        guard let dHrv = impact.deltaHrv else { return coreText("\(impact.label) (\(recText)% Recovery)") }
        let hrvText = formatSigned(dHrv)
        return coreText("\(impact.label) (\(recText)% Recovery, \(hrvText) ms VFC)")
    }

    private static func formatSigned(_ value: Double) -> String {
        if abs(value - value.rounded()) < 0.05 {
            let rounded = value.rounded()
            return String(format: "%+.0f", rounded == -0.0 ? 0.0 : rounded)
        }
        return String(format: "%+.1f", value)
    }

    // MARK: - Math & Date Utilities

    private static func mean(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0.0 }
        return values.reduce(0.0, +) / Double(values.count)
    }

    private static func standardDeviation(_ values: [Double]) -> Double {
        guard values.count > 1 else { return 0.0 }
        let avg = mean(values)
        let variance = values.reduce(0.0) { acc, val in
            let diff = val - avg
            return acc + diff * diff
        } / Double(values.count)
        return sqrt(max(0.0, variance))
    }

    private static func parseISODate(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) {
            return date
        }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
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

    /// One decimal, with the decimal mark of the app's language.
    private static func decimal(_ value: Double) -> String {
        let text = String(format: "%.1f", value)
        return AppLanguage.current == .french ? text.replacingOccurrences(of: ".", with: ",") : text
    }
}

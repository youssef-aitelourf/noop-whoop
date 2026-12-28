import Foundation

// MARK: - Rolling 24-Hour Intraday Biometrics

public struct Intraday24hPoint: Equatable, Sendable, Identifiable {
    /// Minute epoch (`timestamp / 60`).
    public let id: Int64
    /// Unix seconds at the start of the minute (`id * 60`).
    public let timestamp: Int64
    /// Mean heart rate (bpm) over valid on-wrist samples in this minute.
    public let heartRateAvg: Double
    /// rMSSD (ms) over a 5-minute rolling window centered on this minute, or `nil` if fewer than 10 valid NN diffs.
    public let hrvRmssdMs: Double?
    /// Mean `abs(|g| - 1.0)` over this minute when accelerometer magnitude is present, otherwise `nil`.
    public let motionG: Double?

    public init(
        id: Int64,
        timestamp: Int64,
        heartRateAvg: Double,
        hrvRmssdMs: Double?,
        motionG: Double?
    ) {
        self.id = id
        self.timestamp = timestamp
        self.heartRateAvg = heartRateAvg
        self.hrvRmssdMs = hrvRmssdMs
        self.motionG = motionG
    }
}

public struct IntradayZoneBucket: Equatable, Sendable, Identifiable {
    public let id: Int
    public let label: String
    public let minutes: Int
    public let fraction: Double

    public init(id: Int, label: String, minutes: Int, fraction: Double) {
        self.id = id
        self.label = label
        self.minutes = minutes
        self.fraction = fraction
    }
}

public struct Intraday24hSummary: Equatable, Sendable {
    public static let windowDurationSeconds: Int64 = 86_400

    public let windowStart: Int64
    public let windowEnd: Int64
    public let points: [Intraday24hPoint]
    public let latestHR: Int?
    public let minHR: Int?
    public let maxHR: Int?
    public let restingHR: Int?
    public let hrvRmssdMs: Double?
    public let onWristPercent: Double?
    public let zones: [IntradayZoneBucket]
    public let totalSamples: Int

    public init(
        windowStart: Int64,
        windowEnd: Int64,
        points: [Intraday24hPoint],
        latestHR: Int?,
        minHR: Int?,
        maxHR: Int?,
        restingHR: Int?,
        hrvRmssdMs: Double?,
        onWristPercent: Double?,
        zones: [IntradayZoneBucket],
        totalSamples: Int
    ) {
        self.windowStart = windowStart
        self.windowEnd = windowEnd
        self.points = points
        self.latestHR = latestHR
        self.minHR = minHR
        self.maxHR = maxHR
        self.restingHR = restingHR
        self.hrvRmssdMs = hrvRmssdMs
        self.onWristPercent = onWristPercent
        self.zones = zones
        self.totalSamples = totalSamples
    }

    public static let emptyZones: [IntradayZoneBucket] = [
        IntradayZoneBucket(id: 0, label: "Z0–Z1", minutes: 0, fraction: 0),
        IntradayZoneBucket(id: 1, label: "Z2", minutes: 0, fraction: 0),
        IntradayZoneBucket(id: 2, label: "Z3", minutes: 0, fraction: 0),
        IntradayZoneBucket(id: 3, label: "Z4–Z5", minutes: 0, fraction: 0),
    ]

    public static let empty = Intraday24hSummary(
        windowStart: 0,
        windowEnd: 0,
        points: [],
        latestHR: nil,
        minHR: nil,
        maxHR: nil,
        restingHR: nil,
        hrvRmssdMs: nil,
        onWristPercent: nil,
        zones: emptyZones,
        totalSamples: 0
    )

    /// Builds a rolling 24-hour summary ending at `now` from raw BLE sensor samples.
    /// Never invents values: missing or invalid data stays `nil` or `0`.
    public static func build(
        from samples: [BleSensorSample],
        maxHeartRate: Int,
        now: Date = Date()
    ) -> Intraday24hSummary {
        let windowEnd = Int64(now.timeIntervalSince1970)
        let windowStart = windowEnd - windowDurationSeconds

        // Deduplicate by timestamp within the exact [windowStart, windowEnd] range.
        var byTimestamp: [Int64: BleSensorSample] = [:]
        byTimestamp.reserveCapacity(samples.count)

        for sample in samples {
            guard sample.timestamp >= windowStart, sample.timestamp <= windowEnd else { continue }
            if let existing = byTimestamp[sample.timestamp] {
                if shouldPrefer(sample, over: existing) {
                    byTimestamp[sample.timestamp] = sample
                }
            } else {
                byTimestamp[sample.timestamp] = sample
            }
        }

        let inWindow = byTimestamp.values.sorted { $0.timestamp < $1.timestamp }
        guard !inWindow.isEmpty else {
            return Intraday24hSummary(
                windowStart: windowStart,
                windowEnd: windowEnd,
                points: [],
                latestHR: nil,
                minHR: nil,
                maxHR: nil,
                restingHR: nil,
                hrvRmssdMs: nil,
                onWristPercent: nil,
                zones: emptyZones,
                totalSamples: 0
            )
        }

        let onWristCount = inWindow.reduce(0) { $0 + ($1.skinContact ? 1 : 0) }
        let validSamples = inWindow.filter { $0.skinContact && (25...250).contains($0.heartRate) }

        guard !validSamples.isEmpty else {
            return Intraday24hSummary(
                windowStart: windowStart,
                windowEnd: windowEnd,
                points: [],
                latestHR: nil,
                minHR: nil,
                maxHR: nil,
                restingHR: nil,
                hrvRmssdMs: nil,
                onWristPercent: nil,
                zones: emptyZones,
                totalSamples: inWindow.count
            )
        }

        let onWristPercent = (Double(onWristCount) / Double(inWindow.count)) * 100.0

        // Group valid samples by minute epoch.
        var byMinute: [Int64: [BleSensorSample]] = [:]
        byMinute.reserveCapacity(min(validSamples.count, 1_441))
        for sample in validSamples {
            let minuteEpoch = floorDiv(sample.timestamp, 60)
            byMinute[minuteEpoch, default: []].append(sample)
        }

        let sortedMinutes = byMinute.keys.sorted()
        var points: [Intraday24hPoint] = []
        points.reserveCapacity(sortedMinutes.count)

        for minute in sortedMinutes {
            guard let bucket = byMinute[minute], !bucket.isEmpty else { continue }

            let hrSum = bucket.reduce(0.0) { $0 + Double($1.heartRate) }
            let hrAvg = hrSum / Double(bucket.count)

            var motionSum = 0.0
            var motionCount = 0
            for sample in bucket {
                if let accel = sample.accelMagnitudeG, accel.isFinite {
                    motionSum += abs(abs(accel) - 1.0)
                    motionCount += 1
                }
            }
            let motionG: Double? = motionCount > 0 ? (motionSum / Double(motionCount)) : nil

            // 5-minute rolling window centered on `minute`: [minute - 2, minute + 2]
            var windowRRs: [Int] = []
            var prevTimestamp: Int64?
            for offset in Int64(-2)...Int64(2) {
                guard let neighbor = byMinute[minute + offset] else { continue }
                for sample in neighbor {
                    guard !sample.rrIntervalsMs.isEmpty else { continue }
                    if let prev = prevTimestamp, sample.timestamp - prev > 5 {
                        // Break continuity across gaps > 5 s so non-adjacent beats are never paired.
                        windowRRs.append(0)
                    }
                    windowRRs.append(contentsOf: sample.rrIntervalsMs)
                    prevTimestamp = sample.timestamp
                }
            }
            let pointHrv = LocalBiometricScorer.computeRMSSD(rrIntervalsMs: windowRRs)

            points.append(
                Intraday24hPoint(
                    id: minute,
                    timestamp: minute * 60,
                    heartRateAvg: hrAvg,
                    hrvRmssdMs: pointHrv,
                    motionG: motionG
                )
            )
        }

        // Summary HR stats on valid on-wrist samples.
        let latestHR = validSamples.last?.heartRate
        let sortedHRs = validSamples.map { Double($0.heartRate) }.sorted()
        let minHR = sortedHRs.first.map { Int($0.rounded()) }
        let maxHR = sortedHRs.last.map { Int($0.rounded()) }
        let restingHR = Int(interpolatedPercentile(sortedHRs, p: 0.05).rounded())

        // Window-wide HRV rMSSD on contiguous RR intervals.
        let contiguousRRs = collectContiguousRRs(from: validSamples)
        let summaryHrv = LocalBiometricScorer.computeRMSSD(rrIntervalsMs: contiguousRRs)

        // HR Zones on 1 Hz samples grouped into 4 readable buckets: Z0-Z1, Z2, Z3, Z4-Z5.
        let strainResult = LocalBiometricScorer.computeStrain(
            heartRates: validSamples.map(\.heartRate),
            maxHeartRate: maxHeartRate,
            sampleIntervalSeconds: 1.0
        )
        let z = strainResult.zones
        let z01Milli = z.zoneZeroMilli + z.zoneOneMilli
        let z2Milli = z.zoneTwoMilli
        let z3Milli = z.zoneThreeMilli
        let z45Milli = z.zoneFourMilli + z.zoneFiveMilli
        let totalZoneMilli = z01Milli + z2Milli + z3Milli + z45Milli

        let zones: [IntradayZoneBucket]
        if totalZoneMilli > 0 {
            let total = Double(totalZoneMilli)
            zones = [
                IntradayZoneBucket(
                    id: 0,
                    label: "Z0–Z1",
                    minutes: Int((Double(z01Milli) / 60_000.0).rounded()),
                    fraction: Double(z01Milli) / total
                ),
                IntradayZoneBucket(
                    id: 1,
                    label: "Z2",
                    minutes: Int((Double(z2Milli) / 60_000.0).rounded()),
                    fraction: Double(z2Milli) / total
                ),
                IntradayZoneBucket(
                    id: 2,
                    label: "Z3",
                    minutes: Int((Double(z3Milli) / 60_000.0).rounded()),
                    fraction: Double(z3Milli) / total
                ),
                IntradayZoneBucket(
                    id: 3,
                    label: "Z4–Z5",
                    minutes: Int((Double(z45Milli) / 60_000.0).rounded()),
                    fraction: Double(z45Milli) / total
                ),
            ]
        } else {
            zones = emptyZones
        }

        return Intraday24hSummary(
            windowStart: windowStart,
            windowEnd: windowEnd,
            points: points,
            latestHR: latestHR,
            minHR: minHR,
            maxHR: maxHR,
            restingHR: restingHR,
            hrvRmssdMs: summaryHrv,
            onWristPercent: onWristPercent,
            zones: zones,
            totalSamples: inWindow.count
        )
    }

    // MARK: - Helpers

    private static func shouldPrefer(_ candidate: BleSensorSample, over existing: BleSensorSample) -> Bool {
        if candidate.skinContact && !existing.skinContact { return true }
        if !candidate.skinContact && existing.skinContact { return false }
        if candidate.source == .historical && existing.source != .historical { return true }
        if existing.rrIntervalsMs.isEmpty && !candidate.rrIntervalsMs.isEmpty { return true }
        return false
    }

    private static func collectContiguousRRs(from sortedSamples: [BleSensorSample]) -> [Int] {
        var rrs: [Int] = []
        var prevTimestamp: Int64?
        for sample in sortedSamples {
            guard !sample.rrIntervalsMs.isEmpty else { continue }
            if let prev = prevTimestamp, sample.timestamp - prev > 5 {
                rrs.append(0)
            }
            rrs.append(contentsOf: sample.rrIntervalsMs)
            prevTimestamp = sample.timestamp
        }
        return rrs
    }

    private static func interpolatedPercentile(_ sortedValues: [Double], p: Double) -> Double {
        guard !sortedValues.isEmpty else { return 0 }
        let clampedP = min(1.0, max(0.0, p))
        let pos = clampedP * Double(sortedValues.count - 1)
        let lower = Int(floor(pos))
        let upper = Int(ceil(pos))
        if lower == upper {
            return sortedValues[lower]
        }
        let weight = pos - Double(lower)
        return sortedValues[lower] * (1.0 - weight) + sortedValues[upper] * weight
    }

    private static func floorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
        let q = value / divisor
        let r = value % divisor
        return (r != 0 && ((r < 0) != (divisor < 0))) ? q - 1 : q
    }
}

import Foundation

// MARK: - Interactive Sleep Hypnogram Lookup

/// Resolves any scrubbed timestamp along a sleep hypnogram to its exact stage segment
/// or explicitly reports a missing/off-wrist (`stage == nil`) gap.
public enum SleepHypnogramLookup {
    public struct Reading: Equatable, Sendable {
        public let unix: Int64
        /// `nil` means missing / off-wrist telemetry (`noData`), never fabricated sleep.
        public let stage: WhoopSleepStage?
        public let segmentStart: Int64
        public let segmentEnd: Int64

        public var durationSeconds: Int64 { max(0, segmentEnd - segmentStart) }

        public init(unix: Int64, stage: WhoopSleepStage?, segmentStart: Int64, segmentEnd: Int64) {
            self.unix = unix
            self.stage = stage
            self.segmentStart = segmentStart
            self.segmentEnd = segmentEnd
        }
    }

    public static func timestamp(atFraction fraction: Double, in stages: [WhoopSleepStageSegment]) -> Int64? {
        guard let first = stages.first, let last = stages.last else { return nil }
        let start = first.startUnix
        let end = max(start + 1, last.endUnix)
        let clamped = min(1.0, max(0.0, fraction.isFinite ? fraction : 0.0))
        return start + Int64((Double(end - start) * clamped).rounded())
    }

    public static func reading(at unix: Int64, in stages: [WhoopSleepStageSegment]) -> Reading? {
        guard let first = stages.first, let last = stages.last else { return nil }
        let clamped = min(max(unix, first.startUnix), last.endUnix)

        for seg in stages {
            if clamped >= seg.startUnix && clamped <= seg.endUnix {
                return Reading(unix: clamped, stage: seg.stage, segmentStart: seg.startUnix, segmentEnd: seg.endUnix)
            }
        }

        // Check if timestamp falls inside a gap between consecutive segments (off-wrist / noData).
        for idx in 0..<(stages.count - 1) {
            let prev = stages[idx]
            let next = stages[idx + 1]
            if clamped > prev.endUnix && clamped < next.startUnix {
                return Reading(unix: clamped, stage: nil, segmentStart: prev.endUnix, segmentEnd: next.startUnix)
            }
        }

        return Reading(unix: clamped, stage: last.stage, segmentStart: last.startUnix, segmentEnd: last.endUnix)
    }
}

// MARK: - Interactive Biometric Time-Series Aggregation (1 h / 6 h / 24 h / 7 d)

public enum BiometricRangeWindow: String, CaseIterable, Identifiable, Sendable {
    case hour1
    case hours6
    case hours24
    case days7

    public var id: String { rawValue }

    /// Short localized label for segmented pickers.
    public var shortLabel: String {
        switch self {
        case .hour1: "1 h"
        case .hours6: "6 h"
        case .hours24: "24 h"
        case .days7: "7 j"
        }
    }

    public var durationSeconds: Int64 {
        switch self {
        case .hour1: 3_600
        case .hours6: 21_600
        case .hours24: 86_400
        case .days7: 7 * 86_400
        }
    }

    /// Bucket size in seconds. `hour1` uses fine 10 s instantaneous samples; longer ranges average per bucket.
    public var bucketSeconds: Int64 {
        switch self {
        case .hour1: 10
        case .hours6: 120
        case .hours24: 300
        case .days7: 1_800
        }
    }

    /// True when each point displays an instantaneous sample rather than a multi-minute average.
    public var isInstantaneous: Bool {
        self == .hour1
    }

    /// Max gap in seconds beyond which two consecutive points must NOT be connected by a line.
    public var maxLineGapSeconds: Int64 {
        max(180, bucketSeconds * 3)
    }
}

public struct BiometricTimePoint: Equatable, Sendable, Identifiable {
    public let id: Int64
    public let timestamp: Int64
    public let value: Double
    public let min: Double
    public let max: Double
    public let sampleCount: Int
    public let isInstantaneous: Bool

    public init(
        id: Int64,
        timestamp: Int64,
        value: Double,
        min: Double,
        max: Double,
        sampleCount: Int,
        isInstantaneous: Bool
    ) {
        self.id = id
        self.timestamp = timestamp
        self.value = value
        self.min = min
        self.max = max
        self.sampleCount = sampleCount
        self.isInstantaneous = isInstantaneous
    }
}

public enum BiometricTimeSeries {
    /// Builds a clean on-wrist heart-rate series for the requested range window.
    /// Never invents missing points; filters out off-wrist and out-of-range (`<25` or `>250` bpm) rows.
    public static func heartRate(
        from samples: [BleSensorSample],
        window: BiometricRangeWindow,
        now: Date = Date()
    ) -> [BiometricTimePoint] {
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - window.durationSeconds
        return aggregate(
            samples: samples,
            startUnix: startUnix,
            endUnix: endUnix,
            window: window
        ) { sample in
            guard sample.skinContact, (25...250).contains(sample.heartRate) else { return nil }
            return Double(sample.heartRate)
        }
    }

    /// Generic time-bucket aggregator for any per-sample biometric extractor (HR, skin temp delta, etc.).
    public static func aggregate(
        samples: [BleSensorSample],
        startUnix: Int64,
        endUnix: Int64,
        window: BiometricRangeWindow,
        extract: (BleSensorSample) -> Double?
    ) -> [BiometricTimePoint] {
        guard endUnix > startUnix else { return [] }
        let bucket = max(1, window.bucketSeconds)

        var grouped: [Int64: (sum: Double, min: Double, max: Double, count: Int, lastTs: Int64, lastVal: Double)] = [:]
        for s in samples {
            guard s.timestamp >= startUnix, s.timestamp <= endUnix, let val = extract(s), val.isFinite else {
                continue
            }
            let key = (s.timestamp / bucket) * bucket
            if var cur = grouped[key] {
                cur.sum += val
                if val < cur.min { cur.min = val }
                if val > cur.max { cur.max = val }
                cur.count += 1
                if s.timestamp >= cur.lastTs {
                    cur.lastTs = s.timestamp
                    cur.lastVal = val
                }
                grouped[key] = cur
            } else {
                grouped[key] = (val, val, val, 1, s.timestamp, val)
            }
        }

        return grouped.keys.sorted().map { key in
            let g = grouped[key]!
            let value = window.isInstantaneous ? g.lastVal : (g.sum / Double(g.count))
            let ts = window.isInstantaneous ? g.lastTs : (key + bucket / 2)
            return BiometricTimePoint(
                id: key,
                timestamp: ts,
                value: value,
                min: g.min,
                max: g.max,
                sampleCount: g.count,
                isInstantaneous: window.isInstantaneous
            )
        }
    }

    /// Finds the closest recorded point to `timestamp`, returning `nil` if `timestamp` is inside a large gap.
    public static func nearestPoint(
        to timestamp: Int64,
        in points: [BiometricTimePoint],
        maxDistanceSeconds: Int64
    ) -> BiometricTimePoint? {
        guard !points.isEmpty else { return nil }
        var lo = 0
        var hi = points.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if points[mid].timestamp < timestamp {
                lo = mid + 1
            } else {
                hi = mid
            }
        }
        var best = points[lo]
        var bestDist = abs(best.timestamp - timestamp)
        if lo > 0 {
            let prev = points[lo - 1]
            let prevDist = abs(prev.timestamp - timestamp)
            if prevDist < bestDist {
                best = prev
                bestDist = prevDist
            }
        }
        return bestDist <= maxDistanceSeconds ? best : nil
    }
}

import Foundation

// MARK: - Nocturnal & Intraday Respiratory Rate (RSA from R-R intervals)

/// Estimates respiratory rate in breaths per minute (rpm) from beat-to-beat R-R intervals
/// using Respiratory Sinus Arrhythmia (RSA) spectral peak detection in the 0.15–0.40 Hz band (9–24 rpm).
///
/// Works from Night 1 with zero external dependencies and never invents a rate when R-R coverage is insufficient.
public enum RespiratoryRateEstimator {
    private static let minFrequencyHz = 0.15 // 9 rpm
    private static let maxFrequencyHz = 0.40 // 24 rpm
    private static let samplePeriodSec = 0.25 // 4 Hz
    private static let windowSec: Int64 = 180
    private static let stepSec: Int64 = 60
    private static let highRegularityThreshold = 0.12

    /// Returns the median nocturnal respiratory rate (rpm, rounded to 0.1) over `[startUnix, endUnix]`,
    /// or `nil` when fewer than 3 valid RSA windows exist.
    public static func estimateNocturnalRPM(
        from samples: [BleSensorSample],
        startUnix: Int64,
        endUnix: Int64
    ) -> Double? {
        guard endUnix - startUnix >= windowSec else { return nil }
        var rrBySec: [Int64: [Double]] = [:]
        for s in samples where s.skinContact && s.timestamp >= startUnix && s.timestamp <= endUnix && !s.rrIntervalsMs.isEmpty {
            let valid = s.rrIntervalsMs.compactMap { r -> Double? in
                (300...2000).contains(r) ? Double(r) : nil
            }
            if !valid.isEmpty {
                rrBySec[s.timestamp, default: []].append(contentsOf: valid)
            }
        }
        guard !rrBySec.isEmpty else { return nil }

        var allRPMs: [Double] = []
        var highRegRPMs: [Double] = []
        let halfWin = windowSec / 2
        var center = startUnix + halfWin
        while center <= endUnix - halfWin {
            if let est = estimateWindowRPM(rrBySec: rrBySec, from: center - halfWin, to: center + halfWin) {
                allRPMs.append(est.rpm)
                if est.regularity >= highRegularityThreshold {
                    highRegRPMs.append(est.rpm)
                }
            }
            center += stepSec
        }

        let pool = highRegRPMs.count >= 5 ? highRegRPMs : allRPMs
        guard pool.count >= 3 else { return nil }
        let sorted = pool.sorted()
        let mid = sorted.count / 2
        let med = sorted.count % 2 == 1 ? sorted[mid] : 0.5 * (sorted[mid - 1] + sorted[mid])
        guard med >= 8.0 && med <= 28.0 else { return nil }
        return (med * 10.0).rounded() / 10.0
    }

    /// Builds a navigable respiratory rate time series over the requested window for detail charts.
    public static func series(
        from samples: [BleSensorSample],
        window: BiometricRangeWindow,
        now: Date = Date()
    ) -> [BiometricTimePoint] {
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - window.durationSeconds
        var rrBySec: [Int64: [Double]] = [:]
        for s in samples where s.skinContact && s.timestamp >= startUnix && s.timestamp <= endUnix && !s.rrIntervalsMs.isEmpty {
            let valid = s.rrIntervalsMs.compactMap { r -> Double? in
                (300...2000).contains(r) ? Double(r) : nil
            }
            if !valid.isEmpty {
                rrBySec[s.timestamp, default: []].append(contentsOf: valid)
            }
        }
        guard !rrBySec.isEmpty else { return [] }

        let bucket: Int64 = switch window {
        case .hour1: 180
        case .hours6: 600
        case .hours24: 1_800
        case .days7: 7_200
        }
        var grouped: [Int64: [Double]] = [:]
        let halfWin = windowSec / 2
        let evalStep: Int64 = window == .days7 ? 600 : 180
        var center = startUnix + halfWin
        while center <= endUnix - halfWin {
            if let est = estimateWindowRPM(rrBySec: rrBySec, from: center - halfWin, to: center + halfWin),
               est.regularity >= highRegularityThreshold {
                let key = (center / bucket) * bucket
                grouped[key, default: []].append(est.rpm)
            }
            center += evalStep
        }

        return grouped.keys.sorted().compactMap { key in
            guard let vals = grouped[key], !vals.isEmpty else { return nil }
            let sorted = vals.sorted()
            let med = sorted[sorted.count / 2]
            return BiometricTimePoint(
                id: key,
                timestamp: key + bucket / 2,
                value: (med * 10.0).rounded() / 10.0,
                min: sorted.first!,
                max: sorted.last!,
                sampleCount: vals.count,
                isInstantaneous: window == .hour1
            )
        }
    }

    private static func estimateWindowRPM(
        rrBySec: [Int64: [Double]],
        from lo: Int64,
        to hi: Int64
    ) -> (rpm: Double, regularity: Double)? {
        var beats: [(Double, Double)] = []
        for ts in lo..<hi {
            if let vals = rrBySec[ts] {
                let dts = Double(ts)
                for v in vals { beats.append((dts, v)) }
            }
        }
        guard beats.count >= 30 else { return nil }
        let t0 = beats.first!.0
        let tN = beats.last!.0
        guard tN - t0 >= 60.0 else { return nil }
        let n = Int(ceil((tN - t0) / samplePeriodSec - 1e-9))
        guard n >= 64 else { return nil }

        var y = [Double](repeating: 0, count: n)
        var seg = 0
        for i in 0..<n {
            let t = t0 + samplePeriodSec * Double(i)
            while seg < beats.count - 2 && beats[seg + 1].0 < t { seg += 1 }
            let ta = beats[seg].0, tb = beats[seg + 1].0
            let va = beats[seg].1, vb = beats[seg + 1].1
            y[i] = tb <= ta ? va : va + min(max((t - ta) / (tb - ta), 0.0), 1.0) * (vb - va)
        }

        let mean = y.reduce(0, +) / Double(n)
        let denom = Double(max(1, n - 1))
        for i in 0..<n {
            let hann = 0.5 - 0.5 * cos(2.0 * Double.pi * Double(i) / denom)
            y[i] = (y[i] - mean) * hann
        }

        let kLo = max(1, Int(ceil(minFrequencyHz * samplePeriodSec * Double(n))))
        let kHi = Int(floor(maxFrequencyHz * samplePeriodSec * Double(n)))
        guard kHi >= kLo else { return nil }

        var bestK = kLo
        var bestP = -1.0
        var sumP = 0.0
        for k in kLo...kHi {
            let w = -2.0 * Double.pi * Double(k) / Double(n)
            var re = 0.0, im = 0.0
            for j in 0..<n {
                let a = w * Double(j)
                re += y[j] * cos(a)
                im += y[j] * sin(a)
            }
            let p = re * re + im * im
            sumP += p
            if p > bestP {
                bestP = p
                bestK = k
            }
        }
        guard sumP > 0 else { return nil }
        let freqHz = Double(bestK) / (samplePeriodSec * Double(n))
        return (freqHz * 60.0, bestP / sumP)
    }
}

// MARK: - WHOOP 4.0 Skin Temperature (v24 frame[76] in 0.1 °C, strict parity with Python)

/// WHOOP 4.0 skin temperature estimator using `skinTempV24DeciC` (v24 `frame[76]`, direct tenths of °C,
/// no anchor needed, per OpenStrap/protocol#90 & ryanbr/noop#2945: nocturnal worn plateau ~33.5–35.0 °C,
/// off-wrist ~21–24 °C). Legacy `frame[72]` is deprecated as non-temperature and never used.
public enum Whoop4SkinTempEstimator {
    public static let defaultAnchorRaw: Double = 826.0
    public static let anchorCelsius: Double = 33.0
    public static let slopeCPerRaw: Double = 0.05
    public static let validWornRawRange: ClosedRange<Int> = 600...1999
    public static let validV24NocturnalDeciCRange: ClosedRange<Int> = 280...420
    public static let validV24IntradayDeciCRange: ClosedRange<Int> = 200...450
    public static let validCelsiusRange: ClosedRange<Double> = 28.0...42.0

    public static func deviceAnchorRaw(from samples: [BleSensorSample]) -> Double? {
        let valid = samples.compactMap { s -> Int? in
            guard s.skinContact, let raw = s.skinTempRaw, validWornRawRange.contains(raw) else { return nil }
            return raw
        }
        guard valid.count >= 60 else { return nil }
        let sorted = valid.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 1 ? Double(sorted[mid]) : 0.5 * Double(sorted[mid - 1] + sorted[mid])
    }

    public static func celsiusFromV24(deciC: Int, allowAmbientRange: Bool = false) -> Double? {
        let range = allowAmbientRange ? validV24IntradayDeciCRange : validV24NocturnalDeciCRange
        guard range.contains(deciC) else { return nil }
        return Double(deciC) / 10.0
    }

    public static func celsius(raw: Int, anchorRaw: Double) -> Double? {
        guard validWornRawRange.contains(raw) else { return nil }
        let value = anchorCelsius + (Double(raw) - anchorRaw) * slopeCPerRaw
        guard value.isFinite, validCelsiusRange.contains(value) else { return nil }
        return (value * 100.0).rounded() / 100.0
    }

    public static func estimateNocturnalCelsius(
        from samples: [BleSensorSample],
        startUnix: Int64,
        endUnix: Int64,
        anchorRaw: Double = defaultAnchorRaw
    ) -> Double? {
        // Strict v24 frame[76] (0.1 °C direct, no anchor) — exact parity with Python `sleep_scorer`.
        // Frame[72] is deprecated as non-temperature (OpenStrap/edge#935, ryanbr/noop#2945) and never used.
        // Integer half-away median on deci-°C avoids IEEE-754 decimal representation drift (e.g. 34.35).
        _ = anchorRaw
        let v24Deci = samples.compactMap { s -> Int? in
            guard s.skinContact,
                  s.timestamp >= startUnix,
                  s.timestamp <= endUnix,
                  let deciC = s.skinTempV24DeciC,
                  validV24NocturnalDeciCRange.contains(deciC) else { return nil }
            return deciC
        }
        guard v24Deci.count >= 30 else { return nil }
        let sorted = v24Deci.sorted()
        let mid = sorted.count / 2
        let medDeci = sorted.count % 2 == 1
            ? sorted[mid]
            : (sorted[mid - 1] + sorted[mid] + 1) / 2
        return Double(medDeci) / 10.0
    }

    public static func series(
        from samples: [BleSensorSample],
        anchorRaw: Double = defaultAnchorRaw,
        window: BiometricRangeWindow,
        now: Date = Date()
    ) -> [BiometricTimePoint] {
        _ = anchorRaw
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - window.durationSeconds
        return BiometricTimeSeries.aggregate(
            samples: samples,
            startUnix: startUnix,
            endUnix: endUnix,
            window: window
        ) { sample in
            guard sample.skinContact, let deciC = sample.skinTempV24DeciC else { return nil }
            return celsiusFromV24(deciC: deciC, allowAmbientRange: true)
        }
    }
}

// MARK: - WHOOP 4.0 SpO2 Estimator (v24 frame[86] duty-cycled optical windows)

/// Estimates nocturnal and intraday blood oxygen saturation (SpO2 %) from WHOOP 4.0 v24 `frame[86]`
/// duty-cycled optical measurement bursts (~20–30 s every ~19 min while optical slots 2/3 are active).
///
/// Follows the OpenStrap/protocol#90 & ryanbr/noop#2945 window aggregation rules:
/// - Deduplicates per-second timestamps and groups contiguous bursts (`gap <= 60 s`).
/// - Rejects short unlocked glitches (`sampleCount < 5`).
/// - Aggregates each window by its median, then aggregates the night by the median of window medians
///   (requiring `>= 2` locked windows), so dense bursts cannot outvote sparse ones.
public enum Whoop4SpO2Estimator {
    public struct LockedWindow: Equatable, Sendable {
        public let startUnix: Int64
        public let endUnix: Int64
        public let midUnix: Int64
        public let medianPct: Double
        public let minPct: Int
        public let maxPct: Int
        public let sampleCount: Int
    }

    public static let validPctRange: ClosedRange<Int> = 70...100
    public static let maxWindowGapSec: Int64 = 60
    public static let minLockedSamplesPerWindow: Int = 5
    public static let minWindowsForNight: Int = 2

    /// Extracts quality-gated (`>= 5` locked seconds) SpO2 windows in `[startUnix, endUnix]`.
    public static func extractLockedWindows(
        from samples: [BleSensorSample],
        startUnix: Int64,
        endUnix: Int64
    ) -> [LockedWindow] {
        guard startUnix <= endUnix else { return [] }
        // Deduplicate by timestamp (keeping valid worn in-band readings)
        var bySec: [Int64: Int] = [:]
        for s in samples {
            guard s.skinContact,
                  s.timestamp >= startUnix,
                  s.timestamp <= endUnix,
                  let pct = s.spo2CandidatePct,
                  validPctRange.contains(pct) else { continue }
            bySec[s.timestamp] = pct
        }
        guard bySec.count >= minLockedSamplesPerWindow else { return [] }
        let ordered = bySec.keys.sorted().map { ($0, bySec[$0]!) }

        var groups: [[(Int64, Int)]] = []
        var current: [(Int64, Int)] = [ordered[0]]
        for item in ordered.dropFirst() {
            if item.0 - current[current.count - 1].0 <= maxWindowGapSec {
                current.append(item)
            } else {
                groups.append(current)
                current = [item]
            }
        }
        groups.append(current)

        return groups.compactMap { group -> LockedWindow? in
            guard group.count >= minLockedSamplesPerWindow else { return nil }
            let vals = group.map(\.1).sorted()
            let midIdx = vals.count / 2
            let med = vals.count % 2 == 1
                ? Double(vals[midIdx])
                : 0.5 * Double(vals[midIdx - 1] + vals[midIdx])
            let start = group.first!.0
            let end = group.last!.0
            return LockedWindow(
                startUnix: start,
                endUnix: end,
                midUnix: group[group.count / 2].0,
                medianPct: med,
                minPct: vals.first!,
                maxPct: vals.last!,
                sampleCount: group.count
            )
        }
    }

    /// Returns the nightly SpO2 % (median of locked window medians, rounded to 0.1 %)
    /// over `[startUnix, endUnix]`, or `nil` when fewer than `minWindowsForNight` locked windows exist.
    public static func estimateNocturnalPct(
        from samples: [BleSensorSample],
        startUnix: Int64,
        endUnix: Int64
    ) -> Double? {
        let windows = extractLockedWindows(from: samples, startUnix: startUnix, endUnix: endUnix)
        guard windows.count >= minWindowsForNight else { return nil }
        let meds = windows.map(\.medianPct).sorted()
        let mid = meds.count / 2
        let nightMed = meds.count % 2 == 1 ? meds[mid] : 0.5 * (meds[mid - 1] + meds[mid])
        return (nightMed * 10.0).rounded() / 10.0
    }

    /// Builds a navigable SpO2 series (one point per locked measurement window) for detail charts.
    public static func series(
        from samples: [BleSensorSample],
        window: BiometricRangeWindow,
        now: Date = Date()
    ) -> [BiometricTimePoint] {
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - window.durationSeconds
        return extractLockedWindows(from: samples, startUnix: startUnix, endUnix: endUnix).map { w in
            BiometricTimePoint(
                id: w.midUnix,
                timestamp: w.midUnix,
                value: (w.medianPct * 10.0).rounded() / 10.0,
                min: Double(w.minPct),
                max: Double(w.maxPct),
                sampleCount: w.sampleCount,
                isInstantaneous: window == .hour1
            )
        }
    }
}

// MARK: - Multi-Window HRV (rMSSD) Detail Series

public extension BiometricTimeSeries {
    /// Builds a navigable HRV (rMSSD ms) series over 1 h / 6 h / 24 h / 7 d from raw BLE R-R intervals.
    static func hrvRmssd(
        from samples: [BleSensorSample],
        window: BiometricRangeWindow,
        now: Date = Date()
    ) -> [BiometricTimePoint] {
        let endUnix = Int64(now.timeIntervalSince1970)
        let startUnix = endUnix - window.durationSeconds
        let bucket: Int64 = switch window {
        case .hour1: 300
        case .hours6: 900
        case .hours24: 1_800
        case .days7: 7_200
        }

        var rrBuckets: [Int64: [Int]] = [:]
        for s in samples where s.skinContact && s.timestamp >= startUnix && s.timestamp <= endUnix && !s.rrIntervalsMs.isEmpty {
            let key = (s.timestamp / bucket) * bucket
            rrBuckets[key, default: []].append(contentsOf: s.rrIntervalsMs)
        }

        return rrBuckets.keys.sorted().compactMap { key in
            guard let rrs = rrBuckets[key],
                  let rmssd = LocalBiometricScorer.computeRMSSD(rrIntervalsMs: rrs) else { return nil }
            let rounded = (rmssd * 10.0).rounded() / 10.0
            return BiometricTimePoint(
                id: key,
                timestamp: key + bucket / 2,
                value: rounded,
                min: rounded,
                max: rounded,
                sampleCount: rrs.count,
                isInstantaneous: window == .hour1
            )
        }
    }
}

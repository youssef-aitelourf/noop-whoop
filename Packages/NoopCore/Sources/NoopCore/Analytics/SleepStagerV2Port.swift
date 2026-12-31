import Foundation

/// Pure Swift 6 port of NOOP 12's `SleepStagerV2` + 3D gravity stillness window detection,
/// adapted for `NoopCore` with zero external dependencies and audited post-V2 wake smoothing.
///
/// Requires 3D gravity vectors (`accelX`, `accelY`, `accelZ`) on `BleSensorSample`. When 3D
/// gravity is absent (older SQLite rows or synthetic fixtures), callers cleanly fall back to
/// `LocalBiometricScorer`'s 1D magnitude stager.
enum SleepStagerV2Port {

    struct Result: Sendable {
        let startUnix: Int64
        let endUnix: Int64
        let stageSummary: WhoopSleepStageSummary
        let stageSegments: [WhoopSleepStageSegment]
        let restingHeartRate: Double
        let rmssdMilli: Double?
    }

    // MARK: - Stage 0 (3D gravity stillness spine) constants

    private static let gravityStillThresholdG: Double = 0.01
    private static let stillWindowSec: Int = 15 * 60
    private static let stillFraction: Double = 0.70
    private static let maxBridgeGapSec: Int = 20 * 60
    private static let minSleepSec: Int = 90 * 60
    private static let minPreMidnightSec: Int = 180 * 60
    private static let maxSleepSpanSec: Int = 16 * 3600

    // MARK: - SleepStagerV2 constants (a priori physiological priors, matching NOOP 12)

    private static let stageNames = ["deep", "rem", "light", "awake"]
    private static let baseLogPrior: [String: Double] = [
        "light": log(0.50),
        "deep": log(0.15),
        "rem": log(0.22),
        "awake": log(0.10),
    ]
    private static let deepGateThresh: Double = 0.25
    private static let deepGateSlope: Double = 5.0
    private static let jerkFloorMoveMult: Double = 38.0
    private static let jerkFloorGateMult: Double = 55.0
    private static let motionGateBoost: Double = 2.0
    private static let respWeight: Double = 0.6
    private static let remLatencyPenalty: Double = 3.0
    private static let remLatencyMinutes: Double = 60.0
    private static let onsetSustainedEpochs: Int = 10

    private static let transition: [String: [String: Double]] = [
        "deep": ["deep": 0.86, "rem": 0.007, "light": 0.126, "awake": 0.007],
        "rem": ["deep": 0.005, "rem": 0.88, "light": 0.10, "awake": 0.015],
        "light": ["deep": 0.06, "rem": 0.06, "light": 0.85, "awake": 0.03],
        "awake": ["deep": 0.0, "rem": 0.0, "light": 0.10, "awake": 0.90],
    ]

    private struct GravSample {
        let ts: Int
        let x: Double
        let y: Double
        let z: Double
    }

    private struct Epoch {
        let start: Int
        let hr: Double?
        let hrVar: Double?
        let hrFlat11: Double?
        let moveFrac: Double
        let jerkMax: Double
        let respReg: Double?
        let clock: Double
        let jerkScale: Double
        let minutesSinceOnset: Double
    }

    private struct RespDFT {
        let kLo: Int
        let cosines: [[Double]]
        let sines: [[Double]]

        init(n: Int, kLo: Int, kHi: Int) {
            self.kLo = kLo
            var cosines: [[Double]] = []
            var sines: [[Double]] = []
            for k in kLo...kHi {
                let w = -2.0 * Double.pi * Double(k) / Double(n)
                var c = [Double](repeating: 0, count: n)
                var s = [Double](repeating: 0, count: n)
                for j in 0..<n {
                    let a = w * Double(j)
                    c[j] = cos(a)
                    s[j] = sin(a)
                }
                cosines.append(c)
                sines.append(s)
            }
            self.cosines = cosines
            self.sines = sines
        }
    }

    // MARK: - Public Entry Point

    /// Detects and stages the primary nocturnal sleep episode using 3D gravity stillness + SleepStagerV2.
    /// Returns `nil` when insufficient 3D gravity coverage exists (caller should fall back to 1D stager)
    /// or when no qualifying sleep episode is detected.
    static func detectPrimarySleep(
        in candidates: [BleSensorSample],
        dayStartUnix: Int64,
        maxUserHR: Int
    ) -> Result? {
        let gravSamples: [GravSample] = candidates.compactMap { s in
            guard let x = s.accelX, let y = s.accelY, let z = s.accelZ,
                  x.isFinite, y.isFinite, z.isFinite else {
                return nil
            }
            return GravSample(ts: Int(s.timestamp), x: x, y: y, z: z)
        }
        // Require meaningful 3D gravity coverage (>= 60 samples and >= 50% of candidates)
        guard gravSamples.count >= 60,
              Double(gravSamples.count) >= Double(candidates.count) * 0.5 else {
            return nil
        }

        guard let window = detectSleepWindow(grav: gravSamples, samples: candidates, dayStartUnix: Int(dayStartUnix), maxUserHR: maxUserHR) else {
            return nil
        }

        let start = window.start
        let end = window.end
        let wallSec = end - start
        guard wallSec >= minSleepSec, wallSec <= maxSleepSpanSec else { return nil }

        // Build per-second HR lookup for resting HR, HRV, and post-V2 wake smoothing
        var secHR: [Int: Double] = [:]
        secHR.reserveCapacity(candidates.count)
        var rrInWindow: [Int] = []
        for s in candidates {
            let ts = Int(s.timestamp)
            if ts >= start - 330 && ts < end + 390 {
                secHR[ts] = Double(s.heartRate)
            }
            if ts >= start && ts <= end {
                rrInWindow.append(contentsOf: s.rrIntervalsMs)
            }
        }

        // Compute resting HR (lowest 5-min rolling mean HR within sleep window, fallback to P5)
        let rhr = computeOvernightRestingHR(start: start, end: end, secHR: secHR) ?? {
            let hrs = candidates.filter { Int($0.timestamp) >= start && Int($0.timestamp) <= end }.map { Double($0.heartRate) }.sorted()
            return hrs.isEmpty ? 60.0 : hrs[Int(Double(hrs.count - 1) * 0.05)]
        }()
        let rmssd = LocalBiometricScorer.computeRMSSD(rrIntervalsMs: rrInWindow)

        // Run SleepStagerV2 over [start, end]
        let feats = extractFeatures(start: start, end: end, grav: gravSamples, samples: candidates)
        guard !feats.isEmpty else { return nil }
        let labels = stageEpochs(feats)

        // Build raw segments without stretching or merging across missing/off-wrist gaps (> 60 s)
        let maxContiguousGapSec: Int64 = 60
        var rawSegments: [WhoopSleepStageSegment] = []
        for (i, f) in feats.enumerated() {
            let stage = mapStage(labels[i])
            let naturalEnd = min(end, f.start + 30)
            let segStart: Int64
            if i == 0 {
                segStart = Int64(f.start - start <= Int(maxContiguousGapSec) ? start : f.start)
            } else {
                segStart = Int64(f.start)
            }
            let segEnd: Int64
            if i == feats.count - 1 {
                segEnd = Int64(end - naturalEnd <= Int(maxContiguousGapSec) ? end : naturalEnd)
            } else {
                let nextStart = feats[i + 1].start
                let epochGap = nextStart - f.start
                segEnd = Int64(epochGap <= Int(maxContiguousGapSec) ? min(end, nextStart) : naturalEnd)
            }
            guard segEnd > segStart else { continue }
            if let last = rawSegments.last, last.stage == stage, segStart - last.endUnix <= maxContiguousGapSec {
                rawSegments[rawSegments.count - 1] = WhoopSleepStageSegment(
                    startUnix: last.startUnix,
                    endUnix: max(last.endUnix, segEnd),
                    stage: stage
                )
            } else {
                rawSegments.append(WhoopSleepStageSegment(startUnix: segStart, endUnix: segEnd, stage: stage))
            }
        }

        // Count total physiological disturbances before wake smoothing (preserving fragmentation metric)
        let rawDisturbances = rawSegments.filter { $0.stage == .awake }.count

        // Audited post-V2 wake smoothing:
        // Reclassify isolated wake <= 90 s surrounded by contiguous sleep to .light UNLESS its mean HR >= RHR + 20.
        var smoothed: [WhoopSleepStageSegment] = []
        for (idx, seg) in rawSegments.enumerated() {
            var stage = seg.stage
            let dur = seg.endUnix - seg.startUnix
            let touchesGapBefore = idx == 0 || (seg.startUnix - rawSegments[idx - 1].endUnix > maxContiguousGapSec)
            let touchesGapAfter = idx == rawSegments.count - 1 || (rawSegments[idx + 1].startUnix - seg.endUnix > maxContiguousGapSec)
            let isBoundary = touchesGapBefore || touchesGapAfter
            if stage == .awake && !isBoundary && dur <= 90 {
                let segHRs = (Int(seg.startUnix)...Int(seg.endUnix)).compactMap { secHR[$0] }
                let meanHR = segHRs.isEmpty ? 0.0 : segHRs.reduce(0.0, +) / Double(segHRs.count)
                if meanHR < rhr + 20.0 {
                    stage = .light
                }
            }
            if let last = smoothed.last, last.stage == stage, seg.startUnix - last.endUnix <= maxContiguousGapSec {
                smoothed[smoothed.count - 1] = WhoopSleepStageSegment(
                    startUnix: last.startUnix,
                    endUnix: max(last.endUnix, seg.endUnix),
                    stage: stage
                )
            } else {
                smoothed.append(WhoopSleepStageSegment(startUnix: seg.startUnix, endUnix: seg.endUnix, stage: stage))
            }
        }

        var awakeSec = 0.0
        var swsSec = 0.0
        var remSec = 0.0
        var lightSec = 0.0
        for seg in smoothed {
            let d = Double(max(0, seg.endUnix - seg.startUnix))
            switch seg.stage {
            case .awake: awakeSec += d
            case .deep: swsSec += d
            case .rem: remSec += d
            case .light: lightSec += d
            }
        }

        let asleepSec = swsSec + remSec + lightSec
        guard asleepSec >= 3_600 else { return nil }

        let totalInBedMilli = Int((Double(wallSec) * 1_000.0).rounded())
        let awakeMilli = Int((awakeSec * 1_000.0).rounded())
        let swsMilli = Int((swsSec * 1_000.0).rounded())
        let remMilli = Int((remSec * 1_000.0).rounded())
        let lightMilli = Int((lightSec * 1_000.0).rounded())
        let recordedMilli = awakeMilli + swsMilli + remMilli + lightMilli
        let noDataMilli = max(0, totalInBedMilli - recordedMilli)
        let cycleCount = max(1, min(8, Int((asleepSec / 5_400.0).rounded())))

        let summary = WhoopSleepStageSummary(
            totalInBedTimeMilli: totalInBedMilli,
            totalAwakeTimeMilli: awakeMilli,
            totalNoDataTimeMilli: noDataMilli,
            totalLightSleepTimeMilli: lightMilli,
            totalSlowWaveSleepTimeMilli: swsMilli,
            totalRemSleepTimeMilli: remMilli,
            sleepCycleCount: cycleCount,
            disturbanceCount: rawDisturbances
        )

        return Result(
            startUnix: Int64(start),
            endUnix: Int64(end),
            stageSummary: summary,
            stageSegments: smoothed,
            restingHeartRate: rhr,
            rmssdMilli: rmssd
        )
    }

    // MARK: - Naps (24 h)

    /// A daytime sleep episode outside the main night.
    struct NapResult: Sendable, Equatable {
        let startUnix: Int64
        let endUnix: Int64
        /// Seconds on the 3D sleep spine, in ms (bridged wake gaps excluded).
        let asleepMilli: Int
        /// Share of the window's samples where the strap itself reports "asleep" (frame[84] state 2).
        let strapAsleepFraction: Double
    }

    static let minNapSec: Int = 20 * 60
    static let maxNapSec: Int = 3 * 3600
    static let napStrapAsleepMinFraction: Double = 0.30
    static let napMainSleepGuardSec: Int64 = 30 * 60
    /// Naps bridge only short stirs (validated by Youssef on 31/12/2026): a real break makes two naps, while the
    /// night keeps its 20 min for a trip out of bed.
    static let napBridgeGapSec: Int = 10 * 60
    /// The centered 15-min stillness window needs 70 % still samples, so a run starts and ends
    /// ~3 min inside the real still period. Added back when checking the 20-min minimum.
    static let napEdgeTrimSec: Int = Int(Double(stillWindowSec) * (stillFraction - 0.5))
    /// During the day the HR cap is anchored on the last night's resting HR (daytime p20 is too high).
    static let napHRAboveRestingBpm: Double = 25
    /// Strap states needed in the window before its share of "asleep" is trusted.
    static let napMinKnownStates: Int = 60

    /// Naps over a waking stretch: same 3D stillness spine as the night, 20 min ... 3 h, corroborated by
    /// the strap's own sleep state (>= 30 % of the rows that carry it in state 2). Rows without that state
    /// (older history, live rows) never count; no state at all gives no nap. HR cap: last night's resting
    /// HR + 25 bpm when known, else the night rule. A run overlapping a main sleep, or within 30 min of
    /// one, is skipped so the night is never counted twice. `samples` must be sorted by time.
    static func detectNaps(
        in samples: [BleSensorSample],
        excluding consumed: [ClosedRange<Int64>],
        maxUserHR: Int,
        restingHR: Double? = nil
    ) -> [NapResult] {
        let worn = samples.filter { s in s.isWorn && !consumed.contains(where: { $0.contains(s.timestamp) }) }
        let grav: [GravSample] = worn.compactMap { s in
            guard let x = s.accelX, let y = s.accelY, let z = s.accelZ,
                  x.isFinite, y.isFinite, z.isFinite else { return nil }
            return GravSample(ts: Int(s.timestamp), x: x, y: y, z: z)
        }
        guard grav.count >= 60 else { return [] }

        func lowerBound(_ ts: Int64) -> Int {
            var lo = 0, hi = worn.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if worn[mid].timestamp < ts { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }

        var naps: [NapResult] = []
        let hrCap = restingHR.map { min(Double(maxUserHR) * 0.58, max(66.0, $0 + napHRAboveRestingBpm)) }
        for run in stillRuns(grav: grav, samples: worn, maxUserHR: maxUserHR, hrCapOverride: hrCap, bridgeSec: napBridgeGapSec) {
            let span = run.end - run.start
            guard span + 2 * napEdgeTrimSec >= minNapSec, span <= maxNapSec,
                  run.stillSec + 2 * napEdgeTrimSec >= minNapSec else { continue }
            let start = Int64(run.start), end = Int64(run.end)
            let nearMainSleep = consumed.contains { c in
                start < c.upperBound + napMainSleepGuardSec && end > c.lowerBound - napMainSleepGuardSec
            }
            guard !nearMainSleep else { continue }

            var known = 0, asleep = 0
            var i = lowerBound(start)
            while i < worn.count, worn[i].timestamp <= end {
                if let state = worn[i].strapSleepState {
                    known += 1
                    if state == 2 { asleep += 1 }
                }
                i += 1
            }
            guard known >= napMinKnownStates else { continue }
            let fraction = Double(asleep) / Double(known)
            guard fraction >= napStrapAsleepMinFraction else { continue }
            naps.append(NapResult(
                startUnix: start,
                endUnix: end,
                asleepMilli: min(run.stillSec, span) * 1_000,
                strapAsleepFraction: fraction
            ))
        }
        return naps
    }

    /// True if the sample slice has enough 3D gravity axes for SleepStagerV2Port.
    static func hasSufficient3DGravity(_ candidates: [BleSensorSample]) -> Bool {
        let count3D = candidates.reduce(0) { acc, s in
            acc + ((s.accelX != nil && s.accelY != nil && s.accelZ != nil) ? 1 : 0)
        }
        return count3D >= 60 && Double(count3D) >= Double(candidates.count) * 0.5
    }

    // MARK: - Stage 0: 3D Gravity Stillness Window Detection

    /// One still run of the 3D sleep spine: wall span `[start, end]` and seconds spent on the spine.
    private struct StillRun: Equatable {
        let start: Int
        let end: Int
        let stillSec: Int
    }

    private static func detectSleepWindow(
        grav: [GravSample],
        samples: [BleSensorSample],
        dayStartUnix: Int,
        maxUserHR: Int
    ) -> (start: Int, end: Int)? {
        guard grav.count >= 60 else { return nil }
        var best: StillRun?
        for run in stillRuns(grav: grav, samples: samples, maxUserHR: maxUserHR) {
            let span = run.end - run.start
            if span >= minSleepSec && run.stillSec >= minSleepSec && span <= maxSleepSpanSec {
                if run.end < dayStartUnix && run.stillSec < minPreMidnightSec {
                    // Pre-midnight only: require >= 3h
                } else if best == nil || run.stillSec > best!.stillSec {
                    best = run
                }
            }
        }
        guard let best else { return nil }
        return (best.start, best.end)
    }

    /// Every still run of the 3D sleep spine (stillness + HR cap), bridging wake gaps <= 20 min.
    /// Shared by the main night and the naps so both use exactly the same rule.
    private static func stillRuns(
        grav: [GravSample],
        samples: [BleSensorSample],
        maxUserHR: Int,
        hrCapOverride: Double? = nil,
        bridgeSec: Int = maxBridgeGapSec
    ) -> [StillRun] {
        let n = grav.count
        guard n >= 60 else { return [] }

        // Per-sample 3D L2 gravity deltas (do not mark a > 60 s telemetry gap as still)
        var still = [Int](repeating: 0, count: n)
        still[0] = 1
        for i in 1..<n {
            let a = grav[i - 1], b = grav[i]
            let dt = b.ts - a.ts
            guard dt > 0 && dt <= 60 else {
                still[i] = 0
                continue
            }
            let dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z
            let d = (dx * dx + dy * dy + dz * dz).squareRoot()
            still[i] = d <= gravityStillThresholdG ? 1 : 0
        }

        // Prefix sum for O(1) rolling centered stillness fraction
        var pref = [Int](repeating: 0, count: n + 1)
        for i in 0..<n { pref[i + 1] = pref[i] + still[i] }

        // Compute median spacing to convert stillWindowSec into sample count
        var gaps: [Double] = []
        gaps.reserveCapacity(min(n, 500))
        let strideStep = max(1, (n - 1) / 500)
        var gi = 0
        while gi + 1 < n {
            let dt = Double(grav[gi + 1].ts - grav[gi].ts)
            if dt > 0 && dt < 300 { gaps.append(dt) }
            gi += strideStep
        }
        let medianStep: Double
        if gaps.isEmpty {
            medianStep = 1.0
        } else {
            gaps.sort()
            medianStep = max(1.0, gaps[gaps.count / 2])
        }
        let winSamples = max(5, Int((Double(stillWindowSec) / medianStep).rounded()))
        let halfWin = winSamples / 2

        // Also compute an HR sleep cap so motionless sitting at high HR doesn't merge into sleep
        let sleepHRCap: Double
        if let hrCapOverride {
            sleepHRCap = hrCapOverride
        } else {
            let sortedHRs = samples.map { Double($0.heartRate) }.sorted()
            let p20HR = sortedHRs.isEmpty ? 60.0 : sortedHRs[Int(Double(sortedHRs.count - 1) * 0.20)]
            sleepHRCap = min(Double(maxUserHR) * 0.58, max(66.0, p20HR + 16.0))
        }
        var hrByTs: [Int: Double] = [:]
        hrByTs.reserveCapacity(samples.count)
        for s in samples { hrByTs[Int(s.timestamp)] = Double(s.heartRate) }

        var isSleepSpine = [Bool](repeating: false, count: n)
        for i in 0..<n {
            let lo = max(0, i - halfWin)
            let hi = min(n, i + halfWin + 1)
            let frac = Double(pref[hi] - pref[lo]) / Double(max(1, hi - lo))
            if frac >= stillFraction {
                if let h = hrByTs[grav[i].ts] {
                    isSleepSpine[i] = h <= sleepHRCap
                } else {
                    isSleepSpine[i] = true
                }
            }
        }

        // Assemble contiguous runs bridging wake/motion gaps <= bridgeSec
        var runs: [StillRun] = []
        var idx = 0
        while idx < n {
            guard isSleepSpine[idx] else { idx += 1; continue }
            let runStart = grav[idx].ts
            var lastSleepIdx = idx
            var stillSec = 0
            var prevTs = grav[idx].ts
            var j = idx + 1
            while j < n {
                let gap = grav[j].ts - grav[lastSleepIdx].ts
                if gap > bridgeSec { break }
                if isSleepSpine[j] {
                    let rawStep = grav[j].ts - prevTs
                    let step = rawStep <= 60 ? max(1, rawStep) : max(1, Int(medianStep.rounded()))
                    stillSec += step
                    lastSleepIdx = j
                }
                prevTs = grav[j].ts
                j += 1
            }
            let runEnd = grav[lastSleepIdx].ts + Int(medianStep.rounded())
            runs.append(StillRun(start: runStart, end: runEnd, stillSec: stillSec))
            idx = lastSleepIdx + 1
        }
        return runs
    }

    // MARK: - Feature Extraction (Exact SleepStagerV2)

    private static func extractFeatures(
        start: Int,
        end: Int,
        grav: [GravSample],
        samples: [BleSensorSample]
    ) -> [Epoch] {
        guard end > start else { return [] }
        let span = Double(max(1, end - start))
        let padLo = 330
        let padHi = 390

        var hrSum: [Int: Double] = [:], hrCnt: [Int: Int] = [:]
        var rrBy: [Int: [Double]] = [:]
        for s in samples {
            let ts = Int(s.timestamp)
            guard ts >= start - padLo && ts < end + padHi else { continue }
            hrSum[ts, default: 0] += Double(s.heartRate)
            hrCnt[ts, default: 0] += 1
            if !s.rrIntervalsMs.isEmpty {
                for r in s.rrIntervalsMs {
                    rrBy[ts, default: []].append(Double(r))
                }
            }
        }
        var secHR: [Int: Double] = [:]
        secHR.reserveCapacity(hrSum.count)
        for (k, v) in hrSum { secHR[k] = v / Double(hrCnt[k]!) }

        var gxSum: [Int: Double] = [:], gySum: [Int: Double] = [:], gzSum: [Int: Double] = [:], gCnt: [Int: Int] = [:]
        for g in grav {
            guard g.ts >= start - padLo && g.ts < end + padHi else { continue }
            gxSum[g.ts, default: 0] += g.x
            gySum[g.ts, default: 0] += g.y
            gzSum[g.ts, default: 0] += g.z
            gCnt[g.ts, default: 0] += 1
        }
        var secG: [Int: (Double, Double, Double)] = [:]
        secG.reserveCapacity(gCnt.count)
        for (k, c) in gCnt {
            let d = Double(c)
            secG[k] = (gxSum[k]! / d, gySum[k]! / d, gzSum[k]! / d)
        }

        // Prefix sums for O(1) 5-min & 11-min HR std windows
        let gridLo = secHR.keys.min()
        let gridHi = secHR.keys.max()
        var pCnt: [Int] = [], pSum: [Double] = [], pSq: [Double] = []
        if let g0 = gridLo, let g1 = gridHi {
            let count = g1 - g0 + 1
            pCnt = [Int](repeating: 0, count: count + 1)
            pSum = [Double](repeating: 0, count: count + 1)
            pSq = [Double](repeating: 0, count: count + 1)
            for i in 0..<count {
                let v = secHR[g0 + i]
                pCnt[i + 1] = pCnt[i] + (v == nil ? 0 : 1)
                pSum[i + 1] = pSum[i] + (v ?? 0)
                pSq[i + 1] = pSq[i] + (v.map { $0 * $0 } ?? 0)
            }
        }
        func stdOfSeconds(_ lo: Int, _ hi: Int) -> Double? {
            guard let g0 = gridLo, let g1 = gridHi else { return nil }
            let a = max(lo, g0) - g0
            let b = min(hi, g1 + 1) - g0
            if b <= a { return nil }
            let cnt = pCnt[b] - pCnt[a]
            if cnt < 2 { return nil }
            let n = Double(cnt)
            let sv = pSum[b] - pSum[a]
            let sq = pSq[b] - pSq[a]
            let m = sv / n
            let v = (sq - 2 * m * sv + n * m * m) / n
            return (v < 0 ? 0 : v).squareRoot()
        }

        struct RawEpoch {
            let start: Int
            let hr: Double?
            let hrVar: Double?
            let hrFlat11: Double?
            let jerks: [Double]
            let gapSec: Int
            let jerkMax: Double
            let respReg: Double?
            let clock: Double
            let minutes: Double
        }

        var raws: [RawEpoch] = []
        var allJerks: [Double] = []
        var respDFT: [Int: RespDFT] = [:]

        let firstE = ((start + 29) / 30) * 30
        var e = firstE
        while e < end {
            var hrs: [Double] = []
            var gseq: [(Double, Double, Double)] = []
            for s in e..<(e + 30) {
                if let h = secHR[s] { hrs.append(h) }
                if let g = secG[s] { gseq.append(g) }
            }
            if hrs.isEmpty && gseq.isEmpty { e += 30; continue }

            var jerks: [Double] = []
            if gseq.count > 1 {
                jerks.reserveCapacity(gseq.count - 1)
                for i in 1..<gseq.count {
                    let a = gseq[i - 1], b = gseq[i]
                    let dx = a.0 - b.0, dy = a.1 - b.1, dz = a.2 - b.2
                    jerks.append((dx * dx + dy * dy + dz * dz).squareRoot())
                }
            }
            allJerks.append(contentsOf: jerks)
            let jerkMax = jerks.max() ?? 0.0

            let hrMean = hrs.isEmpty ? nil : hrs.reduce(0, +) / Double(hrs.count)
            let hrVar = stdOfSeconds(e - 150, e + 30 + 150)
            let hrFlat11 = stdOfSeconds(e - 330, e + 30 + 360)

            var beats: [(Double, Double)] = []
            for s in (e - 90)..<(e + 120) {
                if let vs = rrBy[s] {
                    for v in vs { beats.append((Double(s), min(max(v, 300), 2000))) }
                }
            }
            beats.sort { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
            let respReg = respRegularity(beats, dft: &respDFT)

            raws.append(RawEpoch(
                start: e, hr: hrMean, hrVar: hrVar, hrFlat11: hrFlat11,
                jerks: jerks, gapSec: max(1, gseq.count - 1), jerkMax: jerkMax,
                respReg: respReg, clock: Double(e + 15 - start) / span,
                minutes: Double(e + 15 - start) / 60.0
            ))
            e += 30
        }

        let jerkScale: Double = {
            if allJerks.isEmpty { return 1e-6 }
            let s = allJerks.sorted()
            let c = s.count
            return c % 2 == 1 ? s[c / 2] : 0.5 * (s[c / 2 - 1] + s[c / 2])
        }()
        let moveThr = jerkScale * jerkFloorMoveMult

        var feats: [Epoch] = []
        feats.reserveCapacity(raws.count)
        for r in raws {
            let moves = r.jerks.reduce(0) { $0 + ($1 > moveThr ? 1 : 0) }
            feats.append(Epoch(
                start: r.start, hr: r.hr, hrVar: r.hrVar, hrFlat11: r.hrFlat11,
                moveFrac: Double(moves) / Double(r.gapSec), jerkMax: r.jerkMax,
                respReg: r.respReg, clock: r.clock, jerkScale: jerkScale,
                minutesSinceOnset: r.minutes
            ))
        }
        return feats
    }

    private static func respRegularity(_ beats: [(Double, Double)], dft: inout [Int: RespDFT]) -> Double? {
        guard beats.count >= 12 else { return nil }
        let t0 = beats.first!.0, tN = beats.last!.0
        guard tN > t0 else { return nil }
        let n = Int(ceil((tN - t0) / 0.25 - 1e-9))
        guard n >= 16 else { return nil }

        var y = [Double](repeating: 0, count: n)
        var seg = 0
        for i in 0..<n {
            let t = t0 + 0.25 * Double(i)
            while seg < beats.count - 2 && beats[seg + 1].0 < t { seg += 1 }
            let ta = beats[seg].0, tb = beats[seg + 1].0
            let va = beats[seg].1, vb = beats[seg + 1].1
            y[i] = tb <= ta ? va : va + min(max((t - ta) / (tb - ta), 0), 1) * (vb - va)
        }
        let mean = y.reduce(0, +) / Double(n)
        for i in 0..<n { y[i] -= mean }

        let kLo = Int(ceil(0.15 * 0.25 * Double(n)))
        let kHi = Int(floor(0.40 * 0.25 * Double(n)))
        guard kHi >= kLo, kLo >= 0 else { return nil }
        let table: RespDFT
        if let cached = dft[n] {
            table = cached
        } else {
            table = RespDFT(n: n, kLo: kLo, kHi: kHi)
            dft[n] = table
        }
        var maxP = 0.0, sumP = 0.0
        for k in kLo...kHi {
            var re = 0.0, im = 0.0
            let c = table.cosines[k - kLo], s = table.sines[k - kLo]
            for j in 0..<n { re += y[j] * c[j]; im += y[j] * s[j] }
            let p = re * re + im * im
            sumP += p
            if p > maxP { maxP = p }
        }
        return sumP > 0 ? maxP / sumP : nil
    }

    // MARK: - 2-Pass Viterbi Staging

    private static func motionQuiescent(_ f: Epoch) -> Bool {
        f.moveFrac <= 0.0 && f.jerkMax <= f.jerkScale * jerkFloorGateMult
    }

    private static func remLatencyGuard(_ minutesSinceOnset: Double) -> Double {
        remLatencyPenalty * min(1.0, max(0.0, 1.0 - minutesSinceOnset / remLatencyMinutes))
    }

    private static func cyclePrior(_ c: Double, _ minutesSinceOnset: Double) -> [String: Double] {
        [
            "deep": 1.2 * max(0.0, 1.0 - c / 0.55),
            "rem": 1.0 * c - remLatencyGuard(minutesSinceOnset),
            "light": 0.0,
            "awake": 0.0,
        ]
    }

    private static func sustainedSleepOnset(_ labels: [String]) -> Int? {
        var run = 0
        for i in labels.indices {
            if labels[i] == "awake" { run = 0; continue }
            run += 1
            if run >= onsetSustainedEpochs { return i - onsetSustainedEpochs + 1 }
        }
        return nil
    }

    private static func viterbi(_ emSeq: [[String: Double]]) -> [String] {
        guard !emSeq.isEmpty else { return [] }
        let logT = transition.mapValues { row in row.mapValues { log(max($0, 1e-9)) } }
        var v = emSeq[0]
        var back: [[String: String]] = []
        back.reserveCapacity(max(0, emSeq.count - 1))
        for t in 1..<emSeq.count {
            var newV = [String: Double]()
            var bp = [String: String]()
            for s in stageNames {
                var bestPrev = stageNames[0]
                var bestVal = v[bestPrev]! + logT[bestPrev]![s]!
                for p in stageNames.dropFirst() {
                    let val = v[p]! + logT[p]![s]!
                    if val > bestVal { bestVal = val; bestPrev = p }
                }
                newV[s] = bestVal + emSeq[t][s]!
                bp[s] = bestPrev
            }
            v = newV
            back.append(bp)
        }
        var last = stageNames[0], lastV = v[last]!
        for s in stageNames.dropFirst() where v[s]! > lastV { lastV = v[s]!; last = s }
        var path = [last]
        for bp in back.reversed() { last = bp[last]!; path.append(last) }
        return path.reversed()
    }

    private static func stageEpochs(_ feats: [Epoch]) -> [String] {
        guard !feats.isEmpty else { return [] }

        func zfun(_ vals: [Double?]) -> (Double?) -> Double {
            let present = vals.compactMap { $0 }
            if present.isEmpty { return { _ in 0.0 } }
            let m = present.reduce(0, +) / Double(present.count)
            let sd0 = (present.reduce(0.0) { $0 + ($1 - m) * ($1 - m) } / Double(present.count)).squareRoot()
            let sd = sd0 == 0 ? 1.0 : sd0
            return { v in v == nil ? 0.0 : (v! - m) / sd }
        }
        let zhr = zfun(feats.map(\.hr))
        let zhv = zfun(feats.map(\.hrVar))
        let zmv = zfun(feats.map { Optional($0.moveFrac) })
        let zrg = zfun(feats.map(\.respReg))

        let fsorted = feats.compactMap(\.hrFlat11).sorted()
        func fpct(_ v: Double?) -> Double {
            guard let v, !fsorted.isEmpty else { return 0.5 }
            var lo = 0, hi = fsorted.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if fsorted[mid] <= v { lo = mid + 1 } else { hi = mid }
            }
            return Double(lo) / Double(fsorted.count)
        }

        var seq: [[String: Double]] = []
        seq.reserveCapacity(feats.count)
        for f in feats {
            let zhrv = zhr(f.hr), zhvv = zhv(f.hrVar), zmvv = zmv(f.moveFrac)
            let gate = deepGateSlope * max(0.0, fpct(f.hrFlat11) - deepGateThresh)
            let awakeCardiac0 = 0.8 * zhvv + 0.4 * zhrv
            let awakeCardiac = motionQuiescent(f) ? min(0.0, awakeCardiac0) : awakeCardiac0
            var em: [String: Double] = [
                "deep": -1.1 * zhvv - 0.5 * zmvv - gate + baseLogPrior["deep"]!,
                "rem": 0.6 * zhvv - 0.6 * zmvv + 0.4 * zhrv + baseLogPrior["rem"]!,
                "light": baseLogPrior["light"]!,
                "awake": 1.0 * zmvv + awakeCardiac + baseLogPrior["awake"]!,
            ]
            let pr = cyclePrior(f.clock, .infinity)
            for s in stageNames { em[s]! += pr[s]! }
            if f.jerkMax > f.jerkScale * jerkFloorGateMult { em["awake"]! += motionGateBoost }
            if let rg = f.respReg {
                let z = zrg(rg)
                em["deep"]! += respWeight * z
                em["rem"]! -= respWeight * z
            }
            seq.append(em)
        }

        let provisional = viterbi(seq)
        let originMin = sustainedSleepOnset(provisional).map { feats[$0].minutesSinceOnset } ?? 0.0
        for i in feats.indices {
            seq[i]["rem"]! -= remLatencyGuard(feats[i].minutesSinceOnset - originMin)
        }
        return viterbi(seq)
    }

    private static func computeOvernightRestingHR(start: Int, end: Int, secHR: [Int: Double]) -> Double? {
        let binSec = 300
        var bestMean: Double?
        var binStart = start
        while binStart < end {
            var sum = 0.0
            var count = 0
            for t in binStart..<min(end, binStart + binSec) {
                if let h = secHR[t], h >= 25.0 {
                    sum += h
                    count += 1
                }
            }
            if count >= 5 {
                let m = sum / Double(count)
                if bestMean == nil || m < bestMean! { bestMean = m }
            }
            binStart += binSec
        }
        return bestMean.map { ($0 * 10.0).rounded() / 10.0 }
    }

    private static func mapStage(_ label: String) -> WhoopSleepStage {
        switch label {
        case "deep": return .deep
        case "rem": return .rem
        case "awake", "wake": return .awake
        default: return .light
        }
    }
}

import Foundation

/// Sports available in the live workout tracker. Raw values match `WhoopSports` IDs.
public enum LiveWorkoutSport: Int, CaseIterable, Identifiable, Codable, Sendable {
    case running = 0
    case walking = 63
    case strength = 45

    public var id: Int { rawValue }

    public var symbol: String {
        switch self {
        case .running: "figure.run"
        case .walking: "figure.walk"
        case .strength: "dumbbell.fill"
        }
    }

    public var frenchName: String {
        switch self {
        case .running: "Course à pied"
        case .walking: "Marche"
        case .strength: "Musculation"
        }
    }

    public var shortFrenchName: String {
        switch self {
        case .running: "Course"
        case .walking: "Marche"
        case .strength: "Muscu"
        }
    }
}

/// Strategy used to decide when heart rate has recovered enough between strength sets.
public enum RestHapticMode: String, CaseIterable, Codable, Sendable {
    case adaptive
    case fixed
}

/// Reason a rest-recovery haptic cue was fired.
public enum RestRecoveryReason: Codable, Equatable, Sendable {
    case targetReached(targetBpm: Int)
    case plateauReached(bpm: Int)
}

/// Pure, deterministic state machine that monitors live heart rate during strength training
/// and signals when the WHOOP 4.0 strap should buzz for the next set.
public struct RestRecoveryMonitor: Codable, Equatable, Sendable {
    public enum Phase: Codable, Equatable, Sendable {
        case waitingForSet
        case inSet(peakBpm: Double, peakAt: Date)
        case recovering(peakBpm: Double, restStartedAt: Date, targetBpm: Double, belowTargetSince: Date?)
        case ready(recoveredAt: Date, recoveredBpm: Double, reason: RestRecoveryReason)
    }

    public static let defaultFixedThreshold = 110
    public static let minFixedThreshold = 75
    public static let maxFixedThreshold = 160

    public var isEnabled: Bool
    public var mode: RestHapticMode
    public var fixedThresholdBpm: Int {
        didSet { fixedThresholdBpm = Self.clampFixed(fixedThresholdBpm) }
    }
    public let restingHR: Double
    public let maxHR: Double

    public private(set) var phase: Phase = .waitingForSet
    public private(set) var adaptiveDriftOffset: Double = 0
    public private(set) var buzzCount: Int = 0
    public private(set) var lastBuzzAt: Date?

    private struct RestSample: Codable, Equatable, Sendable {
        let time: Date
        let bpm: Double
    }

    private var recentRestSamples: [RestSample] = []
    private var peakTimeInRecovery: Date?

    public init(
        isEnabled: Bool = true,
        mode: RestHapticMode = .adaptive,
        fixedThresholdBpm: Int = defaultFixedThreshold,
        restingHR: Double = 60,
        maxHR: Double = 190
    ) {
        self.isEnabled = isEnabled
        self.mode = mode
        self.fixedThresholdBpm = Self.clampFixed(fixedThresholdBpm)
        self.restingHR = max(35, min(110, restingHR))
        self.maxHR = max(self.restingHR + 40, min(230, maxHR))
    }

    public static func clampFixed(_ bpm: Int) -> Int {
        max(minFixedThreshold, min(maxFixedThreshold, bpm))
    }

    /// Karvonen baseline (`RHR + 35 % * HRR`), clamped to a physiologically sensible rest band.
    public var karvonenBaselineBpm: Double {
        let hrr = max(30, maxHR - restingHR)
        let raw = restingHR + 0.35 * hrr
        return max(restingHR + 15, min(maxHR - 35, raw))
    }

    /// Current baseline before per-set peak adjustment.
    public var effectiveBaseBpm: Double {
        switch mode {
        case .fixed:
            Double(fixedThresholdBpm)
        case .adaptive:
            karvonenBaselineBpm + adaptiveDriftOffset
        }
    }

    /// Heart-rate level required to recognize an active working set (`effectiveBase + 15 bpm`).
    public var armingThresholdBpm: Double {
        effectiveBaseBpm + 15
    }

    /// Current target BPM displayed to the user.
    public var currentTargetBpm: Int {
        if case .recovering(_, _, let target, _) = phase {
            return Int(target.rounded())
        }
        return Int(effectiveBaseBpm.rounded())
    }

    /// Resets the current set/recovery cycle (e.g. when toggling mode).
    public mutating func resetCycle() {
        phase = .waitingForSet
        recentRestSamples.removeAll()
        peakTimeInRecovery = nil
    }

    /// Ingests one live HR sample (in BPM). Returns a `RestRecoveryReason` at the exact instant
    /// the strap should buzz, or `nil` otherwise.
    @discardableResult
    public mutating func ingest(bpm: Double, at now: Date) -> RestRecoveryReason? {
        guard isEnabled, bpm.isFinite, bpm >= 30, bpm <= 240 else { return nil }

        switch phase {
        case .waitingForSet:
            if bpm >= armingThresholdBpm {
                phase = .inSet(peakBpm: bpm, peakAt: now)
            }
            return nil

        case .inSet(let peakBpm, let peakAt):
            if bpm > peakBpm {
                phase = .inSet(peakBpm: bpm, peakAt: now)
                return nil
            }
            // Start recovery phase once HR drops by at least 5 bpm from the set peak.
            if peakBpm - bpm >= 5 {
                let target = recoveryTarget(forPeak: peakBpm)
                recentRestSamples = [RestSample(time: now, bpm: bpm)]
                peakTimeInRecovery = peakAt
                let belowSince: Date? = bpm <= target ? now : nil
                phase = .recovering(
                    peakBpm: peakBpm,
                    restStartedAt: now,
                    targetBpm: target,
                    belowTargetSince: belowSince
                )
            }
            return nil

        case .recovering(let peakBpm, let restStartedAt, _, let belowTargetSince):
            // If HR climbs back above the previous peak, the set is still ongoing.
            if bpm > peakBpm {
                recentRestSamples.removeAll()
                phase = .inSet(peakBpm: bpm, peakAt: now)
                return nil
            }

            let target = recoveryTarget(forPeak: peakBpm)
            recentRestSamples.append(RestSample(time: now, bpm: bpm))
            recentRestSamples.removeAll { now.timeIntervalSince($0.time) > 20 }

            let cooldownPassed = lastBuzzAt.map { now.timeIntervalSince($0) >= 25 } ?? true

            // Trigger 1: HR stayed at or below target for at least 3 seconds.
            let nextBelowSince: Date?
            if bpm <= target {
                nextBelowSince = belowTargetSince ?? now
                if cooldownPassed, now.timeIntervalSince(nextBelowSince!) >= 3.0 {
                    // Gently relax drift offset if HR recovered cleanly below baseline.
                    if mode == .adaptive && bpm <= karvonenBaselineBpm + 2 {
                        adaptiveDriftOffset = max(0, adaptiveDriftOffset - 1.5)
                    }
                    let reason = RestRecoveryReason.targetReached(targetBpm: Int(target.rounded()))
                    completeRecovery(at: now, bpm: bpm, reason: reason)
                    return reason
                }
            } else {
                nextBelowSince = nil
            }

            // Trigger 2 (adaptive only): stable recovery plateau after >= 45 s of rest
            // and at least a 15 bpm drop from the set peak.
            if mode == .adaptive,
               cooldownPassed,
               now.timeIntervalSince(restStartedAt) >= 45,
               peakBpm - bpm >= 15,
               let oldest = recentRestSamples.first,
               now.timeIntervalSince(oldest.time) >= 15,
               recentRestSamples.count >= 4 {
                let values = recentRestSamples.map(\.bpm)
                if let low = values.min(), let high = values.max(), (high - low) <= 4.0 {
                    // Gently adapt baseline to late-session cardiac drift (+10 bpm max total).
                    let excess = max(0, bpm - effectiveBaseBpm)
                    adaptiveDriftOffset = min(10, adaptiveDriftOffset + min(3, excess * 0.4))
                    let reason = RestRecoveryReason.plateauReached(bpm: Int(bpm.rounded()))
                    completeRecovery(at: now, bpm: bpm, reason: reason)
                    return reason
                }
            }

            phase = .recovering(
                peakBpm: peakBpm,
                restStartedAt: restStartedAt,
                targetBpm: target,
                belowTargetSince: nextBelowSince
            )
            return nil

        case .ready(let recoveredAt, _, _):
            // Re-arm automatically on the next working set (at least 10 s after recovery).
            if now.timeIntervalSince(recoveredAt) >= 10, bpm >= armingThresholdBpm {
                phase = .inSet(peakBpm: bpm, peakAt: now)
            }
            return nil
        }
    }

    private func recoveryTarget(forPeak peakBpm: Double) -> Double {
        switch mode {
        case .fixed:
            return Double(fixedThresholdBpm)
        case .adaptive:
            let base = effectiveBaseBpm
            let rise = max(15, peakBpm - base)
            // Recover at least 65 % of the set's rise, bounded within [base, base + 8].
            let peakAdjusted = min(base + 8, peakBpm - 0.65 * rise)
            return max(base, peakAdjusted)
        }
    }

    /// Records that the strap buzz was actually delivered over BLE.
    public mutating func recordBuzzDelivered(at now: Date) {
        buzzCount += 1
        lastBuzzAt = now
    }

    private mutating func completeRecovery(at now: Date, bpm: Double, reason: RestRecoveryReason) {
        lastBuzzAt = now
        recentRestSamples.removeAll()
        phase = .ready(recoveredAt: now, recoveredBpm: bpm, reason: reason)
    }
}

/// Live workout accumulator (pure value type): tracks HR stats, HR zones Z0-Z5, live strain,
/// optional estimated energy (never invented if weight or age is missing), and workout steps delta.
public struct LiveWorkoutSessionState: Codable, Equatable, Sendable {
    public let id: UUID
    public let sport: LiveWorkoutSport
    public var startedAt: Date
    public var startDayKey: String

    public private(set) var currentHR: Int?
    public private(set) var lastSampleAt: Date?
    public private(set) var sampleCount: Int = 0
    public private(set) var hrSum: Double = 0
    public private(set) var maxHR: Int?
    /// Seconds spent in each zone Z0...Z5 (6 buckets).
    public private(set) var zoneSeconds: [Double] = Array(repeating: 0, count: 6)
    public private(set) var trimp: Double = 0
    public var workoutSteps: Int = 0
    public var restMonitor: RestRecoveryMonitor

    public let userMaxHR: Double
    public let userRestingHR: Double

    public init(
        id: UUID = UUID(),
        sport: LiveWorkoutSport,
        startedAt: Date,
        startDayKey: String,
        userMaxHR: Double = 190,
        userRestingHR: Double = 60,
        restMonitor: RestRecoveryMonitor? = nil
    ) {
        self.id = id
        self.sport = sport
        self.startedAt = startedAt
        self.startDayKey = startDayKey
        self.userMaxHR = max(120, min(230, userMaxHR))
        self.userRestingHR = max(35, min(110, userRestingHR))
        self.restMonitor = restMonitor ?? RestRecoveryMonitor(
            isEnabled: sport == .strength,
            mode: .adaptive,
            restingHR: self.userRestingHR,
            maxHR: self.userMaxHR
        )
    }

    public var averageHR: Int? {
        guard sampleCount > 0 else { return nil }
        return Int((hrSum / Double(sampleCount)).rounded())
    }

    /// Current HR zone (`0...5`) based on `% HRmax`, matching `Intraday24h`.
    public var currentZone: Int? {
        guard let currentHR else { return nil }
        return Self.zone(forHR: Double(currentHR), maxHR: userMaxHR)
    }

    /// Live WHOOP-style 0...21 strain from accumulated Banister TRIMP.
    public var liveStrain: Double {
        guard trimp > 0 else { return 0 }
        let k = 0.012
        return min(21.0, 21.0 * (1.0 - exp(-k * trimp)))
    }

    public func elapsedSeconds(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(startedAt))
    }

    /// Estimated kilocalories using heart rate when profile weight and age are known; `nil` otherwise.
    public func estimatedKilocalories(
        at now: Date,
        kilograms: Double?,
        ageYears: Int?,
        sex: BodyProfile.Sex?
    ) -> Double? {
        guard let kilograms, kilograms > 0, let ageYears, ageYears > 0, let avg = averageHR else { return nil }
        let minutes = elapsedSeconds(at: now) / 60.0
        guard minutes >= 0.25 else { return nil }
        let age = Double(ageYears)
        // Keytel et al. (2005) — same physiological basis as HeartRateEnergy.
        let kjPerMin: Double
        if sex == .female {
            kjPerMin = -20.4022 + 0.4472 * Double(avg) - 0.1263 * kilograms + 0.074 * age
        } else {
            kjPerMin = -55.0969 + 0.6309 * Double(avg) + 0.1988 * kilograms + 0.2017 * age
        }
        let kcalPerMin = max(1.0, kjPerMin / 4.184)
        return kcalPerMin * minutes
    }

    /// Ingests a live HR reading. Returns a rest-recovery haptic reason if the strap should buzz.
    @discardableResult
    public mutating func ingestHeartRate(_ bpm: Int, at now: Date) -> RestRecoveryReason? {
        guard bpm >= 30, bpm <= 240 else { return nil }
        let dt: Double
        if let prev = lastSampleAt {
            dt = max(0, min(5.0, now.timeIntervalSince(prev)))
        } else {
            dt = 1.0
        }

        currentHR = bpm
        lastSampleAt = now
        sampleCount += 1
        hrSum += Double(bpm)
        maxHR = max(maxHR ?? bpm, bpm)

        if dt > 0 {
            let z = Self.zone(forHR: Double(bpm), maxHR: userMaxHR)
            zoneSeconds[z] += dt
            let hrrFrac = max(0, min(1.2, (Double(bpm) - userRestingHR) / max(30, userMaxHR - userRestingHR)))
            let dtMin = dt / 60.0
            trimp += dtMin * hrrFrac * 0.64 * exp(1.92 * hrrFrac)
        }

        if sport == .strength {
            return restMonitor.ingest(bpm: Double(bpm), at: now)
        }
        return nil
    }

    /// Backdates the workout start time (e.g. "started 10 minutes ago") and folds in
    /// any stored BLE HR samples from `[newStart, oldStart)` without triggering past rest buzzes.
    public mutating func backdateStart(
        to newStart: Date,
        dayKey: String,
        historicalSamples: [BleSensorSample]
    ) {
        let oldStart = startedAt
        guard newStart < oldStart else { return }
        startedAt = newStart
        startDayKey = dayKey

        let valid = historicalSamples
            .filter { $0.heartRate >= 30 && $0.heartRate <= 240 }
            .sorted { $0.timestamp < $1.timestamp }
        guard !valid.isEmpty else { return }

        var prevTs: Int64?
        for sample in valid {
            let dt: Double
            if let prev = prevTs {
                dt = max(0, min(5.0, Double(sample.timestamp - prev)))
            } else {
                dt = 1.0
            }
            prevTs = sample.timestamp
            let bpm = sample.heartRate
            sampleCount += 1
            hrSum += Double(bpm)
            maxHR = max(maxHR ?? bpm, bpm)
            if currentHR == nil { currentHR = bpm }
            if dt > 0 {
                let z = Self.zone(forHR: Double(bpm), maxHR: userMaxHR)
                zoneSeconds[z] += dt
                let hrrFrac = max(0, min(1.2, (Double(bpm) - userRestingHR) / max(30, userMaxHR - userRestingHR)))
                let dtMin = dt / 60.0
                trimp += dtMin * hrrFrac * 0.64 * exp(1.92 * hrrFrac)
            }
        }
    }

    /// Converts the finished live workout into a `ManualSession` compatible with Noop 1 & Socle.
    public func toManualSession(endedAt: Date) -> ManualSession {
        let minutes = max(1, Int((elapsedSeconds(at: endedAt) / 60.0).rounded()))
        return ManualSession(
            id: id,
            date: startDayKey,
            sportId: sport.rawValue,
            start: startedAt,
            minutes: minutes,
            steps: max(0, workoutSteps)
        )
    }

    public static func zone(forHR hr: Double, maxHR: Double) -> Int {
        let pct = hr / max(100, maxHR)
        switch pct {
        case ..<0.50: return 0
        case 0.50..<0.60: return 1
        case 0.60..<0.70: return 2
        case 0.70..<0.80: return 3
        case 0.80..<0.90: return 4
        default: return 5
        }
    }
}

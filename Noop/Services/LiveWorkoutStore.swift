import Foundation
import NoopCore
import Observation
import UIKit

/// Manages an active live workout session across the entire app.
/// Navigation is completely non-blocking: dismissing the sheet leaves `session` running,
/// and CoreBluetooth HR notifications continue driving live metrics and WHOOP 4.0 rest haptics
/// even when the iPhone is locked in a pocket.
@Observable
@MainActor
final class LiveWorkoutStore {
    private enum Prefs {
        static let restHapticEnabled = "liveWorkout.restHapticEnabled"
        static let restHapticMode = "liveWorkout.restHapticMode"
        static let restHapticFixedBpm = "liveWorkout.restHapticFixedBpm"
    }

    private(set) var session: LiveWorkoutSessionState?
    var isSheetPresented: Bool = false
    private(set) var lastBuzzReason: RestRecoveryReason?

    // User preferences for strength rest-recovery haptics.
    var restHapticEnabled: Bool {
        didSet {
            UserDefaults.standard.set(restHapticEnabled, forKey: Prefs.restHapticEnabled)
            if var current = session {
                current.restMonitor.isEnabled = restHapticEnabled
                if !restHapticEnabled { current.restMonitor.resetCycle() }
                session = current
                liveActivity.update(for: current, force: true)
            }
        }
    }

    var restHapticMode: RestHapticMode {
        didSet {
            UserDefaults.standard.set(restHapticMode.rawValue, forKey: Prefs.restHapticMode)
            if var current = session {
                current.restMonitor.mode = restHapticMode
                current.restMonitor.resetCycle()
                session = current
                liveActivity.update(for: current, force: true)
            }
        }
    }

    var restHapticFixedBpm: Int {
        didSet {
            let clamped = RestRecoveryMonitor.clampFixed(restHapticFixedBpm)
            if restHapticFixedBpm != clamped {
                restHapticFixedBpm = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Prefs.restHapticFixedBpm)
            if var current = session {
                current.restMonitor.fixedThresholdBpm = clamped
                session = current
                liveActivity.update(for: current, force: true)
            }
        }
    }

    var isActive: Bool { session != nil }

    @ObservationIgnored var onBuzzRequested: ((UInt8) -> Bool)?
    @ObservationIgnored var onStateChanged: (() -> Void)?

    @ObservationIgnored private var mergedStepsAtStart: Int = 0
    @ObservationIgnored private var strapStepsAtStart: Int = 0
    @ObservationIgnored private let liveActivity = WorkoutLiveActivityController()

    init(defaults: UserDefaults = .standard) {
        self.restHapticEnabled = (defaults.object(forKey: Prefs.restHapticEnabled) as? Bool) ?? true
        self.restHapticMode = defaults.string(forKey: Prefs.restHapticMode)
            .flatMap(RestHapticMode.init(rawValue:)) ?? .adaptive
        let storedBpm = (defaults.object(forKey: Prefs.restHapticFixedBpm) as? Int)
            ?? RestRecoveryMonitor.defaultFixedThreshold
        self.restHapticFixedBpm = RestRecoveryMonitor.clampFixed(storedBpm)
        liveActivity.endOrphanedIfNeeded()
    }

    func start(
        sport: LiveWorkoutSport,
        userMaxHR: Double,
        userRestingHR: Double,
        todayMergedSteps: Int,
        todayStrapSteps: Int,
        initialLiveHR: Int? = nil,
        at now: Date = Date()
    ) {
        mergedStepsAtStart = max(0, todayMergedSteps)
        strapStepsAtStart = max(0, todayStrapSteps)
        lastBuzzReason = nil

        let monitor = RestRecoveryMonitor(
            isEnabled: sport == .strength ? restHapticEnabled : false,
            mode: restHapticMode,
            fixedThresholdBpm: restHapticFixedBpm,
            restingHR: userRestingHR,
            maxHR: userMaxHR
        )
        var newSession = LiveWorkoutSessionState(
            sport: sport,
            startedAt: now,
            startDayKey: LocalDay.key(for: now),
            userMaxHR: userMaxHR,
            userRestingHR: userRestingHR,
            restMonitor: monitor
        )
        if let hr = initialLiveHR, hr >= 30, hr <= 240 {
            newSession.ingestHeartRate(hr, at: now)
        }
        session = newSession
        isSheetPresented = true
        liveActivity.start(for: newSession)
        onStateChanged?()
    }

    func ingestRealtime(sample: BleSensorSample) {
        guard var current = session else { return }
        let at = Date(timeIntervalSince1970: TimeInterval(sample.timestamp))
        if let reason = current.ingestHeartRate(sample.heartRate, at: at) {
            lastBuzzReason = reason
            _ = onBuzzRequested?(3)
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
        session = current
        liveActivity.update(for: current)
    }

    /// Updates live workout step count from the continuous daily step pipeline without
    /// ever interrupting or resetting `StepCalibrationStore` or `StepCounter`.
    func updateTodaySteps(mergedTotal: Int, strapTotal: Int) {
        guard var current = session else { return }
        // Only apply same-day deltas; if midnight passed mid-workout, keep monotonic count.
        let mergedDelta = max(0, mergedTotal - mergedStepsAtStart)
        let strapDelta = max(0, strapTotal - strapStepsAtStart)
        let best = max(current.workoutSteps, max(mergedDelta, strapDelta))
        if best != current.workoutSteps {
            current.workoutSteps = best
            session = current
            liveActivity.update(for: current)
        }
    }

    func finish(phoneWindowSteps: Int? = nil, at now: Date = Date()) -> ManualSession? {
        guard var current = session else { return nil }
        if let phoneWindowSteps {
            current.workoutSteps = max(current.workoutSteps, max(0, phoneWindowSteps))
        }
        let manual = current.toManualSession(endedAt: now)
        session = nil
        isSheetPresented = false
        lastBuzzReason = nil
        liveActivity.endAll()
        onStateChanged?()
        return manual
    }

    func cancel() {
        guard session != nil else { return }
        session = nil
        isSheetPresented = false
        lastBuzzReason = nil
        liveActivity.endAll()
        onStateChanged?()
    }
}

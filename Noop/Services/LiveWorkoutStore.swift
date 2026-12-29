import Foundation
import NoopCore
import Observation
import UIKit

private struct PersistedLiveWorkout: Codable, Sendable {
    var session: LiveWorkoutSessionState
    var mergedStepsAtStart: Int
    var strapStepsAtStart: Int
}

/// Manages an active live workout session across the entire app.
/// - Persists the active session snapshot to disk so an iOS background kill + BLE relaunch
///   restores the workout and its Live Activity instead of losing it.
/// - Navigation is completely non-blocking.
@Observable
@MainActor
final class LiveWorkoutStore {
    private enum Prefs {
        static let restHapticEnabled = "liveWorkout.restHapticEnabled"
        static let restHapticMode = "liveWorkout.restHapticMode"
        static let restHapticFixedBpm = "liveWorkout.restHapticFixedBpm"
    }

    private static let persistThrottleSeconds: TimeInterval = 15
    private static let maxRestoreAgeSeconds: TimeInterval = 8 * 3600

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
                persist(force: true)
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
                persist(force: true)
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
                persist(force: true)
            }
        }
    }

    var isActive: Bool { session != nil }
    var needsHighFreqSteps: Bool {
        guard let sport = session?.sport else { return false }
        return sport == .running || sport == .walking
    }

    @ObservationIgnored var onBuzzRequested: ((UInt8) -> Bool)?
    @ObservationIgnored var onStateChanged: (() -> Void)?

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var mergedStepsAtStart: Int = 0
    @ObservationIgnored private var strapStepsAtStart: Int = 0
    @ObservationIgnored private var lastPersistedAt: Date = .distantPast
    @ObservationIgnored private let liveActivity = WorkoutLiveActivityController()

    init(
        folder: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent(),
        defaults: UserDefaults = .standard
    ) {
        self.fileURL = folder.appending(path: "live-workout.json")
        self.restHapticEnabled = (defaults.object(forKey: Prefs.restHapticEnabled) as? Bool) ?? true
        self.restHapticMode = defaults.string(forKey: Prefs.restHapticMode)
            .flatMap(RestHapticMode.init(rawValue:)) ?? .adaptive
        let storedBpm = (defaults.object(forKey: Prefs.restHapticFixedBpm) as? Int)
            ?? RestRecoveryMonitor.defaultFixedThreshold
        self.restHapticFixedBpm = RestRecoveryMonitor.clampFixed(storedBpm)

        if let restored = Self.loadPersisted(from: fileURL),
           Date().timeIntervalSince(restored.session.startedAt) < Self.maxRestoreAgeSeconds {
            self.session = restored.session
            self.mergedStepsAtStart = restored.mergedStepsAtStart
            self.strapStepsAtStart = restored.strapStepsAtStart
            liveActivity.restoreOrStart(for: restored.session)
        } else {
            try? FileManager.default.removeItem(at: fileURL)
            liveActivity.endOrphanedIfNeeded()
        }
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
        persist(force: true)
        onStateChanged?()
    }

    func ingestRealtime(sample: BleSensorSample) {
        guard var current = session else { return }
        let at = Date(timeIntervalSince1970: TimeInterval(sample.timestamp))
        if let reason = current.ingestHeartRate(sample.heartRate, at: at) {
            let delivered = onBuzzRequested?(3) ?? false
            if delivered {
                current.restMonitor.recordBuzzDelivered(at: at)
                lastBuzzReason = reason
            }
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
        session = current
        liveActivity.update(for: current)
        persist(force: false)
    }

    /// Updates live workout step count from the continuous daily step pipeline without
    /// ever interrupting or resetting `StepCalibrationStore` or `StepCounter`.
    func updateTodaySteps(mergedTotal: Int, strapTotal: Int) {
        guard var current = session else { return }
        let mergedDelta = max(0, mergedTotal - mergedStepsAtStart)
        let strapDelta = max(0, strapTotal - strapStepsAtStart)
        let best = max(current.workoutSteps, max(mergedDelta, strapDelta))
        if best != current.workoutSteps {
            current.workoutSteps = best
            session = current
            liveActivity.update(for: current)
            persist(force: false)
        }
    }

    func flushPersistence() {
        persist(force: true)
    }

    /// Backdates the active workout start time, folds in historical HR/steps, and restarts
    /// the Live Activity so the Dynamic Island timer reflects the new start time immediately.
    func backdateStart(
        to newStart: Date,
        historicalSamples: [BleSensorSample],
        phoneWindowSteps: Int
    ) {
        guard var current = session, newStart < current.startedAt else { return }
        current.backdateStart(
            to: newStart,
            dayKey: LocalDay.key(for: newStart),
            historicalSamples: historicalSamples
        )
        current.workoutSteps = max(current.workoutSteps, max(0, phoneWindowSteps))
        session = current
        // ActivityAttributes.startedAt is immutable on an existing Activity, so restart cleanly with new start.
        liveActivity.start(for: current)
        persist(force: true)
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
        clearPersisted()
        onStateChanged?()
        return manual
    }

    func cancel() {
        guard session != nil else { return }
        session = nil
        isSheetPresented = false
        lastBuzzReason = nil
        liveActivity.endAll()
        clearPersisted()
        onStateChanged?()
    }

    private func persist(force: Bool) {
        guard let session else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastPersistedAt) >= Self.persistThrottleSeconds else { return }
        lastPersistedAt = now
        let snapshot = PersistedLiveWorkout(
            session: session,
            mergedStepsAtStart: mergedStepsAtStart,
            strapStepsAtStart: strapStepsAtStart
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(snapshot) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func clearPersisted() {
        lastPersistedAt = .distantPast
        try? FileManager.default.removeItem(at: fileURL)
    }

    private static func loadPersisted(from url: URL) -> PersistedLiveWorkout? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(PersistedLiveWorkout.self, from: data)
    }
}

import ActivityKit
import Foundation
import NoopCore

/// Bridges `LiveWorkoutSessionState` to iOS Live Activities (Lock Screen + Dynamic Island).
/// - Stores only the `Sendable` activity `id` on `@MainActor`.
/// - Serializes all `ActivityKit` async operations through a single ordered task chain so updates
///   never arrive out of order and ending stale activities can never race with a newly started one.
@MainActor
final class WorkoutLiveActivityController {
    private var currentActivityId: String?
    private var lastUpdateAt: Date = .distantPast
    private var lastState: LiveWorkoutActivityAttributes.ContentState?
    private var lastPhaseTag: Int = -1
    private var pendingTask: Task<Void, Never>?

    /// Re-attaches to an existing Live Activity after app relaunch, or starts one if none exists.
    func restoreOrStart(for session: LiveWorkoutSessionState) {
        let existingIds = Activity<LiveWorkoutActivityAttributes>.activities.map(\.id)
        if let first = existingIds.first {
            currentActivityId = first
            let extras = Array(existingIds.dropFirst())
            if !extras.isEmpty {
                enqueue { await Self.endActivities(ids: extras) }
            }
            update(for: session, force: true)
        } else {
            start(for: session)
        }
    }

    /// Cleans up any orphaned Live Activities when no active workout exists on launch.
    func endOrphanedIfNeeded() {
        guard currentActivityId == nil else { return }
        let staleIds = Activity<LiveWorkoutActivityAttributes>.activities.map(\.id)
        guard !staleIds.isEmpty else { return }
        enqueue { await Self.endActivities(ids: staleIds) }
    }

    func start(for session: LiveWorkoutSessionState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Snapshot old IDs BEFORE creating the new activity so the cleanup task can never kill it.
        let oldIds = Activity<LiveWorkoutActivityAttributes>.activities.map(\.id)

        let attributes = LiveWorkoutActivityAttributes(
            sportName: session.sport.frenchName,
            sportSymbol: session.sport.symbol,
            startedAt: session.startedAt,
            isStrength: session.sport == .strength
        )
        let state = Self.contentState(for: session)
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30))
        if let activity = try? Activity.request(attributes: attributes, content: content, pushType: nil) {
            currentActivityId = activity.id
            lastState = state
            lastPhaseTag = Self.phaseTag(for: session)
            lastUpdateAt = Date()
        } else {
            currentActivityId = nil
        }

        if !oldIds.isEmpty {
            enqueue { await Self.endActivities(ids: oldIds) }
        }
    }

    func update(for session: LiveWorkoutSessionState, force: Bool = false) {
        guard let activityId = currentActivityId else { return }
        let state = Self.contentState(for: session)
        let phaseTag = Self.phaseTag(for: session)
        let now = Date()
        let isUrgentChange = state.isRestReady != lastState?.isRestReady || phaseTag != lastPhaseTag
        let needsKeepAlive = now.timeIntervalSince(lastUpdateAt) >= 20
        guard force || isUrgentChange || needsKeepAlive || (state != lastState && now.timeIntervalSince(lastUpdateAt) >= 1.5) else {
            return
        }
        lastState = state
        lastPhaseTag = phaseTag
        lastUpdateAt = now
        let staleDate = now.addingTimeInterval(30)
        enqueue {
            guard let activity = Activity<LiveWorkoutActivityAttributes>.activities.first(where: { $0.id == activityId }) else {
                return
            }
            let content = ActivityContent(state: state, staleDate: staleDate)
            await activity.update(content)
        }
    }

    func endAll() {
        currentActivityId = nil
        lastState = nil
        lastPhaseTag = -1
        lastUpdateAt = .distantPast
        let allIds = Activity<LiveWorkoutActivityAttributes>.activities.map(\.id)
        guard !allIds.isEmpty else { return }
        enqueue { await Self.endActivities(ids: allIds) }
    }

    private func enqueue(_ operation: @escaping @Sendable () async -> Void) {
        let previous = pendingTask
        pendingTask = Task.detached {
            await previous?.value
            await operation()
        }
    }

    private nonisolated static func endActivities(ids: [String]) async {
        let idSet = Set(ids)
        for activity in Activity<LiveWorkoutActivityAttributes>.activities where idSet.contains(activity.id) {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }

    private static func phaseTag(for session: LiveWorkoutSessionState) -> Int {
        guard session.sport == .strength && session.restMonitor.isEnabled else { return 0 }
        switch session.restMonitor.phase {
        case .waitingForSet: return 1
        case .inSet: return 2
        case .recovering: return 3
        case .ready: return 4
        }
    }

    private static func contentState(for session: LiveWorkoutSessionState) -> LiveWorkoutActivityAttributes.ContentState {
        let restStatus: String?
        let isReady: Bool
        if session.sport == .strength && session.restMonitor.isEnabled {
            switch session.restMonitor.phase {
            case .waitingForSet:
                restStatus = "Cible ≤ \(session.restMonitor.currentTargetBpm)"
                isReady = false
            case .inSet(let peak, _):
                restStatus = "Set · pic \(Int(peak.rounded()))"
                isReady = false
            case .recovering(_, _, let target, _):
                restStatus = "Repos → ≤ \(Int(target.rounded()))"
                isReady = false
            case .ready:
                restStatus = "Prêt ✓"
                isReady = true
            }
        } else {
            restStatus = nil
            isReady = false
        }

        return LiveWorkoutActivityAttributes.ContentState(
            heartRate: session.currentHR,
            zone: session.currentZone ?? 0,
            steps: session.workoutSteps,
            strain: session.liveStrain,
            restStatus: restStatus,
            isRestReady: isReady
        )
    }
}

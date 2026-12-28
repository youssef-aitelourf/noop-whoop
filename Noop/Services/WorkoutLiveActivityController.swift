import ActivityKit
import Foundation
import NoopCore

/// Bridges `LiveWorkoutSessionState` to iOS Live Activities (Lock Screen + Dynamic Island).
/// Stores only the `Sendable` activity `id` on `@MainActor` so Swift 6 strict concurrency
/// never sends a non-Sendable `Activity` instance across actor boundaries.
@MainActor
final class WorkoutLiveActivityController {
    private var currentActivityId: String?
    private var lastUpdateAt: Date = .distantPast
    private var lastState: LiveWorkoutActivityAttributes.ContentState?

    /// Cleans up any orphaned Live Activities from a previous process launch.
    func endOrphanedIfNeeded() {
        guard currentActivityId == nil else { return }
        Task.detached {
            for activity in Activity<LiveWorkoutActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    func start(for session: LiveWorkoutSessionState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        endAll()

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
            lastUpdateAt = Date()
        }
    }

    func update(for session: LiveWorkoutSessionState, force: Bool = false) {
        guard let activityId = currentActivityId else { return }
        let state = Self.contentState(for: session)
        let now = Date()
        let isUrgentChange = state.isRestReady != lastState?.isRestReady || state.restStatus != lastState?.restStatus
        guard force || isUrgentChange || (state != lastState && now.timeIntervalSince(lastUpdateAt) >= 1.5) else {
            return
        }
        lastState = state
        lastUpdateAt = now
        let staleDate = now.addingTimeInterval(30)
        Task.detached {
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
        lastUpdateAt = .distantPast
        Task.detached {
            for activity in Activity<LiveWorkoutActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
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

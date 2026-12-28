import Foundation

/// One walk counted by both the iPhone and the WHOOP 4.0, used to tune the step threshold.
public struct StepCalibrationSession: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var phoneSteps: Int
    public var strapSteps: Int
    public var thresholdUsedG: Double
    public var recommendedThresholdG: Double?

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        phoneSteps: Int,
        strapSteps: Int,
        thresholdUsedG: Double,
        recommendedThresholdG: Double? = nil
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.phoneSteps = phoneSteps
        self.strapSteps = strapSteps
        self.thresholdUsedG = thresholdUsedG
        self.recommendedThresholdG = recommendedThresholdG
    }

    /// `strapSteps - phoneSteps`: positive when the WHOOP counts more than the iPhone.
    public var stepDifference: Int { strapSteps - phoneSteps }

    /// Gap in percent of the iPhone reference. Nil when the phone counted nothing.
    public var percentDifference: Double? {
        guard phoneSteps > 0 else { return nil }
        return Double(strapSteps - phoneSteps) / Double(phoneSteps) * 100.0
    }
}

public enum StepCalibration {
    /// Below this many iPhone steps, the reference is too small to tune anything.
    public static let minimumReferenceSteps = 20
    /// Number of latest valid sessions used by `combineRecommendedThreshold`.
    public static let maxRecentSessions = 5
    /// Threshold candidates, 0.040...0.150 g by 0.005 g.
    public static let thresholdGrid: [Double] = stride(from: 40, through: 150, by: 5).map {
        Double($0) / 1000.0
    }

    /// Sweeps the threshold grid with the same detector and returns the threshold whose step count
    /// is closest to `referencePhoneSteps`. Ties go to the candidate closest to `currentThresholdG`.
    /// Nil when the reference is under 20 steps or there is no signal at all.
    public static func recommendThreshold(
        for magnitudes100Hz: [Double],
        referencePhoneSteps: Int,
        currentThresholdG: Double
    ) -> Double? {
        guard referencePhoneSteps >= minimumReferenceSteps, !magnitudes100Hz.isEmpty else { return nil }
        let current = Whoop4StepConfig.clampedThreshold(currentThresholdG)

        var best: (threshold: Double, error: Int, distance: Double)?
        for threshold in thresholdGrid {
            let steps = Whoop4StepCounter.countSteps(
                in: magnitudes100Hz,
                thresholdG: threshold
            ).totalSteps
            // Never fabricate a recommendation when the strap detected no walking at all.
            guard steps > 0 else { continue }
            let error = abs(steps - referencePhoneSteps)
            let distance = abs(threshold - current)
            if let currentBest = best {
                if error < currentBest.error || (error == currentBest.error && distance < currentBest.distance) {
                    best = (threshold, error, distance)
                }
            } else {
                best = (threshold, error, distance)
            }
        }
        return best?.threshold
    }

    /// Weighted mean of the thresholds recommended by the latest valid sessions, weighted by
    /// the iPhone reference steps. Falls back to `fallback` when no session recommends anything.
    public static func combineRecommendedThreshold(
        sessions: [StepCalibrationSession],
        fallback: Double = Whoop4StepConfig.defaultThresholdG
    ) -> Double {
        let valid = sessions
            .filter { $0.recommendedThresholdG != nil }
            .sorted { $0.endedAt < $1.endedAt }
            .suffix(maxRecentSessions)
        guard !valid.isEmpty else { return Whoop4StepConfig.clampedThreshold(fallback) }

        var weightedSum = 0.0
        var totalWeight = 0.0
        for session in valid {
            guard let recommended = session.recommendedThresholdG else { continue }
            let weight = Double(max(session.phoneSteps, 1))
            weightedSum += Whoop4StepConfig.clampedThreshold(recommended) * weight
            totalWeight += weight
        }
        guard totalWeight > 0 else { return Whoop4StepConfig.clampedThreshold(fallback) }
        return Whoop4StepConfig.clampedThreshold(weightedSum / totalWeight)
    }
}

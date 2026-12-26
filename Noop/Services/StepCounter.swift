import CoreMotion
import Foundation
import NoopCore

struct StepWeek: Sendable {
    /// Per local day, keyed `yyyy-MM-dd`. A day without data is left out.
    var steps: [String: Int] = [:]
    var meters: [String: Double] = [:]
}

/// Daily step totals from the iPhone's pedometer, which only keeps about seven days.
/// The first query is what makes iOS ask for the permission.
enum StepCounter {
    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }
    static var isAuthorized: Bool { CMPedometer.authorizationStatus() == .authorized }

    static var isDenied: Bool {
        let status = CMPedometer.authorizationStatus()
        return status == .denied || status == .restricted
    }

    static func lastWeek() async throws -> StepWeek {
        let pedometer = CMPedometer()
        // The pedometer must outlive every pending callback.
        defer { withExtendedLifetime(pedometer) {} }

        // Gregorian so the keys match the app's day keys whatever calendar the iPhone uses.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date()
        let today = calendar.startOfDay(for: now)

        var week = StepWeek()
        var failure: (any Error)?
        for offset in 0..<7 {
            guard let start = calendar.date(byAdding: .day, value: -offset, to: today),
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: start)
            else { continue }
            do {
                let walk = try await walk(from: start, to: min(nextDay, now), using: pedometer)
                // The pedometer answers 0 for days it did not record.
                guard walk.steps > 0 else { continue }
                week.steps[LocalDay.key(for: start)] = walk.steps
                week.meters[LocalDay.key(for: start)] = walk.meters
            } catch {
                failure = error
            }
        }
        if week.steps.isEmpty, let failure { throw failure }
        return week
    }

    /// Steps counted during a session. 0 when the pedometer cannot tell.
    static func steps(from start: Date, to end: Date) async -> Int {
        guard isAuthorized, end > start else { return 0 }
        let pedometer = CMPedometer()
        defer { withExtendedLifetime(pedometer) {} }
        return (try? await walk(from: start, to: end, using: pedometer).steps) ?? 0
    }

    /// Steps from midnight to `end`, to read a moment back. Nil when none were recorded.
    static func steps(until end: Date) async throws -> Int? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let start = calendar.startOfDay(for: end)
        guard end > start else { return nil }
        let pedometer = CMPedometer()
        defer { withExtendedLifetime(pedometer) {} }
        let steps = try await walk(from: start, to: end, using: pedometer).steps
        return steps > 0 ? steps : nil
    }

    private static func walk(
        from start: Date, to end: Date, using pedometer: CMPedometer
    ) async throws -> (steps: Int, meters: Double?) {
        try await withCheckedThrowingContinuation { continuation in
            // Core Motion calls back on its own queue.
            pedometer.queryPedometerData(from: start, to: end) { @Sendable data, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: (data?.numberOfSteps.intValue ?? 0, data?.distance?.doubleValue))
                }
            }
        }
    }
}

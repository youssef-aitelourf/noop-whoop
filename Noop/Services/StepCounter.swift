import CoreMotion
import Foundation
import NoopCore

/// Daily step totals from the iPhone's pedometer, which only keeps about seven days.
/// The first query is what makes iOS ask for the permission.
enum StepCounter {
    static var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }
    static var isAuthorized: Bool { CMPedometer.authorizationStatus() == .authorized }

    static var isDenied: Bool {
        let status = CMPedometer.authorizationStatus()
        return status == .denied || status == .restricted
    }

    /// Steps per local day for the last seven days, keyed `yyyy-MM-dd`. A day without data is left out.
    static func lastWeek() async throws -> [String: Int] {
        let pedometer = CMPedometer()
        // The pedometer must outlive every pending callback.
        defer { withExtendedLifetime(pedometer) {} }

        // Gregorian so the keys match the app's day keys whatever calendar the iPhone uses.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date()
        let today = calendar.startOfDay(for: now)

        var totals: [String: Int] = [:]
        var failure: (any Error)?
        for offset in 0..<7 {
            guard let start = calendar.date(byAdding: .day, value: -offset, to: today),
                  let nextDay = calendar.date(byAdding: .day, value: 1, to: start)
            else { continue }
            do {
                guard let steps = try await steps(from: start, to: min(nextDay, now), using: pedometer)
                else { continue }
                // The pedometer answers 0 for days it did not record.
                if steps > 0 { totals[LocalDay.key(for: start)] = steps }
            } catch {
                failure = error
            }
        }
        if totals.isEmpty, let failure { throw failure }
        return totals
    }

    private static func steps(from start: Date, to end: Date, using pedometer: CMPedometer) async throws -> Int? {
        try await withCheckedThrowingContinuation { continuation in
            // Core Motion calls back on its own queue.
            pedometer.queryPedometerData(from: start, to: end) { @Sendable data, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: data?.numberOfSteps.intValue)
                }
            }
        }
    }
}

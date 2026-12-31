import Foundation

/// When to read the strap's memory again while it stays connected.
public struct Whoop4SyncSchedule: Sendable, Equatable {
    public static let interval: TimeInterval = 15 * 60
    public static let quietInterval: TimeInterval = 60 * 60
    public static let reopenInterval: TimeInterval = 90
    static let emptyLimit = 3

    private var lastStart: Date?
    private var emptyStreak = 0

    public init() {}

    public mutating func started(at date: Date) { lastStart = date }

    public mutating func finished(records: Int) { emptyStreak = records > 0 ? 0 : emptyStreak + 1 }

    /// `reopened`: the app just came back on screen, so the wait is shorter.
    public func isDue(at date: Date, reopened: Bool = false) -> Bool {
        guard let lastStart else { return true }
        let elapsed = date.timeIntervalSince(lastStart)
        // The phone's clock went back: the last start says nothing any more.
        guard elapsed >= 0 else { return true }
        if reopened { return elapsed >= Self.reopenInterval }
        return elapsed >= (emptyStreak >= Self.emptyLimit ? Self.quietInterval : Self.interval)
    }
}

/// How long to wait after the strap refuses to pair. `nil` means stop and let the person act.
public struct Whoop4PairingRetry: Sendable, Equatable {
    static let delays: [TimeInterval] = [30, 60, 120, 300]
    public private(set) var refusals = 0

    public init() {}

    public mutating func refused() -> TimeInterval? {
        defer { refusals += 1 }
        return refusals < Self.delays.count ? Self.delays[refusals] : nil
    }

    public mutating func reset() { refusals = 0 }
}

public extension BleSensorSample {
    func at(_ timestamp: Int64) -> BleSensorSample {
        guard timestamp != self.timestamp else { return self }
        return BleSensorSample(
            timestamp: timestamp, heartRate: heartRate, rrIntervalsMs: rrIntervalsMs,
            accelMagnitudeG: accelMagnitudeG, accelX: accelX, accelY: accelY, accelZ: accelZ,
            skinContact: skinContact, skinTempRaw: skinTempRaw, skinTempV24DeciC: skinTempV24DeciC,
            spo2RawRed: spo2RawRed, spo2RawIr: spo2RawIr, spo2CandidatePct: spo2CandidatePct,
            respirationRaw: respirationRaw, strapSleepState: strapSleepState, source: source
        )
    }
}

public enum Whoop4LiveClock {
    static let tolerance: Int64 = 120

    /// A live measure happens now: when the strap's clock is wrong, the phone's time is used.
    public static func timestamp(strap: Int64, now: Int64) -> Int64 {
        isWrong(strap: strap, now: now) ? now : strap
    }

    public static func isWrong(strap: Int64, now: Int64) -> Bool { abs(strap - now) > tolerance }
}

/// A batch received with damaged packets is not acknowledged: the strap sends it again. After two tries
/// it is accepted as it is, or the strap would never free its memory.
public struct Whoop4BatchGuard: Sendable, Equatable {
    static let maxHolds = 2
    private var cursor: UInt32?
    private var holds = 0

    public init() {}

    public mutating func shouldHold(damaged: Bool, cursor: UInt32) -> Bool {
        guard damaged else {
            self = Whoop4BatchGuard()
            return false
        }
        if cursor != self.cursor {
            self.cursor = cursor
            holds = 0
        }
        guard holds < Self.maxHolds else { return false }
        holds += 1
        return true
    }
}

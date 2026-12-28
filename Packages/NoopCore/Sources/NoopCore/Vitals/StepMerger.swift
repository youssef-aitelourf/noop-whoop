import Foundation

/// Where the steps of a merged day come from.
public enum StepSource: String, Codable, Equatable, Sendable {
    case phone
    case strap
    case merged
    case none
}

public struct MergedDaySteps: Codable, Equatable, Sendable {
    public let total: Int
    /// Steps taken from the iPhone on the minutes where it moved.
    public let phoneSteps: Int
    /// Steps taken from the WHOOP only on the minutes where the iPhone had none.
    public let strapAddedSteps: Int
    public let source: StepSource

    public init(total: Int, phoneSteps: Int, strapAddedSteps: Int, source: StepSource) {
        self.total = total
        self.phoneSteps = phoneSteps
        self.strapAddedSteps = strapAddedSteps
        self.source = source
    }

    public var isEmpty: Bool { total == 0 }
}

/// Merges iPhone (Apple Health) steps and WHOOP 4.0 steps minute by minute.
///
/// The iPhone wins whenever it has steps in a minute, otherwise the WHOOP fills that minute.
/// The two are never added on the same minute.
public enum StepMerger {
    /// Minute keys are `Int(timestamp / 60)`, values are steps in that minute.
    public static func mergeMinutes(
        phoneByMinute: [Int: Int],
        strapByMinute: [Int: Int]
    ) -> MergedDaySteps {
        var total = 0
        var phoneSteps = 0
        var strapAddedSteps = 0
        for minute in Set(phoneByMinute.keys).union(strapByMinute.keys) {
            let phone = max(0, phoneByMinute[minute] ?? 0)
            if phone > 0 {
                total += phone
                phoneSteps += phone
                continue
            }
            let strap = max(0, strapByMinute[minute] ?? 0)
            if strap > 0 {
                total += strap
                strapAddedSteps += strap
            }
        }

        let source: StepSource
        switch (phoneSteps > 0, strapAddedSteps > 0) {
        case (true, true): source = .merged
        case (true, false): source = .phone
        case (false, true): source = .strap
        case (false, false): source = .none
        }
        return MergedDaySteps(
            total: total,
            phoneSteps: phoneSteps,
            strapAddedSteps: strapAddedSteps,
            source: source
        )
    }

    /// Fallback when the iPhone only gives a day total, without minute detail.
    ///
    /// Minute detail wins when it exists; otherwise the iPhone day total is used alone and the
    /// WHOOP adds nothing (without minutes it is impossible to know which minutes are free).
    /// The WHOOP day fills in only when the iPhone has no steps at all.
    public static func mergeDayTotal(
        phoneDayTotal: Int?,
        phoneByMinute: [Int: Int]?,
        strapByMinute: [Int: Int]
    ) -> MergedDaySteps {
        if let phoneByMinute, phoneByMinute.values.contains(where: { $0 > 0 }) {
            return mergeMinutes(phoneByMinute: phoneByMinute, strapByMinute: strapByMinute)
        }
        if let phoneDayTotal, phoneDayTotal > 0 {
            return MergedDaySteps(
                total: phoneDayTotal,
                phoneSteps: phoneDayTotal,
                strapAddedSteps: 0,
                source: .phone
            )
        }
        let strapTotal = strapByMinute.values.reduce(0) { $0 + max(0, $1) }
        return MergedDaySteps(
            total: strapTotal,
            phoneSteps: 0,
            strapAddedSteps: strapTotal,
            source: strapTotal > 0 ? .strap : .none
        )
    }
}

import Foundation

public enum CoachGrams {
    /// Decimals to show a quantity before and after: one when whole grams would mislead.
    public static func decimals(before: Double, after: Double) -> Int {
        let shownDifference = after.rounded() - before.rounded()
        let isMisleading = before != after
            && (shownDifference == 0 || abs(shownDifference - (after - before)) > 0.5)
        return isMisleading ? 1 : 0
    }
}

import Foundation

/// Where the calories come from, in whole percentages that always add up to 100.
public struct MacroShares: Equatable, Sendable {
    public let protein: Int
    public let netCarbs: Int
    public let fat: Int
    public let alcohol: Int

    /// Nil when the food has no energy.
    public init?(_ nutrients: Nutrients) {
        let energies = [
            nutrients.protein * 4, nutrients.netCarbs * 4, nutrients.fat * 9, nutrients.alcohol * 7,
        ].map { max(0, $0) }
        let total = energies.reduce(0, +)
        guard total > 0 else { return nil }

        let exact = energies.map { $0 / total * 100 }
        var rounded = exact.map { Int($0) }
        // The points lost by rounding down go to the largest remainders.
        let byRemainder = exact.indices.sorted {
            exact[$0] - Double(rounded[$0]) > exact[$1] - Double(rounded[$1])
        }
        for index in byRemainder.prefix(100 - rounded.reduce(0, +)) { rounded[index] += 1 }

        protein = rounded[0]
        netCarbs = rounded[1]
        fat = rounded[2]
        alcohol = rounded[3]
    }
}

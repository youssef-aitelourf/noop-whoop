import Foundation

/// Coarse time-of-day phase used for subtle ambient gradients and dynamic daily copy.
public enum AmbientDayPhase: String, CaseIterable, Sendable, Equatable {
    case morning
    case day
    case evening
    case night

    /// Maps an hour of the day (`0...23`, normalized modulo 24) to its ambient period.
    public static func forHour(_ hour: Int) -> AmbientDayPhase {
        let normalized = ((hour % 24) + 24) % 24
        switch normalized {
        case 5..<11: return .morning
        case 11..<17: return .day
        case 17..<21: return .evening
        default: return .night
        }
    }

    public static func current(at date: Date = Date(), calendar: Calendar = .current) -> AmbientDayPhase {
        forHour(calendar.component(.hour, from: date))
    }
}

/// Pure layout helper keeping Recovery / Strain / Sleep tiles from duplicating
/// the top 3-ring strip while preserving them in accessibility 1-column or no-strap modes.
public enum HomeBoardFilter {
    private static let ringCards: Set<HomeCard> = [.recovery, .strain, .sleep]

    public static func showsThreeScoresRow(hasStrapData: Bool, oneColumn: Bool) -> Bool {
        hasStrapData && !oneColumn
    }

    public static func cardsForGrid(
        _ cards: [HomeCard],
        resized: Set<HomeCard>,
        hasStrapData: Bool,
        oneColumn: Bool
    ) -> [HomeCard] {
        guard showsThreeScoresRow(hasStrapData: hasStrapData, oneColumn: oneColumn) else {
            return cards
        }
        return cards.filter { !ringCards.contains($0) }
    }
}

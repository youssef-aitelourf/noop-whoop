import Foundation

/// The pages of the app.
public enum AppPage: String, CaseIterable, Sendable {
    case home, activity, sleep, nutrition
}

/// The cards the home page can show. Raw values are saved: do not rename them.
public enum HomeCard: String, CaseIterable, Identifiable, Hashable, Sendable {
    case coach, recovery, strain, sleep, sessions, meals
    case calories, steps, skinTemp, weight, hrv, rhr, spo2, respiratory
    case night, macros

    public var id: String { rawValue }

    public init(_ metric: VitalsMetric) {
        switch metric {
        case .recovery: self = .recovery
        case .strain: self = .strain
        case .sleep: self = .sleep
        }
    }

    /// The data card this one is, if it is one. Both share their raw values.
    public var tile: VitalsTile? { VitalsTile(rawValue: rawValue) }

    public var isScore: Bool { self == .recovery || self == .strain || self == .sleep }

    /// The width it has until the user picks the other one.
    public var isFullWidth: Bool {
        switch self {
        case .coach, .recovery, .sleep, .sessions, .weight, .night, .macros: true
        case .strain, .meals, .calories, .steps, .skinTemp, .hrv, .rhr, .spo2, .respiratory: false
        }
    }

    /// Whether it also reads well at the other width.
    public var canResize: Bool {
        switch self {
        case .coach, .sessions, .night, .macros: false
        case .recovery, .strain, .sleep, .meals: true
        case .calories, .steps, .skinTemp, .weight, .hrv, .rhr, .spo2, .respiratory: true
        }
    }

    /// `resized` holds the cards the user gave their other width.
    public func isFullWidth(resized: Set<HomeCard>) -> Bool {
        canResize && resized.contains(self) ? !isFullWidth : isFullWidth
    }

    public static let defaults: [HomeCard] = [.coach, .recovery, .sleep, .steps, .meals]

    /// Cards to show. `tiles` is what a version without a composable home saved: those cards are kept,
    /// after what that version always showed. Unknown names are skipped.
    public static func visible(saved: [String]?, tiles: [String]?) -> [HomeCard] {
        let cards: [HomeCard]
        if let saved {
            cards = saved.compactMap(HomeCard.init(rawValue:))
        } else if tiles != nil {
            cards = [.coach, .recovery, .sleep, .meals, .sessions]
                + VitalsTile.visible(from: tiles).compactMap { HomeCard(rawValue: $0.rawValue) }
        } else {
            cards = defaults
        }
        var seen = Set<HomeCard>()
        return cards.filter { seen.insert($0).inserted }
    }

    /// `card` moved by `offset` places, as far as the ends.
    public static func moved(_ card: HomeCard, by offset: Int, in cards: [HomeCard]) -> [HomeCard] {
        guard let index = cards.firstIndex(of: card) else { return cards }
        var result = cards
        result.remove(at: index)
        result.insert(card, at: min(result.count, max(0, index + offset)))
        return result
    }
}

/// One place on the home page.
public enum HomeItem: Hashable, Identifiable, Sendable {
    case card(HomeCard)
    /// Stands for recovery and strain while there is no strap data.
    case strap

    public var id: Self { self }

    private func isFullWidth(resized: Set<HomeCard>) -> Bool {
        switch self {
        case .card(let card): card.isFullWidth(resized: resized)
        case .strap: true
        }
    }

    /// Full cards take a row. The others go two per row in order; one left alone takes its row.
    public static func rows(
        _ cards: [HomeCard], resized: Set<HomeCard> = [], oneColumn: Bool = false, hasStrapData: Bool = true
    ) -> [[HomeItem]] {
        var items: [HomeItem] = []
        for card in cards {
            if hasStrapData || (card != .recovery && card != .strain) {
                items.append(.card(card))
            } else if !items.contains(.strap) {
                items.append(.strap)
            }
        }
        var rows: [[HomeItem]] = []
        var open: [HomeItem] = []
        for item in items {
            if oneColumn || item.isFullWidth(resized: resized) {
                if !open.isEmpty { rows.append(open) }
                rows.append([item])
                open = []
            } else {
                open.append(item)
                if open.count == 2 {
                    rows.append(open)
                    open = []
                }
            }
        }
        if !open.isEmpty { rows.append(open) }
        return rows
    }
}

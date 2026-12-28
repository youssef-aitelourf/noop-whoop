import Foundation

/// A change the coach suggests. Nothing happens until the user accepts it.
///
/// Saved in conversations: a new associated value must be optional, a case is never renamed.
public enum CoachAction: Codable, Equatable, Sendable {
    case goals(MacroTargets)
    /// Without a date, the day of the message.
    case weight(Double, date: String? = nil)
    /// What was eaten, in words. The food base gives the values, never the coach.
    case food(String, date: String? = nil, meal: Meal? = nil)
    /// Foods already noted, as they were when the coach suggested the change.
    case editFoods([NutritionEntry], change: CoachFoodChange)
    case deleteFoods([NutritionEntry])
    case deleteWeight(WeightEntry)
    /// `isEstimated`: the user gave no start or no duration, so the card asks to check them.
    case addSession(ManualSession, isEstimated: Bool)
    /// `after` keeps the identifier of `before`.
    case editSession(before: ManualSession, after: ManualSession)
    case deleteSession(ManualSession)
    /// Only the habits that were said; the others keep their value. Nil notes stay as they are.
    case journal(date: String, habits: [HabitKey: Bool], notes: String?)
    case remember(CoachMemoryCategory, String)
    case forget(CoachMemoryItem)
    case addAlarm(StrapAlarm)
    case toggleAlarm(StrapAlarm, isEnabled: Bool)
    case deleteAlarm(StrapAlarm)
    /// Daily step goal (`nil` resets to the automatic usual steps).
    case stepGoal(Int?)

    /// Meals and goals live on the account.
    public var needsAccount: Bool {
        switch self {
        case .goals, .food, .editFoods, .deleteFoods: true
        default: false
        }
    }
}

/// What changes for every food of a proposal. Nil keeps the current value.
public struct CoachFoodChange: Codable, Equatable, Sendable {
    public var date: String?
    public var meal: Meal?
    /// Only when the proposal is about a single food.
    public var grams: Double?

    public init(date: String? = nil, meal: Meal? = nil, grams: Double? = nil) {
        self.date = date
        self.meal = meal
        self.grams = grams
    }
}

/// What the coach may refer to and change. The prompt gives each item a short reference, resolved here.
public struct CoachActionContext: Sendable {
    public var now: Date
    public var timeZone: TimeZone
    public var hasAccount: Bool
    public var isJournalEnabled: Bool
    /// Foods of the last days, newest day first.
    public var foods: [NutritionEntry]
    /// Newest first, 30 at most.
    public var sessions: [ManualSession]
    /// Newest first, 30 at most.
    public var weights: [WeightEntry]
    public var memory: [CoachMemoryItem]
    public var alarms: [StrapAlarm]
    /// Newest first: what was suggested lately and what became of it.
    public var recentDecisions: [CoachLogEvent]

    public init(
        now: Date = Date(), timeZone: TimeZone = .current, hasAccount: Bool = false, isJournalEnabled: Bool = false,
        foods: [NutritionEntry] = [], sessions: [ManualSession] = [], weights: [WeightEntry] = [],
        memory: [CoachMemoryItem] = [], alarms: [StrapAlarm] = [], recentDecisions: [CoachLogEvent] = []
    ) {
        self.now = now
        self.timeZone = timeZone
        self.hasAccount = hasAccount
        self.isJournalEnabled = isJournalEnabled
        self.foods = foods
        self.sessions = sessions
        self.weights = weights
        self.memory = memory
        self.alarms = alarms
        self.recentDecisions = recentDecisions
    }
}

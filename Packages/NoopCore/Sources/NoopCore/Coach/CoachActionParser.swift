import Foundation

extension CoachActionContext {
    /// What the prompt lists, and so what a reference can point to.
    var listedFoods: [NutritionEntry] { Array(foods.prefix(80)) }
    var listedSessions: [ManualSession] { Array(sessions.prefix(30)) }
    var listedWeights: [WeightEntry] { Array(weights.prefix(30)) }
    var listedMemory: [CoachMemoryItem] { Array(memory.prefix(30)) }
    var listedAlarms: [StrapAlarm] { Array(alarms.prefix(30)) }

    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    var today: String { LocalDay.key(for: now, timeZone: timeZone) }

    func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: now) ?? now
    }

    /// "HH:mm" in the time zone of the iPhone.
    func time(of date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Nil when the day does not exist.
    func instant(date: String, time: String) -> Date? {
        let day = date.split(separator: "-").compactMap { Int($0) }
        let clock = time.split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, clock.count == 2,
              let instant = calendar.date(from: DateComponents(
                  year: day[0], month: day[1], day: day[2], hour: clock[0], minute: clock[1]
              )),
              LocalDay.key(for: instant, timeZone: timeZone) == date
        else { return nil }
        return instant
    }
}

public enum CoachActionParser {
    private static let limit = 6

    /// Separates the text to show from the changes it suggests. An unusable suggestion is dropped.
    public static func split(_ reply: String, context: CoachActionContext) -> (text: String, actions: [CoachAction]) {
        var actions: [CoachAction] = []
        for match in reply.matches(of: /(?s)<action>(.*?)<\/action>/) {
            guard let value = try? JSONDecoder().decode(JSONValue.self, from: Data(match.output.1.utf8)) else { continue }
            // Small models sometimes put several changes in one tag.
            let objects = if case .array(let values) = value { values } else { [value] }
            for case .object(let fields) in objects {
                guard let action = try? ActionDraft(fields: fields, context: context).action(),
                      context.hasAccount || !action.needsAccount, !actions.contains(action)
                else { continue }
                actions.append(action)
            }
        }
        let text = reply
            .replacing(/(?s)<action>.*?<\/action>/, with: "")
            // An answer cut short can leave a tag open.
            .replacing(/(?s)<action>.*$/, with: "")
            .replacing("</action>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (text, Array(actions.prefix(limit)))
    }
}

private enum JSONValue: Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }
}

/// One JSON suggestion. A missing or null field is nil; a wrong one throws, which drops the suggestion.
private struct ActionDraft {
    private struct Unusable: Error {}

    let fields: [String: JSONValue]
    let context: CoachActionContext

    func action() throws -> CoachAction {
        switch try text("type") {
        case "goals": try goals()
        case "weight": .weight(try required(kilograms()), date: try date())
        case "delete_weight": .deleteWeight(try item("W", in: context.listedWeights))
        case "food": try food()
        case "edit_food": try editFoods()
        case "delete_food": .deleteFoods(try items("F", in: context.listedFoods))
        case "session": try addSession()
        case "edit_session": try editSession()
        case "delete_session": .deleteSession(try item("S", in: context.listedSessions))
        case "journal": try journal()
        case "remember": try remember()
        case "forget": .forget(try item("M", in: context.listedMemory))
        case "alarm": try addAlarm()
        case "toggle_alarm": try toggleAlarm()
        case "delete_alarm": .deleteAlarm(try item("A", in: context.listedAlarms))
        case "step_goal": try stepGoal()
        default: throw Unusable()
        }
    }

    // MARK: Actions

    private func goals() throws -> CoachAction {
        let protein = try required(number("protein"))
        let netCarbs = try required(number("net_carbs"))
        let fat = try required(number("fat"))
        guard (0...1000).contains(protein), (0...1500).contains(netCarbs), (0...1000).contains(fat) else { throw Unusable() }
        let targets = MacroTargets(protein: protein.rounded(), netCarbs: netCarbs.rounded(), fat: fat.rounded())
        guard targets.kcal > 0 else { throw Unusable() }
        return .goals(targets)
    }

    private func kilograms() throws -> Double? {
        guard let kilograms = try number("kilograms") else { return nil }
        guard WeightLog.validRange.contains(kilograms) else { throw Unusable() }
        return (kilograms * 10).rounded() / 10
    }

    private func food() throws -> CoachAction {
        let words = if case .array(let values) = fields["foods"] {
            try values.compactMap(string).joined(separator: ", ")
        } else {
            try required(text("foods"))
        }
        guard !words.isEmpty else { throw Unusable() }
        return .food(String(words.prefix(500)), date: try date(), meal: try meal() ?? mealOfTime())
    }

    /// Meals have no time. One that the coach still writes only tells which meal it was.
    private func mealOfTime() -> Meal? {
        guard let clock = try? time(), let instant = context.instant(date: context.today, time: clock) else { return nil }
        return Meal.suggested(at: instant, timeZone: context.timeZone)
    }

    private func editFoods() throws -> CoachAction {
        let entries = try items("F", in: context.listedFoods)
        let change = CoachFoodChange(date: try date(), meal: try meal(), grams: try number("grams"))
        if let grams = change.grams {
            guard grams > 0, grams <= 5000, entries.count == 1 else { throw Unusable() }
        }
        let changes = entries.contains { entry in
            change.date.map { $0 != entry.date } == true
                || change.meal.map { $0 != entry.meal } == true
                || change.grams.map { $0 != entry.grams } == true
        }
        guard changes else { throw Unusable() }
        return .editFoods(entries, change: change)
    }

    private func addSession() throws -> CoachAction {
        let sportId = try required(sport())
        let day = try date()
        let clock = try time()
        let given = try minutes()
        var duration = given ?? 60
        var date = day ?? context.today
        let start: Date
        if let clock {
            start = try past(date: date, time: clock)
            let elapsed = Int(context.now.timeIntervalSince(start) / 60)
            // Without a duration, a session that has just ended is shorter than an hour.
            if given == nil, elapsed >= 5 { duration = min(duration, elapsed) }
            guard duration <= elapsed else { throw Unusable() }
        } else {
            let latest = context.now.addingTimeInterval(Double(-duration * 60))
            let usual = ["morning": "09:00", "midday": "12:30", "afternoon": "15:00", "evening": "19:00"]
            if let momentClock = usual[try text("moment")?.lowercased() ?? ""] {
                start = min(try required(context.instant(date: date, time: momentClock)), latest)
                date = LocalDay.key(for: start, timeZone: context.timeZone)
            } else if date == context.today {
                start = latest
                date = LocalDay.key(for: start, timeZone: context.timeZone)
            } else {
                start = min(try required(context.instant(date: date, time: "18:00")), latest)
            }
        }
        let session = ManualSession(
            date: date, sportId: sportId, start: start, minutes: duration, exercises: try exercises(), note: try note()
        )
        return .addSession(session, isEstimated: clock == nil || given == nil)
    }

    private func editSession() throws -> CoachAction {
        let before = try item("S", in: context.listedSessions)
        let day = try date()
        let newTime = try time()
        let newMinutes = try minutes()
        var date = before.date
        var start = before.start
        let clock = context.time(of: before.start)
        if day.map({ $0 != before.date }) == true || newTime.map({ $0 != clock }) == true {
            date = day ?? before.date
            start = try required(context.instant(date: date, time: newTime ?? clock))
        }
        let after = ManualSession(
            id: before.id, date: date, sportId: try sport() ?? before.sportId, start: start,
            minutes: newMinutes ?? before.minutes, steps: before.steps,
            exercises: try exercises() ?? before.exercises, note: try note() ?? before.note
        ).keepingAppleHealth(of: before)
        guard after != before else { throw Unusable() }
        if after.start != before.start || after.minutes != before.minutes {
            guard after.start.addingTimeInterval(Double(after.minutes * 60)) <= context.now else { throw Unusable() }
        }
        return .editSession(before: before, after: after)
    }

    private func journal() throws -> CoachAction {
        guard context.isJournalEnabled else { throw Unusable() }
        var habits: [HabitKey: Bool] = [:]
        switch fields["habits"] {
        case nil, .null: break
        case .object(let values):
            for (name, value) in values {
                let key = try required(HabitKey.allCases.first { folded($0.rawValue) == folded(name) })
                if case .null = value { continue }
                habits[key] = try bool(value)
            }
        default: throw Unusable()
        }
        let notes = try text("notes").map { String($0.prefix(500)) }
        guard !habits.isEmpty || notes != nil else { throw Unusable() }
        return .journal(date: try date() ?? context.today, habits: habits, notes: notes)
    }

    private func remember() throws -> CoachAction {
        let content = String(try required(text("content")).prefix(300))
        guard let name = try text("category") else { return .remember(.note, content) }
        let category = CoachMemoryCategory.allCases.first {
            [$0.rawValue, $0.labelFr, $0.label].map(folded).contains(folded(name))
        }
        return .remember(try required(category), content)
    }

    // MARK: Fields

    private func required<T>(_ value: T?) throws -> T {
        guard let value else { throw Unusable() }
        return value
    }

    private func string(_ value: JSONValue?) throws -> String? {
        switch value {
        case nil, .null: return nil
        case .string(let text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty || ["null", "?"].contains(trimmed) ? nil : trimmed
        case .number(let number):
            return number == number.rounded() && abs(number) < 1e9 ? String(Int(number)) : String(number)
        default: throw Unusable()
        }
    }

    private func text(_ key: String) throws -> String? {
        try string(fields[key])
    }

    private func number(_ key: String) throws -> Double? {
        try number(fields[key])
    }

    private func number(_ value: JSONValue?) throws -> Double? {
        guard let text = try string(value) else { return nil }
        let number = try required(Double(text.replacingOccurrences(of: ",", with: ".")))
        guard number.isFinite else { throw Unusable() }
        return number
    }

    private func bool(_ value: JSONValue) throws -> Bool {
        if case .bool(let bool) = value { return bool }
        switch try string(value).map(folded) {
        case "true", "yes", "oui", "1": return true
        case "false", "no", "non", "0": return false
        default: throw Unusable()
        }
    }

    private func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private func date() throws -> String? {
        guard let date = try text("date") else { return nil }
        let oldest = LocalDay.key(for: context.day(-366), timeZone: context.timeZone)
        guard date.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil, context.instant(date: date, time: "12:00") != nil,
              date >= oldest, date <= context.today
        else { throw Unusable() }
        return date
    }

    /// Accepts "09:05", "9:05", "10h" and "10h30".
    private func time() throws -> String? {
        guard let raw = try text("time") else { return nil }
        let compact = raw.lowercased().filter { !$0.isWhitespace }
        let match = try required(compact.wholeMatch(of: /(\d{1,2})(?:h(\d{2})?|:(\d{2}))/))
        let hour = try required(Int(match.output.1))
        let minute = Int(match.output.2 ?? match.output.3 ?? "0") ?? 0
        guard hour < 24, minute < 60 else { throw Unusable() }
        return String(format: "%02d:%02d", hour, minute)
    }

    @discardableResult
    private func past(date: String, time: String) throws -> Date {
        let instant = try required(context.instant(date: date, time: time))
        guard instant <= context.now else { throw Unusable() }
        return instant
    }

    private func meal() throws -> Meal? {
        guard let name = try text("meal").map(folded) else { return nil }
        let names: [Meal: [String]] = [
            .breakfast: ["breakfast", "petit-dejeuner", "petit dejeuner"],
            .lunch: ["lunch", "dejeuner"],
            .dinner: ["dinner", "diner"],
            .snack: ["snack", "collation", "en-cas", "encas", "gouter"],
        ]
        return try required(names.first { $0.value.contains(name) }?.key)
    }

    /// By identifier or by name, among the sports the app offers.
    private func sport() throws -> Int? {
        guard let name = try text("sport").map(folded) else { return nil }
        let sports = EnergyExpenditure.sports
        let found = sports.first { String($0.id) == name }
            ?? sports.first { folded($0.name) == name || folded($0.nameFr) == name }
            ?? sports.first { $0.nameFr.components(separatedBy: " / ").map(folded).contains(name) }
        return try required(found).id
    }

    private func minutes() throws -> Int? {
        guard let minutes = try number("minutes") else { return nil }
        guard (5...600).contains(minutes) else { throw Unusable() }
        return Int(minutes.rounded())
    }

    private func note() throws -> String? {
        try text("note").map { String($0.prefix(300)) }
    }

    /// Nil when none is given: an empty list never erases the exercises of a session.
    private func exercises() throws -> [SessionExercise]? {
        let values: [JSONValue]
        switch fields["exercises"] {
        case nil, .null: return nil
        case .array(let list): values = list
        case .object(let single): values = [.object(single)]
        default: throw Unusable()
        }
        let exercises = try values.prefix(30).map { value -> SessionExercise in
            guard case .object(let fields) = value else {
                return SessionExercise(name: String(try required(string(value)).prefix(80)))
            }
            let sets = try number(fields["sets"])
            if let sets, !(1...100).contains(sets) { throw Unusable() }
            var note = try string(fields["note"])
            // A load said in words, like "lourd", is a note.
            var kilograms: Double?
            if let load = try string(fields["kilograms"]) {
                if let value = try? number(fields["kilograms"]) {
                    guard (0...1000).contains(value) else { throw Unusable() }
                    kilograms = value > 0 ? value : nil
                } else {
                    note = [load, note].compactMap { $0 }.joined(separator: ", ")
                }
            }
            return SessionExercise(
                name: String(try required(string(fields["name"])).prefix(80)),
                sets: sets.map { Int($0.rounded()) },
                reps: try string(fields["reps"]).map { String($0.prefix(20)) },
                kilograms: kilograms,
                note: note.map { String($0.prefix(120)) }
            )
        }
        return exercises.isEmpty ? nil : exercises
    }

    private func stepGoal() throws -> CoachAction {
        switch fields["steps"] {
        case nil, .null:
            return .stepGoal(nil)
        default:
            let value = Int((try required(number("steps"))).rounded())
            guard StepGoal.range.contains(value) else { throw Unusable() }
            return .stepGoal(value)
        }
    }

    private func addAlarm() throws -> CoachAction {
        let hour: Int
        let minute: Int
        if let timeText = try text("time") {
            let parts = timeText.split(separator: ":").compactMap { Int($0) }
            guard parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]) else { throw Unusable() }
            hour = parts[0]
            minute = parts[1]
        } else {
            let h = Int((try required(number("hour"))).rounded())
            let m = Int((try number("minute") ?? 0).rounded())
            guard (0...23).contains(h), (0...59).contains(m) else { throw Unusable() }
            hour = h
            minute = m
        }
        let label = (try text("label")).map { String($0.prefix(60)) } ?? ""
        let days = try alarmWeekdays()
        let enabled: Bool
        switch fields["enabled"] {
        case nil, .null: enabled = true
        case .bool(let flag): enabled = flag
        default: throw Unusable()
        }
        return .addAlarm(StrapAlarm(hour: hour, minute: minute, label: label, weekdays: days, isEnabled: enabled))
    }

    private func toggleAlarm() throws -> CoachAction {
        let existing = try item("A", in: context.listedAlarms)
        let enabled: Bool
        switch fields["enabled"] {
        case .bool(let flag): enabled = flag
        case nil, .null: enabled = !existing.isEnabled
        default: throw Unusable()
        }
        return .toggleAlarm(existing, isEnabled: enabled)
    }

    private func alarmWeekdays() throws -> Set<AlarmWeekday> {
        let rawValues: [JSONValue]
        switch fields["weekdays"] {
        case nil, .null: return []
        case .array(let list): rawValues = list
        case .string(let single): rawValues = [.string(single)]
        default: throw Unusable()
        }
        let lookup: [String: AlarmWeekday] = [
            "mon": .monday, "monday": .monday, "lun": .monday, "lundi": .monday,
            "tue": .tuesday, "tuesday": .tuesday, "mar": .tuesday, "mardi": .tuesday,
            "wed": .wednesday, "wednesday": .wednesday, "mer": .wednesday, "mercredi": .wednesday,
            "thu": .thursday, "thursday": .thursday, "jeu": .thursday, "jeudi": .thursday,
            "fri": .friday, "friday": .friday, "ven": .friday, "vendredi": .friday,
            "sat": .saturday, "saturday": .saturday, "sam": .saturday, "samedi": .saturday,
            "sun": .sunday, "sunday": .sunday, "dim": .sunday, "dimanche": .sunday,
        ]
        var result = Set<AlarmWeekday>()
        for value in rawValues {
            let token = try required(string(value)).trimmingCharacters(in: .whitespacesAndNewlines)
            let key = folded(token)
            if key == "weekdays" || key == "semaine" {
                result.formUnion([.monday, .tuesday, .wednesday, .thursday, .friday])
            } else if key == "weekend" || key == "week-end" {
                result.formUnion([.saturday, .sunday])
            } else if key == "everyday" || key == "daily" || key == "tous" {
                result.formUnion(AlarmWeekday.allCases)
            } else if let day = lookup[key] {
                result.insert(day)
            } else {
                throw Unusable()
            }
        }
        return result
    }

    // MARK: References

    /// "items" and "item" are both accepted. One unknown reference drops the whole suggestion.
    private func items<T>(_ letter: Character, in list: [T]) throws -> [T] {
        var references: [String] = []
        for value in [fields["items"], fields["item"]] {
            let values: [JSONValue] = if case .array(let list) = value { list } else { [value ?? .null] }
            for value in values {
                guard let text = try string(value) else { continue }
                references += text.split { !$0.isLetter && !$0.isNumber }.map(String.init)
            }
        }
        var indices: [Int] = []
        for reference in references {
            let number = try required(reference.first?.uppercased() == String(letter) ? Int(reference.dropFirst()) : nil)
            guard number >= 1, number <= list.count else { throw Unusable() }
            if !indices.contains(number - 1) { indices.append(number - 1) }
        }
        guard !indices.isEmpty else { throw Unusable() }
        return indices.map { list[$0] }
    }

    private func item<T>(_ letter: Character, in list: [T]) throws -> T {
        let found = try items(letter, in: list)
        guard found.count == 1 else { throw Unusable() }
        return found[0]
    }
}

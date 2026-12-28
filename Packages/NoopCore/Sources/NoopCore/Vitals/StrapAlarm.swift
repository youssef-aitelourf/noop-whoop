import Foundation

/// Calendar weekday (`1 = Sunday ... 7 = Saturday`), ordered Monday-first for French UI display.
public enum AlarmWeekday: Int, CaseIterable, Codable, Hashable, Sendable {
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7
    case sunday = 1

    public var shortLetterFR: String {
        switch self {
        case .monday: "L"
        case .tuesday: "M"
        case .wednesday: "M"
        case .thursday: "J"
        case .friday: "V"
        case .saturday: "S"
        case .sunday: "D"
        }
    }

    public var shortNameFR: String {
        switch self {
        case .monday: "Lun"
        case .tuesday: "Mar"
        case .wednesday: "Mer"
        case .thursday: "Jeu"
        case .friday: "Ven"
        case .saturday: "Sam"
        case .sunday: "Dim"
        }
    }

    public var shortNameEN: String {
        switch self {
        case .monday: "Mon"
        case .tuesday: "Tue"
        case .wednesday: "Wed"
        case .thursday: "Thu"
        case .friday: "Fri"
        case .saturday: "Sat"
        case .sunday: "Sun"
        }
    }
}

/// One user-configured WHOOP 4.0 wrist alarm.
public struct StrapAlarm: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var hour: Int
    public var minute: Int
    public var label: String
    /// Empty set means a one-shot alarm (fires once, then auto-disables).
    public var weekdays: Set<AlarmWeekday>
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        hour: Int,
        minute: Int,
        label: String = "",
        weekdays: Set<AlarmWeekday> = [],
        isEnabled: Bool = true
    ) {
        self.id = id
        self.hour = max(0, min(23, hour))
        self.minute = max(0, min(59, minute))
        self.label = label
        self.weekdays = weekdays
        self.isEnabled = isEnabled
    }

    public var formattedTime: String {
        String(format: "%02d:%02d", hour, minute)
    }

    public var repeatSummaryFR: String {
        if weekdays.isEmpty { return "Une fois" }
        let week: Set<AlarmWeekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let weekend: Set<AlarmWeekday> = [.saturday, .sunday]
        if weekdays.count == 7 { return "Tous les jours" }
        if weekdays == week { return "Lun – Ven" }
        if weekdays == weekend { return "Sam, Dim" }
        return AlarmWeekday.allCases
            .filter { weekdays.contains($0) }
            .map(\.shortNameFR)
            .joined(separator: ", ")
    }

    public var repeatSummaryEN: String {
        if weekdays.isEmpty { return "Once" }
        let week: Set<AlarmWeekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
        let weekend: Set<AlarmWeekday> = [.saturday, .sunday]
        if weekdays.count == 7 { return "Every day" }
        if weekdays == week { return "Mon – Fri" }
        if weekdays == weekend { return "Sat, Sun" }
        return AlarmWeekday.allCases
            .filter { weekdays.contains($0) }
            .map(\.shortNameEN)
            .joined(separator: ", ")
    }

    /// Computes the next fire date strictly after `now` (at least 5 seconds ahead).
    public func nextFireDate(after now: Date, calendar: Calendar = .current) -> Date? {
        guard isEnabled else { return nil }
        let startOfToday = calendar.startOfDay(for: now)
        let threshold = now.addingTimeInterval(5)

        for dayOffset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: dayOffset, to: startOfToday) else { continue }
            var comps = calendar.dateComponents([.year, .month, .day], from: day)
            comps.hour = hour
            comps.minute = minute
            comps.second = 0
            guard let candidate = calendar.date(from: comps), candidate > threshold else { continue }

            if weekdays.isEmpty {
                return candidate
            }
            let wd = calendar.component(.weekday, from: candidate)
            if let weekday = AlarmWeekday(rawValue: wd), weekdays.contains(weekday) {
                return candidate
            }
        }
        return nil
    }
}

/// Pure scheduler that picks the single earliest upcoming alarm to arm on the WHOOP 4.0 firmware
/// (supporting unlimited alarms per day by automatically advancing to the next one after each fires).
public enum StrapAlarmSchedule {
    public struct NextAlarm: Equatable, Sendable {
        public let alarm: StrapAlarm
        public let fireDate: Date

        public init(alarm: StrapAlarm, fireDate: Date) {
            self.alarm = alarm
            self.fireDate = fireDate
        }
    }

    public static func nextScheduled(
        from alarms: [StrapAlarm],
        after now: Date,
        calendar: Calendar = .current
    ) -> NextAlarm? {
        alarms
            .compactMap { alarm -> NextAlarm? in
                guard let fireDate = alarm.nextFireDate(after: now, calendar: calendar) else { return nil }
                return NextAlarm(alarm: alarm, fireDate: fireDate)
            }
            .min { lhs, rhs in
                if lhs.fireDate != rhs.fireDate { return lhs.fireDate < rhs.fireDate }
                return lhs.alarm.id.uuidString < rhs.alarm.id.uuidString
            }
    }

    /// Disables the previously armed one-shot alarm if its fire time has passed.
    public static func disablingElapsedOneShot(
        in alarms: [StrapAlarm],
        armedAlarmId: UUID?,
        armedFireDate: Date?,
        now: Date
    ) -> [StrapAlarm] {
        guard let armedAlarmId, let armedFireDate, armedFireDate <= now else { return alarms }
        return alarms.map { alarm in
            guard alarm.id == armedAlarmId, alarm.weekdays.isEmpty, alarm.isEnabled else { return alarm }
            var copy = alarm
            copy.isEnabled = false
            return copy
        }
    }
}

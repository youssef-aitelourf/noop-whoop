import Foundation

/// Consecutive days, both ends included, as `yyyy-MM-dd` keys.
public struct DaySpan: Equatable, Sendable {
    public let start: String
    public let end: String

    public init(start: String, end: String) {
        self.start = start
        self.end = end
    }

    public func contains(_ day: String) -> Bool { day >= start && day <= end }

    public var days: [String] {
        TrendSeries.points(ending: end, count: TrendSeries.days(from: start, to: end) + 1) { _ in nil }.map(\.date)
    }
}

/// The lengths a chart can show. Rolling: a week is not nearly empty on Monday.
public enum TrendPeriod: CaseIterable, Sendable {
    case week, fortnight, month, quarter, halfYear, year

    /// What one bar stands for.
    public enum Grouping: Sendable {
        case day, week, month

        /// The days of the bar that ends on `end`.
        public func span(ending end: String) -> DaySpan {
            switch self {
            case .day: DaySpan(start: end, end: end)
            case .week: DaySpan(start: TrendSeries.day(end, adding: -6), end: end)
            case .month: DaySpan(start: TrendSeries.firstOfMonth(end), end: end)
            }
        }
    }

    public var grouping: Grouping {
        switch self {
        case .week, .fortnight, .month: .day
        case .quarter, .halfYear: .week
        case .year: .month
        }
    }

    /// Days of the period. Nil for a year, counted in months.
    private var length: Int? {
        switch self {
        case .week: 7
        case .fortnight: 14
        case .month: 30
        case .quarter: 13 * 7
        case .halfYear: 26 * 7
        case .year: nil
        }
    }

    public func start(ending end: String) -> String {
        length.map { TrendSeries.day(end, adding: 1 - $0) } ?? TrendSeries.firstOfMonth(end, adding: -11)
    }

    public func span(ending end: String) -> DaySpan {
        DaySpan(start: start(ending: end), end: end)
    }

    /// The bars of the period that ends on `end`, oldest first.
    public func spans(ending end: String) -> [DaySpan] {
        guard let length else {
            return (-11...0).map { offset in
                let first = TrendSeries.firstOfMonth(end, adding: offset)
                return DaySpan(start: first, end: offset == 0 ? end : TrendSeries.lastOfMonth(first))
            }
        }
        let size = grouping == .week ? 7 : 1
        return stride(from: length / size - 1, through: 0, by: -1).map {
            grouping.span(ending: TrendSeries.day(end, adding: -$0 * size))
        }
    }

    fileprivate func previousEnd(_ end: String) -> String {
        length.map { TrendSeries.day(end, adding: -$0) }
            ?? TrendSeries.lastOfMonth(TrendSeries.firstOfMonth(end, adding: -12))
    }

    fileprivate func nextEnd(_ end: String) -> String {
        length.map { TrendSeries.day(end, adding: $0) }
            ?? TrendSeries.lastOfMonth(TrendSeries.firstOfMonth(end, adding: 12))
    }
}

/// One bar: a day, or the days of a week or of a month.
public struct TrendBar: Equatable, Sendable {
    public let span: DaySpan
    /// The average per day with a value, or their sum. Nil without any.
    public let value: Double?
    public let measuredDays: Int
    public let total: Double

    /// The bar as a point of the chart, named by its last day.
    public var point: TrendPoint { TrendPoint(date: span.end, value: value) }

    /// `leavingOut` is the day still under way: it has its own bar among days, and stays out of an average.
    public static func bars(
        _ period: TrendPeriod, ending end: String, summed: Bool = false, leavingOut: String? = nil,
        value: (String) -> Double?
    ) -> [TrendBar] {
        period.spans(ending: end).map { span in
            let days = period.grouping == .day ? [span.end] : span.days.filter { $0 != leavingOut }
            let values = days.compactMap(value)
            let total = values.reduce(0, +)
            return TrendBar(
                span: span,
                value: values.isEmpty ? nil : summed ? total : total / Double(values.count),
                measuredDays: values.count,
                total: total
            )
        }
    }

    /// The dashed line of the chart, nil under two measured days. Bars of averages weigh their days, as the
    /// caption does; bars of sums give the average bar, in their own unit.
    public static func averageLine(_ bars: [TrendBar], summed: Bool) -> Double? {
        let days = bars.reduce(0) { $0 + $1.measuredDays }
        guard days > 1 else { return nil }
        guard summed else { return bars.reduce(0) { $0 + $1.total } / Double(days) }
        let values = bars.compactMap(\.value)
        return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }
}

/// Which period a chart shows, and which of its days is selected.
public struct TrendBrowse: Equatable, Sendable {
    public private(set) var period: TrendPeriod
    public private(set) var end: String
    /// A day: in a period of weeks or months, its bar is the selected one.
    public var selected: String

    public init(period: TrendPeriod = .week, opening: String, today: String, selected: String? = nil) {
        self.period = period
        end = min(opening, today)
        self.selected = selected ?? end
    }

    public var span: DaySpan { period.span(ending: end) }

    /// The last day of the selected bar, which is its point on the chart.
    public var barKey: String {
        period.spans(ending: end).first { $0.contains(selected) }?.end ?? end
    }

    /// Back as far as the period that holds the first known value.
    public func canGoBack(first: String?) -> Bool {
        first.map { $0 < span.start } ?? false
    }

    public func canGoForward(today: String) -> Bool { end < today }

    public mutating func move(back: Bool, first: String?, today: String, value: (String) -> Double?) {
        guard back ? canGoBack(first: first) : canGoForward(today: today) else { return }
        end = back ? period.previousEnd(end) : min(today, period.nextEnd(end))
        selectLastValue(value)
    }

    /// The selected day stays: in the current period when it holds it, else in one that ends on its bar.
    public mutating func change(to period: TrendPeriod, today: String) {
        self.period = period
        if period.span(ending: today).contains(selected) {
            end = today
            return
        }
        end = period.grouping == .month ? min(today, TrendSeries.lastOfMonth(selected)) : selected
    }

    /// The days of the selected bar of weeks or months.
    public mutating func showDays(value: (String) -> Double?) {
        guard period.grouping != .day else { return }
        end = barKey
        period = period.grouping == .week ? .week : .month
        selectLastValue(value)
    }

    private mutating func selectLastValue(_ value: (String) -> Double?) {
        selected = TrendBar.bars(period, ending: end, value: value).last { $0.value != nil }?.span.end ?? end
    }
}

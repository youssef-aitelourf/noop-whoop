import Foundation

/// Locale-safe formatting and parsing for numeric text fields (never emits thousands separators).
public enum NumericInput {
    /// Formats a number for editing without grouping separators.
    /// Uses `.` or `,` according to `locale`, trimming trailing fractional zeros.
    public static func format(_ value: Double, maxDecimals: Int = 1, locale: Locale = .current) -> String {
        guard value.isFinite else { return "" }
        let style = FloatingPointFormatStyle<Double>(locale: locale)
            .grouping(.never)
            .precision(.fractionLength(0 ... max(0, maxDecimals)))
        return value.formatted(style)
    }

    /// Parses a user-entered number, tolerating spaces (including narrow no-break spaces) and `,` or `.`.
    public static func parse(_ raw: String) -> Double? {
        let compact = raw
            .filter { !$0.isWhitespace }
            .replacingOccurrences(of: ",", with: ".")
        guard !compact.isEmpty, let value = Double(compact), value.isFinite else { return nil }
        return value
    }
}

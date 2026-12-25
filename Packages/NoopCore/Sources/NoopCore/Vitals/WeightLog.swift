import Foundation

public struct WeightEntry: Codable, Equatable, Sendable, Identifiable {
    public var id: String { date }
    public let date: String // YYYY-MM-DD
    public let kilograms: Double

    public init(date: String, kilograms: Double) {
        self.date = date
        self.kilograms = kilograms
    }
}

/// The weigh-ins of a file.
public struct WeightImport: Equatable, Sendable {
    /// One per day, oldest first.
    public let entries: [WeightEntry]
    /// Lines that hold something else than a header, a blank or a weigh-in, so the user can be told.
    public let unreadableLines: Int

    public init(entries: [WeightEntry], unreadableLines: Int) {
        self.entries = entries
        self.unreadableLines = unreadableLines
    }
}

public enum WeightLog {
    public static let validRange: ClosedRange<Double> = 30...300

    /// Accepts "74,8", "74.8" and "74,8 kg".
    public static func parse(_ text: String) -> Double? {
        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.hasSuffix("kg") {
            cleaned = cleaned.dropLast(2).trimmingCharacters(in: .whitespaces)
        }
        cleaned = cleaned.replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, cleaned.allSatisfy({ ("0"..."9").contains($0) || $0 == "." }),
              let value = Double(cleaned), validRange.contains(value)
        else { return nil }
        return value
    }

    /// One entry per day, oldest first.
    public static func upserting(_ entry: WeightEntry, into entries: [WeightEntry]) -> [WeightEntry] {
        (entries.filter { $0.date != entry.date } + [entry]).sorted { $0.date < $1.date }
    }

    /// The imported weigh-ins of days that have none: a file never replaces what is there.
    public static func additions(_ imported: [WeightEntry], to entries: [WeightEntry]) -> [WeightEntry] {
        let taken = Set(entries.map(\.date))
        return imported.filter { !taken.contains($0.date) }
    }

    /// The account's weigh-ins of days this iPhone lacks, oldest first. The iPhone's value wins on the
    /// same day, and a day deleted here does not come back. What the server sends is checked.
    public static func accountAdditions(
        _ account: [WeightEntry], to entries: [WeightEntry], removed: [String]
    ) -> [WeightEntry] {
        let valid = account.filter { validRange.contains($0.kilograms) && TrendSeries.isDayKey($0.date) }
        let byDate = Dictionary(valid.map { ($0.date, $0) }, uniquingKeysWith: { _, last in last })
        let deleted = Set(removed)
        return additions(byDate.values.sorted { $0.date < $1.date }, to: entries)
            .filter { !deleted.contains($0.date) }
    }

    /// Whether the account may hold weigh-ins this iPhone has not seen. `lastSent` is nil when unknown.
    /// Whole seconds, as the server holds them: the iPhone's own copy never looks newer.
    public static func mustReadAccount(updatedAt: Date, lastSent: Date?) -> Bool {
        guard let lastSent else { return true }
        return updatedAt.timeIntervalSince1970.rounded(.down) > lastSent.timeIntervalSince1970.rounded(.down)
    }

    /// Reads a spreadsheet exported as CSV: date, then weight; the other columns are ignored.
    /// Dates are day first or `yyyy-MM-dd`, never month first. `today` refuses the days to come.
    public static func readCSV(_ text: String, today: String) -> WeightImport {
        var text = Substring(text)
        if text.first == "\u{FEFF}" { text.removeFirst() }
        let csv = records(text, separator: separator(of: text))
        var byDate: [String: Double] = [:]
        var unreadable = csv.swallowedLines
        var isFirst = true
        for record in csv.records {
            let date = record[0].trimmingCharacters(in: .whitespaces)
            let weight = record.count > 1 ? record[1].trimmingCharacters(in: .whitespaces) : ""
            if date.isEmpty && weight.isEmpty { continue }
            // A header names the columns: no digit where the date goes.
            let isHeader = isFirst && !date.contains(where: \.isNumber)
            isFirst = false
            if isHeader { continue }
            if let key = dayKey(date), key <= today, let kilograms = parse(weight) {
                byDate[key] = kilograms
            } else {
                unreadable += 1
            }
        }
        let entries = byDate.sorted { $0.key < $1.key }.map { WeightEntry(date: $0.key, kilograms: $0.value) }
        return WeightImport(entries: entries, unreadableLines: unreadable)
    }

    /// Comma, or the semicolon of French spreadsheets: the one that follows the date on most lines.
    private static func separator(of text: Substring) -> Unicode.Scalar {
        let lines = text.split(whereSeparator: \.isNewline)
        let dated = lines.filter { $0.first == "\"" || $0.first?.isNumber == true }
        let firsts = (dated.isEmpty ? lines : dated).compactMap { line in line.first { $0 == "," || $0 == ";" } }
        return firsts.filter { $0 == ";" }.count * 2 > firsts.count ? ";" : ","
    }

    /// RFC 4180: a quoted field may hold separators, line breaks and doubled quotes.
    private static func records(
        _ text: Substring, separator: Unicode.Scalar
    ) -> (records: [[String]], swallowedLines: Int) {
        var records: [[String]] = []
        var record: [String] = []
        var field = String.UnicodeScalarView()
        var isQuoted = false
        // Scalars: "\r\n" is a single character.
        var scalars = Substring(text).unicodeScalars[...]
        func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
        }
        func endRecord() {
            endField()
            records.append(record)
            record = []
        }
        while let scalar = scalars.popFirst() {
            if isQuoted {
                if scalar != "\"" {
                    field.append(scalar)
                } else if scalars.first == "\"" {
                    field.append(scalars.removeFirst())
                } else {
                    isQuoted = false
                }
            } else if scalar == "\"" && field.isEmpty {
                isQuoted = true
            } else if scalar == separator {
                endField()
            } else if scalar == "\n" || scalar == "\r" {
                if scalar == "\r" && scalars.first == "\n" { scalars.removeFirst() }
                endRecord()
            } else {
                field.append(scalar)
            }
        }
        // A quote never closed takes the rest of the file with it: those lines are counted.
        let swallowed = isQuoted ? max(0, String(field).split(whereSeparator: \.isNewline).count - 1) : 0
        if !field.isEmpty || !record.isEmpty { endRecord() }
        return (records, swallowed)
    }

    /// `dd/MM/yyyy`, `dd/MM/yy` or `yyyy-MM-dd` as a day key. Nil for a day that does not exist.
    private static func dayKey(_ text: String) -> String? {
        let slashed = text.split(separator: "/", omittingEmptySubsequences: false)
        let parts = slashed.count == 3
            ? Array(slashed.reversed())
            : text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts.allSatisfy({ $0.allSatisfy { ("0"..."9").contains($0) } }),
              slashed.count == 3 ? [2, 4].contains(parts[0].count) : parts[0].count == 4,
              (1...2).contains(parts[1].count), (1...2).contains(parts[2].count),
              var year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2])
        else { return nil }
        if parts[0].count == 2 { year += 2000 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        guard year >= 1900, DateComponents(year: year, month: month, day: day).isValidDate(in: calendar)
        else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    /// Last weight entered on or before `date`.
    public static func value(on date: String, in entries: [WeightEntry]) -> Double? {
        entries.filter { $0.date <= date }.max { $0.date < $1.date }?.kilograms
    }
}

extension WhoopDataset {
    public func replacingWeight(_ kilograms: Double) -> WhoopDataset {
        WhoopDataset(
            source: source,
            scenario: scenario,
            generatedAt: generatedAt,
            profile: profile,
            bodyMeasurement: WhoopBodyMeasurement(
                heightMeter: bodyMeasurement.heightMeter,
                weightKilogram: kilograms,
                maxHeartRate: bodyMeasurement.maxHeartRate
            ),
            cycles: cycles,
            recoveries: recoveries,
            sleeps: sleeps,
            workouts: workouts
        )
    }
}

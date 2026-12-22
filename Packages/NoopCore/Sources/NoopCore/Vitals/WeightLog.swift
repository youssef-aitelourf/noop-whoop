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

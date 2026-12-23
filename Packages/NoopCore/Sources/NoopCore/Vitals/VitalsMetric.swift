import Foundation

/// The three scores shown at the top of the Vitals page.
public enum VitalsMetric: String, CaseIterable, Identifiable, Hashable, Sendable {
    case recovery, strain, sleep

    public var id: String { rawValue }
}

public enum MetricReading: Equatable, Sendable {
    case value(Double)
    case pending
    case missing
}

/// The cards the user can show under "Données". Raw values are saved: do not rename them.
public enum VitalsTile: String, CaseIterable, Identifiable, Hashable, Sendable {
    case calories, steps, skinTemp, weight, hrv, rhr, spo2, respiratory

    public var id: String { rawValue }

    public static let defaults: [VitalsTile] = [.calories, .steps, .skinTemp, .weight]

    /// Tiles to show for a saved selection, in the saved order. Unknown names are skipped.
    public static func visible(from saved: [String]?) -> [VitalsTile] {
        guard let saved else { return defaults }
        var seen = Set<VitalsTile>()
        return saved.compactMap(VitalsTile.init(rawValue:)).filter { seen.insert($0).inserted }
    }

    /// `tile` moved by `offset` places, as far as the ends.
    public static func moved(_ tile: VitalsTile, by offset: Int, in tiles: [VitalsTile]) -> [VitalsTile] {
        guard let index = tiles.firstIndex(of: tile) else { return tiles }
        var result = tiles
        result.remove(at: index)
        result.insert(tile, at: min(result.count, max(0, index + offset)))
        return result
    }
}

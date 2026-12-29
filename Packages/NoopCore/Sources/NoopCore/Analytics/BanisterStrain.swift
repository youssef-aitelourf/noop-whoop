import Foundation

/// Pure Swift 6 port of NOOP 12's Banister TRIMP strain scorer, mapped internally onto
/// Noop 1's canonical `0.0...21.0` WHOOP Strain scale so Coach, targets, and sleep need
/// stay 100% compatible with zero scale drift.
public enum BanisterStrain {

    public static let sedentaryHRR: Double = 0.10
    public static let scale: Double = 0.64
    public static let bMen: Double = 1.92
    public static let bWomen: Double = 1.67
    public static let maxSampleGapMin: Double = 2.0
    public static let whoopMaxStrain: Double = 21.0

    /// Computes Banister cardiovascular strain on the `0.0...21.0` WHOOP scale from
    /// timestamp-ordered BLE samples. Returns `nil` if `maxHR <= restingHR` or insufficient data.
    public static func computeWhoopScale(
        samples: [BleSensorSample],
        maxHeartRate: Double,
        restingHeartRate: Double,
        isFemale: Bool = false
    ) -> Double? {
        let valid = samples.filter { $0.heartRate > 0 && $0.heartRate <= 260 }
        guard valid.count >= 2 else { return nil }
        let hrReserve = maxHeartRate - restingHeartRate
        guard hrReserve > 10.0 else { return nil }

        // Require at least 10 minutes of wall-clock span or >= 600 samples (matching StrandAnalytics)
        let spanSec = valid.last!.timestamp - valid.first!.timestamp
        guard valid.count >= 600 || (valid.count >= 20 && spanSec >= 600) else { return nil }

        let b = isFemale ? bWomen : bMen
        let floorRate = scale * sedentaryHRR * exp(b * sedentaryHRR)
        let ceiling = 24.0 * 60.0 * scale * exp(b)
        let baselineDay = floorRate * 24.0 * 60.0
        let denominator = ceiling - baselineDay + 1.0
        guard denominator > 1.0 else { return nil }

        var trimp = 0.0
        for i in 0..<valid.count {
            let dtMin: Double
            if i + 1 < valid.count {
                let deltaS = abs(Double(valid[i + 1].timestamp - valid[i].timestamp))
                dtMin = min(deltaS > 0 ? deltaS / 60.0 : (1.0 / 60.0), maxSampleGapMin)
            } else {
                let deltaS = abs(Double(valid[i].timestamp - valid[i - 1].timestamp))
                dtMin = min(deltaS > 0 ? deltaS / 60.0 : (1.0 / 60.0), maxSampleGapMin)
            }
            let hrr = max(0.0, min(1.0, (Double(valid[i].heartRate) - restingHeartRate) / hrReserve))
            if hrr > 0 {
                let rate = hrr * scale * exp(b * hrr)
                trimp += dtMin * max(rate - floorRate, 0.0)
            }
        }

        guard trimp > 0 else { return 0.0 }
        let strain100 = 100.0 * log(trimp + 1.0) / log(denominator)
        let strain21 = min(whoopMaxStrain, max(0.0, strain100 * (whoopMaxStrain / 100.0)))
        return (strain21 * 10.0).rounded() / 10.0
    }
}

/// When the sleep debt card turns orange (threshold chosen with Youssef on 31/12/2026).
public enum SleepDebtAlert {
    public static let thresholdMilli = 3_600_000

    public static func isHigh(debtMilli: Int) -> Bool {
        debtMilli > thresholdMilli
    }
}

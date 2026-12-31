import Foundation
import NoopCore
import WidgetKit

/// The figures of the widgets: today's, written into the App Group after each calculation.
extension AppState {
    func updateWidgets(now: Date = Date()) {
        // The made-up data never reach the home screen.
        guard !showsExamples, let defaults = UserDefaults(suiteName: WidgetSnapshot.appGroup) else { return }
        let day = daySummary(on: LocalDay.today)
        func figure(_ metric: VitalsMetric) -> Double? {
            guard case .value(let value) = VitalsReader.reading(metric, in: day) else { return nil }
            return value
        }
        let snapshot = WidgetSnapshot(
            recovery: figure(.recovery).map { Int($0.rounded()) },
            strain: figure(.strain),
            sleepPercent: (day.sleep?.score?.sleepPerformancePercentage).flatMap { $0.isFinite ? Int($0.rounded()) : nil },
            battery: BatteryLevel(strapStatus.batteryPercent)?.percent,
            updatedAt: now
        )
        let previous = WidgetSnapshot.load(from: defaults)
        // A reload costs the widget's daily budget: when a figure changed, or to move its time on every half hour.
        let isDue = previous.map { !$0.hasSameFigures(as: snapshot) || now.timeIntervalSince($0.updatedAt) > 1_800 } ?? true
        guard isDue else { return }
        snapshot.save(to: defaults)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

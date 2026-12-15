import Charts
import NoopCore
import SwiftUI

// MARK: - Range

private enum TrendsRange: Int, CaseIterable, Identifiable {
    case seven = 7
    case fourteen = 14
    case thirty = 30

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .seven: "7J"
        case .fourteen: "14J"
        case .thirty: "30J"
        }
    }
}

// MARK: - Chart point model

private struct TrendChartPoint: Identifiable {
    let id: String
    let date: Date
    let axisLabel: String
    let recoveryScore: Double
    let recoveryZone: RecoveryZone
    let strain: Double
    let hrv: Double?
    let rhr: Double?
    let swsHours: Double
    let remHours: Double
    let lightHours: Double
    let sleepNeedHours: Double
}

private struct TrendPeriodStats {
    let days: [DaySummary]
    let points: [TrendChartPoint]

    init(days: [DaySummary]) {
        self.days = days
        self.points = days.map(Self.makePoint(from:))
    }

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static let axisFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "fr_FR")
        f.timeZone = TimeZone.current
        f.dateFormat = "d MMM"
        return f
    }()

    private static func makePoint(from day: DaySummary) -> TrendChartPoint {
        let date = dayParser.date(from: day.date) ?? Date()
        let stage = day.sleep?.score?.stageSummary
        let msToHours = { (ms: Int) in Double(ms) / 3_600_000.0 }

        return TrendChartPoint(
            id: day.date,
            date: date,
            axisLabel: axisFormatter.string(from: date),
            recoveryScore: day.recovery?.score?.recoveryScore ?? 0,
            recoveryZone: day.recoveryZone,
            strain: day.cycle?.score?.strain ?? 0,
            hrv: day.recovery?.score?.hrvRmssdMilli,
            rhr: day.recovery?.score?.restingHeartRate,
            swsHours: msToHours(stage?.totalSlowWaveSleepTimeMilli ?? 0),
            remHours: msToHours(stage?.totalRemSleepTimeMilli ?? 0),
            lightHours: msToHours(stage?.totalLightSleepTimeMilli ?? 0),
            sleepNeedHours: msToHours(day.sleepNeededMilli)
        )
    }

    var avgRecovery: Double {
        guard !points.isEmpty else { return 0 }
        return points.map(\.recoveryScore).reduce(0, +) / Double(points.count)
    }

    var zoneCounts: (green: Int, yellow: Int, red: Int) {
        var green = 0, yellow = 0, red = 0
        for day in days {
            switch day.recoveryZone {
            case .green: green += 1
            case .yellow: yellow += 1
            case .red: red += 1
            }
        }
        return (green, yellow, red)
    }

    var avgHrv: Double {
        let values = points.compactMap(\.hrv)
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    var hrvStdDev: Double {
        let values = points.compactMap(\.hrv)
        guard values.count > 1 else { return 0 }
        let mean = avgHrv
        let variance = values.map { pow($0 - mean, 2) }.reduce(0, +) / Double(values.count)
        return sqrt(variance)
    }

    var avgStrain: Double {
        guard !points.isEmpty else { return 0 }
        return points.map(\.strain).reduce(0, +) / Double(points.count)
    }

    var workoutCount: Int {
        days.reduce(0) { $0 + $1.workouts.count }
    }

    var avgSleepMilli: Int {
        guard !days.isEmpty else { return 0 }
        return days.map(\.sleepDurationMilli).reduce(0, +) / days.count
    }

    var avgSleepPerformance: Double {
        let values = days.compactMap { $0.sleep?.score?.sleepPerformancePercentage }
        guard !values.isEmpty else { return 0 }
        return values.reduce(0, +) / Double(values.count)
    }

    var avgSleepNeedHours: Double {
        guard !points.isEmpty else { return 0 }
        return points.map(\.sleepNeedHours).reduce(0, +) / Double(points.count)
    }
}

// MARK: - TrendsView

struct TrendsView: View {
    @Environment(AppState.self) private var appState
    @State private var selectedRange: TrendsRange = .thirty

    private var filteredDays: [DaySummary] {
        let count = selectedRange.rawValue
        return Array(appState.snapshot.days.suffix(count))
    }

    private var stats: TrendPeriodStats {
        TrendPeriodStats(days: filteredDays)
    }

    private var baselines: BaselineMetrics {
        appState.snapshot.baselines
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    rangePicker
                    kpiGrid
                    RecoveryTrendChartCard(points: stats.points)
                    StrainTrendChartCard(points: stats.points, baselineStrain: baselines.avgStrain)
                    HRVRHRTrendChartCard(
                        points: stats.points,
                        baselineHrv: baselines.avgHrv,
                        baselineRhr: baselines.avgRhr
                    )
                    SleepArchitectureChartCard(
                        points: stats.points,
                        avgSleepNeedHours: stats.avgSleepNeedHours
                    )
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .background(NoopTheme.background)
            .navigationTitle("Tendances")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var rangePicker: some View {
        HStack(spacing: 8) {
            ForEach(TrendsRange.allCases) { range in
                Button {
                    selectedRange = range
                } label: {
                    Text(range.label)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(
                            selectedRange == range ? NoopTheme.textPrimary : NoopTheme.textMuted
                        )
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            selectedRange == range
                                ? NoopTheme.cardElevated
                                : Color.clear
                        )
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(NoopTheme.card)
        .overlay(
            Capsule()
                .strokeBorder(NoopTheme.border, lineWidth: 1)
        )
        .clipShape(Capsule())
    }

    private var kpiGrid: some View {
        let zones = stats.zoneCounts
        let totalZones = max(zones.green + zones.yellow + zones.red, 1)

        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            kpiCard(title: "Récupération moy.") {
                Text("\(Int(stats.avgRecovery.rounded()))%")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .monospacedDigit()
                recoveryDistributionBar(green: zones.green, yellow: zones.yellow, red: zones.red, total: totalZones)
                Text("V \(zones.green) · J \(zones.yellow) · R \(zones.red)")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
            }

            kpiCard(title: "VFC (HRV) moy.") {
                Text("\(Int(stats.avgHrv.rounded())) ms")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NoopTheme.recoveryGreen)
                    .monospacedDigit()
                Text("±\(Int(stats.hrvStdDev.rounded())) ms")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .monospacedDigit()
            }

            kpiCard(title: "Strain moyen") {
                Text(String(format: "%.1f", stats.avgStrain))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NoopTheme.strainCyan)
                    .monospacedDigit()
                Text("\(stats.workoutCount) séance\(stats.workoutCount == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            kpiCard(title: "Sommeil moyen") {
                Text(NoopTheme.formatDuration(milli: stats.avgSleepMilli))
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NoopTheme.sleepLavender)
                    .monospacedDigit()
                Text("Perf. \(Int(stats.avgSleepPerformance.rounded()))%")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .monospacedDigit()
            }
        }
    }

    private func kpiCard(title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(NoopTheme.textSecondary)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard(padding: 16)
    }

    private func recoveryDistributionBar(green: Int, yellow: Int, red: Int, total: Int) -> some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                if green > 0 {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(NoopTheme.recoveryGreen)
                        .frame(width: max(geo.size.width * CGFloat(green) / CGFloat(total), 4))
                }
                if yellow > 0 {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(NoopTheme.recoveryYellow)
                        .frame(width: max(geo.size.width * CGFloat(yellow) / CGFloat(total), 4))
                }
                if red > 0 {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(NoopTheme.recoveryRed)
                        .frame(width: max(geo.size.width * CGFloat(red) / CGFloat(total), 4))
                }
            }
        }
        .frame(height: 6)
    }
}

// MARK: - Chart cards

private struct RecoveryTrendChartCard: View {
    let points: [TrendChartPoint]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Récupération (%)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            RecoveryBarChart(points: points)
                .frame(height: 200)
        }
        .noopCard(padding: 16)
    }
}

private struct RecoveryBarChart: View {
    let points: [TrendChartPoint]

    var body: some View {
        Chart {
            RecoveryBarMarks(points: points)
            RecoveryZoneRules()
        }
        .chartXAxis {
            trendDateAxisMarks(points: points)
        }
        .chartYAxis {
            trendPercentAxisMarks()
        }
        .chartYScale(domain: 0 ... 100)
        .chartPlotStyle { plot in
            plot.background(Color.white.opacity(0.02))
        }
    }
}

private struct RecoveryBarMarks: ChartContent {
    let points: [TrendChartPoint]

    var body: some ChartContent {
        ForEach(points) { point in
            BarMark(
                x: .value("Jour", point.date),
                y: .value("Récupération", point.recoveryScore)
            )
            .foregroundStyle(NoopTheme.recoveryColor(for: point.recoveryZone))
            .cornerRadius(3)
        }
    }
}

private struct RecoveryZoneRules: ChartContent {
    var body: some ChartContent {
        RuleMark(y: .value("Verte", 67))
            .foregroundStyle(NoopTheme.recoveryGreen.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        RuleMark(y: .value("Jaune", 34))
            .foregroundStyle(NoopTheme.recoveryYellow.opacity(0.6))
            .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
    }
}

private struct StrainTrendChartCard: View {
    let points: [TrendChartPoint]
    let baselineStrain: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Charge d'entraînement (Strain)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            StrainAreaLineChart(points: points, baselineStrain: baselineStrain)
                .frame(height: 200)
        }
        .noopCard(padding: 16)
    }
}

private struct StrainAreaLineChart: View {
    let points: [TrendChartPoint]
    let baselineStrain: Double

    private var strainGradient: LinearGradient {
        LinearGradient(
            colors: [NoopTheme.strainCyan.opacity(0.35), NoopTheme.strainCyan.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    var body: some View {
        Chart {
            StrainAreaMarks(points: points, gradient: strainGradient)
            StrainLineMarks(points: points)
            RuleMark(y: .value("Moyenne", baselineStrain))
                .foregroundStyle(NoopTheme.textMuted)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .chartXAxis {
            trendDateAxisMarks(points: points)
        }
        .chartYAxis {
            trendStrainAxisMarks()
        }
        .chartYScale(domain: 0 ... 21)
        .chartPlotStyle { plot in
            plot.background(Color.white.opacity(0.02))
        }
    }
}

private struct StrainAreaMarks: ChartContent {
    let points: [TrendChartPoint]
    let gradient: LinearGradient

    var body: some ChartContent {
        ForEach(points) { point in
            AreaMark(
                x: .value("Jour", point.date),
                y: .value("Strain", point.strain)
            )
            .foregroundStyle(gradient)
            .interpolationMethod(.catmullRom)
        }
    }
}

private struct StrainLineMarks: ChartContent {
    let points: [TrendChartPoint]

    var body: some ChartContent {
        ForEach(points) { point in
            LineMark(
                x: .value("Jour", point.date),
                y: .value("Strain", point.strain)
            )
            .foregroundStyle(NoopTheme.strainCyan)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.catmullRom)
        }
    }
}

private struct HRVRHRTrendChartCard: View {
    let points: [TrendChartPoint]
    let baselineHrv: Double
    let baselineRhr: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("VFC (HRV) & FC au repos (RHR)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

            VStack(alignment: .leading, spacing: 8) {
                Text("VFC (ms)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(NoopTheme.textSecondary)
                HRVTrendChart(points: points, baseline: baselineHrv)
                    .frame(height: 140)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("FC repos (bpm)")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(NoopTheme.textSecondary)
                RHRTrendChart(points: points, baseline: baselineRhr)
                    .frame(height: 140)
            }
        }
        .noopCard(padding: 16)
    }
}

private struct HRVTrendChart: View {
    let points: [TrendChartPoint]
    let baseline: Double

    var body: some View {
        Chart {
            HRVLineMarks(points: points)
            RuleMark(y: .value("Baseline VFC", baseline))
                .foregroundStyle(NoopTheme.recoveryGreen.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .chartXAxis {
            trendDateAxisMarks(points: points)
        }
        .chartYAxis {
            trendValueAxisMarks()
        }
        .chartPlotStyle { plot in
            plot.background(Color.white.opacity(0.02))
        }
    }
}

private struct HRVLineMarks: ChartContent {
    let points: [TrendChartPoint]

    var body: some ChartContent {
        ForEach(points.filter { $0.hrv != nil }) { point in
            LineMark(
                x: .value("Jour", point.date),
                y: .value("VFC", point.hrv ?? 0)
            )
            .foregroundStyle(NoopTheme.recoveryGreen)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.catmullRom)
            PointMark(
                x: .value("Jour", point.date),
                y: .value("VFC", point.hrv ?? 0)
            )
            .foregroundStyle(NoopTheme.recoveryGreen)
            .symbolSize(18)
        }
    }
}

private struct RHRTrendChart: View {
    let points: [TrendChartPoint]
    let baseline: Double

    var body: some View {
        Chart {
            RHRLineMarks(points: points)
            RuleMark(y: .value("Baseline RHR", baseline))
                .foregroundStyle(NoopTheme.recoveryRed.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .chartXAxis {
            trendDateAxisMarks(points: points)
        }
        .chartYAxis {
            trendValueAxisMarks()
        }
        .chartPlotStyle { plot in
            plot.background(Color.white.opacity(0.02))
        }
    }
}

private struct RHRLineMarks: ChartContent {
    let points: [TrendChartPoint]

    var body: some ChartContent {
        ForEach(points.filter { $0.rhr != nil }) { point in
            LineMark(
                x: .value("Jour", point.date),
                y: .value("RHR", point.rhr ?? 0)
            )
            .foregroundStyle(NoopTheme.recoveryRed)
            .lineStyle(StrokeStyle(lineWidth: 2))
            .interpolationMethod(.catmullRom)
            PointMark(
                x: .value("Jour", point.date),
                y: .value("RHR", point.rhr ?? 0)
            )
            .foregroundStyle(NoopTheme.recoveryRed)
            .symbolSize(18)
        }
    }
}

private struct SleepArchitectureChartCard: View {
    let points: [TrendChartPoint]
    let avgSleepNeedHours: Double

    private static let swsColor = Color(hex: 0x5B4BFF)
    private static let lightColor = Color(hex: 0x3A4160)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Architecture du sommeil (heures)")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            sleepLegend
            SleepStackedBarChart(
                points: points,
                avgSleepNeedHours: avgSleepNeedHours,
                swsColor: Self.swsColor,
                lightColor: Self.lightColor
            )
            .frame(height: 220)
        }
        .noopCard(padding: 16)
    }

    private var sleepLegend: some View {
        HStack(spacing: 12) {
            legendDot(color: Self.swsColor, label: "Profond (SWS)")
            legendDot(color: NoopTheme.sleepLavender, label: "Paradoxal (REM)")
            legendDot(color: Self.lightColor, label: "Léger")
        }
        .font(.caption2)
        .foregroundStyle(NoopTheme.textMuted)
    }

    private func legendDot(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(label)
        }
    }
}

private struct SleepStackedBarChart: View {
    let points: [TrendChartPoint]
    let avgSleepNeedHours: Double
    let swsColor: Color
    let lightColor: Color

    var body: some View {
        Chart {
            SleepStageBarMarks(
                points: points,
                swsColor: swsColor,
                lightColor: lightColor
            )
            RuleMark(y: .value("Besoin moyen", avgSleepNeedHours))
                .foregroundStyle(NoopTheme.sleepLavender.opacity(0.7))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
        }
        .chartXAxis {
            trendDateAxisMarks(points: points)
        }
        .chartYAxis {
            trendHoursAxisMarks()
        }
        .chartPlotStyle { plot in
            plot.background(Color.white.opacity(0.02))
        }
    }
}

private struct SleepStageBarMarks: ChartContent {
    let points: [TrendChartPoint]
    let swsColor: Color
    let lightColor: Color

    var body: some ChartContent {
        ForEach(points) { point in
            BarMark(
                x: .value("Jour", point.date),
                y: .value("Heures", point.swsHours),
                stacking: .standard
            )
            .foregroundStyle(swsColor)

            BarMark(
                x: .value("Jour", point.date),
                y: .value("Heures", point.remHours),
                stacking: .standard
            )
            .foregroundStyle(NoopTheme.sleepLavender)

            BarMark(
                x: .value("Jour", point.date),
                y: .value("Heures", point.lightHours),
                stacking: .standard
            )
            .foregroundStyle(lightColor)
        }
    }
}

// MARK: - Shared axis styles

@AxisContentBuilder
private func trendDateAxisMarks(points: [TrendChartPoint]) -> some AxisContent {
    let strideCount: Int = switch points.count {
    case ...7: 1
    case ...14: 2
    default: 5
    }
    AxisMarks(values: .stride(by: .day, count: strideCount)) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            .foregroundStyle(NoopTheme.border)
        AxisValueLabel(format: .dateTime.day().month(.abbreviated), centered: true)
            .foregroundStyle(NoopTheme.textMuted)
    }
}

@AxisContentBuilder
private func trendPercentAxisMarks() -> some AxisContent {
    AxisMarks(position: .leading, values: [0, 34, 67, 100]) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            .foregroundStyle(NoopTheme.border)
        AxisValueLabel {
            if let v = value.as(Int.self) {
                Text("\(v)%")
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
    }
}

@AxisContentBuilder
private func trendStrainAxisMarks() -> some AxisContent {
    AxisMarks(position: .leading) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            .foregroundStyle(NoopTheme.border)
        AxisValueLabel()
            .foregroundStyle(NoopTheme.textMuted)
    }
}

@AxisContentBuilder
private func trendValueAxisMarks() -> some AxisContent {
    AxisMarks(position: .leading) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            .foregroundStyle(NoopTheme.border)
        AxisValueLabel()
            .foregroundStyle(NoopTheme.textMuted)
    }
}

@AxisContentBuilder
private func trendHoursAxisMarks() -> some AxisContent {
    AxisMarks(position: .leading) { value in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
            .foregroundStyle(NoopTheme.border)
        AxisValueLabel {
            if let hours = value.as(Double.self) {
                Text(String(format: "%.0fh", hours))
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
    }
}

#if DEBUG
#Preview {
    TrendsView()
        .environment(AppState())
}
#endif
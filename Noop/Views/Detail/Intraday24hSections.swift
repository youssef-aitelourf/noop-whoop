import NoopCore
import SwiftUI

// MARK: - Reusable Rolling 24-Hour Intraday Sections

/// Compact 24-hour continuous heart rate curve with interactive scrubbing and resting/min/max/on-wrist stats.
/// Hidden when no heart rate points exist in the rolling 24-hour window.
struct Intraday24hHRSection: View {
    @Environment(AppState.self) private var appState
    @State private var selectedPoint: Intraday24hPoint?

    private var summary: Intraday24hSummary { appState.intraday24h }

    private var series: [(point: Intraday24hPoint, value: Double)] {
        summary.points.map { ($0, $0.heartRateAvg) }
    }

    var body: some View {
        if !series.isEmpty {
            DetailSection(title: "FC continue (24 h)") {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    IntradayReadoutHeader(
                        title: selectedPoint != nil
                            ? String(localized: "Fréquence cardiaque")
                            : String(localized: "Dernière FC"),
                        value: readoutValue,
                        selectedTimestamp: selectedPoint?.timestamp,
                        accentColor: NoopTheme.recoveryRed
                    )

                    IntradayInteractiveChart(
                        samples: series,
                        windowStart: summary.windowStart,
                        windowEnd: summary.windowEnd,
                        color: NoopTheme.recoveryRed,
                        unitLabel: String(localized: "bpm"),
                        selectedPoint: $selectedPoint
                    )
                    .frame(height: 164)

                    Intraday24hTimeAxis()

                    Text(verbatim: statsLine)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
            }
        }
    }

    private var readoutValue: String {
        if let selectedPoint {
            return "\(Int(selectedPoint.heartRateAvg.rounded())) bpm"
        }
        if let latest = summary.latestHR {
            return "\(latest) bpm"
        }
        return "—"
    }

    private var statsLine: String {
        let rest = summary.restingHR.map { "\($0)" } ?? "—"
        let minVal = summary.minHR.map { "\($0)" } ?? "—"
        let maxVal = summary.maxHR.map { "\($0)" } ?? "—"
        let onWrist = summary.onWristPercent.map { "\(Int($0.rounded())) %" } ?? "—"
        return String(localized: "Repos \(rest) · Min \(minVal) · Max \(maxVal) · Au poignet \(onWrist)")
    }
}

/// Compact 24-hour HRV (rMSSD) curve with interactive scrubbing and 24-hour average when available.
/// Hidden when no HRV points exist in the rolling 24-hour window.
struct Intraday24hHRVSection: View {
    @Environment(AppState.self) private var appState
    @State private var selectedPoint: Intraday24hPoint?

    private var summary: Intraday24hSummary { appState.intraday24h }

    private var series: [(point: Intraday24hPoint, value: Double)] {
        summary.points.compactMap { point in
            guard let hrv = point.hrvRmssdMs else { return nil }
            return (point, hrv)
        }
    }

    var body: some View {
        if !series.isEmpty {
            DetailSection(title: "HRV (rMSSD 24 h)") {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    if let headerValue {
                        IntradayReadoutHeader(
                            title: selectedPoint != nil
                                ? String(localized: "HRV (rMSSD 5 min)")
                                : String(localized: "Moyenne 24 h"),
                            value: headerValue,
                            selectedTimestamp: selectedPoint?.timestamp,
                            accentColor: NoopTheme.recoveryGreen
                        )
                    }

                    IntradayInteractiveChart(
                        samples: series,
                        windowStart: summary.windowStart,
                        windowEnd: summary.windowEnd,
                        color: NoopTheme.recoveryGreen,
                        unitLabel: String(localized: "ms"),
                        selectedPoint: $selectedPoint
                    )
                    .frame(height: 164)

                    Intraday24hTimeAxis()
                }
            }
        }
    }

    private var headerValue: String? {
        if let selectedPoint {
            return selectedPoint.hrvRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "—"
        }
        return summary.hrvRmssdMs.map { "\(Int($0.rounded())) ms" }
    }
}

/// Compact 24-hour accelerometer motion curve with interactive scrubbing.
/// Hidden when no motion points exist in the rolling 24-hour window.
struct Intraday24hMotionSection: View {
    @Environment(AppState.self) private var appState
    @State private var selectedPoint: Intraday24hPoint?

    private var summary: Intraday24hSummary { appState.intraday24h }

    private var series: [(point: Intraday24hPoint, value: Double)] {
        summary.points.compactMap { point in
            guard let motion = point.motionG else { return nil }
            return (point, motion)
        }
    }

    var body: some View {
        if !series.isEmpty {
            DetailSection(title: "Mouvement (24 h)") {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    IntradayReadoutHeader(
                        title: selectedPoint != nil
                            ? String(localized: "Mouvement")
                            : String(localized: "Mouvement moyen"),
                        value: readoutValue,
                        selectedTimestamp: selectedPoint?.timestamp,
                        accentColor: NoopTheme.strainCyan
                    )

                    IntradayInteractiveChart(
                        samples: series,
                        windowStart: summary.windowStart,
                        windowEnd: summary.windowEnd,
                        color: NoopTheme.strainCyan,
                        unitLabel: String(localized: "g"),
                        selectedPoint: $selectedPoint
                    )
                    .frame(height: 164)

                    Intraday24hTimeAxis()
                }
            }
        }
    }

    private var readoutValue: String {
        if let selectedPoint {
            if let motion = selectedPoint.motionG {
                return "\(motion.formatted(.number.precision(.fractionLength(2)))) g"
            }
            return "—"
        }
        let avg = series.reduce(0.0) { $0 + $1.value } / Double(series.count)
        return "\(avg.formatted(.number.precision(.fractionLength(2)))) g"
    }
}

/// Compact 24-hour heart-rate zone bars (Z0–Z5) with durations and percentages.
/// Hidden when no zone has recorded time in the rolling 24-hour window.
struct Intraday24hZonesSection: View {
    @Environment(AppState.self) private var appState

    private var summary: Intraday24hSummary { appState.intraday24h }

    private var hasData: Bool {
        summary.zones.contains { $0.minutes > 0 || $0.fraction > 0 }
    }

    var body: some View {
        if hasData {
            DetailSection(title: "Zones cardiaques Z0–Z5 (24 h)") {
                VStack(spacing: NoopTheme.Space.s) {
                    ForEach(summary.zones) { bucket in
                        zoneRow(bucket)
                    }
                }
            }
        }
    }

    private func zoneRow(_ bucket: IntradayZoneBucket) -> some View {
        let color = zoneColor(for: bucket.id)
        let pct = Int((bucket.fraction * 100.0).rounded())

        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: zoneTitle(for: bucket))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer(minLength: 0)
                Text(verbatim: "\(Intraday24hFormatters.formatZoneMinutes(bucket.minutes)) · \(pct) %")
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
            }

            GeometryReader { proxy in
                let clamped = min(1.0, max(0.0, bucket.fraction))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
                        .fill(NoopTheme.track)
                    if clamped > 0 {
                        RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
                            .fill(color)
                            .frame(width: max(6, proxy.size.width * clamped))
                    }
                }
            }
            .frame(height: 10)
        }
        .accessibilityElement(children: .combine)
    }

    private func zoneTitle(for bucket: IntradayZoneBucket) -> String {
        switch bucket.id {
        case 0: String(localized: "\(bucket.label) (< 60 %)")
        case 1: String(localized: "\(bucket.label) (60–70 %)")
        case 2: String(localized: "\(bucket.label) (70–80 %)")
        default: String(localized: "\(bucket.label) (≥ 80 %)")
        }
    }

    private func zoneColor(for id: Int) -> Color {
        switch id {
        case 0: NoopTheme.strainCyan
        case 1: NoopTheme.recoveryGreen
        case 2: NoopTheme.recoveryYellow
        default: NoopTheme.recoveryRed
        }
    }
}

// MARK: - Shared Building Blocks

struct IntradayReadoutHeader: View {
    let title: String
    let value: String
    let selectedTimestamp: Int64?
    let accentColor: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(NoopTheme.textSecondary)
                Text(verbatim: value)
                    .font(.title2.weight(.bold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            Spacer(minLength: 0)
            if let selectedTimestamp {
                Text(verbatim: Intraday24hFormatters.formatHourMinute(unix: selectedTimestamp))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accentColor.opacity(0.14), in: Capsule())
            }
        }
    }
}

struct Intraday24hTimeAxis: View {
    var body: some View {
        HStack {
            Text(String(localized: "-24h"))
            Spacer()
            Text(String(localized: "-16h"))
            Spacer()
            Text(String(localized: "-8h"))
            Spacer()
            Text(String(localized: "Maint."))
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(NoopTheme.textMuted)
    }
}

enum Intraday24hFormatters {
    static func formatZoneMinutes(_ minutes: Int) -> String {
        guard minutes > 0 else { return String(localized: "0 min") }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return String(format: "%dh %02d", hours, mins)
        }
        return String(localized: "\(mins) min")
    }

    static func formatHourMinute(unix: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(AppLocale.current))
    }
}

// MARK: - Interactive Scrubbing Chart

struct IntradayInteractiveChart: View {
    let samples: [(point: Intraday24hPoint, value: Double)]
    let windowStart: Int64
    let windowEnd: Int64
    let color: Color
    let unitLabel: String
    @Binding var selectedPoint: Intraday24hPoint?

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let bounds = yBounds

            ZStack(alignment: .topLeading) {
                Canvas { context, canvasSize in
                    guard !samples.isEmpty, windowEnd > windowStart, canvasSize.width > 0, canvasSize.height > 0 else {
                        return
                    }

                    let plotRect = CGRect(x: 0, y: 8, width: canvasSize.width, height: max(1, canvasSize.height - 16))
                    let xSpan = Double(windowEnd - windowStart)
                    let yRange = max(0.001, bounds.max - bounds.min)

                    // Subtle horizontal guide lines
                    for fraction in [0.0, 0.5, 1.0] {
                        let y = plotRect.minY + plotRect.height * fraction
                        var guide = Path()
                        guide.move(to: CGPoint(x: plotRect.minX, y: y))
                        guide.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                        context.stroke(guide, with: .color(NoopTheme.separator), lineWidth: 1)
                    }

                    func cgPoint(for item: (point: Intraday24hPoint, value: Double)) -> CGPoint {
                        let xFrac = min(1.0, max(0.0, Double(item.point.timestamp - windowStart) / xSpan))
                        let yFrac = min(1.0, max(0.0, (item.value - bounds.min) / yRange))
                        return CGPoint(
                            x: plotRect.minX + xFrac * plotRect.width,
                            y: plotRect.maxY - yFrac * plotRect.height
                        )
                    }

                    // Split into contiguous segments (gap <= 5 minutes = 300 s): zero invented values on holes.
                    var segments: [[CGPoint]] = []
                    var current: [CGPoint] = []
                    var prevTimestamp: Int64?

                    for item in samples {
                        if let prev = prevTimestamp, item.point.timestamp - prev > 300 {
                            if !current.isEmpty { segments.append(current) }
                            current = []
                        }
                        current.append(cgPoint(for: item))
                        prevTimestamp = item.point.timestamp
                    }
                    if !current.isEmpty { segments.append(current) }

                    let fillGradient = GraphicsContext.Shading.linearGradient(
                        Gradient(colors: [color.opacity(0.22), color.opacity(0.0)]),
                        startPoint: CGPoint(x: 0, y: plotRect.minY),
                        endPoint: CGPoint(x: 0, y: plotRect.maxY)
                    )

                    for segment in segments {
                        if segment.count == 1, let single = segment.first {
                            let dot = Path(ellipseIn: CGRect(x: single.x - 2.5, y: single.y - 2.5, width: 5, height: 5))
                            context.fill(dot, with: .color(color))
                            continue
                        }

                        var strokePath = Path()
                        strokePath.move(to: segment[0])
                        for pt in segment.dropFirst() {
                            strokePath.addLine(to: pt)
                        }

                        var fillPath = strokePath
                        if let last = segment.last, let first = segment.first {
                            fillPath.addLine(to: CGPoint(x: last.x, y: plotRect.maxY))
                            fillPath.addLine(to: CGPoint(x: first.x, y: plotRect.maxY))
                            fillPath.closeSubpath()
                            context.fill(fillPath, with: fillGradient)
                        }

                        context.stroke(
                            strokePath,
                            with: .color(color),
                            style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                        )
                    }

                    // Selected point indicator
                    if let selected = selectedPoint,
                       let match = samples.first(where: { $0.point.id == selected.id }) {
                        let pt = cgPoint(for: match)
                        var cursor = Path()
                        cursor.move(to: CGPoint(x: pt.x, y: plotRect.minY))
                        cursor.addLine(to: CGPoint(x: pt.x, y: plotRect.maxY))
                        context.stroke(
                            cursor,
                            with: .color(color.opacity(0.45)),
                            style: StrokeStyle(lineWidth: 1, dash: [3, 3])
                        )
                        let outer = Path(ellipseIn: CGRect(x: pt.x - 5, y: pt.y - 5, width: 10, height: 10))
                        context.fill(outer, with: .color(NoopTheme.card))
                        context.stroke(outer, with: .color(color), lineWidth: 2.5)
                    }
                }

                VStack {
                    Text(verbatim: formatScaleValue(bounds.max))
                    Spacer()
                    Text(verbatim: formatScaleValue(bounds.min))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(NoopTheme.textMuted)
                .padding(.vertical, 4)
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        selectNearest(atX: value.location.x, width: size.width)
                    }
                    .onEnded { _ in
                        selectedPoint = nil
                    }
            )
        }
    }

    private var yBounds: (min: Double, max: Double) {
        let values = samples.map(\.value)
        let rawMin = values.min() ?? 0
        let rawMax = values.max() ?? 1
        let span = rawMax - rawMin
        let pad = span > 0.01 ? span * 0.12 : max(0.1, rawMax * 0.15)
        let lo = max(0, rawMin - pad)
        let hi = max(lo + 0.1, rawMax + pad)
        return (lo, hi)
    }

    private func formatScaleValue(_ value: Double) -> String {
        if unitLabel == String(localized: "g") {
            return value.formatted(.number.precision(.fractionLength(2)))
        }
        return "\(Int(value.rounded()))"
    }

    private func selectNearest(atX x: CGFloat, width: CGFloat) {
        guard width > 0, windowEnd > windowStart, !samples.isEmpty else {
            selectedPoint = nil
            return
        }
        let frac = min(1.0, max(0.0, Double(x / width)))
        let targetTimestamp = windowStart + Int64((Double(windowEnd - windowStart) * frac).rounded())

        // Only snap to an actual recorded point within 15 minutes of the touch so gaps never show invented values.
        let maxDistanceSec: Int64 = 900
        var best: Intraday24hPoint?
        var bestDist: Int64 = .max

        for item in samples {
            let dist = abs(item.point.timestamp - targetTimestamp)
            if dist < bestDist {
                bestDist = dist
                best = item.point
            }
        }

        selectedPoint = (bestDist <= maxDistanceSec) ? best : nil
    }
}

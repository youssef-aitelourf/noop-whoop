import NoopCore
import SwiftUI

/// Detailed rolling 24-hour real-time view with interactive metric scrubbing and heart-rate zones.
struct Intraday24hView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case heartRate
        case hrv
        case motion
        case zones

        var id: String { rawValue }

        var title: String {
            switch self {
            case .heartRate: String(localized: "FC")
            case .hrv: String(localized: "HRV")
            case .motion: String(localized: "Mouvement")
            case .zones: String(localized: "Zones")
            }
        }
    }

    @Environment(AppState.self) private var appState
    @State private var selectedTab: Tab = .heartRate
    @State private var selectedPoint: Intraday24hPoint?

    private var summary: Intraday24hSummary { appState.intraday24h }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopTheme.Space.m) {
                Picker(String(localized: "Mesure"), selection: $selectedTab) {
                    ForEach(Tab.allCases) { tab in
                        Text(verbatim: tab.title).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: selectedTab) { _, _ in
                    selectedPoint = nil
                }

                if selectedTab == .zones {
                    zonesCard
                } else {
                    interactiveChartCard(for: selectedTab)
                    zonesCard
                }

                summaryCard
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(String(localized: "Dernières 24 h"))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            appState.refreshIntraday24h()
        }
        .onAppear {
            appState.refreshIntraday24h()
        }
    }

    // MARK: - Interactive Chart Card

    private func interactiveChartCard(for tab: Tab) -> some View {
        let series = chartSeries(for: tab)
        let color = chartColor(for: tab)

        return VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: readoutTitle(for: tab))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(NoopTheme.textSecondary)
                    Text(verbatim: readoutValue(for: tab, series: series))
                        .font(.title2.weight(.bold).monospacedDigit())
                        .foregroundStyle(NoopTheme.textPrimary)
                }
                Spacer(minLength: 0)
                if let selectedPoint {
                    Text(verbatim: Self.formatHourMinute(unix: selectedPoint.timestamp))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(color)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(color.opacity(0.14), in: Capsule())
                }
            }

            if series.isEmpty {
                RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                    .fill(NoopTheme.cardElevated.opacity(0.6))
                    .frame(height: 180)
                    .overlay {
                        Text(verbatim: emptyChartMessage(for: tab))
                            .font(.subheadline)
                            .foregroundStyle(NoopTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, NoopTheme.Space.m)
                    }
            } else {
                IntradayInteractiveChart(
                    samples: series,
                    windowStart: summary.windowStart,
                    windowEnd: summary.windowEnd,
                    color: color,
                    unitLabel: unitLabel(for: tab),
                    selectedPoint: $selectedPoint
                )
                .frame(height: 196)
            }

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
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    private func chartSeries(for tab: Tab) -> [(point: Intraday24hPoint, value: Double)] {
        summary.points.compactMap { point in
            switch tab {
            case .heartRate:
                return (point, point.heartRateAvg)
            case .hrv:
                guard let hrv = point.hrvRmssdMs else { return nil }
                return (point, hrv)
            case .motion:
                guard let motion = point.motionG else { return nil }
                return (point, motion)
            case .zones:
                return nil
            }
        }
    }

    private func chartColor(for tab: Tab) -> Color {
        switch tab {
        case .heartRate: NoopTheme.recoveryRed
        case .hrv: NoopTheme.recoveryGreen
        case .motion: NoopTheme.strainCyan
        case .zones: NoopTheme.accent
        }
    }

    private func unitLabel(for tab: Tab) -> String {
        switch tab {
        case .heartRate: String(localized: "bpm")
        case .hrv: String(localized: "ms")
        case .motion: String(localized: "g")
        case .zones: ""
        }
    }

    private func readoutTitle(for tab: Tab) -> String {
        if selectedPoint != nil {
            switch tab {
            case .heartRate: return String(localized: "Fréquence cardiaque")
            case .hrv: return String(localized: "HRV (rMSSD 5 min)")
            case .motion: return String(localized: "Mouvement")
            case .zones: return ""
            }
        }
        switch tab {
        case .heartRate: return String(localized: "Dernière FC")
        case .hrv: return String(localized: "HRV (rMSSD 24 h)")
        case .motion: return String(localized: "Mouvement moyen")
        case .zones: return ""
        }
    }

    private func readoutValue(for tab: Tab, series: [(point: Intraday24hPoint, value: Double)]) -> String {
        if let selectedPoint {
            switch tab {
            case .heartRate:
                return "\(Int(selectedPoint.heartRateAvg.rounded())) bpm"
            case .hrv:
                if let hrv = selectedPoint.hrvRmssdMs {
                    return "\(Int(hrv.rounded())) ms"
                }
                return "—"
            case .motion:
                if let motion = selectedPoint.motionG {
                    return "\(motion.formatted(.number.precision(.fractionLength(2)))) g"
                }
                return "—"
            case .zones:
                return "—"
            }
        }

        switch tab {
        case .heartRate:
            if let hr = summary.latestHR { return "\(hr) bpm" }
            return "—"
        case .hrv:
            if let hrv = summary.hrvRmssdMs { return "\(Int(hrv.rounded())) ms" }
            return "—"
        case .motion:
            guard !series.isEmpty else { return "—" }
            let avg = series.reduce(0.0) { $0 + $1.value } / Double(series.count)
            return "\(avg.formatted(.number.precision(.fractionLength(2)))) g"
        case .zones:
            return "—"
        }
    }

    private func emptyChartMessage(for tab: Tab) -> String {
        switch tab {
        case .heartRate: String(localized: "Aucune mesure de fréquence cardiaque sur les dernières 24 h.")
        case .hrv: String(localized: "Pas assez d'intervalles RR valides pour calculer la HRV.")
        case .motion: String(localized: "Aucune donnée d'accéléromètre sur les dernières 24 h.")
        case .zones: String(localized: "Aucune donnée sur les dernières 24 h.")
        }
    }

    // MARK: - Zones Card

    private var zonesCard: some View {
        DetailSection(title: "Zones cardiaques (24 h)") {
            VStack(spacing: NoopTheme.Space.s) {
                ForEach(summary.zones) { bucket in
                    zoneRow(bucket)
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
                Text(verbatim: "\(Self.formatZoneMinutes(bucket.minutes)) · \(pct) %")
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

    // MARK: - Numeric Summary Card

    private var summaryCard: some View {
        let minMaxValue: String = {
            if let minHR = summary.minHR, let maxHR = summary.maxHR {
                return "\(minHR) – \(maxHR) bpm"
            }
            return "—"
        }()

        return DetailSection(title: "Résumé (24 h)") {
            VStack(spacing: NoopTheme.Space.s) {
                DetailRow(
                    name: String(localized: "FC au repos (p05)"),
                    value: summary.restingHR.map { "\($0) bpm" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "FC min / max"),
                    value: minMaxValue
                )
                Hairline()
                DetailRow(
                    name: String(localized: "HRV (rMSSD)"),
                    value: summary.hrvRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "Temps au poignet"),
                    value: summary.onWristPercent.map { "\(Int($0.rounded())) %" } ?? "—"
                )
                Hairline()
                DetailRow(
                    name: String(localized: "Échantillons"),
                    value: summary.totalSamples.formatted()
                )
            }
        }
    }

    // MARK: - Formatting Helpers

    private static func formatZoneMinutes(_ minutes: Int) -> String {
        guard minutes > 0 else { return String(localized: "0 min") }
        let hours = minutes / 60
        let mins = minutes % 60
        if hours > 0 {
            return String(format: "%dh %02d", hours, mins)
        }
        return String(localized: "\(mins) min")
    }

    private static func formatHourMinute(unix: Int64) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(unix))
        return date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(AppLocale.current))
    }
}

// MARK: - Interactive Scrubbing Chart

private struct IntradayInteractiveChart: View {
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

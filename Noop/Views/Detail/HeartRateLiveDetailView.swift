import NoopCore
import SwiftUI

/// Dedicated live heart rate & interactive multi-range history page (1 h instantaneous, 6 h / 24 h / 7 d averages).
struct HeartRateLiveDetailView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var window: BiometricRangeWindow = .hour1
    @State private var points: [BiometricTimePoint] = []
    @State private var windowStart: Int64 = 0
    @State private var windowEnd: Int64 = 0
    @State private var selectedPoint: BiometricTimePoint?
    @State private var isLoading = false
    @State private var pulse = false

    private var status: StrapLiveStatus { appState.strapStatus }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                liveCard
                rangeChartCard
                windowStatsCard
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(DayMomentBackground())
        .navigationTitle("Fréquence cardiaque")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: window) {
            await loadSeries()
        }
        .refreshable {
            await loadSeries()
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.65).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    // MARK: - Live Header Card

    private var liveCard: some View {
        let liveBPM = status.liveHeartRate ?? points.last.map { Int($0.value.rounded()) }
        let isLive = status.state.isOnline && status.liveHeartRate != nil

        return VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: "heart.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(NoopTheme.recoveryRed)
                    .scaleEffect(!reduceMotion && isLive && pulse ? 1.18 : 0.94)
                Text(isLive ? "En direct · WHOOP 4.0" : "Dernière mesure")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isLive ? NoopTheme.recoveryRed : NoopTheme.textSecondary)
                Spacer(minLength: 0)
                if let rr = status.liveRrMs, isLive {
                    Text(verbatim: "RR \(rr) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }

            HStack(alignment: .lastTextBaseline, spacing: NoopTheme.Space.xs) {
                if let liveBPM {
                    HeroFigure(text: "\(liveBPM)", unit: "bpm")
                } else {
                    Text("Aucune mesure récente")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                Spacer(minLength: 0)
                if !isLive, let lastTs = points.last?.timestamp {
                    Text(Self.formatDateTime(lastTs, includeDate: true))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
        }
        .noopTintedCard(NoopTheme.Tints.recoveryLow)
    }

    // MARK: - Interactive Multi-Window Chart Card

    private var rangeChartCard: some View {
        DetailSection(title: "Historique détaillé") {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Picker("Durée", selection: $window) {
                    ForEach(BiometricRangeWindow.allCases) { item in
                        Text(verbatim: item.shortLabel).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                readoutHeader

                if isLoading && points.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity, minHeight: 170)
                } else if points.isEmpty {
                    EmptyStateView(symbol: "heart.slash", message: "Aucune mesure sur cette fenêtre.")
                        .frame(minHeight: 140)
                } else {
                    BiometricInteractiveLineChart(
                        points: points,
                        windowStart: windowStart,
                        windowEnd: windowEnd,
                        maxLineGapSeconds: window.maxLineGapSeconds,
                        color: NoopTheme.recoveryRed,
                        unit: "bpm",
                        selectedPoint: $selectedPoint
                    )
                    .frame(height: 180)

                    timeAxis
                }
            }
        }
    }

    private var readoutHeader: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            if let sel = selectedPoint {
                let mode = sel.isInstantaneous ? String(localized: "Instantané") : String(localized: "Moyenne")
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "\(Self.formatDateTime(sel.timestamp, includeDate: window == .days7)) · \(mode)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                    HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                        Text(verbatim: "\(Int(sel.value.rounded())) bpm")
                            .font(.title3.weight(.bold).monospacedDigit())
                            .foregroundStyle(NoopTheme.textPrimary)
                        if !sel.isInstantaneous && sel.sampleCount > 1 {
                            Text(verbatim: "min \(Int(sel.min.rounded())) · max \(Int(sel.max.rounded()))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                }
                Spacer(minLength: 0)
                Button {
                    selectedPoint = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                .accessibilityLabel("Effacer la sélection")
            } else {
                Text(window.isInstantaneous
                    ? "Valeurs instantanées · toucher la courbe pour lire"
                    : "Moyennes par intervalle · toucher la courbe pour lire")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
        }
    }

    private var timeAxis: some View {
        HStack {
            Text(Self.formatAxis(windowStart, isMultiDay: window == .days7))
            Spacer()
            Text(Self.formatAxis((windowStart + windowEnd) / 2, isMultiDay: window == .days7))
            Spacer()
            Text(Self.formatAxis(windowEnd, isMultiDay: window == .days7))
        }
        .font(.caption2.monospacedDigit())
        .foregroundStyle(NoopTheme.textSecondary)
    }

    // MARK: - Window Summary Card

    private var windowStatsCard: some View {
        let values = points.map(\.value)
        let avg = values.isEmpty ? nil : Int((values.reduce(0, +) / Double(values.count)).rounded())
        let minV = points.map(\.min).min().map { Int($0.rounded()) }
        let maxV = points.map(\.max).max().map { Int($0.rounded()) }
        let totalCount = points.reduce(0) { $0 + $1.sampleCount }

        return DetailSection(title: "Résumé (\(window.shortLabel))") {
            VStack(spacing: NoopTheme.Space.s) {
                DetailRow(name: "Moyenne", value: avg.map { "\($0) bpm" } ?? "—")
                Hairline()
                DetailRow(name: "Minimum", value: minV.map { "\($0) bpm" } ?? "—")
                Hairline()
                DetailRow(name: "Maximum", value: maxV.map { "\($0) bpm" } ?? "—")
                Hairline()
                DetailRow(name: "Points enregistrés", value: totalCount.formatted())
            }
        }
    }

    // MARK: - Data Loading

    private func loadSeries() async {
        isLoading = true
        selectedPoint = nil
        let selectedWindow = window
        let now = Date()
        let end = Int64(now.timeIntervalSince1970)
        let start = end - selectedWindow.durationSeconds

        let loaded = await Task.detached(priority: .userInitiated) {
            let samples = NoopSQLiteStore.shared.fetchSamples(from: start, to: end)
            return BiometricTimeSeries.heartRate(from: samples, window: selectedWindow, now: now)
        }.value

        windowStart = start
        windowEnd = end
        points = loaded
        isLoading = false
    }

    private static func formatDateTime(_ unix: Int64, includeDate: Bool) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(unix))
        return d.formatted(
            Date.FormatStyle(
                date: includeDate ? .abbreviated : .omitted,
                time: .shortened
            ).locale(AppLocale.current)
        )
    }

    private static func formatAxis(_ unix: Int64, isMultiDay: Bool) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(unix))
        if isMultiDay {
            return d.formatted(.dateTime.weekday(.abbreviated).day().locale(AppLocale.current))
        }
        return d.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}

// MARK: - Reusable Interactive Biometric Line Chart (shared with Lot 3 detail pages)

struct BiometricInteractiveLineChart: View {
    let points: [BiometricTimePoint]
    let windowStart: Int64
    let windowEnd: Int64
    let maxLineGapSeconds: Int64
    let color: Color
    let unit: String
    @Binding var selectedPoint: BiometricTimePoint?

    var body: some View {
        let minVal = points.map(\.min).min() ?? 40
        let maxVal = points.map(\.max).max() ?? 120
        let pad = max(2.0, (maxVal - minVal) * 0.12)
        let yLo = minVal - pad
        let yHi = maxVal + pad
        let spanT = Double(max(1, windowEnd - windowStart))
        let spanY = max(1.0, yHi - yLo)

        GeometryReader { geo in
            Canvas { ctx, size in
                // Horizontal grid lines + min/max labels
                for frac in [0.0, 0.5, 1.0] {
                    let y = size.height * CGFloat(1.0 - frac)
                    var guide = Path()
                    guide.move(to: CGPoint(x: 0, y: y))
                    guide.addLine(to: CGPoint(x: size.width, y: y))
                    ctx.stroke(guide, with: .color(.white.opacity(0.07)), lineWidth: 1)
                }

                // Line segments (breaking cleanly across telemetry gaps)
                var path = Path()
                var prevTs: Int64?
                for pt in points {
                    let x = CGFloat(Double(pt.timestamp - windowStart) / spanT) * size.width
                    let y = size.height - CGFloat((pt.value - yLo) / spanY) * size.height
                    let cg = CGPoint(x: x, y: y)
                    if let last = prevTs, pt.timestamp - last <= maxLineGapSeconds {
                        path.addLine(to: cg)
                    } else {
                        path.move(to: cg)
                    }
                    prevTs = pt.timestamp
                }
                ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

                // Points when sparse (<= 45 buckets)
                if points.count <= 45 {
                    for pt in points {
                        let x = CGFloat(Double(pt.timestamp - windowStart) / spanT) * size.width
                        let y = size.height - CGFloat((pt.value - yLo) / spanY) * size.height
                        let dot = CGRect(x: x - 2.5, y: y - 2.5, width: 5, height: 5)
                        ctx.fill(Path(ellipseIn: dot), with: .color(color))
                    }
                }

                // Active selection crosshair + dot
                if let sel = selectedPoint {
                    let sx = CGFloat(Double(sel.timestamp - windowStart) / spanT) * size.width
                    let sy = size.height - CGFloat((sel.value - yLo) / spanY) * size.height
                    var vline = Path()
                    vline.move(to: CGPoint(x: sx, y: 0))
                    vline.addLine(to: CGPoint(x: sx, y: size.height))
                    ctx.stroke(vline, with: .color(.white.opacity(0.75)), lineWidth: 1.2)
                    let dot = CGRect(x: sx - 5, y: sy - 5, width: 10, height: 10)
                    ctx.fill(Path(ellipseIn: dot), with: .color(color))
                    ctx.stroke(Path(ellipseIn: dot), with: .color(.white), lineWidth: 1.5)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard geo.size.width > 0 else { return }
                        let frac = min(1.0, max(0.0, Double(value.location.x / geo.size.width)))
                        let targetTs = windowStart + Int64((spanT * frac).rounded())
                        selectedPoint = BiometricTimeSeries.nearestPoint(
                            to: targetTs,
                            in: points,
                            maxDistanceSeconds: maxLineGapSeconds
                        )
                    }
            )
        }
        .noopFeedback(.selection, trigger: selectedPoint?.id)
    }
}

/// Compact live HR entry card placed on Home / Activity / RHR detail to open HeartRateLiveDetailView in 1 tap.
struct LiveHeartRateCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        let live = appState.strapStatus.liveHeartRate
        let latest = live ?? appState.intraday24h.latestHR
        let isLive = appState.strapStatus.state.isOnline && live != nil

        NavigationLink {
            HeartRateLiveDetailView()
        } label: {
            HStack(spacing: NoopTheme.Space.s) {
                Image(systemName: "heart.fill")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.recoveryRed)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isLive ? "Fréquence cardiaque · En direct" : "Fréquence cardiaque")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(NoopTheme.textPrimary)
                    Text("Courbe 1 h, 6 h, 24 h et 7 j")
                        .font(.caption)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
                Spacer(minLength: 0)
                Text(verbatim: latest.map { "\($0) bpm" } ?? "—")
                    .font(.headline.monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textMuted)
            }
            .noopCard()
        }
        .buttonStyle(.pressable)
    }
}

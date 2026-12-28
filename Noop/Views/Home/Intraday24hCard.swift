import NoopCore
import SwiftUI

/// Compact rolling 24-hour real-time card shown on the home page.
struct Intraday24hCard: View {
    @Environment(AppState.self) private var appState

    private var summary: Intraday24hSummary { appState.intraday24h }

    private var isReceiving100Hz: Bool {
        appState.stepCalibration.isReceiving100Hz()
    }

    private var currentHR: Int? {
        if appState.strapStatus.state.isOnline,
           let live = appState.strapStatus.liveHeartRate,
           (25...250).contains(live) {
            return live
        }
        return summary.latestHR
    }

    var body: some View {
        NavigationLink {
            Intraday24hView()
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                headerRow
                heartRateRow
                sparklineSection
                miniTilesRow
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityHint(String(localized: "Ouvre le détail des dernières 24 heures"))
    }

    private var headerRow: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            Text(String(localized: "Dernières 24 h · Temps réel"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if isReceiving100Hz {
                Text(String(localized: "100 Hz"))
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.recoveryGreen)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(NoopTheme.recoveryGreen.opacity(0.14), in: Capsule())
            }

            Spacer(minLength: 0)

            HStack(spacing: 2) {
                Text(String(localized: "Détail"))
                    .font(.footnote.weight(.medium))
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    private var heartRateRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(currentHR.map(String.init) ?? "—")
                    .font(.system(.title, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(String(localized: "bpm"))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            Spacer(minLength: 0)

            Text(secondaryStatsLine)
                .font(.caption.monospacedDigit())
                .foregroundStyle(NoopTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
    }

    private var secondaryStatsLine: String {
        let rest = summary.restingHR.map { "\($0)" } ?? "—"
        let maxVal = summary.maxHR.map { "\($0)" } ?? "—"
        let hrv = summary.hrvRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "—"
        return String(localized: "Repos \(rest) · Max \(maxVal) · HRV \(hrv)")
    }

    private var sparklineSection: some View {
        VStack(spacing: 4) {
            if summary.points.isEmpty {
                RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
                    .fill(NoopTheme.cardElevated.opacity(0.6))
                    .frame(height: 56)
                    .overlay {
                        Text(String(localized: "En attente de mesures sur les dernières 24 h"))
                            .font(.caption)
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
            } else {
                IntradaySparkline(
                    points: summary.points,
                    windowStart: summary.windowStart,
                    windowEnd: summary.windowEnd,
                    color: NoopTheme.recoveryRed
                )
                .frame(height: 56)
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
    }

    private var miniTilesRow: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            miniTile(
                title: String(localized: "Au poignet"),
                value: summary.onWristPercent.map { "\(Int($0.rounded())) %" } ?? "—",
                tint: NoopTheme.textPrimary
            )
            miniTile(
                title: String(localized: "HRV (rMSSD)"),
                value: summary.hrvRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "—",
                tint: NoopTheme.textPrimary
            )
            miniTile(
                title: String(localized: "Pas 100 Hz"),
                value: isReceiving100Hz ? String(localized: "Actif") : String(localized: "Veille"),
                tint: isReceiving100Hz ? NoopTheme.recoveryGreen : NoopTheme.textSecondary
            )
        }
    }

    private func miniTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(verbatim: value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(tint)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, NoopTheme.Space.xs)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
        )
    }
}

/// Lightweight 24-hour heart rate sparkline that breaks cleanly across gaps (> 5 min).
private struct IntradaySparkline: View {
    let points: [Intraday24hPoint]
    let windowStart: Int64
    let windowEnd: Int64
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard !points.isEmpty, windowEnd > windowStart, size.width > 0, size.height > 0 else { return }

            let values = points.map(\.heartRateAvg)
            let rawMin = values.min() ?? 40
            let rawMax = values.max() ?? 120
            let span = max(10.0, rawMax - rawMin)
            let minY = rawMin - span * 0.1
            let maxY = rawMax + span * 0.1
            let yRange = max(1.0, maxY - minY)
            let xSpan = Double(windowEnd - windowStart)

            func cgPoint(for point: Intraday24hPoint) -> CGPoint {
                let xFrac = min(1.0, max(0.0, Double(point.timestamp - windowStart) / xSpan))
                let yFrac = min(1.0, max(0.0, (point.heartRateAvg - minY) / yRange))
                return CGPoint(
                    x: xFrac * size.width,
                    y: size.height - (yFrac * (size.height - 6)) - 3
                )
            }

            // Split into contiguous segments (gap <= 5 minutes = 300 s) so missing data is never bridged.
            var segments: [[CGPoint]] = []
            var current: [CGPoint] = []
            var prevTimestamp: Int64?

            for point in points {
                if let prev = prevTimestamp, point.timestamp - prev > 300 {
                    if !current.isEmpty { segments.append(current) }
                    current = []
                }
                current.append(cgPoint(for: point))
                prevTimestamp = point.timestamp
            }
            if !current.isEmpty { segments.append(current) }

            let fillGradient = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [color.opacity(0.24), color.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: 0),
                endPoint: CGPoint(x: 0, y: size.height)
            )

            for segment in segments {
                if segment.count == 1, let single = segment.first {
                    let dot = Path(ellipseIn: CGRect(x: single.x - 2, y: single.y - 2, width: 4, height: 4))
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
                    fillPath.addLine(to: CGPoint(x: last.x, y: size.height))
                    fillPath.addLine(to: CGPoint(x: first.x, y: size.height))
                    fillPath.closeSubpath()
                    context.fill(fillPath, with: fillGradient)
                }

                context.stroke(
                    strokePath,
                    with: .color(color),
                    style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)
                )
            }
        }
        .accessibilityHidden(true)
    }
}

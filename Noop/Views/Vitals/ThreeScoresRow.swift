import NoopCore
import SwiftUI

/// Lightweight WHOOP / NOOP 12 style 3-ring header for Recovery, Strain, and Sleep.
/// Uses native SwiftUI `Circle().trim` with zero 60 fps canvas loop and zero motion sensors.
struct ThreeScoresRow: View {
    let date: String

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: NoopTheme.Space.s) {
            ring(.sleep)
            ring(.recovery)
            ring(.strain)
        }
        .padding(.vertical, NoopTheme.Space.xs)
    }

    private func ring(_ metric: VitalsMetric) -> some View {
        let summary = ScoreSummary(metric, appState: appState, date: date)
        let progress: Double = {
            guard case .value(let raw) = VitalsReader.reading(metric, in: appState.selectedDay) else { return 0 }
            switch metric {
            case .recovery, .sleep: return min(1.0, max(0.0, raw / 100.0))
            case .strain: return min(1.0, max(0.0, raw / 21.0))
            }
        }()
        let ringColor = summary.tint.ink

        return ScoreLink(metric: metric) {
            VStack(spacing: NoopTheme.Space.xs) {
                ZStack {
                    Circle()
                        .stroke(ringColor.opacity(0.18), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: progress)
                        .stroke(ringColor, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.45), value: progress)

                    VStack(spacing: 1) {
                        if let figure = summary.figure {
                            Text(verbatim: figure.number + (figure.unit == "%" ? "%" : ""))
                                .font(.title3.weight(.bold).monospacedDigit())
                                .foregroundStyle(NoopTheme.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        } else {
                            Text(verbatim: "—")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(NoopTheme.textMuted)
                        }
                        if metric == .strain, summary.figure != nil {
                            Text(verbatim: "/ 21")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                .frame(width: 88, height: 88)

                Text(metric.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, NoopTheme.Space.s)
            .padding(.horizontal, NoopTheme.Space.xs)
            .background(
                NoopTheme.card.opacity(0.78),
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                    .strokeBorder(NoopTheme.separator, lineWidth: 1)
            )
        }
        .accessibilityLabel(metric.title)
        .accessibilityValue(summary.spoken)
    }
}

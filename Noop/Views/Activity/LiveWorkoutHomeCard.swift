import NoopCore
import SwiftUI

/// Movable Home card for starting or returning to a live workout.
struct LiveWorkoutHomeCard: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        if let active = appState.liveWorkout.session {
            activeCard(active)
        } else {
            idleCard
        }
    }

    private var idleCard: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: "bolt.heart.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.Tints.activity.ink)
                Text("Activité en direct")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                if let hr = appState.strapStatus.liveHeartRate {
                    Text("\(hr) bpm")
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }

            HStack(spacing: NoopTheme.Space.xs) {
                ForEach(LiveWorkoutSport.allCases) { sport in
                    Button {
                        appState.startLiveWorkout(sport)
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: sport.symbol)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(NoopTheme.Tints.activity.ink)
                            Text(sport.shortFrenchName)
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(NoopTheme.textPrimary)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(
                            NoopTheme.cardElevated,
                            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                        )
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("Démarrer \(sport.frenchName)")
                }
            }
        }
        .padding(NoopTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
    }

    private func activeCard(_ active: LiveWorkoutSessionState) -> some View {
        Button {
            appState.liveWorkout.isSheetPresented = true
        } label: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let elapsed = active.elapsedSeconds(at: context.date)
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        Image(systemName: active.sport.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NoopTheme.Tints.recoveryHigh.ink)
                        Text(active.sport.frenchName)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(NoopTheme.textPrimary)
                        Spacer()
                        HStack(spacing: 5) {
                            Circle()
                                .fill(NoopTheme.Tints.recoveryHigh.ink)
                                .frame(width: 7, height: 7)
                            Text(Self.formatDuration(elapsed))
                                .font(.caption.weight(.bold).monospacedDigit())
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.bold))
                        }
                        .foregroundStyle(NoopTheme.Tints.recoveryHigh.ink)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(NoopTheme.Tints.recoveryHigh.ink.opacity(0.16), in: Capsule())
                    }

                    HStack(spacing: NoopTheme.Space.xs) {
                        miniMetric(
                            label: "Pouls",
                            value: active.currentHR.map { "\($0) bpm" } ?? "—",
                            accent: NoopTheme.Tints.activity.ink
                        )
                        miniMetric(
                            label: "Pas séance",
                            value: "\(active.workoutSteps)",
                            accent: NoopTheme.textPrimary
                        )
                        if active.sport == .strength && active.restMonitor.isEnabled {
                            miniMetric(
                                label: "Reprise",
                                value: restShortLabel(active.restMonitor),
                                accent: restAccent(active.restMonitor)
                            )
                        } else {
                            miniMetric(
                                label: "Strain",
                                value: String(format: "%.1f", active.liveStrain),
                                accent: NoopTheme.Tints.activity.ink
                            )
                        }
                    }
                }
                .padding(NoopTheme.Space.m)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                        .fill(NoopTheme.card)
                        .overlay(
                            RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                                .strokeBorder(NoopTheme.Tints.recoveryHigh.ink.opacity(0.45), lineWidth: 1.5)
                        )
                )
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Revenir à l'activité en cours : \(active.sport.frenchName)")
    }

    private func miniMetric(label: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
    }

    private func restShortLabel(_ monitor: RestRecoveryMonitor) -> String {
        switch monitor.phase {
        case .waitingForSet: "≤ \(monitor.currentTargetBpm)"
        case .inSet(let peak, _): "Set \(Int(peak.rounded()))"
        case .recovering(_, _, let target, _): "→ ≤ \(Int(target.rounded()))"
        case .ready: "Prêt ✓"
        }
    }

    private func restAccent(_ monitor: RestRecoveryMonitor) -> Color {
        switch monitor.phase {
        case .ready: NoopTheme.Tints.recoveryHigh.ink
        case .inSet: NoopTheme.Tints.recoveryMedium.ink
        default: NoopTheme.Tints.sleep.ink
        }
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }
}

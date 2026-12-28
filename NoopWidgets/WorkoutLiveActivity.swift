import ActivityKit
import SwiftUI
import WidgetKit

struct WorkoutLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveWorkoutActivityAttributes.self) { context in
            lockScreenView(context: context)
                .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.12))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        Image(systemName: context.attributes.sportSymbol)
                            .foregroundStyle(zoneColor(context.state.zone))
                        Text(context.attributes.sportName)
                            .font(.caption.weight(.bold))
                            .lineLimit(1)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(spacing: 3) {
                        Image(systemName: "heart.fill")
                            .font(.caption2)
                            .foregroundStyle(context.isStale ? .secondary : zoneColor(context.state.zone))
                        Text(context.isStale ? "—" : (context.state.heartRate.map(String.init) ?? "—"))
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    HStack(spacing: 12) {
                        Text(context.attributes.startedAt, style: .timer)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .multilineTextAlignment(.center)
                        if context.isStale {
                            Text("Signal en pause")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else if let rest = context.state.restStatus {
                            Text(rest)
                                .font(.caption.weight(.bold))
                                .foregroundStyle(context.state.isRestReady ? .green : .purple)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    (context.state.isRestReady ? Color.green : Color.purple).opacity(0.2),
                                    in: Capsule()
                                )
                        }
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Label("\(context.state.steps) pas", systemImage: "figure.walk")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Zone \(context.state.zone)")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(zoneColor(context.state.zone))
                        Spacer()
                        Text(String(format: "Strain %.1f", context.state.strain))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                HStack(spacing: 4) {
                    Image(systemName: context.attributes.sportSymbol)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(zoneColor(context.state.zone))
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .frame(maxWidth: 44)
                }
            } compactTrailing: {
                let showReady = !context.isStale && context.state.isRestReady
                HStack(spacing: 3) {
                    Image(systemName: showReady ? "checkmark.circle.fill" : "heart.fill")
                        .font(.caption2)
                        .foregroundStyle(context.isStale ? .secondary : (showReady ? .green : zoneColor(context.state.zone)))
                    Text(context.isStale ? "—" : (context.state.heartRate.map(String.init) ?? "—"))
                        .font(.caption.weight(.bold).monospacedDigit())
                }
            } minimal: {
                let showReady = !context.isStale && context.state.isRestReady
                Text(context.isStale ? "—" : (context.state.heartRate.map(String.init) ?? "—"))
                    .font(.caption2.weight(.bold).monospacedDigit())
                    .foregroundStyle(context.isStale ? .secondary : (showReady ? .green : zoneColor(context.state.zone)))
            }
        }
    }

    private func lockScreenView(context: ActivityViewContext<LiveWorkoutActivityAttributes>) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: context.attributes.sportSymbol)
                        .foregroundStyle(zoneColor(context.state.zone))
                    Text(context.attributes.sportName)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                }
                Spacer()
                HStack(spacing: 4) {
                    Image(systemName: "heart.fill")
                        .font(.caption)
                        .foregroundStyle(context.isStale ? .secondary : zoneColor(context.state.zone))
                    Text(context.isStale ? "—" : (context.state.heartRate.map(String.init) ?? "—"))
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                    Text("bpm")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("Z\(context.state.zone)")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(zoneColor(context.state.zone))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(zoneColor(context.state.zone).opacity(0.2), in: Capsule())
                }
            }

            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(.green)
                        .frame(width: 7, height: 7)
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.title.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }

                Spacer()

                if context.isStale {
                    Text("Signal en pause")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                } else if let rest = context.state.restStatus {
                    Text(rest)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(context.state.isRestReady ? .green : .purple)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            (context.state.isRestReady ? Color.green : Color.purple).opacity(0.22),
                            in: Capsule()
                        )
                } else {
                    Text(String(format: "Strain %.1f", context.state.strain))
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Label("\(context.state.steps) pas", systemImage: "figure.walk")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                if context.attributes.isStrength {
                    Text(String(format: "Strain %.1f", context.state.strain))
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
    }

    private func zoneColor(_ zone: Int) -> Color {
        switch zone {
        case 1: .gray
        case 2: .blue
        case 3: .green
        case 4: .orange
        case 5: .red
        default: .secondary
        }
    }
}

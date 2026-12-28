import NoopCore
import SwiftUI

/// Multiple WHOOP 4.0 wrist alarms card shown in the Sleep tab.
struct SleepAlarmsCard: View {
    @Environment(AppState.self) private var appState
    @State private var editingAlarm: StrapAlarm?
    @State private var isCreatingNew = false

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: "alarm.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.Tints.sleep.ink)
                Text("Alarmes WHOOP")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                Button {
                    isCreatingNew = true
                } label: {
                    Label("Ajouter", systemImage: "plus")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(NoopTheme.Tints.sleep.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(NoopTheme.Tints.sleep.fill, in: Capsule())
                }
                .buttonStyle(.pressable)
            }

            syncBanner

            if appState.strapAlarms.alarms.isEmpty {
                Text("Ajoute une ou plusieurs alarmes. Le WHOOP 4.0 vibre au poignet même sans téléphone ; double-tape dessus pour arrêter la vibration.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: NoopTheme.Space.xs) {
                    ForEach(appState.strapAlarms.alarms) { alarm in
                        alarmRow(alarm)
                    }
                }
            }

            HStack(spacing: NoopTheme.Space.s) {
                Text("Double-tap sur le WHOOP pour couper")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textSecondary)
                Spacer()
                Button("Tester") {
                    appState.testLiveWorkoutBuzz()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.Tints.sleep.ink)
                .buttonStyle(.plain)

                Button("Stop") {
                    appState.stopStrapVibration()
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.textSecondary)
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(NoopTheme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            NoopTheme.card,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        )
        .sheet(isPresented: $isCreatingNew) {
            SleepAlarmEditorSheet(alarm: nil)
                .statusToast()
        }
        .sheet(item: $editingAlarm) { alarm in
            SleepAlarmEditorSheet(alarm: alarm)
                .statusToast()
        }
    }

    @ViewBuilder
    private var syncBanner: some View {
        switch appState.strapAlarms.syncState {
        case .none:
            EmptyView()
        case .armed(let alarm, let fireDate):
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(NoopTheme.Tints.recoveryHigh.ink)
                Text("Armée sur le WHOOP : **\(Self.formatNext(fireDate))**\(alarm.label.isEmpty ? "" : " · \(alarm.label)")")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                NoopTheme.Tints.recoveryHigh.fill,
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
            )
        case .pendingConnection(let alarm, let fireDate):
            HStack(spacing: 6) {
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .foregroundStyle(NoopTheme.Tints.recoveryMedium.ink)
                Text("En attente du bracelet : **\(Self.formatNext(fireDate))**\(alarm.label.isEmpty ? "" : " · \(alarm.label)")")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                NoopTheme.Tints.recoveryMedium.fill,
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
            )
        }
    }

    private func alarmRow(_ alarm: StrapAlarm) -> some View {
        HStack(spacing: NoopTheme.Space.s) {
            Button {
                editingAlarm = alarm
            } label: {
                HStack(spacing: NoopTheme.Space.xs) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(alarm.formattedTime)
                            .font(.title2.weight(.bold).monospacedDigit())
                            .foregroundStyle(alarm.isEnabled ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        let meta = alarm.label.isEmpty
                            ? alarm.repeatSummaryFR
                            : "\(alarm.label) · \(alarm.repeatSummaryFR)"
                        Text(meta)
                            .font(.caption)
                            .foregroundStyle(NoopTheme.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(NoopTheme.textSecondary.opacity(0.6))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Ouvre l'éditeur pour modifier ou supprimer cette alarme")

            Toggle("", isOn: Binding(
                get: { alarm.isEnabled },
                set: { _ in appState.toggleStrapAlarm(id: alarm.id) }
            ))
            .labelsHidden()
            .tint(NoopTheme.Tints.sleep.ink)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            NoopTheme.cardElevated,
            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        )
        .opacity(alarm.isEnabled ? 1 : 0.65)
        .contextMenu {
            Button {
                editingAlarm = alarm
            } label: {
                Label("Modifier", systemImage: "pencil")
            }
            Button(role: .destructive) {
                appState.deleteStrapAlarm(id: alarm.id)
            } label: {
                Label("Supprimer", systemImage: "trash")
            }
        }
    }

    private static func formatNext(_ date: Date) -> String {
        let cal = Calendar.current
        let timeStr = String(
            format: "%02d:%02d",
            cal.component(.hour, from: date),
            cal.component(.minute, from: date)
        )
        if cal.isDateInToday(date) {
            return "aujourd'hui à \(timeStr)"
        }
        if cal.isDateInTomorrow(date) {
            return "demain à \(timeStr)"
        }
        let day = date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: "fr_FR")))
        return "\(day) à \(timeStr)"
    }
}

/// Full-page wrapper for the WHOOP 4.0 alarms (used from Settings and from the Sleep top-bar button).
struct SleepAlarmsPage: View {
    var showsClose: Bool = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            SleepAlarmsCard()
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle("Alarmes WHOOP")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showsClose {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}

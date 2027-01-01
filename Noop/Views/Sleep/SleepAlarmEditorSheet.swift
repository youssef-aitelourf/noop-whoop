import NoopCore
import SwiftUI

/// Sheet for creating or editing a WHOOP 4.0 wrist alarm.
struct SleepAlarmEditorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    private let existingId: UUID?
    @State private var selectedTime: Date
    @State private var label: String
    @State private var weekdays: Set<AlarmWeekday>
    @State private var isEnabled: Bool

    init(alarm: StrapAlarm?) {
        self.existingId = alarm?.id
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = alarm?.hour ?? 7
        comps.minute = alarm?.minute ?? 0
        self._selectedTime = State(initialValue: Calendar.current.date(from: comps) ?? Date())
        self._label = State(initialValue: alarm?.label ?? "")
        self._weekdays = State(initialValue: alarm?.weekdays ?? [])
        self._isEnabled = State(initialValue: alarm?.isEnabled ?? true)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    DatePicker(
                        "Heure",
                        selection: $selectedTime,
                        displayedComponents: .hourAndMinute
                    )
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "fr_FR"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
                    .background(
                        NoopTheme.card,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                    )

                    VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                        Text("Libellé (optionnel)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NoopTheme.textSecondary)
                        TextField("Ex. Semaine, Sieste, Sport…", text: $label)
                            .textFieldStyle(.plain)
                            .padding(12)
                            .background(
                                NoopTheme.cardElevated,
                                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                            )

                        Text("Répétition (aucun jour = une seule fois)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NoopTheme.textSecondary)
                            .padding(.top, 4)

                        HStack(spacing: 6) {
                            ForEach(AlarmWeekday.allCases, id: \.self) { day in
                                let selected = weekdays.contains(day)
                                Button {
                                    if selected {
                                        weekdays.remove(day)
                                    } else {
                                        weekdays.insert(day)
                                    }
                                } label: {
                                    Text(day.shortLetterFR)
                                        .font(.subheadline.weight(.bold))
                                        .foregroundStyle(selected ? .white : NoopTheme.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 38)
                                        .background(
                                            selected ? NoopTheme.Tints.sleep.ink : NoopTheme.cardElevated,
                                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        )
                                }
                                .buttonStyle(.pressable)
                                .accessibilityLabel(day.shortNameFR)
                            }
                        }
                    }
                    .padding(NoopTheme.Space.m)
                    .background(
                        NoopTheme.card,
                        in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                    )

                    Button {
                        save()
                    } label: {
                        Text("Enregistrer et armer sur le WHOOP")
                            .font(.headline)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(
                                NoopTheme.Tints.sleep.ink,
                                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                            )
                    }
                    .buttonStyle(.pressable)

                    if let existingId {
                        Button(role: .destructive) {
                            appState.deleteStrapAlarm(id: existingId)
                            dismiss()
                        } label: {
                            Text("Supprimer cette alarme")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                        }
                    }

                    Text("Le WHOOP 4.0 stocke la prochaine alarme à venir dans sa mémoire. Si tu en as plusieurs dans la journée, Vigie programme automatiquement la suivante dès que la précédente est passée. Garde un réveil de secours sur ton iPhone pour un réveil critique.")
                        .font(.caption2)
                        .foregroundStyle(NoopTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 8)
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle(existingId == nil ? "Nouvelle alarme" : "Modifier l'alarme")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK") { save() }
                        .fontWeight(.semibold)
                }
            }
        }
    }

    private func save() {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: selectedTime)
        let alarm = StrapAlarm(
            id: existingId ?? UUID(),
            hour: comps.hour ?? 7,
            minute: comps.minute ?? 0,
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            weekdays: weekdays,
            isEnabled: true
        )
        appState.saveStrapAlarm(alarm)
        dismiss()
    }
}

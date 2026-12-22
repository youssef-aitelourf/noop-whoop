import NoopCore
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

private enum JournalSection: String, CaseIterable, Identifiable {
    case checkIn = "Ma journée"
    case impacts = "Effets"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .checkIn: String(localized: "Ma journée")
        case .impacts: String(localized: "Effets")
        }
    }
}

struct JournalView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var section: JournalSection = .checkIn
    @State private var draftHabits: [HabitKey: Bool] = [:]
    @State private var draftNotes: String = ""
    @State private var showSavedConfirmation = false

    private var positiveHabits: [HabitDefinition] {
        NoopHabits.definitions.filter { $0.category == .positive }
    }

    private var negativeHabits: [HabitDefinition] {
        NoopHabits.definitions.filter { $0.category == .negative }
    }

    private var rankedImpacts: [HabitImpact] {
        appState.snapshot.habitImpacts.sorted { lhs, rhs in
            abs(lhs.deltaRecovery ?? 0) > abs(rhs.deltaRecovery ?? 0)
        }
    }

    private var impactBarMaxMagnitude: Double {
        let values = appState.snapshot.habitImpacts.compactMap(\.deltaRecovery).map(abs)
        return max(values.max() ?? 15, 10)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Section", selection: $section) {
                        ForEach(JournalSection.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    switch section {
                    case .checkIn:
                        checkInContent
                    case .impacts:
                        impactsContent
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
            .onAppear { syncDraftFromSelectedDay() }
            .onChange(of: appState.selectedDate) { _, _ in
                syncDraftFromSelectedDay()
            }
        }
    }

    // MARK: - Check-in

    @ViewBuilder
    private var checkInContent: some View {
        dateNavigator

        habitGroup(
            title: String(localized: "Habitudes favorables"),
            subtitle: String(localized: "Coche ce que tu as fait ce jour-là"),
            habits: positiveHabits,
            activeColor: NoopTheme.recoveryGreen
        )

        habitGroup(
            title: String(localized: "Facteurs de stress / freins"),
            subtitle: String(localized: "Signale ce qui a pesé sur ta journée"),
            habits: negativeHabits,
            activeColor: NoopTheme.recoveryRed,
            inactiveAccent: NoopTheme.recoveryYellow
        )

        notesCard

        saveButton
    }

    private var dateNavigator: some View {
        HStack(spacing: 12) {
            Button {
                shiftDate(by: -1)
            } label: {
                Image(systemName: "chevron.left")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .disabled(!canShiftDate(by: -1))
            .foregroundStyle(canShiftDate(by: -1) ? NoopTheme.textPrimary : NoopTheme.textMuted)

            VStack(spacing: 6) {
                Text(DayKey.long(appState.selectedDate))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.center)

                if let recovery = appState.selectedDay.recovery?.score?.recoveryScore {
                    Text("\(VitalsMetric.recovery.title) \(VitalsMetric.recovery.format(recovery))")
                        .font(.caption.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.recoveryColor(for: recovery))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(NoopTheme.cardElevated)
                        .clipShape(Capsule())
                        .overlay {
                            Capsule().stroke(NoopTheme.border, lineWidth: 1)
                        }
                }
            }
            .frame(maxWidth: .infinity)

            Button {
                shiftDate(by: 1)
            } label: {
                Image(systemName: "chevron.right")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
            }
            .disabled(!canShiftDate(by: 1))
            .foregroundStyle(canShiftDate(by: 1) ? NoopTheme.textPrimary : NoopTheme.textMuted)
        }
        .noopCard(padding: 12)
    }

    private func habitGroup(
        title: String,
        subtitle: String,
        habits: [HabitDefinition],
        activeColor: Color,
        inactiveAccent: Color? = nil
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(habits) { habit in
                    habitToggleCell(habit: habit, activeColor: activeColor, inactiveAccent: inactiveAccent)
                }
            }
        }
        .noopCard()
    }

    private func habitToggleCell(
        habit: HabitDefinition,
        activeColor: Color,
        inactiveAccent: Color?
    ) -> some View {
        let isOn = draftHabits[habit.key] ?? false
        let ringColor = isOn ? activeColor : (inactiveAccent ?? NoopTheme.border)

        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                draftHabits[habit.key] = !isOn
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: habit.sfSymbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isOn ? activeColor : NoopTheme.textSecondary)
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isOn ? activeColor : NoopTheme.textMuted)
                }
                Text(habit.label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .background(isOn ? activeColor.opacity(0.12) : NoopTheme.cardElevated)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(ringColor, lineWidth: isOn ? 2 : 1)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(habit.label)
        .accessibilityValue(isOn ? "Activé" : "Désactivé")
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Notes du jour")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

            ZStack(alignment: .topLeading) {
                if draftNotes.isEmpty {
                    Text("Ressenti, niveau d'énergie, douleurs, contexte...")
                        .font(.body)
                        .foregroundStyle(NoopTheme.textMuted)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 8)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $draftNotes)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
            }
            .padding(10)
            .background(NoopTheme.cardElevated)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(NoopTheme.border, lineWidth: 1)
            }
        }
        .noopCard()
    }

    private var saveButton: some View {
        Button {
            appState.saveJournal(
                date: appState.selectedDate,
                habits: draftHabits,
                notes: draftNotes
            )
            #if canImport(UIKit)
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            #endif
            withAnimation(.easeInOut(duration: 0.2)) {
                showSavedConfirmation = true
            }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                withAnimation {
                    showSavedConfirmation = false
                }
            }
        } label: {
            HStack(spacing: 8) {
                if showSavedConfirmation {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(NoopTheme.recoveryGreen)
                }
                Text(showSavedConfirmation ? "Journal enregistré" : "Enregistrer le journal")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .foregroundStyle(NoopTheme.background)
            .background(showSavedConfirmation ? NoopTheme.recoveryGreen.opacity(0.25) : NoopTheme.recoveryGreen)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(showSavedConfirmation ? NoopTheme.recoveryGreen : Color.clear, lineWidth: 1)
            }
        }
        .buttonStyle(.plain)
        .disabled(showSavedConfirmation)
    }

    // MARK: - Impacts

    @ViewBuilder
    private var impactsContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Analyse d'Impact")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)
            Text("Effet moyen sur ta récupération et ta VFC du lendemain")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()

        if rankedImpacts.isEmpty {
            Text("Pas encore assez de données journalières pour estimer les impacts.")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .noopCard()
        } else {
            VStack(spacing: 14) {
                ForEach(rankedImpacts) { impact in
                    habitImpactRow(impact)
                }
            }
        }
    }

    private func habitImpactRow(_ impact: HabitImpact) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(impact.label)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                Text(formattedRecoveryDelta(impact.deltaRecovery))
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(deltaColor(impact.deltaRecovery))
            }

            DivergingImpactBar(
                delta: impact.deltaRecovery ?? 0,
                maxMagnitude: impactBarMaxMagnitude
            )

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("VFC J+1")
                        .font(.caption2)
                        .foregroundStyle(NoopTheme.textMuted)
                    Text(formattedHrvDelta(impact.deltaHrv))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Avec / Sans")
                        .font(.caption2)
                        .foregroundStyle(NoopTheme.textMuted)
                    Text(recoveryWithWithout(impact))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textSecondary)
                }

                Spacer()

                Text("\(impact.occurrences) \(impact.occurrences == 1 ? "jour" : "jours")")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textMuted)
            }
        }
        .noopCard()
    }

    // MARK: - Date & draft helpers

    private func syncDraftFromSelectedDay() {
        if let journal = appState.selectedDay.journal {
            draftHabits = journal.habits
            draftNotes = journal.notes
        } else {
            draftHabits = [:]
            draftNotes = ""
        }
    }

    private func canShiftDate(by offset: Int) -> Bool {
        offset < 0 ? appState.canGoToPreviousDay : appState.canGoToNextDay
    }

    private func shiftDate(by offset: Int) {
        if offset < 0 { appState.goToPreviousDay() } else { appState.goToNextDay() }
    }

    private func formattedRecoveryDelta(_ delta: Double?) -> String {
        guard let delta else { return "N/A" }
        let sign = delta > 0 ? "+" : ""
        return "\(sign)\(Int(delta.rounded()))%"
    }

    private func formattedHrvDelta(_ delta: Double?) -> String {
        guard let delta else { return "N/A" }
        let sign = delta > 0 ? "+" : ""
        return "\(sign)\(Int(delta.rounded())) ms"
    }

    private func recoveryWithWithout(_ impact: HabitImpact) -> String {
        let withText = impact.avgRecoveryWith.map { "\(Int($0.rounded()))%" } ?? "—"
        let withoutText = impact.avgRecoveryWithout.map { "\(Int($0.rounded()))%" } ?? "—"
        return "\(withText) / \(withoutText)"
    }

    private func deltaColor(_ delta: Double?) -> Color {
        guard let delta else { return NoopTheme.textMuted }
        if delta > 0 { return NoopTheme.recoveryGreen }
        if delta < 0 { return NoopTheme.recoveryRed }
        return NoopTheme.textSecondary
    }
}

// MARK: - Diverging bar

private struct DivergingImpactBar: View {
    let delta: Double
    let maxMagnitude: Double

    var body: some View {
        GeometryReader { proxy in
            let halfWidth = proxy.size.width / 2
            let fraction = min(abs(delta) / max(maxMagnitude, 1), 1)
            let barWidth = halfWidth * fraction

            ZStack {
                Capsule()
                    .fill(NoopTheme.cardElevated)
                    .frame(height: 10)

                Rectangle()
                    .fill(NoopTheme.textMuted.opacity(0.5))
                    .frame(width: 2, height: 14)

                if delta < 0, barWidth > 0 {
                    Capsule()
                        .fill(NoopTheme.recoveryRed)
                        .frame(width: barWidth, height: 10)
                        .position(x: halfWidth - barWidth / 2, y: proxy.size.height / 2)
                } else if delta > 0, barWidth > 0 {
                    Capsule()
                        .fill(NoopTheme.recoveryGreen)
                        .frame(width: barWidth, height: 10)
                        .position(x: halfWidth + barWidth / 2, y: proxy.size.height / 2)
                }
            }
        }
        .frame(height: 14)
    }
}

#Preview {
    JournalView()
        .environment(AppState())
}
import NoopCore
import SwiftUI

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
    @Environment(\.scenePhase) private var scenePhase

    @State private var section: JournalSection = .checkIn
    @State private var draftHabits: [HabitKey: Bool] = [:]
    @State private var draftNotes: String = ""
    /// The day the draft was written for, and what it showed when opened.
    @State private var draftDay = ""
    @State private var loadedHabits: [HabitKey: Bool] = [:]
    @State private var loadedNotes = ""
    @State private var showSavedConfirmation = false
    /// Haptics only for a tap, not when the day changes.
    @State private var toggles = 0
    @State private var saves = 0
    @FocusState private var isEditingNotes: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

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
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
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
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .noopKeyboard()
            .safeAreaInset(edge: .bottom) {
                if section == .checkIn {
                    saveButton
                        .noopActionBar()
                }
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Journal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                }
            }
            .noopFeedback(.selection, trigger: toggles)
            .noopFeedback(.success, trigger: saves)
            .onAppear { syncDraftFromSelectedDay() }
            .onChange(of: appState.selectedDate) { _, _ in
                saveDraftIfChanged()
                syncDraftFromSelectedDay()
            }
            // Closing, also by swipe.
            .onDisappear { saveDraftIfChanged() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { saveDraftIfChanged() }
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
            activeColor: NoopTheme.recoveryRed
        )

        notesCard
    }

    private var dateNavigator: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            DaySwitcher(
                date: appState.selectedDate,
                canGoBack: appState.canGoToPreviousDay,
                canGoForward: appState.canGoToNextDay,
                goToToday: appState.goToToday,
                move: shiftDate
            )

            if let recovery = appState.selectedDay.recovery?.score?.recoveryScore {
                Text("\(VitalsMetric.recovery.title) \(VitalsMetric.recovery.format(recovery))")
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.recoveryColor(for: recovery))
            }
        }
        .noopCard()
    }

    private func habitGroup(
        title: String,
        subtitle: String,
        habits: [HabitDefinition],
        activeColor: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: NoopTheme.Space.s, alignment: .top),
                    count: typeSize.isAccessibilitySize ? 1 : 2
                ),
                spacing: NoopTheme.Space.s
            ) {
                ForEach(habits) { habit in
                    habitToggleCell(habit: habit, activeColor: activeColor)
                }
            }
        }
        .noopCard()
    }

    private func habitToggleCell(habit: HabitDefinition, activeColor: Color) -> some View {
        let isOn = draftHabits[habit.key] ?? false

        return Button {
            toggles += 1
            withAnimation(.snappy) {
                draftHabits[habit.key] = !isOn
            }
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                HStack {
                    Image(systemName: habit.sfSymbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(isOn ? activeColor : NoopTheme.textSecondary)
                    Spacer()
                    Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isOn ? activeColor : NoopTheme.textMuted)
                }
                Text(habit.label)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(NoopTheme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .background(
                isOn ? activeColor.opacity(0.14) : NoopTheme.cardElevated,
                in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
            )
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(habit.label)
        .accessibilityValue(isOn ? "Activé" : "Désactivé")
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Notes du jour")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)

            ZStack(alignment: .topLeading) {
                if draftNotes.isEmpty {
                    Text("Ressenti, niveau d'énergie, douleurs, contexte...")
                        .font(.body)
                        .foregroundStyle(NoopTheme.textMuted)
                        .padding(.horizontal, NoopTheme.Space.xxs)
                        .padding(.vertical, NoopTheme.Space.xs)
                        .allowsHitTesting(false)
                }

                TextEditor(text: $draftNotes)
                    .font(.body)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .scrollContentBackground(.hidden)
                    .focused($isEditingNotes)
                    .frame(minHeight: 120)
            }
            .noopField(isFocused: isEditingNotes)
        }
        .noopCard()
    }

    private var saveButton: some View {
        Button {
            saveDraft()
            isEditingNotes = false
            saves += 1
            showSavedConfirmation = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(2))
                showSavedConfirmation = false
            }
        } label: {
            Label(
                showSavedConfirmation ? "Journal enregistré" : "Enregistrer le journal",
                systemImage: showSavedConfirmation ? "checkmark.circle.fill" : "square.and.arrow.down"
            )
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        .buttonStyle(.noopPrimary)
        .disabled(showSavedConfirmation)
    }

    // MARK: - Impacts

    @ViewBuilder
    private var impactsContent: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text("Analyse d'impact")
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Effet moyen sur ta récupération et ta VFC du lendemain")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if rankedImpacts.isEmpty {
            EmptyStateView(
                symbol: "chart.bar.xaxis",
                message: "Pas encore assez de données journalières pour estimer les impacts.",
                actionTitle: "Ma journée"
            ) { section = .checkIn }
            .noopCard()
        } else {
            VStack(spacing: NoopTheme.Space.m) {
                ForEach(rankedImpacts) { impact in
                    habitImpactRow(impact)
                }
            }
        }
    }

    private func habitImpactRow(_ impact: HabitImpact) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(impact.label)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer()
                Text(formattedRecoveryDelta(impact.deltaRecovery))
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(deltaColor(impact.deltaRecovery))
            }

            DivergingImpactBar(
                delta: impact.deltaRecovery ?? 0,
                maxMagnitude: impactBarMaxMagnitude
            )

            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: NoopTheme.Space.m) {
                    impactFigures(impact)
                    Spacer(minLength: 0)
                    impactDays(impact)
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                    impactFigures(impact)
                    impactDays(impact)
                }
            }
        }
        .noopCard()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func impactFigures(_ impact: HabitImpact) -> some View {
        figure("VFC J+1", formattedHrvDelta(impact.deltaHrv))
        figure("Avec / Sans", recoveryWithWithout(impact))
    }

    private func figure(_ name: LocalizedStringKey, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(name)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    private func impactDays(_ impact: HabitImpact) -> some View {
        (impact.occurrences == 1 ? Text("1 jour") : Text("\(impact.occurrences) jours"))
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textSecondary)
    }

    // MARK: - Date & draft helpers

    private func syncDraftFromSelectedDay() {
        draftDay = appState.selectedDate
        let journal = appState.journalEntries[draftDay]
        draftHabits = journal?.habits ?? [:]
        draftNotes = journal?.notes ?? ""
        loadedHabits = draftHabits
        loadedNotes = draftNotes
    }

    private func saveDraft() {
        appState.saveJournal(date: draftDay, habits: draftHabits, notes: draftNotes)
        loadedHabits = draftHabits
        loadedNotes = draftNotes
    }

    /// Only what was written here and is not saved yet: an untouched day gets no entry.
    private func saveDraftIfChanged() {
        func checked(_ habits: [HabitKey: Bool]) -> Set<HabitKey> { Set(habits.filter(\.value).keys) }
        func differs(_ habits: [HabitKey: Bool], _ notes: String) -> Bool {
            checked(draftHabits) != checked(habits) || draftNotes != notes
        }
        let saved = appState.journalEntries[draftDay]
        guard !draftDay.isEmpty, differs(loadedHabits, loadedNotes),
              differs(saved?.habits ?? [:], saved?.notes ?? "") else { return }
        saveDraft()
    }

    private func shiftDate(by offset: Int) {
        if offset < 0 { appState.goToPreviousDay() } else { appState.goToNextDay() }
    }

    private func formattedRecoveryDelta(_ delta: Double?) -> String {
        guard let delta else { return String(localized: "Pas assez de données") }
        let sign = delta > 0 ? "+" : ""
        return "\(sign)\(Int(delta.rounded()))%"
    }

    private func formattedHrvDelta(_ delta: Double?) -> String {
        guard let delta else { return String(localized: "Pas assez de données") }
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
                    .fill(NoopTheme.track)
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
import NoopCore
import SwiftUI

struct SessionEditorView: View {
    /// Nil to add a session.
    let session: ManualSession?
    /// Set to accept a suggestion of the coach instead of saving directly.
    let onAccept: ((ManualSession) async throws -> Void)?

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var date: String
    @State private var failure: String?
    @State private var sportId: Int
    @State private var start: Date
    @State private var minutesText: String
    @State private var isSaving = false
    @FocusState private var isTyping: Bool

    init(date: String, session: ManualSession?, onAccept: ((ManualSession) async throws -> Void)? = nil) {
        self.session = session
        self.onAccept = onAccept
        _date = State(initialValue: date)
        let day = SessionTime.day(date)
        var minutes = 60
        var start = day.start.addingTimeInterval(18 * 3600)
        if date == LocalDay.today {
            // The last hour, or what has passed since midnight, on whole five minutes.
            let elapsed = Int(Date().timeIntervalSince(day.start) / 300) * 5
            minutes = min(60, max(SessionDurationField.range.lowerBound, elapsed))
            start = day.start.addingTimeInterval(Double(max(0, elapsed - minutes)) * 60)
        }
        _sportId = State(initialValue: session?.sportId ?? EnergyExpenditure.sports.first?.id ?? 71)
        _start = State(initialValue: session?.start ?? start)
        _minutesText = State(initialValue: String(session?.minutes ?? minutes))
    }

    private var minutes: Int? {
        Int(minutesText).flatMap { SessionDurationField.range.contains($0) ? $0 : nil }
    }

    private var end: Date? { minutes.map { start.addingTimeInterval(Double($0) * 60) } }

    private var endsInFuture: Bool { end.map { $0 > Date() } ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    fields
                    summary
                    if let session, session.exercises?.isEmpty == false || session.note?.isEmpty == false {
                        ExerciseList(session: session)
                            .noopCard()
                    }
                    if let failure {
                        FormMessage(text: failure)
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                saveButton
                    .noopActionBar()
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle(session == nil ? Text("Nouvelle séance") : Text("Modifier la séance"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                        .disabled(isSaving)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("OK") { isTyping = false }
                }
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                label("Sport")
                Menu {
                    Picker("Sport", selection: $sportId) {
                        ForEach(EnergyExpenditure.sports, id: \.id) { sport in
                            Text(verbatim: sport.localizedName).tag(sport.id)
                        }
                        if !EnergyExpenditure.sports.contains(where: { $0.id == sportId }) {
                            Text(verbatim: WhoopSports.meta(for: sportId).localizedName).tag(sportId)
                        }
                    }
                } label: {
                    FieldMenuLabel(text: WhoopSports.meta(for: sportId).localizedName)
                }
                .accessibilityLabel(Text("Sport"))
                .accessibilityValue(Text(verbatim: WhoopSports.meta(for: sportId).localizedName))
            }

            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                label("Jour")
                DatePicker("Jour", selection: day, in: CoachClock.editableDays, displayedComponents: .date)
                    .labelsHidden()
                    .environment(\.locale, AppLocale.current)
                    .frame(minHeight: 44)
            }

            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                label("Début, le \(DayKey.inSentence(date))")
                DatePicker("Début", selection: $start, in: startRange, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .frame(minHeight: 44)
            }

            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                label("Durée")
                SessionDurationField(text: $minutesText, isTyping: $isTyping)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    /// Changing the day keeps the time of the start.
    private var day: Binding<Date> {
        Binding(
            get: { SessionTime.day(date).start.addingTimeInterval(12 * 3600) },
            set: { chosen in
                date = LocalDay.key(for: chosen)
                start = CoachClock.moving(start, to: date)
            }
        )
    }

    /// Never in the future: today stops now, a past day at its last minute.
    private var startRange: ClosedRange<Date> {
        let day = SessionTime.day(date)
        return day.start...max(day.start, min(Date(), day.end.addingTimeInterval(-60)))
    }

    private func label(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
    }

    @ViewBuilder
    private var summary: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            if let minutes, let end {
                if let kilograms = WeightLog.value(on: date, in: appState.weights) ?? appState.weights.first?.kilograms {
                    let burned = EnergyExpenditure.kilocalories(of: draft(minutes: minutes, steps: 0), kilograms: kilograms)
                    Text("Environ \(burned.wholeKcalText) en plus du repos")
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textPrimary)
                } else {
                    note("Ajoute ton poids pour voir l'estimation.")
                }
                if endsInFuture {
                    warning("La fin de la séance est dans le futur.")
                } else if end > SessionTime.day(date).end {
                    note("Elle finit le lendemain à \(SessionTime.text(end)) et compte pour le jour du début.")
                }
                if let other = overlapped(until: end) {
                    warning("Elle chevauche une autre séance : \(WhoopSports.meta(for: other.sportId).localizedName), \(SessionTime.text(other.start)).")
                }
            } else {
                warning("Entre une durée entre 5 et 600 minutes.")
            }
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private func warning(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(NoopTheme.recoveryYellow)
    }

    private var saveButton: some View {
        Button {
            Task { await save() }
        } label: {
            HStack(spacing: NoopTheme.Space.xs) {
                if isSaving {
                    ProgressView()
                }
                Text(onAccept == nil ? "Enregistrer" : "Accepter")
            }
        }
        .buttonStyle(.noopPrimary)
        .disabled(isSaving || minutes == nil || endsInFuture)
    }

    private func overlapped(until end: Date) -> ManualSession? {
        appState.sessions(on: date).first {
            $0.id != session?.id && $0.start < end && start < $0.start.addingTimeInterval(Double($0.minutes) * 60)
        }
    }

    private func draft(minutes: Int, steps: Int) -> ManualSession {
        let draft = ManualSession(
            id: session?.id ?? UUID(), date: date, sportId: sportId,
            start: start, minutes: minutes, steps: steps,
            exercises: session?.exercises, note: session?.note
        )
        return session.map { draft.keepingAppleHealth(of: $0) } ?? draft
    }

    private func save() async {
        guard !isSaving, let minutes, let end, !endsInFuture else { return }
        isSaving = true
        isTyping = false
        let steps: Int
        // The iPhone forgets old steps: keep the count while the times do not change.
        if let session, session.start == start, session.minutes == minutes, session.steps > 0 {
            steps = session.steps
        } else {
            steps = await StepCounter.steps(from: start, to: end)
        }
        guard let onAccept else {
            appState.saveSession(draft(minutes: minutes, steps: steps))
            dismiss()
            return
        }
        failure = nil
        do {
            try await onAccept(draft(minutes: minutes, steps: steps))
            dismiss()
        } catch {
            failure = error.localizedDescription
            isSaving = false
            AccessibilityNotification.Announcement(error.localizedDescription).post()
        }
    }
}

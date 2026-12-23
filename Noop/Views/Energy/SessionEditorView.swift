import NoopCore
import SwiftUI

struct SessionEditorView: View {
    let date: String
    /// Nil to add a session.
    let session: ManualSession?

    private static let range = 5...600
    private static let step = 5

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var sportId: Int
    @State private var start: Date
    @State private var minutesText: String
    @State private var isSaving = false
    @FocusState private var isTyping: Bool

    init(date: String, session: ManualSession?) {
        self.date = date
        self.session = session
        let day = SessionTime.day(date)
        var minutes = 60
        var start = day.start.addingTimeInterval(18 * 3600)
        if date == LocalDay.today {
            // The last hour, or what has passed since midnight, on whole five minutes.
            let elapsed = Int(Date().timeIntervalSince(day.start) / 300) * 5
            minutes = min(60, max(Self.range.lowerBound, elapsed))
            start = day.start.addingTimeInterval(Double(max(0, elapsed - minutes)) * 60)
        }
        _sportId = State(initialValue: session?.sportId ?? EnergyExpenditure.sports.first?.id ?? 71)
        _start = State(initialValue: session?.start ?? start)
        _minutesText = State(initialValue: String(session?.minutes ?? minutes))
    }

    private var minutes: Int? {
        Int(minutesText).flatMap { Self.range.contains($0) ? $0 : nil }
    }

    private var end: Date? { minutes.map { start.addingTimeInterval(Double($0) * 60) } }

    private var endsInFuture: Bool { end.map { $0 > Date() } ?? false }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    fields
                    summary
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
                label("Début, le \(DayKey.inSentence(date))")
                DatePicker("Début", selection: $start, in: startRange, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .frame(minHeight: 44)
            }

            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                label("Durée")
                duration
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    /// Never in the future: today stops now, a past day at its last minute.
    private var startRange: ClosedRange<Date> {
        let day = SessionTime.day(date)
        return day.start...max(day.start, min(Date(), day.end.addingTimeInterval(-60)))
    }

    private var duration: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            stepButton("minus", label: "5 minutes de moins", offset: -Self.step)
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xxs) {
                TextField("Durée", text: $minutesText)
                    .keyboardType(.numberPad)
                    .focused($isTyping)
                    .multilineTextAlignment(.trailing)
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize()
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .accessibilityLabel("Durée en minutes")
                Text(verbatim: "min")
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .noopField(isFocused: isTyping)
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            stepButton("plus", label: "5 minutes de plus", offset: Self.step)
        }
    }

    private func stepButton(_ symbol: String, label: LocalizedStringKey, offset: Int) -> some View {
        Button {
            isTyping = false
            let next = (Int(minutesText) ?? 60) + offset
            minutesText = String(min(Self.range.upperBound, max(Self.range.lowerBound, next)))
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .accessibilityLabel(label)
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
                Text("Enregistrer")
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
        ManualSession(
            id: session?.id ?? UUID(), date: date, sportId: sportId,
            start: start, minutes: minutes, steps: steps
        )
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
        appState.saveSession(draft(minutes: minutes, steps: steps))
        dismiss()
    }
}

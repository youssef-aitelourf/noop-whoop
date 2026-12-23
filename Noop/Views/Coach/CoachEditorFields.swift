import NoopCore
import SwiftUI

struct CoachGoalFields: View {
    @Binding var edited: CoachAction?
    @State private var targets: MacroTargets

    init(initial: MacroTargets, edited: Binding<CoachAction?>) {
        _targets = State(initialValue: initial)
        _edited = edited
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            MacroGoalEditor(targets: $targets)
            if targets.kcal <= 0 {
                FormMessage(text: String(localized: "Choisis au moins quelques grammes."))
            }
        }
        .onChange(of: targets) { edited = targets.kcal > 0 ? .goals(targets) : nil }
    }
}

struct CoachWeightFields: View {
    @Binding var edited: CoachAction?
    @State private var text: String
    @State private var day: Date
    @FocusState private var isFocused: Bool

    init(kilograms: Double, date: String, edited: Binding<CoachAction?>) {
        _text = State(initialValue: NumericInput.format(kilograms, maxDecimals: 1, locale: AppLocale.current))
        _day = State(initialValue: CoachClock.date(date, "12:00") ?? Date())
        _edited = edited
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                TextField("Poids", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($isFocused)
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .noopField(isFocused: isFocused)
                    .accessibilityLabel("Poids en kilogrammes")
                Text(verbatim: "kg")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }
            DatePicker("Jour", selection: $day, in: CoachClock.editableDays, displayedComponents: .date)
                .environment(\.locale, AppLocale.current)
                .frame(minHeight: 44)
            if WeightLog.parse(text) == nil {
                FormMessage(text: String(localized: "Entre un poids entre 30 et 300 kg."))
            }
        }
        .onChange(of: text) { update() }
        .onChange(of: day) { update() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { isFocused = false }
            }
        }
    }

    private func update() {
        edited = WeightLog.parse(text).map { .weight($0, date: LocalDay.key(for: day)) }
    }
}

/// Only what is touched, or already suggested, changes: each food keeps the rest.
struct CoachFoodFields: View {
    let entries: [NutritionEntry]
    @Binding var edited: CoachAction?
    @State private var draft: CoachFoodDraft
    @State private var day: Date
    @FocusState private var isTypingGrams: Bool

    init(entries: [NutritionEntry], change: CoachFoodChange, edited: Binding<CoachAction?>) {
        self.entries = entries
        _edited = edited
        let grams = entries.first.map { CoachFoodEdit($0, change).grams } ?? 0
        let draft = CoachFoodDraft(
            entries: entries, change: change,
            gramsText: NumericInput.format(grams, maxDecimals: 1, locale: AppLocale.current)
        )
        _draft = State(initialValue: draft)
        _day = State(initialValue: CoachClock.date(draft.day, "12:00") ?? Date())
    }

    private var clock: Binding<Date> {
        Binding(get: { draft.clock(now: Date()) }, set: { draft.pick($0, now: Date()) })
    }

    private var clockRange: ClosedRange<Date> {
        let start = CoachClock.date(draft.day, "00:00") ?? .distantPast
        let end = draft.day == LocalDay.today ? Date() : (CoachClock.date(draft.day, "23:59") ?? Date())
        return start ... max(start, end, draft.clock(now: Date()))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                DatePicker("Jour", selection: $day, in: CoachClock.editableDays, displayedComponents: .date)
                    .frame(minHeight: 44)
                DatePicker("Heure", selection: clock, in: clockRange, displayedComponents: .hourAndMinute)
                    .frame(minHeight: 44)
                Picker("Repas", selection: $draft.meal) {
                    Text("Inchangé").tag(Meal?.none)
                    ForEach(Meal.allCases) { Text(verbatim: $0.title).tag(Meal?.some($0)) }
                }
                .frame(minHeight: 44)
                if entries.count == 1 {
                    TextField("Quantité (g)", text: $draft.gramsText)
                        .keyboardType(.decimalPad)
                        .focused($isTypingGrams)
                        .monospacedDigit()
                        .noopField(isFocused: isTypingGrams)
                        .accessibilityLabel("Quantité (g)")
                    if draft.isGramsInvalid {
                        FormMessage(text: String(localized: "Indique une quantité entre 0,1 et 5 000 g."))
                    }
                }
            }
            .environment(\.locale, AppLocale.current)
            .noopCard()
            if entries.count > 1 {
                Text("Ce que tu ne changes pas reste comme avant.")
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            CoachFoodChangeList(entries: entries, change: draft.change(now: Date()) ?? draft.original)
                .noopCard()
        }
        .onChange(of: day) { draft.day = LocalDay.key(for: day) }
        .onChange(of: draft) {
            edited = draft.change(now: Date()).map { .editFoods(entries, change: $0) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { isTypingGrams = false }
            }
        }
    }
}

struct CoachJournalFields: View {
    let date: String
    @Binding var edited: CoachAction?
    @State private var habits: [HabitKey: Bool]
    @State private var notes: String
    private let keepsNotes: Bool
    @FocusState private var isTyping: Bool

    init(date: String, habits: [HabitKey: Bool], notes: String?, edited: Binding<CoachAction?>) {
        self.date = date
        _habits = State(initialValue: habits)
        _notes = State(initialValue: notes ?? "")
        keepsNotes = notes == nil
        _edited = edited
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ForEach(HabitKey.allCases.filter { habits[$0] != nil }) { key in
                Toggle(isOn: Binding(get: { habits[key] ?? false }, set: { habits[key] = $0 })) {
                    Text(verbatim: key.label)
                        .foregroundStyle(NoopTheme.textPrimary)
                }
                .frame(minHeight: 44)
            }
            TextField("Notes", text: $notes, axis: .vertical)
                .lineLimit(2 ... 5)
                .focused($isTyping)
                .noopField(isFocused: isTyping)
        }
        .noopCard()
        .onChange(of: habits) { update() }
        .onChange(of: notes) { update() }
    }

    private func update() {
        // Untouched empty notes keep the ones of the day.
        edited = .journal(date: date, habits: habits, notes: keepsNotes && notes.isEmpty ? nil : notes)
    }
}

struct CoachMemoryFields: View {
    @Binding var edited: CoachAction?
    @State private var category: CoachMemoryCategory
    @State private var content: String
    @FocusState private var isTyping: Bool

    init(category: CoachMemoryCategory, content: String, edited: Binding<CoachAction?>) {
        _category = State(initialValue: category)
        _content = State(initialValue: content)
        _edited = edited
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Picker("Catégorie", selection: $category) {
                ForEach(CoachMemoryCategory.allCases) { Text(verbatim: $0.label).tag($0) }
            }
            .frame(minHeight: 44)
            TextField("Fait durable sur l'athlète…", text: $content, axis: .vertical)
                .lineLimit(2 ... 5)
                .focused($isTyping)
                .noopField(isFocused: isTyping)
        }
        .noopCard()
        .onChange(of: category) { update() }
        .onChange(of: content) { update() }
    }

    private func update() {
        let text = content.trimmingCharacters(in: .whitespacesAndNewlines)
        edited = text.isEmpty ? nil : .remember(category, text)
    }
}

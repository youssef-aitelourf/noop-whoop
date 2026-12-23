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
    @State private var change: CoachFoodChange
    @State private var day: Date
    @State private var clock: Date
    @State private var gramsText: String
    @State private var initialGramsText: String
    @State private var gramsInvalid = false
    @FocusState private var isTypingGrams: Bool

    init(entries: [NutritionEntry], change: CoachFoodChange, edited: Binding<CoachAction?>) {
        self.entries = entries
        _edited = edited
        _change = State(initialValue: change)
        let first = entries.first.map { CoachFoodEdit($0, change) }
        _day = State(initialValue: first.flatMap { CoachClock.date($0.date, "12:00") } ?? Date())
        _clock = State(initialValue: first?.eatenAt ?? Date())
        let formatted = NumericInput.format(first?.grams ?? 0, maxDecimals: 1, locale: AppLocale.current)
        _gramsText = State(initialValue: formatted)
        _initialGramsText = State(initialValue: formatted)
    }

    private var clockRange: ClosedRange<Date> {
        let selectedDay = LocalDay.key(for: day)
        let start = CoachClock.date(selectedDay, "00:00") ?? .distantPast
        let end = selectedDay == LocalDay.today ? Date() : (CoachClock.date(selectedDay, "23:59") ?? Date())
        return start ... max(start, end)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                DatePicker("Jour", selection: $day, in: CoachClock.editableDays, displayedComponents: .date)
                    .frame(minHeight: 44)
                DatePicker("Heure", selection: $clock, in: clockRange, displayedComponents: .hourAndMinute)
                    .frame(minHeight: 44)
                Picker("Repas", selection: $change.meal) {
                    Text("Inchangé").tag(Meal?.none)
                    ForEach(Meal.allCases) { Text(verbatim: $0.title).tag(Meal?.some($0)) }
                }
                .frame(minHeight: 44)
                if entries.count == 1 {
                    TextField("Quantité (g)", text: $gramsText)
                        .keyboardType(.decimalPad)
                        .focused($isTypingGrams)
                        .monospacedDigit()
                        .noopField(isFocused: isTypingGrams)
                        .accessibilityLabel("Quantité (g)")
                    if gramsInvalid {
                        FormMessage(text: String(localized: "Entre une quantité entre 0,1 et 5 000 g."))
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
            CoachFoodChangeList(entries: entries, change: change)
                .noopCard()
        }
        .onChange(of: day) {
            let newDay = LocalDay.key(for: day)
            change.date = newDay
            if newDay == LocalDay.today, clock > Date() {
                clock = Date()
            }
        }
        .onChange(of: clock) { change.time = CoachClock.time(clock) }
        .onChange(of: gramsText) { update() }
        .onChange(of: change) { update() }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { isTypingGrams = false }
            }
        }
    }

    private func update() {
        var result = change
        gramsInvalid = false
        if entries.count == 1, gramsText != initialGramsText {
            guard let grams = NumericInput.parse(gramsText), grams > 0, grams <= 5000 else {
                gramsInvalid = true
                edited = nil
                return
            }
            result.grams = grams
            change.grams = grams
        }
        edited = .editFoods(entries, change: result)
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

import NoopCore
import SwiftUI

struct WeightView: View {
    /// Day being logged. Without one, the day open on Vitals.
    var date: String?

    @Environment(AppState.self) private var appState
    @State private var opened: TrendBrowse?
    @State private var showEntry = false

    private var loggedDate: String { date ?? appState.selectedDay.date }

    private var browse: Binding<TrendBrowse> {
        Binding(
            get: { opened ?? TrendBrowse(period: .month, opening: loggedDate, today: LocalDay.today) },
            set: { opened = $0 }
        )
    }

    var body: some View {
        let history = appState.tileHistory(.weight, shown: loggedDate)
        let shown = browse.wrappedValue
        let window = TrendWindow(shown, series: weightStyle(history), history: history)
        // Every weigh-in of the period, whatever the bars gather.
        let weighIns = shown.span.days.map { TrendPoint(date: $0, value: history.value($0)) }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                WeightHeader(date: loggedDate, points: weighIns, period: shown.period)
                PeriodPicker(period: Binding(
                    get: { browse.wrappedValue.period },
                    set: { browse.wrappedValue.change(to: $0, today: LocalDay.today) }
                ))
                PeriodBrowser(browse: browse, history: history) {
                    if window.grouping == .day {
                        WeightChart(points: window.points, selection: TrendWindow.selection(browse))
                    } else {
                        TrendChart(
                            points: window.points, series: window.series, grouping: window.grouping,
                            selection: TrendWindow.selection(browse)
                        )
                    }
                }
                if window.grouping != .day {
                    BarSummary(window: window, key: shown.barKey) {
                        browse.wrappedValue.showDays(value: history.value)
                    }
                }
                WeightImportButton()
                WeightHistory()
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                showEntry = true
            } label: {
                Label("Noter mon poids", systemImage: "plus")
            }
            .buttonStyle(.noopPrimary)
            .noopActionBar()
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(VitalsTile.weight.title)
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showEntry) {
            WeightEntrySheet(date: loggedDate)
        }
    }

    private func weightStyle(_ history: TrendHistory) -> TrendSeriesStyle {
        .tile(.weight, title: VitalsTile.weight.title) { history }
    }
}

/// Last weight, then the change between the first and last weigh-in of the period.
private struct WeightHeader: View {
    let date: String
    let points: [TrendPoint]
    let period: TrendPeriod

    @Environment(AppState.self) private var appState

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .lastTextBaseline) {
                value
                Spacer(minLength: NoopTheme.Space.s)
                change(alignment: .trailing)
            }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                value
                change(alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var value: some View {
        if let kilograms = appState.tileValue(.weight, on: date) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                HeroFigure(text: kilograms.appFormatted(decimals: 1), unit: "kg")
                if appState.tileSource(.weight, on: date) == .example {
                    note(String(localized: "Donnée d'exemple"))
                }
            }
        } else {
            Text(verbatim: appState.missingReason(.weight, on: date)?.label ?? String(localized: "Pas de données"))
                .font(.title2.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    @ViewBuilder
    private func change(alignment: HorizontalAlignment) -> some View {
        if let stats = PeriodStats(points) {
            if stats.count > 1 {
                let change = WeightChange(from: stats.first, to: stats.last, over: period.spokenName)
                VStack(alignment: alignment, spacing: NoopTheme.Space.xxs) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        if let symbol = change.symbol {
                            Image(systemName: symbol)
                                .imageScale(.small)
                                .accessibilityHidden(true)
                        }
                        Text(verbatim: change.amount)
                    }
                    .font(.headline)
                    .foregroundStyle(NoopTheme.textPrimary)
                    note(change.period)
                }
            } else {
                note(String(localized: "Une seule pesée sur \(period.spokenName)"))
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.subheadline)
            .foregroundStyle(NoopTheme.textSecondary)
    }
}

private struct WeightHistory: View {
    @Environment(AppState.self) private var appState
    @State private var entryToDelete: WeightEntry?

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            Hairline()
            if appState.weights.isEmpty {
                Text("Aucune saisie pour l'instant. Tes poids enregistrés apparaîtront ici.")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .padding(.vertical, NoopTheme.Space.m)
            }
            ForEach(appState.weights.reversed()) { entry in
                WeightRow(entry: entry) { entryToDelete = entry }
                Hairline()
            }
        }
        .confirmationDialog(
            "Supprimer cette saisie ?",
            isPresented: Binding(get: { entryToDelete != nil }, set: { if !$0 { entryToDelete = nil } }),
            titleVisibility: .visible,
            presenting: entryToDelete
        ) { entry in
            Button("Supprimer", role: .destructive) { appState.deleteWeight(on: entry.date) }
            Button("Annuler", role: .cancel) {}
        } message: { entry in
            Text("\(VitalsTile.weight.format(entry.kilograms)), le \(DayKey.withYear(entry.date))")
        }
    }
}

private struct WeightRow: View {
    let entry: WeightEntry
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: NoopTheme.Space.s) {
            DetailRow(name: DayKey.withYear(entry.date), value: VitalsTile.weight.format(entry.kilograms))
                .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                Button(role: .destructive, action: onDelete) {
                    Label("Supprimer", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions pour le \(DayKey.withYear(entry.date))")
        }
        .padding(.vertical, NoopTheme.Space.xxs)
    }
}

private struct WeightEntrySheet: View {
    let date: String

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var isEditing: Bool

    private var kilograms: Double? { WeightLog.parse(text) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    Text("Poids du \(DayKey.inSentence(date))")
                        .font(.headline)
                        .foregroundStyle(NoopTheme.textPrimary)
                    field
                    origin
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                    if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, kilograms == nil {
                        Text("Entre un poids entre 30 et 300 kg.")
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.recoveryYellow)
                    }
                    Button(action: save) {
                        Text("Enregistrer")
                    }
                    .buttonStyle(.noopPrimary)
                    .disabled(kilograms == nil)
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .noopKeyboard()
            .background(NoopTheme.background)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            text = appState.tileValue(.weight, on: date)?.appFormatted(decimals: 1) ?? ""
            isEditing = true
        }
    }

    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            TextField("Poids", text: $text)
                .keyboardType(.decimalPad)
                .focused($isEditing)
                .font(.largeTitle.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .fixedSize()
                .noopField(isFocused: isEditing)
                .accessibilityLabel("Poids en kilogrammes")
            Text(verbatim: "kg")
                .font(.title3)
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture { isEditing = true }
    }

    /// Says where the prefilled value comes from, so an estimate never looks like an entry.
    private var origin: Text {
        if appState.weights.contains(where: { $0.date == date }) {
            return Text("Tu as saisi ce poids pour ce jour.")
        }
        if let earlier = appState.weights.last(where: { $0.date < date }) {
            return Text("Rien de saisi ce jour-là. Valeur proposée : ta saisie du \(DayKey.withYear(earlier.date)).")
        }
        if !text.isEmpty, let latest = appState.weights.last {
            return Text("Rien de saisi jusqu'à ce jour. Valeur proposée : ta saisie du \(DayKey.withYear(latest.date)).")
        }
        return appState.showsExamples
            ? Text("Tu n'as encore rien saisi. Cette valeur vient des données d'exemple.")
            : Text("Aucune pesée enregistrée jusqu'à ce jour.")
    }

    private func save() {
        guard let kilograms else { return }
        appState.saveWeight(kilograms, on: date)
        dismiss()
    }
}

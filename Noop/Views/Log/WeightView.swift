import NoopCore
import SwiftUI

struct WeightView: View {
    /// Day being logged. Without one, the day open on Vitals.
    var date: String?

    @Environment(AppState.self) private var appState
    @State private var days = 7

    private var loggedDate: String { date ?? appState.selectedDay.date }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopTheme.Space.m) {
                WeightEntryCard(date: loggedDate)
                WeightTrendCard(date: loggedDate, days: $days)
                WeightHistoryCard()
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(VitalsTile.weight.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeightEntryCard: View {
    let date: String

    @Environment(AppState.self) private var appState
    @State private var text = ""
    @FocusState private var isEditing: Bool

    private var kilograms: Double? { WeightLog.parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Poids du \(DayKey.inSentence(date))")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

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

            origin
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)

            if kilograms == nil {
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
        .noopCard()
        .onChange(of: date, initial: true) { prefill() }
        .onChange(of: appState.weights) { prefill() }
    }

    /// Says where the prefilled value comes from, so an estimate never looks like an entry.
    private var origin: Text {
        if appState.weights.contains(where: { $0.date == date }) {
            return Text("Tu as saisi ce poids pour ce jour.")
        }
        if let earlier = appState.weights.last(where: { $0.date < date }) {
            return Text("Rien de saisi ce jour-là. Valeur proposée : ta saisie du \(DayKey.withYear(earlier.date)).")
        }
        if let latest = appState.weights.last {
            return Text("Rien de saisi jusqu'à ce jour. Valeur proposée : ta saisie du \(DayKey.withYear(latest.date)).")
        }
        return switch appState.snapshot.mode {
        case .synthetic: Text("Tu n'as encore rien saisi. Cette valeur vient des données d'exemple.")
        case .live: Text("Tu n'as encore rien saisi. Cette valeur vient de ton profil WHOOP.")
        case .bluetooth: Text("Tu n'as encore rien saisi. Cette valeur est celle par défaut de l'app.")
        }
    }

    private func prefill() {
        text = appState.tileValue(.weight, on: date)?.appFormatted(decimals: 1) ?? ""
    }

    private func save() {
        guard let kilograms else { return }
        isEditing = false
        appState.saveWeight(kilograms, on: date)
    }
}

private struct WeightTrendCard: View {
    let date: String

    @Environment(AppState.self) private var appState
    @Binding var days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            PeriodPicker(days: $days)
            TrendChart(
                points: appState.trend(for: .weight, days: days, ending: date),
                color: NoopTheme.textPrimary,
                label: VitalsTile.weight.title,
                format: VitalsTile.weight.format
            )
        }
        .noopCard()
    }
}

private struct WeightHistoryCard: View {
    @Environment(AppState.self) private var appState
    @State private var entryToDelete: WeightEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            Text("Historique")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

            if appState.weights.isEmpty {
                Text("Aucune saisie pour l'instant. Tes poids enregistrés apparaîtront ici.")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            ForEach(appState.weights.reversed()) { entry in
                if entry.date != appState.weights.last?.date { Hairline() }
                WeightRow(entry: entry) { entryToDelete = entry }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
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
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(VitalsTile.weight.format(entry.kilograms))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(DayKey.withYear(entry.date))
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .tint(NoopTheme.recoveryRed)
            .accessibilityLabel("Supprimer la saisie du \(DayKey.withYear(entry.date))")
        }
    }
}

import NoopCore
import SwiftUI

struct WeightView: View {
    @State private var days = 7

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                WeightEntryCard()
                WeightTrendCard(days: $days)
                WeightHistoryCard()
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(VitalsTile.weight.title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct WeightEntryCard: View {
    @Environment(AppState.self) private var appState
    @State private var text = ""
    @FocusState private var isEditing: Bool

    private var date: String { appState.selectedDay.date }
    private var kilograms: Double? { WeightLog.parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Poids du \(LogDayLabel.long(date))")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                TextField("Poids", text: $text)
                    .keyboardType(.decimalPad)
                    .focused($isEditing)
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(minHeight: 44)
                    .accessibilityLabel("Poids en kilogrammes")
                Text(verbatim: "kg")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityHidden(true)
            }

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
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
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
            return Text("Rien de saisi ce jour-là. Valeur proposée : ta saisie du \(LogDayLabel.full(earlier.date)).")
        }
        if let latest = appState.weights.last {
            return Text("Rien de saisi jusqu'à ce jour. Valeur proposée : ta saisie du \(LogDayLabel.full(latest.date)).")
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
    @Environment(AppState.self) private var appState
    @Binding var days: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            PeriodPicker(days: $days)
            TrendChart(
                points: appState.trend(for: .weight, days: days),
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
        VStack(alignment: .leading, spacing: 8) {
            Text("Historique")
                .font(.headline)
                .foregroundStyle(NoopTheme.textPrimary)

            if appState.weights.isEmpty {
                Text("Aucune saisie pour l'instant. Tes poids enregistrés apparaîtront ici.")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }

            ForEach(appState.weights.reversed()) { entry in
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
            Text("\(VitalsTile.weight.format(entry.kilograms)), le \(LogDayLabel.full(entry.date))")
        }
    }
}

private struct WeightRow: View {
    let entry: WeightEntry
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(VitalsTile.weight.format(entry.kilograms))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                Text(LogDayLabel.full(entry.date))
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
            .accessibilityLabel("Supprimer la saisie du \(LogDayLabel.full(entry.date))")
        }
    }
}

/// Day keys are plain calendar dates: read and written in the same fixed time zone, they never shift.
enum LogDayLabel {
    static func long(_ key: String) -> String {
        format(key) { $0.weekday(.wide).day().month(.wide) }
    }

    static func full(_ key: String) -> String {
        format(key) { $0.day().month(.wide).year() }
    }

    private static func format(_ key: String, _ fields: (Date.FormatStyle) -> Date.FormatStyle) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return key }
        let base = Date.FormatStyle(locale: AppLocale.current, calendar: calendar, timeZone: .gmt)
        return date.formatted(fields(base))
    }
}

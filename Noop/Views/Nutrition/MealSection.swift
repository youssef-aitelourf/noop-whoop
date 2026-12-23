import NoopCore
import SwiftUI

/// One meal of the day: its name and calories, then its foods.
/// The body is several views on purpose, so that the lazy stack of the page builds rows as they come.
struct MealSection: View {
    let meal: Meal
    let entries: [NutritionEntry]
    /// False while the account cannot change anything.
    let canChange: Bool
    let deleting: Set<UUID>
    let add: () -> Void
    let open: (NutritionEntry) -> Void
    let delete: (NutritionEntry) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AccessibilityOptions.self) private var options

    var body: some View {
        header
        if entries.isEmpty {
            Text("Rien pour l'instant")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.vertical, NoopTheme.Space.xxs)
                .overlay(alignment: .top) { Hairline() }
        } else {
            ForEach(entries) { entry in
                row(entry)
            }
        }
    }

    private var header: some View {
        HStack(spacing: NoopTheme.Space.s) {
            if options.leftHanded { addButton }
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                title
                if !entries.isEmpty { macros }
            }
            if !options.leftHanded { addButton }
        }
        .frame(minHeight: 44)
        .padding(.top, NoopTheme.Space.l)
        .padding(.bottom, NoopTheme.Space.xs)
    }

    private var title: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }
        return layout {
            Text(meal.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !entries.isEmpty {
                Text(verbatim: dynamicTypeSize.isAccessibilitySize ? kcal.kcalText : NutritionFigure.text(kcal))
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .contentTransition(.numericText())
                    .accessibilityLabel(kcal.kcalText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    /// "P 16 g  G 45 g  L 8 g", for this meal alone.
    private var macros: some View {
        let sum = entries.reduce(Nutrients.zero) { $0 + $1.nutrients }
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))
        return layout {
            ForEach(Macro.allCases) { macro in
                Text(verbatim: "\(macro.letter)\u{00A0}\(macro.grams(in: sum).gramsText)")
                    .accessibilityLabel(Text(verbatim: "\(macro.title), \(macro.grams(in: sum).gramsText)"))
            }
        }
        .font(.footnote.monospacedDigit())
        .foregroundStyle(NoopTheme.textSecondary)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var addButton: some View {
        if canChange {
            Button(action: add) {
                Image(systemName: "plus")
            }
            .buttonStyle(.noopIcon)
            .accessibilityLabel("Ajouter un aliment, \(meal.title)")
        }
    }

    private func row(_ entry: NutritionEntry) -> some View {
        let isDeleting = deleting.contains(entry.id)
        return Button {
            open(entry)
        } label: {
            MealEntryRow(entry: entry, isBusy: isDeleting)
        }
        .buttonStyle(.pressable)
        .disabled(isDeleting)
        .contentShape(.contextMenuPreview, Rectangle())
        .contextMenu {
            if canChange, !isDeleting {
                Button("Modifier", systemImage: "pencil") { open(entry) }
                Button("Supprimer", systemImage: "trash", role: .destructive) { delete(entry) }
            }
        }
        .accessibilityLabel(Text(verbatim: "\(entry.foodName), \(entry.quantityText), \(entry.nutrients.kcal.kcalText)"))
        .accessibilityActions {
            if canChange, !isDeleting {
                Button("Supprimer") { delete(entry) }
            }
        }
        .overlay(alignment: .top) { Hairline() }
    }
}

import NoopCore
import SwiftUI

/// One meal of the day on a card of its color: calories, macros, then its foods.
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
    @ScaledMetric(relativeTo: .title3) private var iconSide = 34.0

    private var tint: Tint { meal.tint }
    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                header
                if entries.isEmpty {
                    Text("Rien pour l'instant")
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textSecondary)
                } else {
                    macros
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NoopTheme.Space.m)
            .padding(.vertical, NoopTheme.Space.s)
            // The rows reach the edges of the card, so that their menu preview has margins.
            ForEach(entries) { entry in
                row(entry)
            }
        }
        .padding(.bottom, entries.isEmpty ? 0 : NoopTheme.Space.xxs)
        .noopTintedCard(tint, padding: 0)
    }

    // MARK: Header

    @ViewBuilder
    private var header: some View {
        if isStacked {
            // The title takes the whole width under the icon and the button.
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                HStack(spacing: NoopTheme.Space.s) {
                    if options.leftHanded { addButton }
                    icon
                    Spacer(minLength: 0)
                    if !options.leftHanded { addButton }
                }
                title
            }
        } else {
            HStack(spacing: NoopTheme.Space.s) {
                if options.leftHanded { addButton }
                icon
                title
                if !options.leftHanded { addButton }
            }
        }
    }

    private var icon: some View {
        let side = min(iconSide, 52)
        return Image(systemName: meal.symbol)
            .resizable()
            .scaledToFit()
            .frame(width: side * 0.55, height: side * 0.55)
            .foregroundStyle(tint.ink)
            .frame(width: side, height: side)
            .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
            .accessibilityHidden(true)
    }

    private var title: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: NoopTheme.Space.xxs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s))
        let kcal = entries.reduce(0) { $0 + $1.nutrients.kcal }
        return layout {
            Text(meal.title)
                .font(.title3.weight(.bold))
                .foregroundStyle(tint.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !entries.isEmpty {
                Text(verbatim: isStacked ? kcal.kcalText : NutritionFigure.text(kcal))
                    .font(.body.weight(.bold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .contentTransition(.numericText())
                    .accessibilityLabel(kcal.kcalText)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var addButton: some View {
        if canChange {
            Button(action: add) {
                Image(systemName: "plus")
            }
            .buttonStyle(.noopIcon(ink: tint.ink, fill: NoopTheme.background))
            .accessibilityLabel("Ajouter un aliment, \(meal.title)")
        }
    }

    // MARK: Macros

    /// Three equal boxes for this meal alone, one under the other at accessibility sizes.
    private var macros: some View {
        let sum = entries.reduce(Nutrients.zero) { $0 + $1.nutrients }
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.xs))
        return layout {
            ForEach(Macro.allCases) { macro in
                box(macro, grams: macro.grams(in: sum))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func box(_ macro: Macro, grams: Double) -> some View {
        VStack(alignment: isStacked ? .leading : .center, spacing: 0) {
            Text(verbatim: grams.gramsText)
                .font(.headline.monospacedDigit())
                .foregroundStyle(macro.color)
                .contentTransition(.numericText())
            Text(macro.title)
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: isStacked ? .leading : .center)
        .padding(.horizontal, isStacked ? NoopTheme.Space.s : NoopTheme.Space.xxs)
        .padding(.vertical, NoopTheme.Space.xs)
        .background(NoopTheme.background, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(macro.title), \(grams.gramsText)"))
    }

    // MARK: Foods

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
        .accessibilityLabel(Text(verbatim: spoken(entry)))
        .accessibilityActions {
            if canChange, !isDeleting {
                Button("Supprimer") { delete(entry) }
            }
        }
        .overlay(alignment: .top) {
            Hairline().padding(.horizontal, NoopTheme.Space.m)
        }
    }

    private func spoken(_ entry: NutritionEntry) -> String {
        let macros = Macro.allCases.map { "\($0.title) \($0.grams(in: entry.nutrients).gramsText)" }
        return ([entry.foodName, entry.quantityText, entry.nutrients.kcal.kcalText] + macros).joined(separator: ", ")
    }
}

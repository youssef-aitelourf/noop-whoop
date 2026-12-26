import NoopCore
import SwiftUI

/// One meal of the day on a card of its color: calories, macros, then its foods.
struct MealSection: View {
    let meal: Meal
    let date: String
    let entries: [NutritionEntry]
    /// False while the account cannot change anything.
    let canChange: Bool
    let deleting: Set<UUID>
    /// A way to add food was picked, for the day shown when the menu opened.
    let choose: (AddFoodMenu.Choice, String) -> Void
    /// Only now can the next screen be presented.
    let menuClosed: () -> Void
    let open: (NutritionEntry) -> Void
    let delete: (NutritionEntry) -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AccessibilityOptions.self) private var options
    @ScaledMetric(relativeTo: .title3) private var iconSide = 34.0

    @State private var showsMenu = false
    @State private var menuDate = ""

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
                    MacroBoxes(nutrients: entries.reduce(.zero) { $0 + $1.nutrients })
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
            Button {
                menuDate = date
                showsMenu = true
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(.noopIcon(ink: tint.ink, fill: NoopTheme.background))
            .accessibilityLabel("Ajouter un aliment, \(meal.title)")
            .popover(isPresented: $showsMenu) {
                AddFoodPopover { choice in
                    choose(choice, menuDate)
                    showsMenu = false
                }
                // A popover has no onDismiss: a sheet asked for while it is up would be dropped.
                .onDisappear(perform: menuClosed)
            }
        }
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
        ([entry.foodName, entry.quantityText, entry.nutrients.kcal.kcalText] + entry.nutrients.spokenMacros)
            .joined(separator: ", ")
    }
}

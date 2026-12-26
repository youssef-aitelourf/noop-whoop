import SwiftUI

/// The three ways to add food, on a sheet as tall as its content.
struct AddFoodMenu: View {
    enum Choice: CaseIterable, Identifiable {
        case search, scan, describe

        var id: Self { self }

        var title: LocalizedStringKey {
            switch self {
            case .search: "Chercher"
            case .scan: "Scanner"
            case .describe: "Décrire"
            }
        }

        var symbol: String {
            switch self {
            case .search: "magnifyingglass"
            case .scan: "barcode.viewfinder"
            case .describe: "mic.fill"
            }
        }

        var tint: Tint {
            switch self {
            case .search: NoopTheme.Tints.breakfast
            case .scan: NoopTheme.Tints.lunch
            case .describe: NoopTheme.Tints.sleep
            }
        }
    }

    let choose: (Choice) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// A first guess, replaced by the measure.
    @State private var height: CGFloat = 220

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(spacing: NoopTheme.Space.m) {
                HStack {
                    Text("Ajouter")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(NoopTheme.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.noopIcon)
                    .accessibilityLabel("Fermer")
                }
                tiles
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.top, NoopTheme.Space.l)
            .padding(.bottom, NoopTheme.Space.xs)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(NoopTheme.background)
    }

    private var tiles: some View {
        let layout = isStacked
            ? AnyLayout(VStackLayout(spacing: NoopTheme.Space.s))
            : AnyLayout(HStackLayout(spacing: NoopTheme.Space.s))
        return layout {
            ForEach(Choice.allCases) { choice in
                tile(choice)
            }
        }
        // The three as tall as the tallest.
        .fixedSize(horizontal: false, vertical: true)
    }

    private func tile(_ choice: Choice) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        let layout = isStacked
            ? AnyLayout(HStackLayout(spacing: NoopTheme.Space.m))
            : AnyLayout(VStackLayout(spacing: NoopTheme.Space.xs))
        return Button {
            choose(choice)
        } label: {
            layout {
                Image(systemName: choice.symbol)
                    .font(.title)
                    .accessibilityHidden(true)
                Text(choice.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(isStacked ? nil : 1)
                    .minimumScaleFactor(0.8)
                if isStacked { Spacer(minLength: 0) }
            }
            .foregroundStyle(choice.tint.ink)
            .padding(NoopTheme.Space.s)
            .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity)
            .background(choice.tint.fill, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
    }
}

/// The same three ways, floating beside the + of a meal.
struct AddFoodPopover: View {
    let choose: (AddFoodMenu.Choice) -> Void

    @ScaledMetric(relativeTo: .body) private var iconSide = 40.0

    var body: some View {
        // Scrolls only when the largest texts do not fit.
        ViewThatFits(in: .vertical) {
            rows
            ScrollView { rows }
        }
        .presentationCompactAdaptation(.popover)
    }

    private var rows: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            ForEach(AddFoodMenu.Choice.allCases) { choice in
                row(choice)
            }
        }
        .padding(NoopTheme.Space.m)
        .frame(minWidth: 220)
    }

    private func row(_ choice: AddFoodMenu.Choice) -> some View {
        let side = min(iconSide, 56)
        return Button {
            choose(choice)
        } label: {
            HStack(spacing: NoopTheme.Space.s) {
                Image(systemName: choice.symbol)
                    .resizable()
                    .scaledToFit()
                    .frame(width: side * 0.48, height: side * 0.48)
                    .foregroundStyle(choice.tint.ink)
                    .frame(width: side, height: side)
                    .background(choice.tint.fill, in: Circle())
                    .noopContrastOutline(Circle())
                    .accessibilityHidden(true)
                Text(choice.title)
                    .foregroundStyle(NoopTheme.textPrimary)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
}

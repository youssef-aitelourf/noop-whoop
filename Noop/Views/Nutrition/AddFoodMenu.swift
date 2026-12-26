import SwiftUI

/// The three ways to add food.
enum AddFoodMenu {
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
}

/// They float beside the + of a meal.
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

import NoopCore
import SwiftUI

/// Shaped like the summary card and the four meals, neutral until there is something to say.
struct NutritionSkeleton: View {
    @Environment(AccessibilityOptions.self) private var options

    var body: some View {
        VStack(spacing: NoopTheme.Space.s) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: "0 000 kcal")
                    .font(.title)
                ForEach(Macro.allCases) { macro in
                    HStack(spacing: NoopTheme.Space.xs) {
                        MacroBadge(macro)
                        NotchBar(fraction: 0, color: NoopTheme.track)
                        Text(verbatim: "00 / 000 g")
                            .font(.subheadline)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard(padding: NoopTheme.Space.screen)
            .padding(.bottom, NoopTheme.Space.m - NoopTheme.Space.s)
            ForEach(Meal.allCases) { meal in
                VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                    HStack(spacing: NoopTheme.Space.s) {
                        if options.leftHanded { button }
                        RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous)
                            .fill(NoopTheme.track)
                            .frame(width: 34, height: 34)
                        Text(meal.title)
                            .font(.title3.weight(.bold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !options.leftHanded { button }
                    }
                    Text("Rien pour l'instant")
                        .font(.subheadline)
                }
                .padding(.horizontal, NoopTheme.Space.m)
                .padding(.vertical, NoopTheme.Space.s)
                .noopCard(padding: 0)
            }
        }
        .skeleton()
    }

    private var button: some View {
        Circle()
            .fill(NoopTheme.track)
            .frame(width: 44, height: 44)
    }
}

import NoopCore
import SwiftUI

/// Shaped like the summary card and the four meals.
struct NutritionSkeleton: View {
    @Environment(AccessibilityOptions.self) private var options

    var body: some View {
        VStack(spacing: 0) {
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
            ForEach(Meal.allCases) { meal in
                HStack(spacing: NoopTheme.Space.s) {
                    if options.leftHanded { button }
                    Text(meal.title)
                        .font(.title3.weight(.bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !options.leftHanded { button }
                }
                .padding(.top, NoopTheme.Space.l)
                .padding(.bottom, NoopTheme.Space.xs)
                Hairline()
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

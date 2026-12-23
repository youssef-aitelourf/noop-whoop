import SwiftUI

/// Placeholder of a list of foods while it loads.
struct FoodRowsSkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { _ in
                HStack {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        Text(verbatim: "Nom de cet aliment")
                        Text(verbatim: "Marque")
                            .font(.footnote)
                    }
                    Spacer(minLength: NoopTheme.Space.s)
                    Text(verbatim: "000,0 kcal")
                }
                .padding(.vertical, NoopTheme.Space.s)
            }
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .noopCard(padding: 0)
        .skeleton()
    }
}

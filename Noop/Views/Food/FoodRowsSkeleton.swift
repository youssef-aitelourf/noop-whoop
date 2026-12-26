import SwiftUI

/// Placeholder of a list of foods while it loads.
struct FoodRowsSkeleton: View {
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: "Nom de cet aliment")
                        Spacer(minLength: NoopTheme.Space.s)
                        Text(verbatim: "000,0 kcal")
                    }
                    Text(verbatim: "Marque")
                        .font(.footnote)
                    Text(verbatim: "100 g   P 00   G 00   L 00")
                        .font(.subheadline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, NoopTheme.Space.s)
            }
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .noopCard(padding: 0)
        .skeleton()
    }
}

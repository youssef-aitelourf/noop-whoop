import SwiftUI

/// Placeholder of the food cards of a proposal. Neutral: no meal is known yet.
struct SentenceRowsSkeleton: View {
    var body: some View {
        VStack(spacing: NoopTheme.Space.s) {
            ForEach(0..<3, id: \.self) { _ in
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
                .noopCard(padding: NoopTheme.Space.s)
            }
        }
        .skeleton()
    }
}

import SwiftUI

/// Horizontal bar split in proportion to each segment's amount. The legend carries the values.
struct SegmentBar: View {
    let segments: [(amount: Int, color: Color)]

    var body: some View {
        let shown = segments.filter { $0.amount > 0 }
        let total = max(shown.reduce(0) { $0 + $1.amount }, 1)
        GeometryReader { geometry in
            HStack(spacing: 0) {
                ForEach(shown.indices, id: \.self) { index in
                    shown[index].color
                        .frame(width: geometry.size.width * Double(shown[index].amount) / Double(total))
                }
            }
        }
        .frame(height: 12)
        .background(NoopTheme.track)
        .clipShape(Capsule())
        .noopContrastOutline(Capsule())
        .accessibilityHidden(true)
    }
}

struct LegendItem: View {
    let name: String
    let value: String
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text("\(name) : \(value)")
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
        }
        .accessibilityElement(children: .combine)
    }
}

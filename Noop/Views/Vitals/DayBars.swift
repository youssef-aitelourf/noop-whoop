import SwiftUI

/// The small bars of a card: one per day, the selected one filled, a track where there is nothing.
struct DayBars: View {
    let days: [(date: String, value: Double?)]
    let selected: String
    let color: Color
    var spacing = NoopTheme.Space.xs

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.barTrack) private var track

    private static let height: CGFloat = 56

    var body: some View {
        let top = max(1, days.compactMap(\.value).max() ?? 0)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(days, id: \.date) { day in
                let isSelected = day.date == selected
                VStack(spacing: NoopTheme.Space.xxs) {
                    Color.clear
                        .frame(height: Self.height)
                        .overlay(alignment: .bottom) {
                            if let value = day.value, value > 0 {
                                shape
                                    .fill(isSelected ? color : .clear)
                                    .overlay { shape.strokeBorder(color, lineWidth: NoopTheme.outlineWidth) }
                                    .frame(height: max(6, Self.height * CGFloat(value / top)))
                            } else {
                                Capsule()
                                    .fill(track)
                                    .frame(height: 4)
                            }
                        }
                        .frame(maxWidth: 14)
                    Text(verbatim: DayKey.format(day.date, .dateTime.weekday(.narrow)))
                        .font(.footnote.weight(isSelected ? .bold : .regular))
                        .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                        // One letter: always whole, never smaller.
                        .fixedSize()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: selected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

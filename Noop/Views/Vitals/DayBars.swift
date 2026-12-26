import NoopCore
import SwiftUI

/// The small bars of a card: one per day, the selected one filled, a track where there is nothing.
struct DayBars: View {
    let days: [TrendPoint]
    let selected: String
    let color: Color
    /// A color that depends on the value, such as the zone of a recovery.
    var valueColor: ((Double) -> Color)?
    /// Full height. The highest value when nil.
    var maximum: Double?
    var spacing = NoopTheme.Space.xs
    /// Lower than the full height, the bars take what the card leaves them.
    var minHeight: CGFloat = 56
    var showsLetters = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.barTrack) private var track

    private static let height: CGFloat = 56

    var body: some View {
        let top = maximum ?? max(1, days.compactMap(\.value).max() ?? 0)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
        // A few days have room for wider bars.
        let width: CGFloat = days.count <= 3 ? 28 : 14
        HStack(alignment: .bottom, spacing: spacing) {
            ForEach(days) { day in
                let isSelected = day.date == selected
                VStack(spacing: NoopTheme.Space.xxs) {
                    GeometryReader { geometry in
                        let full = geometry.size.height
                        Group {
                            if let value = day.value, value > 0 {
                                let ink = valueColor?(value) ?? color
                                shape
                                    .fill(isSelected ? ink : .clear)
                                    .overlay { shape.strokeBorder(ink, lineWidth: NoopTheme.outlineWidth) }
                                    .frame(height: max(6, full * CGFloat(min(1, value / top))))
                            } else {
                                Capsule()
                                    .fill(track)
                                    .frame(height: 4)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    .frame(minHeight: minHeight, idealHeight: Self.height, maxHeight: Self.height)
                    .frame(maxWidth: width)
                    if showsLetters {
                        DayLetter(date: day.date, isSelected: isSelected)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .animation(reduceMotion ? nil : .snappy, value: selected)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

/// A line over a few days, each point above the letter of its day.
struct DayLine: View {
    let days: [TrendPoint]
    let selected: String
    let color: Color

    var body: some View {
        VStack(spacing: NoopTheme.Space.xxs) {
            MiniLine(values: days.map(\.value), color: color, isInColumns: true)
            HStack(spacing: 0) {
                ForEach(days) { day in
                    DayLetter(date: day.date, isSelected: day.date == selected)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }
}

private struct DayLetter: View {
    let date: String
    let isSelected: Bool

    var body: some View {
        Text(verbatim: DayKey.format(date, .dateTime.weekday(.narrow)))
            .font(.footnote.weight(isSelected ? .bold : .regular))
            .foregroundStyle(isSelected ? NoopTheme.textPrimary : NoopTheme.textSecondary)
            // One letter: always whole, never smaller.
            .fixedSize()
    }
}

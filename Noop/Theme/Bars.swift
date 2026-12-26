import SwiftUI

extension EnvironmentValues {
    /// The empty part of a bar.
    @Entry var barTrack = NoopTheme.track
}

/// Bar of a figure against its scale, all values from 0 to 1.
struct NotchBar: View {
    let fraction: Double
    let color: Color
    /// An average: a vertical line.
    var mark: Double?
    /// A target: a bracket.
    var target: ClosedRange<Double>?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.barTrack) private var track

    private static let height: CGFloat = 12
    private static let markHeight: CGFloat = 22
    private static let line: CGFloat = 3

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
            ZStack(alignment: .leading) {
                shape
                    .fill(track)
                    .overlay(alignment: .leading) {
                        shape
                            .fill(color)
                            .frame(width: width * clamped(fraction))
                            .animation(reduceMotion ? nil : .snappy, value: fraction)
                    }
                    .overlay {
                        if contrast == .increased { shape.strokeBorder(NoopTheme.outline, lineWidth: 1) }
                    }
                    .frame(height: Self.height)
                if let mark {
                    Rectangle()
                        .fill(NoopTheme.textPrimary)
                        .frame(width: Self.line, height: Self.markHeight)
                        // A gap, so the line stands out on a fill close to its color.
                        .padding(.horizontal, 2)
                        .background(NoopTheme.background)
                        .offset(x: min(max(0, width * clamped(mark) - Self.line / 2 - 2), width - Self.line - 4))
                }
                if let target {
                    let start = width * clamped(target.lowerBound)
                    Bracket()
                        .stroke(NoopTheme.textPrimary, lineWidth: Self.line)
                        .frame(
                            width: max(Self.line * 3, width * clamped(target.upperBound) - start),
                            height: Self.markHeight - Self.line
                        )
                        .offset(x: start)
                }
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: mark == nil && target == nil ? Self.height : Self.markHeight)
        .accessibilityHidden(true)
    }

    private struct Bracket: Shape {
        func path(in rect: CGRect) -> Path {
            Path { path in
                path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            }
        }
    }
}

/// Where today's value sits against the usual range, all values from 0 to 1.
struct RangeBar: View {
    let value: Double
    let usual: ClosedRange<Double>
    let color: Color

    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.barTrack) private var track

    private static let dot: CGFloat = 16

    var body: some View {
        GeometryReader { geometry in
            // Line, band and dot share one scale, inset so the dot never leaves the bar.
            let span = geometry.size.width - Self.dot
            let start = Self.dot / 2 + span * clamped(usual.lowerBound)
            let end = Self.dot / 2 + span * clamped(usual.upperBound)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(track)
                    .overlay {
                        if contrast == .increased { Capsule().strokeBorder(NoopTheme.outline, lineWidth: 1) }
                    }
                    .frame(height: 6)
                RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
                    .fill(NoopTheme.textMuted)
                    .frame(width: max(4, end - start), height: 12)
                    .offset(x: start)
                Circle()
                    .fill(color)
                    .frame(width: Self.dot, height: Self.dot)
                    .padding(3)
                    .background(NoopTheme.background, in: Circle())
                    .offset(x: span * clamped(value) - 3)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: Self.dot + 6)
        .accessibilityHidden(true)
    }
}

/// A few days as small bars in a tile. A day without data stays empty.
struct MiniBars: View {
    let values: [Double?]
    /// One per value; the last one repeats if there are fewer.
    let colors: [Color]
    /// The last day filled, the others outlined.
    var highlightsLast = true
    /// Full height. The highest value when nil.
    var maximum: Double?
    /// Under each bar, such as the initial of the day.
    var labels: [String] = []
    var height: CGFloat = 56


    var body: some View {
        let top = maximum ?? values.compactMap { $0 }.max() ?? 0
        HStack(alignment: .bottom, spacing: NoopTheme.Space.xs) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                let isLast = index == values.count - 1
                VStack(spacing: NoopTheme.Space.xxs) {
                    bar(value, of: top, color: color(at: index), isFilled: !highlightsLast || isLast)
                    if labels.indices.contains(index) {
                        Text(verbatim: labels[index])
                            .font(.footnote.weight(highlightsLast && isLast ? .bold : .regular))
                            .foregroundStyle(isLast ? NoopTheme.textPrimary : NoopTheme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityHidden(true)
    }

    private func color(at index: Int) -> Color {
        colors.indices.contains(index) ? colors[index] : colors.last ?? NoopTheme.textPrimary
    }

    private func bar(_ value: Double?, of top: Double, color: Color, isFilled: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.bar, style: .continuous)
        return Color.clear
            .frame(height: height)
            .overlay(alignment: .bottom) {
                if let value, top > 0 {
                    shape
                        .fill(isFilled ? color : .clear)
                        .overlay { shape.strokeBorder(color, lineWidth: NoopTheme.outlineWidth) }
                        .frame(height: max(6, height * clamped(value / top)))
                }
            }
            .frame(maxWidth: 14)
    }
}

/// A short trend in a tile, broken where a day has no data, today as a dot.
struct MiniLine: View {
    let values: [Double?]
    var color: Color = NoopTheme.textPrimary
    var height: CGFloat = 36

    private nonisolated static let dot: CGFloat = 8

    var body: some View {
        Canvas { context, size in
            let known = values.compactMap { $0 }
            guard let low = known.min(), let high = known.max() else { return }
            let inset = Self.dot / 2
            func point(_ index: Int, _ value: Double) -> CGPoint {
                let x = values.count > 1 ? Double(index) / Double(values.count - 1) : 0.5
                // A flat series runs through the middle.
                let y = high > low ? (value - low) / (high - low) : 0.5
                return CGPoint(
                    x: inset + x * (size.width - Self.dot),
                    y: size.height - inset - y * (size.height - Self.dot)
                )
            }
            var line = Path()
            var isDrawing = false
            for (index, value) in values.enumerated() {
                guard let value else {
                    isDrawing = false
                    continue
                }
                let next = point(index, value)
                if isDrawing {
                    line.addLine(to: next)
                } else {
                    line.move(to: next)
                    // A day alone between two gaps has no line: a dot, large enough to be seen.
                    if index + 1 >= values.count || values[index + 1] == nil {
                        context.fill(
                            Path(ellipseIn: CGRect(x: next.x - 2.5, y: next.y - 2.5, width: 5, height: 5)),
                            with: .color(color)
                        )
                    }
                }
                isDrawing = true
            }
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            if let index = values.lastIndex(where: { $0 != nil }), let value = values[index] {
                let center = point(index, value)
                let rect = CGRect(x: center.x - inset, y: center.y - inset, width: Self.dot, height: Self.dot)
                context.fill(Path(ellipseIn: rect), with: .color(color))
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

private func clamped(_ fraction: Double) -> Double {
    min(1, max(0, fraction))
}

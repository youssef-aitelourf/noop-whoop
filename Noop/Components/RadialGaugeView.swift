import SwiftUI

/// Jauge circulaire athlétique de 270° (ouverte vers le bas), inspirée WHOOP.
struct RadialGaugeView: View {
    let value: Double
    let max: Double
    let displayValue: String
    let label: String
    let sublabel: String
    let color: Color
    var size: CGFloat = 152
    var lineWidth: CGFloat = 12
    var targetRange: ClosedRange<Double>? = nil

    /// Portion de cercle occupée par l'arc (270°).
    private static let arcSpan: Double = 0.75
    private static let track = Color(hex: 0x1A1E29)

    @State private var animatedFraction: Double = 0

    private var targetFraction: Double {
        guard max > 0 else { return 0 }
        return Swift.min(Swift.max(value / max, 0), 1)
    }

    var body: some View {
        ZStack {
            ZStack {
                // Piste
                arc(from: 0, to: 1)
                    .stroke(Self.track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                // Bande cible (Strain optimal)
                if let range = targetRange, max > 0 {
                    let lo = Swift.min(Swift.max(range.lowerBound / max, 0), 1)
                    let hi = Swift.min(Swift.max(range.upperBound / max, 0), 1)
                    if hi > lo {
                        arc(from: lo, to: hi)
                            .stroke(
                                color.opacity(0.28),
                                style: StrokeStyle(lineWidth: lineWidth + 6, lineCap: .butt)
                            )
                    }
                }

                // Arc actif
                if animatedFraction > 0.001 {
                    arc(from: 0, to: animatedFraction)
                        .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                        .shadow(color: color.opacity(0.55), radius: lineWidth * 0.8)
                }
            }
            .padding(lineWidth / 2 + 3)

            centerContent
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) { animatedFraction = targetFraction }
        }
        .onChange(of: targetFraction) { _, newValue in
            withAnimation(.easeInOut(duration: 0.7)) { animatedFraction = newValue }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(displayValue), \(sublabel)")
    }

    private var centerContent: some View {
        VStack(spacing: size * 0.01) {
            Text(displayValue)
                .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(label.uppercased())
                .font(.system(size: Swift.max(9, size * 0.075), weight: .semibold, design: .rounded))
                .tracking(1.4)
                .foregroundStyle(NoopTheme.textSecondary)
                .lineLimit(1)
            Text(sublabel)
                .font(.system(size: Swift.max(9, size * 0.07), weight: .medium, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, lineWidth + 6)
        .offset(y: size * 0.02)
    }

    /// Sous-arc de l'arc de 270°, `from`/`to` exprimés en fraction [0, 1] de l'arc.
    private func arc(from: Double, to: Double) -> some Shape {
        Circle()
            .trim(from: from * Self.arcSpan, to: to * Self.arcSpan)
            .rotation(.degrees(135))
    }
}

#Preview {
    HStack(spacing: 20) {
        RadialGaugeView(
            value: 78, max: 100, displayValue: "78%", label: "Recovery",
            sublabel: "Zone Verte", color: NoopTheme.recoveryGreen
        )
        RadialGaugeView(
            value: 12.4, max: 21, displayValue: "12.4", label: "Strain",
            sublabel: "Cible 10–14", color: NoopTheme.strainCyan, targetRange: 10...14
        )
    }
    .padding()
    .background(NoopTheme.background)
}

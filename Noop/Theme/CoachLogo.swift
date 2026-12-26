import SwiftUI

/// The mark of the coach: the rings of the app icon around their dot.
struct CoachLogo: View {
    /// Stands for this drawing where an SF Symbol name is expected.
    nonisolated static let symbol = "noop.coach"

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let width = side * 0.13
            func ring(_ radius: Double, from start: Double, to end: Double, _ color: Color) {
                var arc = Path()
                arc.addArc(
                    center: center, radius: side * radius,
                    startAngle: .degrees(start), endAngle: .degrees(end), clockwise: false
                )
                context.stroke(arc, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
            }
            ring(0.43, from: 205, to: 405, NoopTheme.Tints.recoveryHigh.ink)
            ring(0.24, from: 63, to: 280, NoopTheme.Tints.activity.ink)
            let dot = side * 0.075
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - dot, y: center.y - dot, width: dot * 2, height: dot * 2)),
                with: .color(NoopTheme.textPrimary)
            )
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

import NoopCore
import SwiftUI

/// A small battery with its percent written inside (sketch croquis-batterie, 31/12/2026).
/// Fixed size: it must fit in the round top-bar button at every text size.
struct BatteryGlyph: View {
    let level: BatteryLevel

    @Environment(\.colorSchemeContrast) private var contrast

    private let width: CGFloat = 24
    private let height: CGFloat = 13
    private let line: CGFloat = 1.6

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5)
                    .strokeBorder(tint, lineWidth: line)
                RoundedRectangle(cornerRadius: 1.8)
                    .fill(tint.opacity(contrast == .increased ? 0.2 : 0.28))
                    .frame(width: max(0, (width - 2 * (line + 1)) * level.fill))
                    .padding(line + 1)
                Text(verbatim: "\(level.percent)")
                    .font(.system(size: level.percent == 100 ? 8 : 9, weight: .heavy).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .padding(.horizontal, line)
                    .frame(maxWidth: .infinity)
            }
            .frame(width: width, height: height)
            RoundedRectangle(cornerRadius: 1)
                .fill(tint)
                .frame(width: 2, height: 4)
        }
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }

    private var tint: Color {
        switch level.alert {
        case .low: NoopTheme.Tints.recoveryLow.ink
        case .medium: NoopTheme.Tints.recoveryMedium.ink
        case .normal: NoopTheme.textPrimary
        }
    }
}

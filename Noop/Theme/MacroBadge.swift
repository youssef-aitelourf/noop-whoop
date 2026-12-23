import SwiftUI

/// The letter of a macro in a square of its color.
struct MacroBadge: View {
    private let macro: Macro

    @ScaledMetric(relativeTo: .footnote) private var side = 22.0

    init(_ macro: Macro) {
        self.macro = macro
    }

    var body: some View {
        Text(verbatim: macro.letter)
            .font(.footnote.weight(.bold))
            .foregroundStyle(NoopTheme.onAccent)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: side, height: side)
            .background(macro.color, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.badge, style: .continuous))
            .accessibilityLabel(macro.title)
    }
}

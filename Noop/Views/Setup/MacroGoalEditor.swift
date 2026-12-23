import NoopCore
import SwiftUI

/// Edits the three macros in grams, with the calories they add up to.
struct MacroGoalEditor: View {
    @Binding var targets: MacroTargets

    @FocusState private var focus: Macro?

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text(verbatim: targets.kcal.wholeKcalText)
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityLabel("Total : \(targets.kcal.wholeKcalText)")
                SegmentBar(segments: Macro.allCases.map {
                    (amount: Int(($0.grams(in: targets) * $0.kcalPerGram).rounded()), color: $0.fillColor)
                })
            }
            ForEach(Macro.allCases) { macro in
                Hairline()
                MacroGoalRow(macro: macro, targets: $targets, focus: $focus)
            }
        }
        .noopCard()
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("OK") { focus = nil }
            }
        }
    }
}

import NoopCore
import SwiftUI

struct PeriodPicker: View {
    @Binding var period: TrendPeriod

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Six choices: on two rows when large text leaves no room on one.
        ViewThatFits(in: .horizontal) {
            row(TrendPeriod.allCases)
            VStack(spacing: NoopTheme.Space.xxs) {
                row(Array(TrendPeriod.allCases.prefix(3)))
                row(Array(TrendPeriod.allCases.suffix(3)))
            }
        }
        .padding(NoopTheme.Space.xxs)
        .background(NoopTheme.card, in: shape)
        .noopContrastOutline(shape)
        .noopFeedback(.selection, trigger: period)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 26, style: .continuous)
    }

    private func row(_ options: [TrendPeriod]) -> some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            ForEach(options, id: \.self) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { period = option }
                } label: {
                    Text(verbatim: option.shortName)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(option == period ? NoopTheme.onAccent : NoopTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .frame(minWidth: 44)
                        .background(option == period ? NoopTheme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(option.spokenName)
                .accessibilityAddTraits(option == period ? .isSelected : [])
            }
        }
    }
}

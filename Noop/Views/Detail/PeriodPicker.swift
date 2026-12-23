import SwiftUI

struct PeriodPicker: View {
    @Binding var days: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            ForEach([7, 14, 30], id: \.self) { option in
                Button {
                    withAnimation(reduceMotion ? nil : .snappy) { days = option }
                } label: {
                    Text("\(option) jours")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .foregroundStyle(option == days ? NoopTheme.onAccent : NoopTheme.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(option == days ? NoopTheme.accent : .clear, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(option == days ? .isSelected : [])
                .accessibilityShowsLargeContentViewer {
                    Text("\(option) jours")
                }
            }
        }
        .padding(NoopTheme.Space.xxs)
        .background(NoopTheme.card, in: Capsule())
        .noopContrastOutline(Capsule())
        // Three choices side by side: larger labels would not fit.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .noopFeedback(.selection, trigger: days)
    }
}

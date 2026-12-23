import SwiftUI

/// Previous day, date, next day.
struct DaySwitcher: View {
    let date: String
    var canGoBack = true
    let canGoForward: Bool
    /// -1 or +1.
    let move: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Haptic only on a tap, not when the day changes on its own.
    @State private var taps = 0

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            arrow("chevron.left", label: "Jour précédent", enabled: canGoBack, offset: -1)
            Text(label)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityShowsLargeContentViewer {
                    Text(DayKey.long(date))
                }
                .frame(maxWidth: .infinity)
                .accessibilityLabel(DayKey.long(date))
            arrow("chevron.right", label: "Jour suivant", enabled: canGoForward, offset: 1)
        }
        .noopFeedback(.selection, trigger: taps)
    }

    /// Abbreviated at the accessibility sizes, where the long form takes three lines.
    private var label: String {
        typeSize.isAccessibilitySize
            ? DayKey.format(date, .dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : DayKey.long(date)
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, enabled: Bool, offset: Int) -> some View {
        Button {
            taps += 1
            move(offset)
        } label: {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .accessibilityShowsLargeContentViewer {
            Label(label, systemImage: symbol)
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

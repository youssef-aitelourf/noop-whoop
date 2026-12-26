import SwiftUI

/// Previous day, date, next day. On a past day the date leads back to today.
struct DaySwitcher: View {
    let date: String
    var canGoBack = true
    let canGoForward: Bool
    let goToToday: () -> Void
    /// -1 or +1.
    let move: (Int) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    /// Haptic only on a tap, not when the day changes on its own.
    @State private var taps = 0

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            arrow("chevron.left", label: "Jour précédent", enabled: canGoBack, offset: -1)
            middle
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .frame(maxWidth: .infinity)
            arrow("chevron.right", label: "Jour suivant", enabled: canGoForward, offset: 1)
        }
        .noopFeedback(.selection, trigger: taps)
    }

    @ViewBuilder
    private var middle: some View {
        if canGoForward {
            Button {
                taps += 1
                goToToday()
            } label: {
                // As tall as the arrows at the default size: the page does not move.
                VStack(spacing: 0) {
                    day(lines: 1)
                    HStack(spacing: NoopTheme.Space.xxs) {
                        Image(systemName: "arrow.uturn.backward")
                        Text("Revenir à aujourd'hui")
                            .multilineTextAlignment(.center)
                            .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                            .minimumScaleFactor(0.6)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.accent)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityShowsLargeContentViewer {
                Label("Revenir à aujourd'hui", systemImage: "arrow.uturn.backward")
            }
            .accessibilityLabel("Revenir à aujourd'hui")
            .accessibilityValue(DayKey.long(date))
        } else {
            day(lines: 2)
                .accessibilityShowsLargeContentViewer {
                    Text(DayKey.long(date))
                }
                .accessibilityLabel(DayKey.long(date))
        }
    }

    private func day(lines: Int) -> some View {
        Text(label)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(0.6)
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

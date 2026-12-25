import NoopCore
import SwiftUI

/// The dates of the period between two arrows, over a chart that swipes from one period to the next.
struct PeriodBrowser<Content: View>: View {
    @Binding var browse: TrendBrowse
    let history: TrendHistory
    @ViewBuilder var content: Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Counts the moves, so that only they slide the chart: a change of length does not.
    @State private var moves = 0
    @State private var entering = Edge.leading

    /// The system's back gesture starts there.
    private static var backEdge: CGFloat { 32 }

    var body: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            header
            ZStack(alignment: .top) {
                content
                    .id(moves)
                    .transition(reduceMotion ? .identity : .asymmetric(
                        insertion: .move(edge: entering).combined(with: .opacity), removal: .opacity
                    ))
            }
            .frame(maxWidth: .infinity)
            // Up to the edges of the screen: the first date under the chart is wider than its bar.
            .padding(.horizontal, NoopTheme.Space.screen)
            .clipped()
            .padding(.horizontal, -NoopTheme.Space.screen)
            .contentShape(Rectangle())
            // Beside the scrolling of the page and the touch of a bar, and only when mostly horizontal.
            .simultaneousGesture(
                DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { drag in
                    let distance = drag.translation.width
                    guard drag.startLocation.x > Self.backEdge, abs(distance) > 48,
                          abs(distance) > abs(drag.translation.height) * 1.5
                    else { return }
                    move(back: distance > 0)
                }
            )
        }
        .noopFeedback(.selection, trigger: moves)
    }

    private var header: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            arrow("chevron.left", "Période précédente", back: true, isEnabled: browse.canGoBack(first: history.first))
            Text(verbatim: DayKey.range(browse.span))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            arrow(
                "chevron.right", "Période suivante", back: false,
                isEnabled: browse.canGoForward(today: LocalDay.today)
            )
        }
    }

    private func arrow(_ symbol: String, _ label: LocalizedStringKey, back: Bool, isEnabled: Bool) -> some View {
        Button {
            move(back: back)
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(isEnabled ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.4))
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }

    private func move(back: Bool) {
        guard back ? browse.canGoBack(first: history.first) : browse.canGoForward(today: LocalDay.today) else { return }
        entering = back ? .leading : .trailing
        withAnimation(reduceMotion ? nil : .snappy) {
            moves += 1
            browse.move(back: back, first: history.first, today: LocalDay.today, value: history.value)
        }
    }
}

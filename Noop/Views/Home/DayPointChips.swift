import NoopCore
import SwiftUI

/// The four moments: four across, two by two when their times do not fit.
struct DayPointChips: View {
    let board: DayPointBoard
    let shown: DayMoment
    let choose: (DayMoment) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            grid
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.xs) {
                    ForEach(DayMoment.allCases, id: \.self) { chip($0, isFixed: true) }
                }
                grid
            }
        }
    }

    private var grid: some View {
        Grid(horizontalSpacing: NoopTheme.Space.xs, verticalSpacing: NoopTheme.Space.xs) {
            GridRow {
                chip(.morning)
                chip(.midday)
            }
            GridRow {
                chip(.afternoon)
                chip(.evening)
            }
        }
    }

    private func chip(_ moment: DayMoment, isFixed: Bool = false) -> some View {
        let isSelected = moment == shown
        let isAvailable = board.available.contains(moment)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return Button {
            choose(moment)
        } label: {
            Text(verbatim: DayPointText.time(moment))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                // Four across keep the whole time, or make way for two rows, where a long one shrinks a little.
                .lineLimit(1)
                .minimumScaleFactor(isFixed ? 1 : 0.6)
                .fixedSize(horizontal: isFixed, vertical: false)
                .foregroundStyle(
                    isSelected ? NoopTheme.onAccent : isAvailable ? NoopTheme.textPrimary : NoopTheme.textMuted.opacity(0.6)
                )
                .padding(.horizontal, NoopTheme.Space.xxs)
                .padding(.vertical, NoopTheme.Space.xs)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(isSelected ? NoopTheme.accent : NoopTheme.card, in: shape)
                .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
        .disabled(!isAvailable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityValue(isAvailable ? "" : reason(moment))
    }

    /// Why a moment cannot be chosen.
    private func reason(_ moment: DayMoment) -> String {
        if let current = board.current, moment.minutes > current.minutes {
            return String(localized: "Pas encore l'heure")
        }
        return String(localized: "Point manqué")
    }
}

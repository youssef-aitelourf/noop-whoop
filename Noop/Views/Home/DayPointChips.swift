import NoopCore
import SwiftUI

/// The moments that happened, each in its color, in a row that scrolls when the day is full.
struct DayPointChips: View {
    let board: DayPointBoard
    let shown: DayMoment
    let choose: (DayMoment) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: NoopTheme.Space.xs) {
                ForEach(board.moments, id: \.self) { chip($0) }
            }
        } else {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        ForEach(board.moments, id: \.self) { chip($0) }
                    }
                    .padding(.horizontal, NoopTheme.Space.screen)
                }
                .scrollIndicators(.hidden)
                // Up to the edges of the screen, past the margin of the page.
                .padding(.horizontal, -NoopTheme.Space.screen)
                .onAppear { reader.scrollTo(shown, anchor: .center) }
                .onChange(of: shown) { withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo(shown, anchor: .center) } }
            }
        }
    }

    private func chip(_ moment: DayMoment) -> some View {
        let isSelected = moment == shown
        let tint = DayPointText.tint(moment)
        let name = DayPointText.name(moment)
        let time = board.time(moment, appState)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return Button {
            choose(moment)
        } label: {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: DayPointText.symbol(moment))
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    if let name {
                        Text(verbatim: name).font(.footnote.weight(.semibold))
                    }
                    Text(verbatim: time)
                        .font(name == nil ? .footnote.weight(.semibold) : .caption)
                        .monospacedDigit()
                }
                if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .foregroundStyle(isSelected ? NoopTheme.onAccent : tint.ink)
            .padding(.horizontal, NoopTheme.Space.s)
            .padding(.vertical, NoopTheme.Space.xs)
            .frame(minHeight: 48)
            .background(isSelected ? tint.ink : tint.fill, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
        .id(moment)
        .accessibilityLabel(name.map { "\($0), \(time)" } ?? time)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

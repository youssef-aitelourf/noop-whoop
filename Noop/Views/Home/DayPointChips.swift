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
                ForEach(items, id: \.self) { item($0) }
            }
        } else {
            ScrollViewReader { reader in
                ScrollView(.horizontal) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        ForEach(items, id: \.self) { item($0) }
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

    private enum Item: Hashable {
        case moment(DayMoment)
        case nap(String)
    }

    /// The moments, with each nap slid in at its time.
    private var items: [Item] {
        var result: [Item] = []
        var pending = board.naps
        for moment in board.moments {
            if let at = board.at(moment, appState) {
                while let nap = pending.first, nap.start < at {
                    result.append(.nap(nap.id))
                    pending.removeFirst()
                }
            }
            result.append(.moment(moment))
        }
        return result + pending.map { .nap($0.id) }
    }

    @ViewBuilder
    private func item(_ item: Item) -> some View {
        switch item {
        case .moment(let moment): chip(moment)
        case .nap(let id):
            if let nap = board.naps.first(where: { $0.id == id }) { napChip(nap) }
        }
    }

    /// A nap: touching it opens the sleep page on the same day.
    private func napChip(_ nap: NapSummary) -> some View {
        let tint = NoopTheme.Tints.sleep
        let time = SleepNapsCard.clock(nap.start)
        let length = NoopTheme.formatDuration(milli: nap.asleepMilli)
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
        return Button {
            appState.selectedTab = .sleep
        } label: {
            HStack(spacing: NoopTheme.Space.xs) {
                Image(systemName: "moon.zzz.fill")
                    .font(.footnote.weight(.semibold))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Sieste").font(.footnote.weight(.semibold))
                    Text(verbatim: "\(time) · \(length)")
                        .font(.caption)
                        .monospacedDigit()
                }
                if typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            }
            .foregroundStyle(tint.ink)
            .padding(.horizontal, NoopTheme.Space.s)
            .padding(.vertical, NoopTheme.Space.xs)
            .frame(minHeight: 48)
            .background(tint.fill, in: shape)
            .noopContrastOutline(shape)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(String(localized: "Sieste, \(time), \(length)"))
        .accessibilityHint(String(localized: "Ouvre la page Sommeil."))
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

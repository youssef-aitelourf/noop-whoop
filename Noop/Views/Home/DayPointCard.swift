import NoopCore
import SwiftUI

/// The check-in of a moment, and under it the other ones of the day.
struct DayPointCard: View {
    let board: DayPointBoard

    @Environment(AppState.self) private var appState
    /// Nil: the last one.
    @State private var chosen: DayMoment?

    var body: some View {
        let moment = chosen.flatMap { board.moments.contains($0) ? $0 : nil } ?? board.standard
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            DayPointSheet(page: board.page(moment, appState))
            if board.moments.count > 1 || !board.naps.isEmpty {
                DayPointChips(board: board, shown: moment) { chosen = $0 }
            }
        }
        // Another day, or something new: back to the last one.
        .onChange(of: "\(board.date) \(board.standard.rawValue)") { chosen = nil }
    }
}

/// The card itself: title, sentence, figures. Touching it opens the coach.
private struct DayPointSheet: View {
    let page: DayPointPage

    @Environment(AppState.self) private var appState

    var body: some View {
        let title = DayPointText.title(page.facts.moment)
        let tint = DayPointText.tint(page.facts.moment)
        Button {
            appState.showCoach = true
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                RowOrStack {
                    HStack(spacing: NoopTheme.Space.xs) {
                        heading(title, tint).fixedSize()
                        Spacer(minLength: 0)
                        time
                    }
                } stack: {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        heading(title, tint)
                        time
                    }
                }
                Text(verbatim: page.sentence)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(page.facts.rows) { row in
                        Hairline()
                        DayPointRow(label: DayPointText.label(row), value: DayPointText.value(row))
                    }
                }
                if let footnote = page.footnote {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                        Hairline()
                        Text(verbatim: footnote)
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(NoopTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // The line closes the last row, as close to it as the rows are to each other.
                    .padding(.top, -NoopTheme.Space.s)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopTintedCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(spoken)
        .accessibilityHint("Ouvre le coach")
        .accessibilityAction { appState.showCoach = true }
    }

    private func heading(_ title: String, _ tint: Tint) -> some View {
        CardHeader(title: title, symbol: DayPointText.symbol(page.facts.moment), tint: tint)
    }

    /// When it happened. The title of a fixed hour says it already.
    @ViewBuilder
    private var time: some View {
        if page.facts.moment.fixedMinutes == nil {
            Text(verbatim: page.time)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
        }
    }

    private var spoken: String {
        let rows = page.facts.rows.map { "\(DayPointText.label($0)) : \(DayPointText.value($0))" }
        return ([page.sentence] + rows + [page.footnote].compactMap { $0 }).joined(separator: ". ")
    }
}

/// One line when it fits. The largest text always stacks: measuring both there left texts cut and gaps between
/// the cards.
private struct RowOrStack<Row: View, Stack: View>: View {
    @ViewBuilder let row: Row
    @ViewBuilder let stack: Stack

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            stack
        } else {
            ViewThatFits(in: .horizontal) {
                row
                stack
            }
        }
    }
}

/// A figure on its line, under its name when both do not fit.
private struct DayPointRow: View {
    let label: String
    let value: String

    var body: some View {
        RowOrStack {
            HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                name.fixedSize()
                Spacer(minLength: 0)
                figure.fixedSize()
            }
        } stack: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                // Whole on as many lines as they need.
                name.fixedSize(horizontal: false, vertical: true)
                figure.fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.subheadline)
        .foregroundStyle(NoopTheme.textPrimary)
        .padding(.vertical, NoopTheme.Space.xs)
    }

    private var name: some View {
        Text(verbatim: label)
    }

    private var figure: some View {
        Text(verbatim: value)
            .fontWeight(.semibold)
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}

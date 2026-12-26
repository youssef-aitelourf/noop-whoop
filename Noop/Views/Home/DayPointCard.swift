import NoopCore
import SwiftUI

/// The point of a moment, and under it the four of the day.
struct DayPointCard: View {
    let board: DayPointBoard

    @Environment(AppState.self) private var appState
    /// Nil: the default one.
    @State private var chosen: DayMoment?

    var body: some View {
        let moment = chosen.flatMap { board.available.contains($0) ? $0 : nil } ?? board.standard
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            DayPointSheet(page: board.page(moment, appState))
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text(board.isToday ? "Les quatre points du jour" : "Les quatre points de ce jour")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .accessibilityAddTraits(.isHeader)
                DayPointChips(board: board, shown: moment) { chosen = $0 }
            }
            if board.isToday, appState.pointReminders == nil {
                DayPointReminderOffer()
            }
        }
        // Another day, or the next moment: back to the default one.
        .onChange(of: "\(board.date) \(board.standard.rawValue)") { chosen = nil }
    }
}

/// The card itself: title, sentence, figures. Touching it opens the coach.
private struct DayPointSheet: View {
    let page: DayPointPage

    @Environment(AppState.self) private var appState

    var body: some View {
        let title = DayPointText.title(page.facts.moment)
        Button {
            appState.showCoach = true
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                RowOrStack {
                    HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.xs) {
                        heading(title).fixedSize()
                        Spacer(minLength: 0)
                        takenTime
                    }
                } stack: {
                    VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                        heading(title)
                        takenTime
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
            .noopCard()
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(spoken)
        .accessibilityHint("Ouvre le coach")
        .accessibilityAction { appState.showCoach = true }
    }

    private func heading(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.headline)
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var takenTime: some View {
        if let taken = page.takenText {
            Text(verbatim: taken)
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

/// Offered once, under the card.
private struct DayPointReminderOffer: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            Text("Te prévenir à chaque point ?")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            RowOrStack {
                HStack(spacing: NoopTheme.Space.xs) { buttons }
            } stack: {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xs) { buttons }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .noopCard()
    }

    @ViewBuilder
    private var buttons: some View {
        Button("Oui") {
            Task {
                await appState.setPointReminders(true)
                // The offer is gone: say why nothing will come.
                if appState.pointReminders == false {
                    appState.showError(String(localized: "Les notifications de Noop sont refusées. Autorise-les dans les réglages d'iOS."))
                }
            }
        }
        .buttonStyle(.noopPill)
        Button("Non merci") { Task { await appState.setPointReminders(false) } }
            .buttonStyle(.noopPill)
    }
}

import NoopCore
import SwiftUI

/// Half a row: the one figure that matters at this moment.
struct DayPointTile: View {
    let board: DayPointBoard

    @Environment(AppState.self) private var appState

    var body: some View {
        let page = board.page(board.standard, appState)
        let title = DayPointText.title(page.facts.moment)
        let row = Self.main(page.facts)
        let tint = DayPointText.tint(page.facts.moment)
        Button {
            appState.showCoach = true
        } label: {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                // One word: the whole title would not fit half a row.
                CardHeader(
                    title: DayPointText.name(page.facts.moment) ?? page.time,
                    symbol: DayPointText.symbol(page.facts.moment), tint: tint
                )
                if let row {
                    figure(row)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .noopSmallCard(tint)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(title)
        .accessibilityValue(row.map { "\(DayPointText.label($0)) : \(DayPointText.value($0))" } ?? "")
        .accessibilityHint("Ouvre le coach")
        .accessibilityAction { appState.showCoach = true }
    }

    private static func main(_ facts: DayPointFacts) -> DayPointFacts.Row? {
        let wanted: [DayPointFacts.Row.Kind] = switch facts.moment {
        case .wake, .morning: [.night, .kcalLeft, .stepsLeft]
        case .breakfast, .lunch, .snack, .dinner, .midday, .afternoon: [.kcalLeft, .stepsLeft]
        case .session: [.sessions]
        case .steps, .end, .evening: [.steps]
        }
        let rows = facts.rows
        return wanted.lazy.compactMap { kind in rows.first { $0.kind == kind } }.first ?? rows.first
    }

    @ViewBuilder
    private func figure(_ row: DayPointFacts.Row) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            if row.isDone && row.kind != .steps {
                Text("Objectif atteint")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
            } else {
                HeroFigure(text: text(row), unit: unit(row), size: .tile)
            }
            Text(verbatim: caption(row))
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func text(_ row: DayPointFacts.Row) -> String {
        switch row.kind {
        case .night, .sessions: DayPointText.duration(minutes: row.value)
        default: DayPointText.count(row.value)
        }
    }

    private func unit(_ row: DayPointFacts.Row) -> String? {
        switch row.kind {
        case .kcalLeft, .kcalEaten, .kcalBurned: "kcal"
        case .proteinLeft, .proteinEaten: "g"
        case .night, .sessions, .steps, .stepsLeft: nil
        }
    }

    private func caption(_ row: DayPointFacts.Row) -> String {
        switch row.kind {
        case .night: String(localized: "de sommeil")
        case .stepsLeft: row.isDone ? String(localized: "Pas") : String(localized: "pas restants")
        case .kcalLeft: row.isOver ? String(localized: "au-dessus") : String(localized: "restantes")
        case .steps:
            if let total = row.total {
                String(localized: "pas sur \(DayPointText.count(total))")
            } else {
                String(localized: "pas")
            }
        default: DayPointText.label(row)
        }
    }
}

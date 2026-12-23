import NoopCore
import SwiftUI

/// Before, after and difference of each value. Stacked when the columns do not fit.
struct CoachProposalTable: View {
    struct Row: Identifiable {
        var macro: Macro?
        let name: String
        let unit: String
        let before: Double?
        let after: Double
        var decimals = 0

        var id: String { name }

        /// Nil when nothing changes, as shown.
        var change: Double? {
            guard let before else { return nil }
            let scale = pow(10, Double(decimals))
            let change = ((after * scale).rounded() - (before * scale).rounded()) / scale
            return change == 0 ? nil : change
        }

        func figure(_ value: Double) -> String { value.appFormatted(decimals: decimals) }

        /// "+15" or "−15".
        var changeText: String? {
            change.map { ($0 > 0 ? "+" : "\u{2212}") + figure(abs($0)) }
        }

        var changeWords: String? {
            change.map {
                let amount = "\(figure(abs($0))) \(unit)"
                return $0 > 0 ? String(localized: "\(amount) de plus") : String(localized: "\(amount) de moins")
            }
        }

        var spoken: String {
            let new = "\(figure(after)) \(unit)"
            guard let before else { return "\(name) : \(new)" }
            let old = "\(figure(before)) \(unit)"
            return String(localized: "\(name) : avant \(old), après \(new), \(changeWords ?? String(localized: "sans changement"))")
        }
    }

    let rows: [Row]

    @Environment(\.dynamicTypeSize) private var typeSize

    private var comparesValues: Bool { rows.contains { $0.before != nil } }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                stacked
            } else {
                ViewThatFits(in: .horizontal) {
                    table
                    stacked
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation {
            VStack {
                ForEach(rows) { Text(verbatim: $0.spoken) }
            }
        }
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: NoopTheme.Space.m, verticalSpacing: NoopTheme.Space.s) {
            if comparesValues {
                GridRow {
                    Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                    Text("Avant")
                    Text("Après")
                    Text("Écart")
                }
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            }
            ForEach(rows) { row in
                Hairline()
                GridRow {
                    name(row)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if comparesValues {
                        Text(verbatim: row.before.map(row.figure) ?? "–")
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    Text(verbatim: comparesValues ? row.figure(row.after) : "\(row.figure(row.after)) \(row.unit)")
                        .fontWeight(row.change == nil ? .regular : .bold)
                        .foregroundStyle(NoopTheme.textPrimary)
                    if comparesValues {
                        Text(verbatim: row.changeText ?? "")
                            .fontWeight(.bold)
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                }
                .monospacedDigit()
            }
        }
    }

    private var stacked: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ForEach(rows) { row in
                Hairline()
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    name(row)
                    if let before = row.before {
                        Text("Avant : \(row.figure(before)) \(row.unit)")
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    Text("Après : \(row.figure(row.after)) \(row.unit)")
                        .fontWeight(.bold)
                        .foregroundStyle(NoopTheme.textPrimary)
                    if let words = row.changeWords {
                        Text("Écart : \(words)")
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                }
                .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func name(_ row: Row) -> some View {
        HStack(spacing: NoopTheme.Space.xs) {
            if let macro = row.macro { MacroBadge(macro) }
            Text(verbatim: row.name)
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }
}

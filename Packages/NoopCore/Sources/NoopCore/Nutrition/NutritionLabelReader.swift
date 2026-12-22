import Foundation

/// What could be read on a nutrition label, for 100 g or 100 ml. Absent values stay nil.
public struct NutritionLabel: Equatable, Sendable {
    public var kcal: Double?
    public var protein: Double?
    public var netCarbs: Double?
    public var fat: Double?
    /// Nil when the label does not say, or says both.
    public var isPer100ml: Bool?

    public var isEmpty: Bool { kcal == nil && protein == nil && netCarbs == nil && fat == nil }
}

/// Reads the text lines of a French or English nutrition label. It never invents a value.
public enum NutritionLabelReader {
    public static func read(_ lines: [String]) -> NutritionLabel {
        let lines = lines.map(Line.init)
        let columns = columns(of: lines)
        let protein = macro(.protein, in: lines, columns: columns)
        let netCarbs = macro(.carbs, in: lines, columns: columns)
        let fat = macro(.fat, in: lines, columns: columns)
        var expected: Double?
        if let protein, let netCarbs, let fat { expected = 4 * protein + 4 * netCarbs + 9 * fat }
        return NutritionLabel(
            kcal: energy(in: lines, columns: columns, expected: expected),
            protein: protein, netCarbs: netCarbs, fat: fat, isPer100ml: isPer100ml(lines)
        )
    }

    // MARK: Lines

    private enum Kind {
        case energy, protein, carbs, fat
        /// Sub-values and other nutrients: they end the value of the one before.
        case other
    }

    private enum Unit: String {
        case g, mg, kcal, kj, percent = "%"
    }

    private struct Value {
        let number: Double
        let unit: Unit?
    }

    private struct Keyword {
        let kind: Kind
        let range: Range<String.Index>
    }

    private struct Line {
        /// Lowercase, without accents, with a point as the decimal mark.
        let text: String
        let keywords: [Keyword]

        init(_ raw: String) {
            var text = raw.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "fr_FR"))
                .lowercased()
                .replacingOccurrences(of: "\u{00A0}", with: " ")
                .replacingOccurrences(of: "\u{202F}", with: " ")
            text = text.replacingOccurrences(of: "(?<=\\d),(?=\\d)", with: ".", options: .regularExpression)
            self.text = text
            keywords = Self.patterns
                .flatMap { kind, pattern in
                    NutritionLabelReader.ranges(of: pattern, in: text).map { Keyword(kind: kind, range: $0) }
                }
                .sorted { $0.range.lowerBound < $1.range.lowerBound }
        }

        private static let patterns: [(Kind, String)] = [
            (.energy, "\\b(valeur energetique|energie|energy|calories)\\b"),
            (.protein, "\\bprotei?nes?\\b|\\bproteins?\\b"),
            (.carbs, "\\bglucides?\\b|\\bcarbohydrates?\\b|\\bcarbs\\b"),
            (.fat, "\\bmatieres? grasses?\\b|\\blipides?\\b|(?<!saturated )(?<!trans )\\bfat\\b|\\bgraisses\\b(?! sat)"),
            (.other, "\\bdont\\b|\\bof which\\b|\\bacides? gras\\b|\\bsatur\\w*( fat)?|\\bgraisses satur\\w*|\\btrans fat\\b"
                + "|\\bsucres?\\b|\\bsugars?\\b|\\bpolyols?\\b|\\bamidon\\b|\\bstarch\\b|\\bfib(re|er)s?\\b"
                + "|\\bsel\\b|\\bsalt\\b|\\bsodium\\b|\\bcalcium\\b|\\bvitamin\\w*"),
        ]

        /// The reference intake footnote has energy figures that are not the food's.
        var isFootnote: Bool {
            text.range(of: "reference|apports? |adulte|adult|2 ?000 ?kcal|8 ?400 ?kj", options: .regularExpression) != nil
        }

        /// Only figures and their units.
        var isValues: Bool {
            text.contains(where: \.isNumber)
                && text.replacingOccurrences(of: "kcal|kj|mg|g\\b", with: "", options: .regularExpression)
                    .allSatisfy { !$0.isLetter }
        }

        /// What follows the name of `kind`, up to the next nutrient. Nil when the line does not name it.
        func segment(of kind: Kind) -> (text: Substring, startsLine: Bool)? {
            guard let first = keywords.firstIndex(where: { $0.kind == kind }) else { return nil }
            var start = keywords[first].range.upperBound
            var end = text.endIndex
            for keyword in keywords[(first + 1)...] {
                // The same nutrient named in a second language is not the end of it.
                if keyword.kind != kind {
                    end = max(start, keyword.range.lowerBound)
                    break
                }
                start = keyword.range.upperBound
            }
            let before = text[..<keywords[first].range.lowerBound]
            return (text[start..<end], !before.contains(where: \.isLetter) || before.hasSuffix("total "))
        }
    }

    private static func ranges(of pattern: String, in text: String) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        var start = text.startIndex
        while start < text.endIndex,
              let range = text.range(of: pattern, options: .regularExpression, range: start..<text.endIndex),
              !range.isEmpty {
            found.append(range)
            start = range.upperBound
        }
        return found
    }

    // MARK: Figures

    /// Figures of a piece of text, with their units. Spaces may separate thousands.
    private static func values(in text: Substring) -> [Value] {
        let text = String(text).replacingOccurrences(
            of: "\\b(pour|per|par) ?100 ?(g|ml)\\b", with: " ", options: .regularExpression
        )
        let pattern = "(?<![\\d.])(\\d{1,2} \\d{3}(?!\\d)|\\d+)(\\.\\d+)?( ?(kcal|kj|mg|g|%)(?![a-z]))?"
        return ranges(of: pattern, in: text).compactMap { range in
            var match = text[range].filter { $0 != " " }
            var unit: Unit?
            for candidate in [Unit.kcal, .kj, .mg, .g, .percent] where match.hasSuffix(candidate.rawValue) {
                unit = candidate
                match.removeLast(candidate.rawValue.count)
                break
            }
            // "1,550 kJ" on an English label is one thousand five hundred and fifty.
            if unit == .kj, match.range(of: "^\\d\\.\\d{3}$", options: .regularExpression) != nil {
                match.removeAll { $0 == "." }
            }
            guard let number = Double(match) else { return nil }
            return Value(number: number, unit: unit)
        }
    }

    // MARK: Columns

    private struct Columns {
        /// Position of the column for 100 g or ml among the values of a row.
        var index = 0
        var count = 1

        /// With two columns and a single value, there is no telling which one it is.
        func pick(_ values: [Double]) -> Double? {
            values.count >= count && values.indices.contains(index) ? values[index] : nil
        }
    }

    private static let hundred = "(?<![\\d.])100 ?(g|ml)\\b"

    /// The header says whether there is a portion column, and which side it is on.
    private static func columns(of lines: [Line]) -> Columns {
        for line in lines {
            // The header comes before the figures.
            let isRow = line.keywords.contains {
                $0.kind != .other && !values(in: line.text[$0.range.upperBound...]).isEmpty
            }
            if isRow { break }
            guard line.keywords.isEmpty,
                  let reference = line.text.range(of: hundred, options: .regularExpression)
            else { continue }
            let portion = "portions?\\b|servings?\\b|\\b(par|per) (?!100)[a-z]+"
                + "|(?<![\\d.])(?!100 ?(g|ml))\\d+(\\.\\d+)? ?(g|ml|cl)\\b"
            guard let other = line.text.range(of: portion, options: .regularExpression) else { continue }
            return Columns(index: other.lowerBound < reference.lowerBound ? 1 : 0, count: 2)
        }
        return Columns()
    }

    private static func isPer100ml(_ lines: [Line]) -> Bool? {
        let grams = lines.contains { $0.text.range(of: "(?<![\\d.])100 ?g\\b", options: .regularExpression) != nil }
        let milliliters = lines.contains {
            $0.text.range(of: "(?<![\\d.])100 ?ml\\b", options: .regularExpression) != nil
        }
        return grams == milliliters ? nil : milliliters
    }

    // MARK: Values

    private static func macro(_ kind: Kind, in lines: [Line], columns: Columns) -> Double? {
        var rows: [(values: [Double], startsLine: Bool)] = []
        for (index, line) in lines.enumerated() {
            guard let segment = line.segment(of: kind) else { continue }
            var found = values(in: segment.text)
            if found.isEmpty, !line.text.contains(where: \.isNumber) {
                found = lines[(index + 1)...].prefix { $0.isValues }.flatMap { values(in: $0.text[...]) }
            }
            let grams = found.filter { $0.unit == nil || $0.unit == .g }.map(\.number)
            if !grams.isEmpty { rows.append((grams, segment.startsLine)) }
        }
        // A row of the table beats a claim in the middle of a sentence.
        guard let row = rows.first(where: \.startsLine) ?? rows.first,
              let value = columns.pick(row.values), (0...100).contains(value)
        else { return nil }
        return value
    }

    /// `expected` comes from the macros. It only settles which figure is the right one when some are unreadable.
    private static func energy(in lines: [Line], columns: Columns, expected: Double?) -> Double? {
        let usable = lines.filter { !$0.isFootnote }
        let hasUnit = "\\d ?(kcal|kj)\\b"
        guard let first = usable.firstIndex(where: { $0.segment(of: .energy) != nil })
            ?? usable.firstIndex(where: { $0.text.range(of: hasUnit, options: .regularExpression) != nil })
        else { return nil }

        let line = usable[first]
        var found = values(in: line.segment(of: .energy)?.text ?? line.text[...])
        // The kilocalories are often written under the kilojoules.
        for next in usable[(first + 1)...] {
            let continues = next.isValues || (next.keywords.isEmpty
                && next.text.range(of: hasUnit, options: .regularExpression) != nil)
            guard continues else { break }
            found += values(in: next.text[...])
        }

        var kcal = found.filter { $0.unit == .kcal }.map(\.number)
        var kilojoules = found.filter { $0.unit == .kj }.map(\.number)

        // Units given once, next to the name: "Énergie (kJ/kcal) 2255/539".
        if kcal.isEmpty, kilojoules.isEmpty {
            let bare = found.filter { $0.unit == nil }.map(\.number)
            if line.text.range(of: "kj ?/ ?kcal", options: .regularExpression) != nil {
                kilojoules = bare.enumerated().filter { $0.offset % 2 == 0 }.map(\.element)
                kcal = bare.enumerated().filter { $0.offset % 2 == 1 }.map(\.element)
            } else if line.text.range(of: "\\b(kcal|calories)\\b", options: .regularExpression) != nil {
                kcal = bare
            } else if line.text.range(of: "\\bkj\\b", options: .regularExpression) != nil {
                kilojoules = bare
            }
        }

        let value: Double?
        if let picked = columns.pick(kcal) {
            value = picked
        } else if kcal.isEmpty {
            value = columns.pick(kilojoules).map { ($0 / 4.184).rounded() }
        } else {
            // One of the two columns was misread: the kilojoules beside it cannot be trusted either.
            value = expected.flatMap { expected in kcal.first { abs($0 - expected) <= expected * 0.15 } }
        }
        guard let value, (0...1000).contains(value) else { return nil }
        return value
    }
}

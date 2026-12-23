import Foundation
import NoopCore

extension SessionExercise {
    /// "4 x 8, 30 kg, lourd". Empty when only the name is known.
    var summary: String {
        var parts: [String] = []
        switch (sets, reps) {
        case let (sets?, reps?): parts.append("\(sets) x \(reps)")
        case let (sets?, nil): parts.append(String(localized: "\(sets) séries"))
        case let (nil, reps?): parts.append(String(localized: "\(reps) répétitions"))
        case (nil, nil): break
        }
        if let kilograms {
            let figure = kilograms.formatted(.number.precision(.fractionLength(0...2)).locale(AppLocale.current))
            parts.append("\(figure)\u{00A0}kg")
        }
        if let note, !note.isEmpty { parts.append(note) }
        return parts.joined(separator: ", ")
    }
}

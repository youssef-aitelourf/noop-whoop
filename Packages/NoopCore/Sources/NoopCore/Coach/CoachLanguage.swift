import Foundation
import NaturalLanguage

/// The coach answers in the language it is written to, whatever the app is shown in.
public enum CoachLanguage {
    /// Nil when the text is too short, or could be either.
    public static func detect(_ text: String) -> AppLanguage? {
        // Figures and marks say nothing, and pull the guess around.
        let words = text.split { !$0.isLetter && $0 != "'" && $0 != "’" }
        // Said by both languages: "ok", "VFC ?", "strain", "kg".
        let telling = words.filter { $0.count > 1 && $0 != $0.uppercased() && !shared.contains($0.lowercased()) }
        guard !telling.isEmpty else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = [.french, .english]
        recognizer.processString(telling.joined(separator: " "))
        guard let best = recognizer.languageHypotheses(withMaximum: 1).first, best.value >= 0.75 else { return nil }
        return best.key == .english ? .english : .french
    }

    /// The language of the question, else that of the latest message that has one, else the app's.
    static func resolved(question: String, history: [CoachMessage]) -> AppLanguage {
        if let language = detect(question) { return language }
        for message in history.reversed() where message.role == .user {
            if let language = detect(message.content) { return language }
        }
        return .current
    }

    /// After everything else in the instructions: the conversation before may be in another language.
    static var rule: String {
        coreText("Réponds dans la langue du dernier message de l'athlète, même si la conversation, ses données ou ces consignes sont dans une autre. S'il est trop court pour le savoir, réponds en français.")
    }

    private static let shared: Set<String> = [
        "ok", "okay", "strain", "recovery", "coach", "sport", "stop", "cardio", "hiit", "rem", "stress", "whoop", "noop",
        "kg", "kcal", "km", "min", "cl", "ml", "bpm", "ms",
    ]
}

import Foundation

/// Text of a field where Return sends although the field takes several lines.
public enum TypedText {
    /// Return leaves the text as it was, wherever the cursor stood. Pasted lines are joined with one space.
    public static func withoutLineBreaks(_ text: String, previous: String) -> String {
        if text.filter({ !$0.isNewline }) == previous { return previous }
        return text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

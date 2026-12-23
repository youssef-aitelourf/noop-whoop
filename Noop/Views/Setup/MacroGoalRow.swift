import NoopCore
import SwiftUI

struct MacroGoalRow: View {
    let macro: Macro
    @Binding var targets: MacroTargets
    var focus: FocusState<Macro?>.Binding

    @State private var text = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let step = 5.0

    private var grams: Double { macro.grams(in: targets) }

    private var limit: Double { macro == .netCarbs ? 1500 : 1000 }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: NoopTheme.Space.s) {
                    name
                    Spacer(minLength: 0)
                    energy
                }
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    name
                    energy
                }
            }
            // Beside the field, the two buttons leave it no room at the largest text sizes.
            if typeSize.isAccessibilitySize {
                field
                HStack(spacing: NoopTheme.Space.xs) {
                    minusButton
                    plusButton
                }
            } else {
                HStack(spacing: NoopTheme.Space.xs) {
                    minusButton
                    field
                    plusButton
                }
            }
        }
        .onChange(of: grams, initial: true) {
            // While typing, the text is left alone as long as it says the same amount.
            if focus.wrappedValue != macro || parsed(text) != grams { text = formatted(grams) }
        }
        .onChange(of: text) {
            // Only typing changes the amount: showing it rounded must not.
            guard focus.wrappedValue == macro, let value = parsed(text) else { return }
            set(value)
            if value > limit { text = formatted(limit) }
        }
        .onChange(of: focus.wrappedValue) {
            if focus.wrappedValue != macro { text = formatted(grams) }
        }
    }

    private var field: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            TextField(macro.title, text: $text)
                .keyboardType(.decimalPad)
                .focused(focus, equals: macro)
                .multilineTextAlignment(.trailing)
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityLabel("\(macro.title), en grammes")
            Text(verbatim: "g")
                .foregroundStyle(NoopTheme.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity)
        .noopField(isFocused: focus.wrappedValue == macro)
    }

    private var minusButton: some View {
        button("minus", label: removeLabel) { set(grams - Self.step) }
            .disabled(grams <= 0)
    }

    private var plusButton: some View {
        button("plus", label: addLabel) { set(grams + Self.step) }
            .disabled(grams >= limit)
    }

    private var name: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            Circle()
                .fill(macro.fillColor)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
            Text(verbatim: macro.title)
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }

    private var energy: some View {
        Text(verbatim: (grams * macro.kcalPerGram).wholeKcalText)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textSecondary)
    }

    private var addLabel: String {
        switch macro {
        case .protein: String(localized: "Ajouter 5 g de protéines")
        case .netCarbs: String(localized: "Ajouter 5 g de glucides nets")
        case .fat: String(localized: "Ajouter 5 g de lipides")
        }
    }

    private var removeLabel: String {
        switch macro {
        case .protein: String(localized: "Retirer 5 g de protéines")
        case .netCarbs: String(localized: "Retirer 5 g de glucides nets")
        case .fat: String(localized: "Retirer 5 g de lipides")
        }
    }

    private func button(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.noopIcon)
        .accessibilityLabel(label)
    }

    private func set(_ value: Double) {
        let clamped = min(limit, max(0, value))
        switch macro {
        case .protein: targets.protein = clamped
        case .netCarbs: targets.netCarbs = clamped
        case .fat: targets.fat = clamped
        }
    }

    /// Nil for something that is not an amount. An empty field counts as zero.
    private func parsed(_ text: String) -> Double? {
        let cleaned = text.filter { !$0.isWhitespace }.replacingOccurrences(of: ",", with: ".")
        if cleaned.isEmpty { return 0 }
        guard let value = Double(cleaned), value.isFinite, value >= 0 else { return nil }
        return value
    }

    private func formatted(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...1)).grouping(.never).locale(AppLocale.current))
    }
}

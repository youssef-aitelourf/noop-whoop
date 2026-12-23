import NoopCore
import SwiftUI

/// Each food with its values before and after.
struct CoachFoodChangeList: View {
    let entries: [NutritionEntry]
    let change: CoachFoodChange

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            ForEach(entries) { entry in
                if entry.id != entries.first?.id { Hairline() }
                row(CoachFoodEdit(entry, change))
            }
        }
    }

    private func row(_ edit: CoachFoodEdit) -> some View {
        let changes = CoachWording.changes(edit)
        return VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
            Text(verbatim: edit.entry.foodName)
                .font(.body.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
            // Where the food is now, so that the change has a subject.
            Text(verbatim: "\(CoachWording.day(edit.entry.date)) · \(SessionTime.text(edit.entry.eatenAt)) · \(edit.entry.meal.title)")
                .font(.footnote)
                .foregroundStyle(NoopTheme.textSecondary)
            if changes.isEmpty {
                Text("Déjà à jour")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                Text(verbatim: "\(change.before) → \(change.after)")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityLabel("avant \(change.before), après \(change.after)")
            }
        }
        .monospacedDigit()
        .accessibilityElement(children: .combine)
    }
}

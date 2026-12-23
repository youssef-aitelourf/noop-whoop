import NoopCore
import SwiftUI

/// The exercises and the note of a session. Nothing when it has neither.
struct ExerciseList: View {
    let session: ManualSession

    var body: some View {
        let exercises = session.exercises ?? []
        if !exercises.isEmpty || session.note?.isEmpty == false {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                ForEach(Array(exercises.enumerated()), id: \.offset) { _, exercise in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: exercise.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NoopTheme.textPrimary)
                        if !exercise.summary.isEmpty {
                            Text(verbatim: exercise.summary)
                                .font(.subheadline)
                                .monospacedDigit()
                                .foregroundStyle(NoopTheme.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if let note = session.note, !note.isEmpty {
                    Text(verbatim: note)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textSecondary)
                }
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

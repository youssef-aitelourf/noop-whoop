import NoopCore
import SwiftUI

/// A recorded workout, read only, and what was typed for the same effort.
struct WorkoutDetailView: View {
    let id: String

    @Environment(AppState.self) private var appState
    @State private var editing: SessionEditing?
    @State private var sessionToDelete: ManualSession?

    var body: some View {
        // Looked up each time, so that an edited or deleted session shows.
        let entry = appState.sessionEntries.first { $0.id == id }
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                if let entry, let workout = entry.workout {
                    Text(verbatim: "\(DayKey.long(entry.date)) · \(SessionTime.text(entry.start)) · \(SessionTime.duration(entry.minutes))")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textSecondary)
                    if let source = entry.source(isExample: appState.showsExamples) {
                        Text(verbatim: source)
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textMuted)
                    }
                    WorkoutSummary(workout: workout)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .noopCard()
                    ForEach(entry.sessions) { session in
                        typed(session)
                    }
                } else {
                    EmptyStateView(symbol: "figure.run", message: "Cette séance n'existe plus.")
                }
            }
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(entry?.sport.localizedName ?? String(localized: "Séances"))
        .navigationBarTitleDisplayMode(.inline)
        .sessionEditorSheet($editing)
        .sessionDeletionDialog($sessionToDelete)
    }

    private func typed(_ session: ManualSession) -> some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
            HStack(spacing: NoopTheme.Space.s) {
                Text(verbatim: "\(WhoopSports.meta(for: session.sportId).localizedName) · \(SessionTime.text(session.start))")
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                SessionDeleteButton(session: session) { sessionToDelete = session }
            }
            ExerciseList(session: session)
            Button("Modifier la séance") {
                editing = SessionEditing(date: session.date, session: session)
            }
            .buttonStyle(.noopSecondary)
        }
        .noopCard()
    }
}

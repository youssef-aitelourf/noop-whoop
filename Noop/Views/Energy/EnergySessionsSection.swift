import NoopCore
import SwiftUI

/// Sessions of one day.
struct EnergySessionsSection: View {
    let date: String
    /// The total comes from the strap or WHOOP: sessions are not added to it.
    let isMeasured: Bool

    private struct Editing: Identifiable {
        let id = UUID()
        let session: ManualSession?
    }

    @Environment(AppState.self) private var appState
    @State private var editing: Editing?
    @State private var sessionToDelete: ManualSession?

    var body: some View {
        let sessions = appState.sessions(on: date)
        DetailSection(title: "Séances") {
            if isMeasured {
                DetailNote("Le total vient du bracelet ou de WHOOP et comprend déjà le sport : les séances n'y sont pas ajoutées.")
            } else if sessions.isEmpty {
                DetailNote("Aucune séance ce jour-là.")
            }
            ForEach(sessions) { session in
                if session.id != sessions.first?.id { Hairline() }
                SessionRow(session: session) {
                    editing = Editing(session: session)
                } onDelete: {
                    sessionToDelete = session
                }
            }
            Button("Ajouter une séance") {
                editing = Editing(session: nil)
            }
            .buttonStyle(.noopSecondary)
        }
        .sheet(item: $editing) { editing in
            SessionEditorView(date: date, session: editing.session)
                .statusToast()
        }
        .sessionDeletionDialog($sessionToDelete)
    }
}

extension View {
    /// Asks before deleting the bound session.
    func sessionDeletionDialog(_ session: Binding<ManualSession?>) -> some View {
        modifier(SessionDeletionDialog(session: session))
    }
}

private struct SessionDeletionDialog: ViewModifier {
    @Binding var session: ManualSession?

    @Environment(AppState.self) private var appState

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Supprimer cette séance ?",
            isPresented: Binding(get: { session != nil }, set: { if !$0 { session = nil } }),
            titleVisibility: .visible,
            presenting: session
        ) { session in
            Button("Supprimer", role: .destructive) { appState.deleteSession(id: session.id) }
            Button("Annuler", role: .cancel) {}
        } message: { session in
            Text("\(WhoopSports.meta(for: session.sportId).localizedName), \(SessionTime.text(session.start))")
        }
    }
}

private struct SessionRow: View {
    let session: ManualSession
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(AppState.self) private var appState

    var body: some View {
        let sport = WhoopSports.meta(for: session.sportId).localizedName
        HStack(alignment: .top, spacing: NoopTheme.Space.s) {
            Button(action: onEdit) {
                VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: NoopTheme.Space.s) {
                            name(sport)
                            Spacer(minLength: 0)
                            energy
                        }
                        VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                            name(sport)
                            energy
                        }
                    }
                    Text(verbatim: "\(SessionTime.text(session.start)) · \(SessionTime.duration(session.minutes))")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(NoopTheme.textSecondary)
                    ExerciseList(session: session)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityHint("Modifie la séance")

            Button(role: .destructive, action: onDelete) {
                Image(systemName: "trash")
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .tint(NoopTheme.recoveryRed)
            .accessibilityLabel("Supprimer la séance : \(sport), \(SessionTime.text(session.start))")
        }
    }

    private func name(_ sport: String) -> some View {
        Text(verbatim: sport)
            .font(.body.weight(.semibold))
            .foregroundStyle(NoopTheme.textPrimary)
    }

    @ViewBuilder
    private var energy: some View {
        if let kilograms = WeightLog.value(on: session.date, in: appState.weights) ?? appState.weights.first?.kilograms {
            Text(verbatim: EnergyExpenditure.kilocalories(of: session, kilograms: kilograms).wholeKcalText)
                .font(.subheadline.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(NoopTheme.textPrimary)
        }
    }
}

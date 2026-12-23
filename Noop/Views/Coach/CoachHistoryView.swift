import NoopCore
import SwiftUI

/// Everything the coach said and every change it suggested.
struct CoachHistoryView: View {
    private enum Segment: Hashable {
        case actions, conversations
    }

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var segment = Segment.actions
    @State private var confirmsErase = false
    @State private var isErasing = false
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                    Picker("Section", selection: $segment) {
                        Text("Actions").tag(Segment.actions)
                        Text("Conversations").tag(Segment.conversations)
                    }
                    .pickerStyle(.segmented)
                    if let failure {
                        FormMessage(text: failure)
                    }
                    content
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .refreshable {
                await appState.history.load()
                appState.history.backfill(appState.coachMessages) { appState.isExample($0) }
                await appState.history.synchronizeAndWait()
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Historique")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if isErasing {
                        ProgressView()
                    } else {
                        Button("Effacer", role: .destructive) { confirmsErase = true }
                            .disabled(appState.history.visibleLines.isEmpty)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .disabled(isErasing)
                }
            }
            .alert("Effacer l'historique ?", isPresented: $confirmsErase) {
                Button("Effacer l'historique", role: .destructive, action: erase)
                Button("Annuler", role: .cancel) {}
            } message: {
                Text("Les conversations et les actions sont effacées sur cet iPhone et sur le serveur. C'est définitif.")
            }
            .task { appState.syncCoachHistory() }
        }
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(isErasing)
    }

    @ViewBuilder
    private var content: some View {
        let isActions = segment == .actions
        let events = appState.history.events(of: isActions ? .decision : .message)
        if events.isEmpty {
            EmptyStateView(
                symbol: isActions ? "checklist" : "bubble.left.and.bubble.right",
                message: isActions ? "Aucune action pour l'instant." : "Aucune conversation pour l'instant."
            )
            .padding(.top, NoopTheme.Space.xl)
        }
        ForEach(days(events), id: \.day) { group in
            Text(verbatim: DayKey.long(group.day))
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            // Actions newest first; a conversation reads from its beginning.
            ForEach(isActions ? group.events : group.events.reversed()) { event in
                if isActions {
                    CoachHistoryActionRow(event: event)
                } else if let message = event.message {
                    CoachHistoryMessageRow(message: message)
                }
            }
        }
    }

    /// Events come newest first, so the days do too.
    private func days(_ events: [CoachLogEvent]) -> [(day: String, events: [CoachLogEvent])] {
        var days: [(day: String, events: [CoachLogEvent])] = []
        for event in events {
            let day = LocalDay.key(for: event.at)
            if days.last?.day == day {
                days[days.count - 1].events.append(event)
            } else {
                days.append((day, [event]))
            }
        }
        return days
    }

    private func erase() {
        isErasing = true
        failure = nil
        Task {
            defer { isErasing = false }
            do {
                try await appState.history.erase()
            } catch {
                failure = String(localized: "Rien n'a été effacé. \(error.localizedDescription)")
                AccessibilityNotification.Announcement(failure ?? "").post()
            }
        }
    }
}

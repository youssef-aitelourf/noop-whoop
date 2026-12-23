import NoopCore
import SwiftUI

/// The foods of one meal, read live from the store.
struct MealView: View {
    let meal: Meal
    let date: String

    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @State private var edited: NutritionEntry?
    @State private var showSearch = false
    @State private var deleting: Set<UUID> = []
    @State private var deleteError: String?
    @State private var deleted: DeletedEntry?

    private var nutrition: NutritionStore { appState.nutrition }
    private var canChange: Bool { nutrition.isConnected && !nutrition.needsPassword }
    private var entries: [NutritionEntry]? { nutrition.days[date]?.entries(of: meal) }

    var body: some View {
        List {
            if nutrition.needsPassword {
                NutritionNotice(text: String(localized: "Ta session est terminée."), action: "Ouvrir les réglages") {
                    appState.showSettings = true
                }
                .listRowBackground(Color.clear)
            }
            if let entries {
                if entries.isEmpty {
                    empty
                } else {
                    totals(of: entries)
                    Section {
                        ForEach(entries) { entry in
                            row(entry)
                        }
                    }
                    .listRowBackground(NoopTheme.card)
                    .listRowSeparatorTint(NoopTheme.separator)
                }
            } else {
                EmptyStateView(symbol: "wifi.slash", message: "Ce jour n'est pas gardé sur cet iPhone.")
                    .listRowBackground(Color.clear)
            }
        }
        .scrollContentBackground(.hidden)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(meal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canChange {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showSearch = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Ajouter un aliment")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { bottomBar }
        .sheet(isPresented: $showSearch) {
            FoodSearchView(meal: meal, date: date)
                .statusToast()
        }
        .sheet(item: $edited) { entry in
            FoodSheet(mode: .edit(entry))
                .statusToast()
        }
    }

    // MARK: Rows

    private func totals(of entries: [NutritionEntry]) -> some View {
        let sum = entries.reduce(Nutrients.zero) { $0 + $1.nutrients }
        return Section {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Text(verbatim: sum.kcal.kcalText)
                    .font(.title.weight(.semibold).monospacedDigit())
                    .foregroundStyle(NoopTheme.textPrimary)
                ForEach(Macro.allCases) { macro in
                    DetailRow(name: macro.title, value: macro.grams(in: sum).gramsText)
                }
            }
            .contentTransition(.numericText())
        }
        .listRowBackground(NoopTheme.card)
        .listRowSeparatorTint(NoopTheme.separator)
    }

    private var empty: some View {
        EmptyStateView(
            symbol: "fork.knife",
            message: "Rien pour l'instant",
            actionTitle: canChange ? "Ajouter un aliment" : nil
        ) { showSearch = true }
        .padding(.top, NoopTheme.Space.l)
        .listRowBackground(Color.clear)
    }

    private func row(_ entry: NutritionEntry) -> some View {
        let isDeleting = deleting.contains(entry.id)
        return Button {
            edited = entry
        } label: {
            MealEntryRow(entry: entry, isBusy: isDeleting)
        }
        .disabled(isDeleting)
        .swipeActions(edge: .trailing) {
            if canChange, !isDeleting {
                // No destructive role: the row only leaves once the server has deleted it.
                Button("Supprimer") { delete(entry) }
                    .tint(NoopTheme.recoveryRed)
            }
        }
        .contextMenu {
            if canChange, !isDeleting {
                Button("Supprimer", role: .destructive) { delete(entry) }
            }
        }
    }

    // MARK: Delete and undo

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if let deleteError {
                Text(verbatim: deleteError)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(NoopTheme.Space.s)
                    .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
            }
            if let deleted {
                UndoDeleteBar(
                    deleted: deleted,
                    restore: restore,
                    close: options.messagesStay ? { self.deleted = nil } : nil
                )
                    .task(id: deleted.id) { await expire(deleted.id) }
            }
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.bottom, deleteError == nil && deleted == nil ? 0 : NoopTheme.Space.xs)
    }

    private func delete(_ entry: NutritionEntry) {
        guard !deleting.contains(entry.id) else { return }
        deleting.insert(entry.id)
        deleteError = nil
        Task {
            defer { deleting.remove(entry.id) }
            do {
                try await nutrition.delete(entry)
                deleted = DeletedEntry(entry: entry)
                AccessibilityNotification.Announcement(String(localized: "Aliment supprimé")).post()
            } catch is CancellationError {
            } catch {
                deleteError = error.localizedDescription
            }
        }
    }

    private func restore() {
        guard var current = deleted, !current.isRestoring else { return }
        current.isRestoring = true
        current.error = nil
        deleted = current
        Task {
            do {
                try await nutrition.add(current.draft)
                if deleted?.id == current.id { deleted = nil }
            } catch {
                guard deleted?.id == current.id else { return }
                deleted?.isRestoring = false
                if !(error is CancellationError) { deleted?.error = error.localizedDescription }
            }
        }
    }

    /// The offer lasts 6 seconds, 10 with VoiceOver, or until closed. Once used, it stays until the food is back.
    private func expire(_ id: UUID) async {
        guard !options.messagesStay else { return }
        let delay: Duration = .seconds(UIAccessibility.isVoiceOverRunning ? 10 : 6)
        guard (try? await Task.sleep(for: delay)) != nil else { return }
        guard let deleted, deleted.id == id, !deleted.isRestoring, deleted.error == nil else { return }
        self.deleted = nil
    }
}

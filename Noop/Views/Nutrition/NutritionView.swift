import NoopCore
import SwiftUI

struct NutritionView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.scenePhase) private var scenePhase
    /// Last load error of each day, so that a late answer never speaks about another day.
    @State private var failures: [String: String] = [:]
    @State private var favoritesAccount: String?
    @State private var showSetup = false
    @State private var deletion = MealDeletion()
    // A sheet belongs to the day it was opened from.
    @State private var search: SearchTarget?
    @State private var edited: NutritionEntry?

    private var nutrition: NutritionStore { appState.nutrition }
    private var canAdd: Bool { nutrition.isConnected && !nutrition.needsPassword }

    private struct SearchTarget: Identifiable {
        let meal: Meal
        let date: String
        var id: String { "\(date) \(meal.rawValue)" }
    }

    /// Signing in, or entering the password again, loads the open day without changing it.
    private struct LoadKey: Equatable {
        let date: String
        let account: String?
        let needsPassword: Bool
    }

    private var loadKey: LoadKey {
        LoadKey(date: nutrition.selectedDate, account: accountKey, needsPassword: nutrition.needsPassword)
    }

    private var accountKey: String? {
        nutrition.account.map { "\($0.serverURL.absoluteString) \($0.email)" }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // No spacing of its own: meal rows touch, the rest pads itself.
                LazyVStack(spacing: 0) {
                    if nutrition.isUnreadable {
                        NutritionSkeleton()
                            .padding(.top, NoopTheme.Space.m)
                    } else if nutrition.isConnected {
                        connectedContent
                    } else {
                        signedOutContent
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.bottom, NoopTheme.Space.m)
            }
            .noopKeyboard()
            .refreshable {
                await appState.refreshAll(loadsDay: false)
                await load()
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Nutrition")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbarItem() }
        }
        .task(id: loadKey) { await load() }
        .task(id: loadKey) { await loadFavorites() }
        .onChange(of: accountKey) { deletion.reset() }
        .onChange(of: nutrition.selectedDate) { deletion.error = nil }
        .sheet(item: $search) { target in
            FoodSearchView(meal: target.meal, date: target.date)
                .statusToast()
        }
        .sheet(item: $edited) { entry in
            FoodSheet(mode: .edit(entry))
                .statusToast()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await load() }
        }
        .fullScreenCover(isPresented: $showSetup) {
            SetupView()
                .statusToast()
        }
    }

    // MARK: Content

    private var signedOutContent: some View {
        EmptyStateView(
            symbol: "fork.knife",
            message: "Note ce que tu manges et suis tes objectifs.",
            actionTitle: "Se connecter"
        ) { showSetup = true }
        .padding(.top, NoopTheme.Space.xl)
    }

    @ViewBuilder
    private var connectedContent: some View {
        let date = nutrition.selectedDate
        DaySwitcher(date: date, canGoForward: nutrition.canGoToNextDay) {
            nutrition.moveSelectedDay(by: $0)
        }
        notice(for: date)
        if let day = nutrition.days[date] {
            NutritionSummary(
                totals: day.totals,
                goal: nutrition.goal(on: date) ?? day.goal,
                burned: appState.energyBurned(on: date),
                date: date
            )
            .padding(.top, NoopTheme.Space.m)
            ForEach(Meal.allCases) { meal in
                MealSection(
                    meal: meal,
                    entries: day.entries(of: meal),
                    canChange: canAdd,
                    deleting: deletion.deleting,
                    add: { search = SearchTarget(meal: meal, date: date) },
                    open: { edited = $0 },
                    delete: { deletion.delete($0, in: nutrition) }
                )
            }
        } else if nutrition.needsPassword || (nutrition.isOffline && failures[date] != nil) {
            EmptyStateView(symbol: "wifi.slash", message: "Ce jour n'est pas gardé sur cet iPhone.")
                .padding(.top, NoopTheme.Space.xl)
        } else if failures[date] == nil {
            NutritionSkeleton()
                .padding(.top, NoopTheme.Space.m)
        }
        if canAdd, nutrition.nextSetupStep == .profile || nutrition.nextSetupStep == .goals {
            setupRow
                .padding(.top, NoopTheme.Space.m)
        }
    }

    @ViewBuilder
    private func notice(for date: String) -> some View {
        if nutrition.needsPassword {
            NutritionNotice(text: String(localized: "Ta session est terminée."), action: "Ouvrir les réglages") {
                appState.showSettings = true
            }
        } else if nutrition.isOffline {
            NutritionNotice(text: String(localized: "Hors ligne"), action: "Réessayer") {
                Task { await load() }
            }
        } else if let message = failures[date] {
            NutritionNotice(text: message, action: "Réessayer") {
                Task { await load() }
            }
        }
    }

    private var setupRow: some View {
        Button {
            showSetup = true
        } label: {
            Text("Terminer la configuration")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(NoopTheme.accent)
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.pressable)
    }

    // MARK: Bottom bar

    /// Undo and errors of deletions, above the sentence field.
    private var bottomBar: some View {
        VStack(spacing: 0) {
            VStack(spacing: NoopTheme.Space.xs) {
                if let error = deletion.error {
                    Text(verbatim: error)
                        .font(.footnote)
                        .foregroundStyle(NoopTheme.textPrimary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(NoopTheme.Space.s)
                        .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
                }
                if let deleted = deletion.deleted {
                    UndoDeleteBar(
                        deleted: deleted,
                        restore: { deletion.restore(in: nutrition) },
                        // After a failure the bar stays: it must be possible to close it.
                        close: options.messagesStay || deleted.error != nil ? { deletion.deleted = nil } : nil
                    )
                    .task(id: deleted.id) { await expire(deleted.id) }
                }
            }
            .padding(.horizontal, NoopTheme.Space.m)
            .padding(.bottom, deletion.error == nil && deletion.deleted == nil ? 0 : NoopTheme.Space.xs)
            if canAdd {
                SentenceBar(date: nutrition.selectedDate)
            }
        }
    }

    /// The offer lasts 6 seconds, 10 with VoiceOver, or until closed. Once used, it stays until the food is back.
    private func expire(_ id: UUID) async {
        guard !options.messagesStay else { return }
        let delay: Duration = .seconds(UIAccessibility.isVoiceOverRunning ? 10 : 6)
        guard (try? await Task.sleep(for: delay)) != nil else { return }
        guard let deleted = deletion.deleted, deleted.id == id, !deleted.isRestoring, deleted.error == nil else { return }
        deletion.deleted = nil
    }

    // MARK: Loading

    private func load() async {
        guard canAdd else { return }
        let date = nutrition.selectedDate
        failures[date] = nil
        do {
            try await nutrition.loadDay(date)
        } catch is CancellationError {
        } catch {
            failures[date] = error.localizedDescription
        }
    }

    private func loadFavorites() async {
        guard canAdd, let account = accountKey, favoritesAccount != account else { return }
        // Not shown here: a failure is retried the next time.
        guard (try? await nutrition.loadFavorites()) != nil else { return }
        favoritesAccount = account
    }
}

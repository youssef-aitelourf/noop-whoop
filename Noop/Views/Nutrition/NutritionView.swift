import NoopCore
import SwiftUI

struct NutritionView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Last load error of each day, so that a late answer never speaks about another day.
    @State private var failures: [String: String] = [:]
    @State private var favoritesAccount: String?
    @State private var showSetup = false
    @State private var deletion = MealDeletion()
    // A sheet belongs to the day it was opened from.
    @State private var search: SearchTarget?
    @State private var edited: NutritionEntry?
    @State private var addMenu: DayTarget?
    @State private var scanner: DayTarget?
    @State private var describing: DayTarget?
    /// Opened once the menu has closed.
    @State private var chosen: (choice: AddFoodMenu.Choice, target: DayTarget)?
    @State private var choices = 0
    /// Acted on once the scanner has closed.
    @State private var scanned: (scan: FoodSearchList.Scanned, target: DayTarget)?
    /// The sentence being described, not sent yet.
    @State private var sentence = ""

    private var nutrition: NutritionStore { appState.nutrition }
    private var canAdd: Bool { nutrition.isConnected && !nutrition.needsPassword }

    private struct SearchTarget: Identifiable {
        /// Without one, the hour decides.
        let meal: Meal?
        let date: String
        var scan: FoodSearchList.Scanned?
        var id: String { "\(date) \(meal?.rawValue ?? "")" }
    }

    private struct DayTarget: Identifiable {
        let date: String
        /// The meal whose + was tapped.
        var meal: Meal?
        var id: String { date }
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

    /// From the size at which each macro takes several lines, the summary would fill half the screen.
    private var pinnedViews: PinnedScrollableViews {
        dynamicTypeSize >= .xxLarge ? [] : .sectionHeaders
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                // No spacing of its own: each part pads itself.
                LazyVStack(spacing: 0, pinnedViews: pinnedViews) {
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
            .refreshable {
                await appState.refreshAll(loadsDay: false)
                await load()
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Nutrition")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { CoachToolbarItem() }
        }
        .task(id: loadKey) { await load() }
        .task(id: loadKey) { await loadFavorites() }
        .onChange(of: accountKey) {
            deletion.reset()
            sentence = ""
        }
        .onChange(of: nutrition.selectedDate) { deletion.error = nil }
        .sheet(item: $search) { target in
            FoodSearchView(meal: target.meal, date: target.date, scan: target.scan)
                .statusToast()
        }
        .sheet(item: $addMenu, onDismiss: openChoice) { target in
            AddFoodMenu { choice in
                chosen = (choice, target)
                choices += 1
                addMenu = nil
            }
            .statusToast()
        }
        .fullScreenCover(item: $scanner, onDismiss: openScan) { target in
            BarcodeScannerView(
                onFound: { scanned = (.found($0), target) },
                onCreate: { scanned = (.unknown($0), target) }
            )
            .statusToast()
        }
        .sheet(item: $describing) { target in
            DescribeMealView(date: target.date, meal: target.meal, text: $sentence)
                .statusToast()
        }
        .noopFeedback(.selection, trigger: choices)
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
        DaySwitcher(date: date, canGoForward: nutrition.canGoToNextDay, goToToday: nutrition.goToToday) {
            nutrition.moveSelectedDay(by: $0)
        }
        notice(for: date)
        if let day = nutrition.days[date] {
            // With the header's own margin, as far from the day as the meals are from each other.
            Color.clear.frame(height: NoopTheme.Space.xs)
            Section {
                ForEach(Meal.allCases) { meal in
                    MealSection(
                        meal: meal,
                        date: date,
                        entries: day.entries(of: meal),
                        canChange: canAdd,
                        deleting: deletion.deleting,
                        choose: { choice, date in
                            chosen = (choice, DayTarget(date: date, meal: meal))
                            choices += 1
                        },
                        menuClosed: openChoice,
                        open: { edited = $0 },
                        delete: { deletion.delete($0, in: nutrition) }
                    )
                    .padding(.top, meal == Meal.allCases.first ? NoopTheme.Space.xxs : NoopTheme.Space.s)
                }
                setup
            } header: {
                summary(of: day, on: date)
            }
        } else {
            if nutrition.needsPassword || (nutrition.isOffline && failures[date] != nil) {
                EmptyStateView(symbol: "wifi.slash", message: "Ce jour n'est pas gardé sur cet iPhone.")
                    .padding(.top, NoopTheme.Space.xl)
            } else if failures[date] == nil {
                NutritionSkeleton()
                    .padding(.top, NoopTheme.Space.m)
            }
            setup
        }
    }

    /// Stays under the title while the meals scroll. Its backdrop hides them, up to the screen edges.
    private func summary(of day: NutritionDay, on date: String) -> some View {
        NutritionSummary(
            totals: day.totals,
            goal: nutrition.goal(on: date) ?? day.goal,
            burned: appState.energyBurned(on: date),
            date: date
        )
        .padding(.top, NoopTheme.Space.xs)
        .padding(.bottom, NoopTheme.Space.s)
        .background {
            VStack(spacing: 0) {
                NoopTheme.background
                LinearGradient(
                    colors: [NoopTheme.background, NoopTheme.background.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: NoopTheme.Space.s)
            }
            .padding(.horizontal, -NoopTheme.Space.screen)
            .ignoresSafeArea(edges: .top)
        }
    }

    @ViewBuilder
    private var setup: some View {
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

    // MARK: Adding

    private func openChoice() {
        guard let chosen else { return }
        self.chosen = nil
        let target = chosen.target
        switch chosen.choice {
        case .search: search = SearchTarget(meal: target.meal, date: target.date)
        case .scan: scanner = target
        case .describe: describing = target
        }
    }

    /// The search goes on with what the camera read. Closed without a result, nothing opens.
    private func openScan() {
        if let scanned {
            search = SearchTarget(meal: scanned.target.meal, date: scanned.target.date, scan: scanned.scan)
        }
        scanned = nil
    }

    // MARK: Bottom bar

    /// Undo and errors of deletions, above the + button. No backdrop: the list shows around them.
    private var bottomBar: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if let error = deletion.error {
                Text(verbatim: error)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(NoopTheme.Space.s)
                    .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
                    .padding(.horizontal, NoopTheme.Space.m)
            }
            if let deleted = deletion.deleted {
                UndoDeleteBar(
                    deleted: deleted,
                    restore: { deletion.restore(in: nutrition) },
                    // After a failure the bar stays: it must be possible to close it.
                    close: options.messagesStay || deleted.error != nil ? { deletion.deleted = nil } : nil
                )
                .task(id: deleted.id) { await expire(deleted.id) }
                .padding(.horizontal, NoopTheme.Space.m)
            }
            if canAdd {
                addButton
                    .frame(maxWidth: .infinity, alignment: options.leftHanded ? .leading : .trailing)
                    .padding(.horizontal, NoopTheme.Space.screen)
            }
        }
        .padding(.bottom, NoopTheme.Space.xs)
    }

    private var addButton: some View {
        Button {
            addMenu = DayTarget(date: nutrition.selectedDate)
        } label: {
            Image(systemName: "plus")
                .font(.title2.weight(.semibold))
                // Larger symbols would spill out of the circle.
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .foregroundStyle(NoopTheme.onAccent)
                .frame(width: 56, height: 56)
                .background(NoopTheme.accent, in: Circle())
                .noopContrastOutline(Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Ajouter un repas")
        .accessibilityShowsLargeContentViewer {
            Label("Ajouter un repas", systemImage: "plus")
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

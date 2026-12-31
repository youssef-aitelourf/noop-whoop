import NoopCore
import SwiftUI

struct NutritionView: View {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Last load error of each day, so that a late answer never speaks about another day.
    @State private var failures: [String: String] = [:]
    @State private var favoritesAccount: String?
    @State private var showSetup = false
    @State private var deletion = MealDeletion()
    @State private var edited: NutritionEntry?
    /// Picked in the menu of a meal, opened once that menu has closed.
    @State private var chosen: FoodAddRequest?
    @State private var choices = 0

    private var nutrition: NutritionStore { appState.nutrition }
    private var canAdd: Bool { nutrition.isConnected && !nutrition.needsPassword }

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

    /// From the size at which each macro takes several lines, the band would fill half the screen.
    private var hasBand: Bool { dynamicTypeSize < .xxLarge }

    /// Where the meals start under the top bar, and where the summary ends, on screen.
    @State private var contentTop: CGFloat = 0
    @State private var summaryBottom: CGFloat = .infinity
    private static let top = "top"

    private var showsBand: Bool {
        hasBand && nutrition.days[nutrition.selectedDate] != nil && summaryBottom < contentTop
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScrollView {
                    // No spacing of its own: each part pads itself.
                    LazyVStack(spacing: 0) {
                        Color.clear.frame(height: 0).id(Self.top)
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
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY + $0.safeAreaInsets.top } action: {
                    contentTop = $0
                }
                .overlay(alignment: .top) {
                    if showsBand, let day = nutrition.days[nutrition.selectedDate] {
                        band(of: day, on: nutrition.selectedDate) {
                            withAnimation(reduceMotion ? nil : .snappy) { reader.scrollTo(Self.top, anchor: .top) }
                        }
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: showsBand)
            }
            .refreshable {
                await appState.refreshAll(loadsDay: false)
                await load()
            }
            .safeAreaInset(edge: .bottom) { bottomBar }
            .background(DayMomentBackground(page: .nutrition))
            // No title: the tab and the color of the page say where it is (#36).
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                SideMenuToolbarItem()
                if !nutrition.isUnreadable, nutrition.isConnected {
                    ToolbarItem(placement: .principal) { NutritionToolbarDaySwitcher() }
                }
            }
            .noopTranslucentTopBar()
        }
        .task(id: loadKey) { await load() }
        .task(id: loadKey) { await loadFavorites() }
        .onChange(of: accountKey) {
            deletion.reset()
        }
        .onChange(of: nutrition.selectedDate) { deletion.error = nil }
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
        notice(for: date)
        if let day = nutrition.days[date] {
            summary(of: day, on: date)
            Group {
                ForEach(Meal.allCases) { meal in
                    MealSection(
                        meal: meal,
                        date: date,
                        entries: day.entries(of: meal),
                        canChange: canAdd,
                        deleting: deletion.deleting,
                        choose: { choice, date in
                            chosen = FoodAddRequest(choice: choice, date: date, meal: meal)
                            choices += 1
                        },
                        menuClosed: openChoice,
                        open: { edited = $0 },
                        delete: { deletion.delete($0, in: nutrition) }
                    )
                    .padding(.top, meal == Meal.allCases.first ? NoopTheme.Space.xxs : NoopTheme.Space.s)
                }
                setup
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

    /// At the top of the day; once it has scrolled under the top bar, `band` takes its place.
    private func summary(of day: NutritionDay, on date: String) -> some View {
        NutritionSummary(
            totals: day.totals,
            goal: nutrition.goal(on: date) ?? day.goal,
            burned: appState.energyBurned(on: date),
            date: date
        )
        .padding(.top, NoopTheme.Space.xs)
        .padding(.bottom, NoopTheme.Space.s)
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { summaryBottom = $0 }
    }

    /// Opaque up to the top of the screen: the meals never show through the bar.
    private func band(of day: NutritionDay, on date: String, toTop: @escaping () -> Void) -> some View {
        Button(action: toTop) {
            NutritionBand(totals: day.totals, goal: nutrition.goal(on: date) ?? day.goal)
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    DayMomentBand(page: .nutrition)
                        .overlay(alignment: .bottom) { Hairline() }
                        .ignoresSafeArea(edges: .top)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("nutritionBand")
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
        appState.foodRequest = chosen
    }

    // MARK: Bottom bar

    /// Undo and errors of deletions, above the bar. No backdrop: the list shows around them.
    private var bottomBar: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if let error = deletion.error {
                Text(verbatim: error)
                    .font(.footnote)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(NoopTheme.Space.s)
                    .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
                    .noopContrastOutline(RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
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
        }
        .padding(.bottom, NoopTheme.Space.xs)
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

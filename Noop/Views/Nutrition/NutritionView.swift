import NoopCore
import SwiftUI

struct NutritionView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    /// Last load error of each day, so that a late answer never speaks about another day.
    @State private var failures: [String: String] = [:]
    @State private var favoritesAccount: String?
    @State private var showSetup = false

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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    if nutrition.isConnected {
                        connectedContent
                    } else {
                        signedOutContent
                    }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.bottom, NoopTheme.Space.m)
            }
            .refreshable { await load() }
            .safeAreaInset(edge: .bottom) {
                if canAdd {
                    SentenceBar(date: nutrition.selectedDate)
                }
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Nutrition")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar { SettingsToolbarItem() }
        }
        .task(id: loadKey) { await load() }
        .task(id: loadKey) { await loadFavorites() }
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
            VStack(spacing: 0) {
                ForEach(Meal.allCases) { meal in
                    if meal != Meal.allCases.first {
                        Hairline()
                            .padding(.leading, NoopTheme.Space.m)
                    }
                    MealRow(meal: meal, date: date, entries: day.entries(of: meal), canAdd: canAdd)
                        // A sheet or a pushed page belongs to the day it was opened from.
                        .id("\(date) \(meal.rawValue)")
                }
            }
            .noopCard(padding: 0)
        } else if nutrition.needsPassword || (nutrition.isOffline && failures[date] != nil) {
            EmptyStateView(symbol: "wifi.slash", message: "Ce jour n'est pas gardé sur cet iPhone.")
                .padding(.top, NoopTheme.Space.l)
        } else if failures[date] == nil {
            placeholder
        }
        if canAdd, nutrition.nextSetupStep == .profile || nutrition.nextSetupStep == .goals {
            setupRow
        }
    }

    /// Shaped like the calorie card and the meals.
    private var placeholder: some View {
        VStack(spacing: NoopTheme.Space.m) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.s) {
                Text(verbatim: "0 000,0")
                    .font(.largeTitle)
                Text(verbatim: "0 000,0 sur 0 000 kcal")
                ThinBar(fraction: 0, color: NoopTheme.track)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noopCard(padding: NoopTheme.Space.screen)
            VStack(spacing: 0) {
                ForEach(Meal.allCases) { meal in
                    Text(meal.title)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .padding(.vertical, NoopTheme.Space.s)
                }
            }
            .padding(.horizontal, NoopTheme.Space.m)
            .noopCard(padding: 0)
        }
        .skeleton()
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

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
            VStack(spacing: 0) {
                NutritionTitleRow()
                    .padding(.horizontal, 20)
                ScrollView {
                    VStack(spacing: 10) {
                        if nutrition.isConnected {
                            connectedContent
                        } else {
                            signedOutContent
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 16)
                }
                .refreshable { await load() }
            }
            .safeAreaInset(edge: .bottom) {
                if canAdd {
                    SentenceBar(date: nutrition.selectedDate)
                }
            }
            .background(NoopTheme.background.ignoresSafeArea())
            // Names the back button of pushed pages; the bar itself is hidden here.
            .navigationTitle("Nutrition")
            .toolbar(.hidden, for: .navigationBar)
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
        VStack(spacing: 16) {
            Text("Note ce que tu manges et suis tes objectifs.")
                .font(.body)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
            SettingsButton(title: "Se connecter", isProminent: true) { showSetup = true }
        }
        .padding(.top, 32)
    }

    @ViewBuilder
    private var connectedContent: some View {
        let date = nutrition.selectedDate
        NutritionDayRow()
        notice(for: date)
        if let day = nutrition.days[date] {
            NutritionSummary(
                totals: day.totals,
                goal: nutrition.goal(on: date) ?? day.goal,
                burned: appState.energyBurned(on: date),
                date: date
            )
            .padding(.bottom, 6)
            ForEach(Meal.allCases) { meal in
                MealCard(meal: meal, date: date, entries: day.entries(of: meal), canAdd: canAdd)
                    // A sheet or a pushed page belongs to the day it was opened from.
                    .id("\(date) \(meal.rawValue)")
            }
        } else if nutrition.needsPassword || (nutrition.isOffline && failures[date] != nil) {
            Text("Ce jour n'est pas gardé sur cet iPhone.")
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.top, 24)
        } else if failures[date] == nil {
            ProgressView()
                .padding(.top, 32)
        }
        if canAdd, nutrition.nextSetupStep == .profile || nutrition.nextSetupStep == .goals {
            setupRow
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
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

private struct NutritionTitleRow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack {
            Text("Nutrition")
                .font(.title.bold())
                .foregroundStyle(NoopTheme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.title3)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Réglages")
        }
    }
}

private struct NutritionDayRow: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        HStack {
            arrow("chevron.left", label: "Jour précédent", enabled: true, offset: -1)
            Text(DayKey.long(appState.nutrition.selectedDate))
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            arrow("chevron.right", label: "Jour suivant", enabled: appState.nutrition.canGoToNextDay, offset: 1)
        }
    }

    private func arrow(_ symbol: String, label: LocalizedStringKey, enabled: Bool, offset: Int) -> some View {
        Button {
            appState.nutrition.moveSelectedDay(by: offset)
        } label: {
            Image(systemName: symbol)
                .foregroundStyle(enabled ? NoopTheme.textPrimary : NoopTheme.separator)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

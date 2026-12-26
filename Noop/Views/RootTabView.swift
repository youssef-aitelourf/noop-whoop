import SwiftUI

struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSetup = false
    /// The page chosen in the side menu.
    @State private var menuPage: MenuPage?

    var body: some View {
        @Bindable var bindableState = appState

        TabView(selection: $bindableState.selectedTab) {
            HomeView()
                .tabItem { Label("Accueil", systemImage: "house.fill") }
                .tag(NoopTab.home)

            ActivityView()
                .tabItem { Label("Activité", systemImage: "figure.run") }
                .tag(NoopTab.activity)

            SleepView()
                .tabItem { Label("Sommeil", systemImage: "bed.double.fill") }
                .tag(NoopTab.sleep)

            NutritionView()
                .tabItem { Label("Nutrition", systemImage: "fork.knife") }
                .tag(NoopTab.nutrition)
        }
        // The page behind the menu is not read.
        .accessibilityHidden(appState.showMenu)
        .background(NoopTheme.background.ignoresSafeArea())
        .statusToast()
        // Here only: the covers have their own toast, one haptic is enough.
        .noopFeedback(.success, trigger: appState.statusMessage) { _, message in message != nil }
        .noopFeedback(.error, trigger: appState.errorMessage) { _, message in message != nil }
        .overlay {
            SideMenuOverlay { menuPage = $0 }
        }
        .sheet(isPresented: $bindableState.showCoach, onDismiss: openSettingsAfterCoach) {
            CoachView()
                .statusToast()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(item: $menuPage) { page in
            MenuPageView(page: page)
                .statusToast()
        }
        .fullScreenCover(isPresented: $bindableState.showSettings) {
            SettingsHomeView()
                .statusToast()
        }
        .fullScreenCover(isPresented: $showSetup) {
            SetupView()
                .statusToast()
        }
        .onAppear { showSetup = appState.nutrition.shouldOfferSetup }
        // Signing in, on a new iPhone too, brings the coach's history. Switching accounts clears the active screen.
        .onChange(of: appState.nutrition.account) { old, new in
            if old != new { appState.handleAccountChange() }
            appState.syncCoachHistory()
        }
        .onChange(of: appState.nutrition.needsPassword) { appState.syncCoachHistory() }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            PointReminders.clearDelivered()
            await appState.followMoments()
        }
        // Again at each launch: the language may have changed.
        .task {
            if appState.pointReminders == true { await PointReminders.schedule() }
        }
        .onChange(of: appState.reminderTaps) { menuPage = nil }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appState.refreshIfStale()
            appState.syncCoachHistory()
            appState.nutrition.refreshToday()
            appState.backup.scheduleSync(after: .seconds(1))
            refreshSteps()
            if appState.healthKit.isEnabled {
                Task { await appState.syncHealthKit(silent: true) }
            }
        }
    }

    private func openSettingsAfterCoach() {
        guard appState.opensSettingsAfterCoach else { return }
        appState.opensSettingsAfterCoach = false
        appState.showSettings = true
    }

    /// Never triggers the permission prompt: it only runs once the user has allowed step counting.
    private func refreshSteps() {
        guard StepCounter.isAuthorized else { return }
        Task {
            guard let week = try? await StepCounter.lastWeek() else { return }
            appState.mergeSteps(week.steps, meters: week.meters)
        }
    }
}

extension View {
    /// Shows `AppState` messages above this view. Full-screen covers need their own.
    func statusToast() -> some View { modifier(StatusToast()) }
}

private struct StatusToast: ViewModifier {
    @Environment(AppState.self) private var appState
    @Environment(AccessibilityOptions.self) private var options
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { toastBanner }
            .animation(reduceMotion ? nil : .snappy, value: appState.statusMessage)
            .animation(reduceMotion ? nil : .snappy, value: appState.errorMessage)
    }

    @ViewBuilder
    private var toastBanner: some View {
        if let message = appState.errorMessage {
            toast(text: message, symbol: "exclamationmark.triangle.fill", color: NoopTheme.recoveryRed)
        } else if let message = appState.statusMessage {
            toast(text: message, symbol: "checkmark.circle.fill", color: NoopTheme.recoveryGreen)
        }
    }

    private func toast(text: String, symbol: String, color: Color) -> some View {
        HStack(spacing: NoopTheme.Space.xs) {
            HStack(spacing: NoopTheme.Space.s) {
                Image(systemName: symbol)
                    .foregroundStyle(color)
                    .accessibilityHidden(true)
                Text(text)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    // Nothing cuts a message the user can take their time to read.
                    .lineLimit(options.messagesStay ? nil : 3)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
            .onTapGesture { appState.dismissBanner() }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Toucher pour fermer")
            .accessibilityAction { appState.dismissBanner() }

            if options.messagesStay {
                Button {
                    appState.dismissBanner()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.noopIcon)
                .accessibilityLabel("Fermer")
            }
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.vertical, NoopTheme.Space.s)
        .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous))
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.top, NoopTheme.Space.xs)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }
}

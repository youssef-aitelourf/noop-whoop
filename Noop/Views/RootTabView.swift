import SwiftUI

struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSetup = false

    var body: some View {
        @Bindable var bindableState = appState

        TabView(selection: $bindableState.selectedTab) {
            VitalsView()
                .tabItem { Label("Vitals", systemImage: "waveform.path.ecg") }
                .tag(NoopTab.vitals)

            NutritionView()
                .tabItem { Label("Nutrition", systemImage: "fork.knife") }
                .tag(NoopTab.nutrition)

            CoachView()
                .tabItem { Label("Coach", systemImage: "sparkles") }
                .tag(NoopTab.coach)
        }
        .background(NoopTheme.background.ignoresSafeArea())
        .statusToast()
        // Here only: the covers have their own toast, one haptic is enough.
        .sensoryFeedback(.success, trigger: appState.statusMessage) { _, message in message != nil }
        .sensoryFeedback(.error, trigger: appState.errorMessage) { _, message in message != nil }
        .fullScreenCover(isPresented: $bindableState.showSettings) {
            SettingsHomeView()
                .statusToast()
        }
        .fullScreenCover(isPresented: $showSetup) {
            SetupView()
                .statusToast()
        }
        .onAppear { showSetup = appState.nutrition.shouldOfferSetup }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            appState.refreshIfStale()
            appState.nutrition.refreshToday()
            appState.backup.scheduleSync(after: .seconds(1))
            refreshSteps()
            if appState.healthKit.isEnabled {
                Task { await appState.syncHealthKit(silent: true) }
            }
        }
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { toastBanner }
            .animation(.snappy, value: appState.statusMessage)
            .animation(.snappy, value: appState.errorMessage)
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
        HStack(spacing: NoopTheme.Space.s) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(text)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.vertical, NoopTheme.Space.s)
        .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous))
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.top, NoopTheme.Space.xs)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
        .onTapGesture { appState.dismissBanner() }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Toucher pour fermer")
    }
}

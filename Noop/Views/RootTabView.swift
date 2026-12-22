import SwiftUI
import UIKit

struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSetup = false

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(NoopTheme.background)
        appearance.shadowColor = UIColor(NoopTheme.border)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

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

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { toastBanner }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: appState.statusMessage)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: appState.errorMessage)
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
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
            Text(text)
                .font(.footnote.weight(.medium))
                .foregroundStyle(NoopTheme.textPrimary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(NoopTheme.cardElevated)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(color.opacity(0.45), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 14, y: 6)
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .transition(.move(edge: .top).combined(with: .opacity))
        .onTapGesture { appState.dismissBanner() }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Toucher pour fermer")
    }
}

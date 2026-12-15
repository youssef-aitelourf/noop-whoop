import SwiftUI
import UIKit

struct RootTabView: View {
    @Environment(AppState.self) private var appState

    init() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(red: 0x0C / 255, green: 0x0E / 255, blue: 0x13 / 255, alpha: 1)
        appearance.shadowColor = UIColor(red: 0x1D / 255, green: 0x21 / 255, blue: 0x2B / 255, alpha: 1)

        let normal = UIColor(red: 0x5B / 255, green: 0x62 / 255, blue: 0x72 / 255, alpha: 1)
        let selected = UIColor(red: 0x16 / 255, green: 0xE0 / 255, blue: 0x65 / 255, alpha: 1)
        for item in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            item.normal.iconColor = normal
            item.normal.titleTextAttributes = [.foregroundColor: normal]
            item.selected.iconColor = selected
            item.selected.titleTextAttributes = [.foregroundColor: selected]
        }

        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }

    var body: some View {
        @Bindable var bindableState = appState

        TabView(selection: $bindableState.selectedTab) {
            OverviewView()
                .tabItem { Label("Aujourd'hui", systemImage: "waveform.path.ecg") }
                .tag(NoopTab.overview)

            TrendsView()
                .tabItem { Label("Tendances", systemImage: "chart.xyaxis.line") }
                .tag(NoopTab.trends)

            JournalView()
                .tabItem { Label("Journal", systemImage: "checklist") }
                .tag(NoopTab.journal)

            CoachView()
                .tabItem { Label("Coach", systemImage: "sparkles") }
                .tag(NoopTab.coach)

            SettingsView()
                .tabItem { Label("Réglages", systemImage: "slider.horizontal.3") }
                .tag(NoopTab.settings)
        }
        .background(NoopTheme.background.ignoresSafeArea())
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
                .font(.system(size: 13, weight: .medium, design: .rounded))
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

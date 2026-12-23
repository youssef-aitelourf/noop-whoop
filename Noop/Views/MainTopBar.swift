import SwiftUI

extension NoopTab {
    static let all: [NoopTab] = [.vitals, .nutrition, .coach]

    var title: LocalizedStringKey {
        switch self {
        case .vitals: "Vitals"
        case .nutrition: "Nutrition"
        case .coach: "Coach"
        }
    }

    var symbol: String {
        switch self {
        case .vitals: "waveform.path.ecg"
        case .nutrition: "fork.knife"
        case .coach: "sparkles"
        }
    }
}

extension View {
    /// First screen of a tab: the tabs and the settings take the place of the navigation bar.
    /// The pages opened from it keep the system bar, with its back button.
    func mainTopBar(@ViewBuilder actions: () -> some View = { EmptyView() }) -> some View {
        safeAreaInset(edge: .top, spacing: 0) { MainTopBar(actions: actions()) }
            .toolbar(.hidden, for: .navigationBar)
    }
}

private struct MainTopBar<Actions: View>: View {
    let actions: Actions

    @Environment(AppState.self) private var appState

    var body: some View {
        HStack(spacing: NoopTheme.Space.xs) {
            tabs
            Spacer(minLength: 0)
            actions
            Button {
                appState.showSettings = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.noopIcon)
            .accessibilityLabel("Réglages")
        }
        .padding(.horizontal, NoopTheme.Space.screen)
        .padding(.top, NoopTheme.Space.xs)
        .padding(.bottom, NoopTheme.Space.s)
        .background {
            // What scrolls under the bar fades out, up to the screen edge.
            VStack(spacing: 0) {
                NoopTheme.background
                LinearGradient(
                    colors: [NoopTheme.background, NoopTheme.background.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: NoopTheme.Space.s)
            }
            .padding(.bottom, -NoopTheme.Space.xs)
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(NoopTab.all, id: \.self) { tab in
                let isSelected = appState.selectedTab == tab
                Button {
                    appState.selectedTab = tab
                } label: {
                    Text(tab.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(isSelected ? NoopTheme.onAccent : NoopTheme.textSecondary)
                        .padding(.horizontal, NoopTheme.Space.s)
                        .frame(minHeight: 44)
                        .background {
                            if isSelected {
                                Capsule()
                                    .fill(NoopTheme.accent)
                                    .noopContrastOutline(Capsule())
                                    .padding(NoopTheme.Space.xxs)
                            }
                        }
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityShowsLargeContentViewer {
                    Label(tab.title, systemImage: tab.symbol)
                }
            }
        }
        .background(NoopTheme.track, in: Capsule())
        .noopContrastOutline(Capsule())
        // The three tabs and two buttons share one line.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
    }
}

import SwiftUI

/// Scrolling layout shared by the settings home and its pages.
struct SettingsPage<Content: View>: View {
    private let title: LocalizedStringKey
    private let titleDisplayMode: NavigationBarItem.TitleDisplayMode
    private let content: Content

    init(
        _ title: LocalizedStringKey,
        titleDisplayMode: NavigationBarItem.TitleDisplayMode = .inline,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.titleDisplayMode = titleDisplayMode
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: NoopTheme.Space.m) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NoopTheme.Space.screen)
            .padding(.vertical, NoopTheme.Space.m)
        }
        .scrollDismissesKeyboard(.interactively)
        // Here because a sheet does not inherit it from the root.
        .toggleStyle(.noop)
        .background(NoopTheme.background.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(titleDisplayMode)
    }
}

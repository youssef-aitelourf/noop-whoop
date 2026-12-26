import NoopCore
import SwiftUI

/// Opens the side menu, at the top left of the home page.
struct SideMenuToolbarItem: ToolbarContent {
    @Environment(AppState.self) private var appState

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                appState.showMenu = true
            } label: {
                // Always an image: a bar button made of text is drawn as a wide capsule.
                let initial = appState.nutrition.account?.email.first
                Image(systemName: "person.fill")
                    .opacity(initial == nil ? 1 : 0)
                    .overlay {
                        if let initial {
                            Text(verbatim: String(initial).uppercased())
                                .font(.body.weight(.bold))
                                .fixedSize()
                        }
                    }
                    .noopToolbarCircle()
            }
            .accessibilityLabel("Menu")
        }
    }
}

/// A page the menu opens.
enum MenuPage: Identifiable {
    case journal, goals, strap, health, language

    var id: Self { self }
}

/// The panel over the left of the screen, on a dimmed page. No edge swipe opens it: that one goes back.
struct SideMenuOverlay: View {
    let open: (MenuPage) -> Void

    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                if appState.showMenu {
                    Color.black.opacity(0.4)
                        .ignoresSafeArea()
                        .onTapGesture { close() }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                    SideMenuPanel(open: open, close: close)
                        .frame(width: min(340, geometry.size.width * 0.82))
                        .transition(reduceMotion ? .opacity : .move(edge: .leading))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy, value: appState.showMenu)
    }

    private func close() {
        appState.showMenu = false
    }
}

private struct SideMenuPanel: View {
    let open: (MenuPage) -> Void
    let close: () -> Void

    @Environment(AppState.self) private var appState
    @GestureState private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    row("Journal", symbol: "book", value: appState.journalValue) { open(.journal) }
                    Hairline()
                    row("Objectifs", symbol: "target", value: appState.goalValue) { open(.goals) }
                    Hairline()
                    row("Bracelet", symbol: "applewatch", value: appState.strapStatus.state.label) { open(.strap) }
                    Hairline()
                    row("Apple Santé", symbol: "heart.text.square", value: appState.healthKitValue) { open(.health) }
                    Hairline()
                    row("Langue", symbol: "globe", value: LanguagePreference.stored.title) { open(.language) }
                    Spacer(minLength: NoopTheme.Space.xl)
                    row("Réglages", symbol: "slider.horizontal.3", value: "") { appState.showSettings = true }
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.s)
                // Réglages stays at the bottom, and everything scrolls at the largest sizes.
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        // A drag that closes must not press the row it started on.
        .disabled(drag < 0)
        .background(NoopTheme.background.ignoresSafeArea())
        .offset(x: drag)
        .simultaneousGesture(
            DragGesture(minimumDistance: 20, coordinateSpace: .global)
                .updating($drag) { value, drag, _ in
                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                    drag = min(0, value.translation.width)
                }
                .onEnded { value in
                    if value.translation.width < -60, -value.translation.width > abs(value.translation.height) {
                        close()
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { close() }
        .onAppear { AccessibilityNotification.ScreenChanged().post() }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: NoopTheme.Space.s) {
            VStack(alignment: .leading, spacing: NoopTheme.Space.xxs) {
                Text(verbatim: "Noop")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: appState.nutrition.account?.email ?? String(localized: "Non connecté"))
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                close()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.noopIcon)
            .accessibilityLabel("Fermer le menu")
        }
        .padding(.bottom, NoopTheme.Space.m)
    }

    private func row(
        _ title: LocalizedStringKey, symbol: String, value: String, action: @escaping () -> Void
    ) -> some View {
        Button {
            close()
            action()
        } label: {
            SettingsRow(title: title, value: value, symbol: symbol, alwaysStacks: true)
        }
        .buttonStyle(.pressable)
    }
}

/// A page of the menu, over the whole screen.
struct MenuPageView: View {
    let page: MenuPage

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    /// Kept as the page opened: turning the journal on does not swap the page under the finger.
    @State private var opensJournal: Bool?

    var body: some View {
        // The journal has its own "Fermer".
        if page == .journal, opensJournal ?? appState.journalEnabled {
            JournalView()
                .onAppear { opensJournal = true }
        } else {
            NavigationStack {
                content
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Fermer") { dismiss() }
                                .fontWeight(.semibold)
                        }
                    }
            }
            .onAppear { opensJournal = false }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch page {
        case .journal: JournalSettingsView()
        case .goals: GoalsSettingsView()
        case .strap: StrapSettingsView()
        case .health: HealthKitSettingsView()
        case .language: LanguageSettingsView()
        }
    }
}

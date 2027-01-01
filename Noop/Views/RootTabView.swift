import NoopCore
import SwiftUI

struct RootTabView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showSetup = false
    /// The menu of the + is open.
    @State private var showsAdd = false
    @State private var isTyping = false
    /// The margin at the bottom of the screen.
    @State private var homeIndicator: CGFloat = 0
    @State private var editing: SessionEditing?
    /// The page chosen in the side menu.
    @State private var menuPage: MenuPage?

    var body: some View {
        @Bindable var bindableState = appState
        @Bindable var bindableLiveWorkout = appState.liveWorkout

        TabView(selection: $bindableState.selectedTab) {
            HomeView().barPage(.home, clearance: clearance)
            ActivityView().barPage(.activity, clearance: clearance)
            SleepView().barPage(.sleep, clearance: clearance)
            NutritionView().barPage(.nutrition, clearance: clearance)
        }
        // Behind its menu, only the bar itself is read.
        .accessibilityHidden(showsAdd)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { inset in
            if !isTyping { homeIndicator = inset }
        }
        .overlay(alignment: .bottom) { barBackdrop }
        .overlay { addBackdrop }
        .overlay(alignment: .bottom) { bar }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            isTyping = true
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isTyping = false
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
        .sheet(isPresented: $bindableLiveWorkout.isSheetPresented) {
            LiveWorkoutView()
                .statusToast()
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $bindableState.showCoach, onDismiss: openSettingsAfterCoach) {
            CoachView()
                .statusToast()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .foodAddFlow()
        .sessionEditorSheet($editing)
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
            appState.serverDaysAccountChanged()
        }
        .onChange(of: appState.nutrition.needsPassword) {
            appState.syncCoachHistory()
            appState.serverDaysAccountChanged()
        }
        // Again each time something happens: a meal, a session, the step goal.
        .task(id: [scenePhase == .active ? "active" : ""] + appState.checkInKey) {
            guard scenePhase == .active else { return }
            await appState.followMoments()
        }
        .onChange(of: appState.selectedTab) { showsAdd = false }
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

    // MARK: Bar

    /// Hidden under the keyboard rather than carried above it.
    private var bar: some View {
        VStack(spacing: NoopTheme.Space.s) {
            if showsAdd {
                AddMenuPanel(
                    pastDay: pastDay,
                    activeSport: appState.liveWorkout.session?.sport,
                    choose: add,
                    close: closeAdd
                )
                    .frame(maxWidth: 520)
                    .padding(.horizontal, NoopTabBar.sideMargin)
                    // Above the button, which stands out of the bar.
                    .padding(.bottom, NoopTabBar.buttonSide / 2)
                    .transition(
                        reduceMotion ? .opacity : .scale(scale: 0.9, anchor: .bottom).combined(with: .opacity)
                    )
            }
            NoopTabBar(showsAdd: $showsAdd)
                .padding(.bottom, barMargin)
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .opacity(isTyping ? 0 : 1)
        .accessibilityHidden(isTyping || appState.showMenu)
        .allowsHitTesting(!isTyping)
    }

    /// Without a home indicator there is no margin to sink into.
    private var barMargin: CGFloat { homeIndicator > 0 ? -NoopTabBar.sink : NoopTheme.Space.xs }

    /// The bar and the part of its button that stands out. Nothing under the keyboard, where the bar is hidden.
    private var clearance: CGFloat { isTyping ? 0 : NoopTabBar.height + barMargin + NoopTabBar.overhang }

    /// The page ends in its own color at the top of the bar, so that nothing shows through the notch.
    private var barBackdrop: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [NoopTheme.background.opacity(0), NoopTheme.background], startPoint: .top, endPoint: .bottom
            )
            .frame(height: NoopTheme.Space.l)
            // From just above the bar, whose corners turn down into the notch.
            Color.clear
                .frame(height: NoopTabBar.height + barMargin + 6)
                .background(NoopTheme.background, ignoresSafeAreaEdges: .bottom)
                .overlay(alignment: .top) {
                    let side = NoopTabBar.buttonSide + 2 * NoopTabBar.gap
                    Circle()
                        .fill(NoopTheme.background)
                        .frame(width: side, height: side)
                        .offset(y: 6 - side / 2)
                }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .opacity(isTyping ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var addBackdrop: some View {
        if showsAdd {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .onTapGesture(perform: closeAdd)
                .accessibilityHidden(true)
                .transition(.opacity)
        }
    }

    private func closeAdd() {
        withAnimation(reduceMotion ? nil : .snappy) { showsAdd = false }
    }

    /// The day on screen: what is added goes there.
    private var shownDay: String {
        appState.selectedTab == .nutrition ? appState.nutrition.selectedDate : appState.selectedDay.date
    }

    private var pastDay: String? {
        shownDay == LocalDay.today ? nil : DayKey.format(shownDay, .dateTime.weekday(.wide).day().month(.wide))
    }

    private func add(_ choice: AddMenuPanel.Choice) {
        closeAdd()
        switch choice {
        case .coach:
            appState.showCoach = true
        case .session:
            editing = SessionEditing(date: shownDay, session: nil)
        case .liveWorkout(let sport):
            appState.startLiveWorkout(sport)
        case .resumeLiveWorkout:
            appState.liveWorkout.isSheetPresented = true
        case .food(let way):
            if !appState.nutrition.isConnected {
                showSetup = true
            } else if appState.nutrition.needsPassword {
                appState.showSettings = true
            } else {
                appState.foodRequest = FoodAddRequest(choice: way, date: shownDay)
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
    /// A page of the bar: the one of iOS is hidden, and its place left free for ours.
    fileprivate func barPage(_ tab: NoopTab, clearance: CGFloat) -> some View {
        background(BarRoom(height: clearance).accessibilityHidden(true))
        .toolbar(.hidden, for: .tabBar)
        .tag(tab)
    }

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
        // Solid: the title under it must not show through.
        .background(NoopTheme.cardElevated, in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous))
        .noopContrastOutline(RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous))
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.top, NoopTheme.Space.xs)
        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
    }
}

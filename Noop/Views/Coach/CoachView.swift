import NoopCore
import SwiftUI

struct CoachView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showMemorySheet = false
    @State private var showDataSheet = false
    @State private var confirmsClear = false
    @State private var showHistory = false
    @State private var briefingVisible = true
    /// When the 24 hours shown are counted from: not moved while reading.
    @State private var now = Date()
    @State private var olderDaysShown = 0
    /// Counts the times the page was opened, to scroll on each.
    @State private var openings = 0
    @FocusState private var composerFocused: Bool
    /// An answer of the local engine stands for one no AI service gave.
    private var hasNewAnswer: Bool {
        guard let last = appState.coachMessages.last, last.role == .assistant else { return false }
        return last.providerUsed != NoopCoachService.localProviderId
    }

    var body: some View {
        @Bindable var bindableState = appState

        NavigationStack {
            messageFeed
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    CoachComposer(
                        text: $bindableState.coachDraft,
                        isFocused: $composerFocused,
                        // The briefing lists the same questions.
                        showsSuggestions: !appState.coachMessages.isEmpty && !briefingVisible,
                        submit: submit
                    )
                }
                .background(NoopTheme.background.ignoresSafeArea())
                .navigationTitle("Coach")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fermer") { appState.showCoach = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) { moreMenu }
                }
                // Gives the answers the name of their model.
                .task {
                    if appState.coachUsesServer, appState.coachServer == nil { try? await appState.loadCoachServer() }
                }
                .sheet(isPresented: $showMemorySheet) {
                    CoachMemorySheet()
                        .statusToast()
                }
                .sheet(isPresented: $showDataSheet) {
                    CoachDataSheet()
                }
                .sheet(isPresented: $showHistory) {
                    CoachHistoryView()
                        .statusToast()
                }
                .alert("Effacer la conversation ?", isPresented: $confirmsClear) {
                    Button("Effacer la conversation", role: .destructive) { appState.clearCoachHistory() }
                    Button("Annuler", role: .cancel) {}
                } message: {
                    Text("L'écran est vidé. L'historique garde les messages, et la mémoire du coach reste.")
                }
                .noopFeedback(.success, trigger: appState.isSendingCoach) { wasSending, isSending in
                    wasSending && !isSending && hasNewAnswer
                }
                .onChange(of: appState.isSendingCoach) { wasSending, isSending in
                    if wasSending, !isSending { announceAnswer() }
                }
        }
        // On the stack: the panel opening, not the way back from a page pushed inside.
        .onAppear {
            now = Date()
            olderDaysShown = 0
            openings += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            now = Date()
        }
    }

    private var moreMenu: some View {
        Menu {
            Button {
                showMemorySheet = true
            } label: {
                Label {
                    Text("Mémoire Coach")
                    if !appState.coachMemory.isEmpty {
                        Text("\(appState.coachMemory.count) notes")
                    }
                } icon: {
                    Image(systemName: "brain.head.profile")
                }
            }
            Button {
                showHistory = true
            } label: {
                Label("Historique", systemImage: "clock.arrow.circlepath")
            }
            Button {
                showDataSheet = true
            } label: {
                Label("Données envoyées au coach", systemImage: "curlybraces")
            }
            Divider()
            Button(role: .destructive) {
                confirmsClear = true
            } label: {
                Label("Effacer la conversation", systemImage: "trash")
            }
            .disabled(appState.coachMessages.isEmpty)
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("Plus d'actions")
    }

    // MARK: - Message feed

    private var feed: CoachFeed {
        CoachFeed(appState.coachMessages, now: now, timeZone: .current)
    }

    private var messageFeed: some View {
        let split = feed
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: NoopTheme.Space.m) {
                    // Above the advice: what a touch reveals then appears under the button, without a jump.
                    olderMessages(split.olderDays)
                    CoachBriefing(submit: submit)
                        .onAppear { briefingVisible = true }
                        .onDisappear { briefingVisible = false }
                    ForEach(split.recent) { message in
                        CoachMessageView(message: message)
                            .id(message.id)
                    }
                    #if DEBUG
                    ForEach(appState.sampleCoachMessages) { CoachMessageView(message: $0) }
                    #endif
                    if appState.isSendingCoach {
                        CoachTypingIndicator()
                            .id("typing")
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.s)
                .id("feed")
            }
            .noopKeyboard(showsDone: false)
            .onTapGesture {
                if composerFocused { composerFocused = false }
            }
            .onChange(of: appState.coachMessages.count) { old, new in
                if new > old, isInConversation { scrollToLatest(proxy: proxy) }
            }
            .onChange(of: appState.isSendingCoach) {
                scrollToLatest(proxy: proxy)
            }
            .onChange(of: openings, initial: true) { land(proxy: proxy) }
            #if DEBUG
            .task { appState.sampleCoachMessages = await appState.coachSamples() }
            #endif
        }
    }

    @ViewBuilder
    private func olderMessages(_ days: [CoachFeed.Day]) -> some View {
        if days.count > olderDaysShown {
            Button("Messages plus anciens") { olderDaysShown += 1 }
                .buttonStyle(.noopPill)
        }
        ForEach(days.suffix(olderDaysShown)) { day in
            Text(verbatim: DayKey.long(day.date))
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ForEach(day.messages) { message in
                CoachMessageView(message: message)
                    .id(message.id)
            }
        }
    }

    /// The end of the conversation when something was said in the last 24 hours, else the advice.
    private func land(proxy: ScrollViewProxy) {
        let showsEnd = appState.isSendingCoach
            || !CoachFeed(appState.coachMessages, now: Date(), timeZone: .current).recent.isEmpty
        Task {
            // Twice: the lazy stack only measures the rows once it has reached them.
            for _ in 0..<2 {
                if showsEnd {
                    proxy.scrollTo("bottom", anchor: .bottom)
                } else {
                    proxy.scrollTo("feed", anchor: .top)
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private var isInConversation: Bool {
        if appState.isSendingCoach { return true }
        guard let last = appState.coachMessages.last else { return false }
        return Date().timeIntervalSince(last.timestamp) < 3600
    }

    private func scrollToLatest(proxy: ScrollViewProxy, animated: Bool = true) {
        guard !appState.coachMessages.isEmpty || appState.isSendingCoach else { return }
        withAnimation(animated && !reduceMotion ? .snappy : nil) {
            if !appState.isSendingCoach, let last = appState.coachMessages.last, last.role == .assistant {
                // An answer opens on its first line, even when its charts are taller than the screen.
                proxy.scrollTo(last.id, anchor: .top)
            } else {
                proxy.scrollTo("bottom", anchor: .bottom)
            }
        }
    }

    /// VoiceOver reads an answer once it is whole.
    private func announceAnswer() {
        guard let last = appState.coachMessages.last, last.role == .assistant else { return }
        var text = String(CoachMessageView.readable(last.content).characters)
        if last.proposals?.isEmpty == false {
            text += " " + String(localized: "Une proposition attend ta réponse.")
        }
        if let visuals = last.visuals, !visuals.isEmpty {
            let names = visuals.map(\.name).formatted(.list(type: .and).locale(AppLocale.current))
            text += " " + String(localized: "Visuels : \(names).")
        }
        AccessibilityNotification.Announcement(text).post()
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !appState.isSendingCoach else { return }
        appState.coachDraft = ""
        composerFocused = false
        Task {
            await appState.sendCoachMessage(trimmed)
        }
    }
}

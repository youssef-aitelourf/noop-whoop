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
    /// Tells which day is today: not moved while reading.
    @State private var now = Date()
    @State private var olderDaysShown = 0
    /// Kept, as merging the whole history is too much for every keystroke.
    @State private var olderDays: [CoachFeed.Day] = []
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
                    Button("Effacer la conversation", role: .destructive) {
                        appState.clearCoachHistory()
                        olderDaysShown = 0
                    }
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
            appState.syncCoachHistory()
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

    /// What the older days are made of.
    private struct OlderSources: Equatable {
        let messages: [CoachMessage]
        let historyLines: Int
        let account: String?
        let showsExamples: Bool
        let now: Date
    }

    private var olderSources: OlderSources {
        OlderSources(
            messages: appState.coachMessages,
            historyLines: appState.history.lines.count,
            account: appState.history.accountKey,
            showsExamples: appState.showsExamples,
            now: now
        )
    }

    private func mergeOlderDays() {
        let history = appState.history.visibleLines
            .filter { appState.showsExamples || $0.isExample != true }
            .compactMap { $0.event.kind == .message ? $0.event.message : nil }
        olderDays = CoachFeed(appState.coachMessages, history: history, now: now, timeZone: .current).olderDays
    }

    private var messageFeed: some View {
        let split = feed
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: NoopTheme.Space.m) {
                    // Above the advice: what a touch reveals then appears under the button, without a jump.
                    olderMessages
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
            .onChange(of: olderSources, initial: true) { mergeOlderDays() }
            #if DEBUG
            .task { appState.sampleCoachMessages = await appState.coachSamples() }
            #endif
        }
    }

    @ViewBuilder
    private var olderMessages: some View {
        if olderDays.count > olderDaysShown {
            Button("Messages plus anciens") { olderDaysShown += 1 }
                .buttonStyle(.noopPill)
        }
        let conversation = Set(appState.coachMessages.map(\.id))
        ForEach(olderDays.suffix(olderDaysShown)) { day in
            Text(verbatim: DayKey.long(day.date))
                .font(.title3.weight(.semibold))
                .foregroundStyle(NoopTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            ForEach(day.messages) { message in
                // What is only in the history can be read, not acted on.
                if conversation.contains(message.id) {
                    CoachMessageView(message: message)
                        .id(message.id)
                } else {
                    CoachHistoryMessageRow(message: message)
                }
            }
        }
    }

    /// The end of the conversation when something was said today, else the advice.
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

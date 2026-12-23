import NoopCore
import SwiftUI

struct CoachView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inputText = ""
    @State private var showMemorySheet = false
    @State private var showDataSheet = false
    @State private var confirmsClear = false
    @FocusState private var composerFocused: Bool

    private var emptySuggestions: [String] {
        var suggestions = [
            String(localized: "Fais-moi un bilan de ma récupération aujourd'hui"),
            String(localized: "Quelle séance me conseilles-tu aujourd'hui ?"),
            String(localized: "À quelle heure me coucher ce soir ?"),
            String(localized: "Est-ce que je montre des signes de surentraînement ?"),
        ]
        if appState.nutrition.isConnected {
            suggestions.append(String(localized: "Mes objectifs de macros sont-ils adaptés ?"))
        }
        if appState.journalEnabled {
            suggestions.append(String(localized: "Quelles habitudes de mon journal jouent le plus sur ma récupération ?"))
        }
        return suggestions
    }

    /// With a key, an answer of the local engine stands for one the AI service failed to give.
    private var hasNewAnswer: Bool {
        guard let last = appState.coachMessages.last, last.role == .assistant else { return false }
        return !appState.aiHasKey || last.providerUsed != NoopCoachService.localProviderId
    }

    var body: some View {
        NavigationStack {
            messageFeed
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    CoachComposer(
                        text: $inputText,
                        isFocused: $composerFocused,
                        showsSuggestions: !appState.coachMessages.isEmpty,
                        submit: submit
                    )
                }
                .background(NoopTheme.background.ignoresSafeArea())
                .navigationTitle("Coach")
                .toolbarTitleDisplayMode(.inlineLarge)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) { moreMenu }
                    SettingsToolbarItem()
                }
                .sheet(isPresented: $showMemorySheet) {
                    CoachMemorySheet()
                        .statusToast()
                }
                .sheet(isPresented: $showDataSheet) {
                    CoachDataSheet()
                }
                .alert("Effacer la conversation ?", isPresented: $confirmsClear) {
                    Button("Effacer la conversation", role: .destructive) { appState.clearCoachHistory() }
                    Button("Annuler", role: .cancel) {}
                } message: {
                    Text("Les messages sont effacés. La mémoire du coach reste.")
                }
                .sensoryFeedback(.success, trigger: appState.isSendingCoach) { wasSending, isSending in
                    wasSending && !isSending && hasNewAnswer
                }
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

    private var messageFeed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: NoopTheme.Space.m) {
                    CoachSummaryCard()
                    if appState.coachMessages.isEmpty && !appState.isSendingCoach {
                        emptyState
                    } else {
                        ForEach(appState.coachMessages) { message in
                            CoachMessageView(message: message)
                                .id(message.id)
                        }
                        if appState.isSendingCoach {
                            CoachTypingIndicator()
                                .id("typing")
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.s)
            }
            .onChange(of: appState.coachMessages.count) {
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: appState.isSendingCoach) {
                scrollToBottom(proxy: proxy)
            }
            .onAppear {
                scrollToBottom(proxy: proxy, animated: false)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool = true) {
        guard !appState.coachMessages.isEmpty || appState.isSendingCoach else { return }
        withAnimation(animated && !reduceMotion ? .snappy : nil) {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
    }

    private var emptyState: some View {
        VStack(spacing: NoopTheme.Space.l) {
            EmptyStateView(
                symbol: "sparkles",
                message: "Je connais ta récupération, ton sommeil et ton sport des 30 derniers jours."
            )
            VStack(spacing: NoopTheme.Space.xs) {
                ForEach(emptySuggestions, id: \.self) { prompt in
                    CoachSuggestionPill(text: prompt, fillsWidth: true) { submit(prompt) }
                }
            }
            .disabled(appState.isSendingCoach)
        }
        .padding(.top, NoopTheme.Space.m)
    }

    private func submit(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !appState.isSendingCoach else { return }
        inputText = ""
        composerFocused = false
        Task {
            await appState.sendCoachMessage(trimmed)
        }
    }
}

import NoopCore
import SwiftUI

struct CoachView: View {
    @Environment(AppState.self) private var appState
    @State private var inputText = ""
    @FocusState private var composerFocused: Bool

    private static let emptySuggestions: [String] = [
        "Fais-moi un bilan complet de ma récupération aujourd'hui",
        "Quel strain et quelle séance me conseilles-tu aujourd'hui ?",
        "Analyse l'évolution de ma VFC (HRV) sur les 7 derniers jours",
        "À quelle heure me coucher ce soir pour combler ma dette de sommeil ?",
        "Quelles habitudes de mon journal impactent le plus ma récupération ?",
        "Est-ce que je montre des signes de surentraînement ?"
    ]

    private static let quickSuggestions: [String] = [
        "Résume ma journée en 3 points",
        "Strain cible pour aujourd'hui ?",
        "Comment améliorer ma recovery demain ?"
    ]

    private var trimmedInput: String {
        inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                statusAndMetricsBar
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 10)

                messageFeed

                composerBar
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Noop Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        appState.clearCoachHistory()
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(
                                appState.coachMessages.isEmpty
                                    ? NoopTheme.textMuted
                                    : NoopTheme.textSecondary
                            )
                    }
                    .disabled(appState.coachMessages.isEmpty)
                    .accessibilityLabel("Effacer la conversation")
                }
            }
        }
    }

    // MARK: - Status & metrics

    private var statusAndMetricsBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            engineStatusPill

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    metricChip(
                        title: "Date",
                        value: NoopTheme.formatShortDate(appState.selectedDay.date),
                        valueColor: NoopTheme.textPrimary
                    )
                    if let recovery = appState.selectedDay.recovery?.score?.recoveryScore {
                        metricChip(
                            title: "Recovery",
                            value: "\(Int(recovery.rounded()))%",
                            valueColor: NoopTheme.recoveryColor(for: appState.selectedDay.recoveryZone)
                        )
                    }
                    if let strain = appState.selectedDay.cycle?.score?.strain {
                        metricChip(
                            title: "Strain",
                            value: String(format: "%.1f", strain),
                            valueColor: NoopTheme.strainCyan
                        )
                    }
                    if let hrv = appState.selectedDay.recovery?.score?.hrvRmssdMilli {
                        metricChip(
                            title: "VFC",
                            value: "\(Int(hrv.rounded())) ms",
                            valueColor: NoopTheme.textPrimary
                        )
                    }
                    if let rhr = appState.selectedDay.recovery?.score?.restingHeartRate {
                        metricChip(
                            title: "RHR",
                            value: "\(Int(rhr.rounded())) bpm",
                            valueColor: NoopTheme.textPrimary
                        )
                    }
                    if let sleep = appState.selectedDay.sleep?.score?.sleepPerformancePercentage {
                        metricChip(
                            title: "Sommeil",
                            value: "\(Int(sleep.rounded()))%",
                            valueColor: NoopTheme.sleepLavender
                        )
                    }
                    metricChip(
                        title: "Source",
                        value: dataModeLabel(appState.snapshot.mode),
                        valueColor: NoopTheme.textSecondary
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var engineStatusPill: some View {
        if appState.aiHasKey {
            let provider = appState.aiDetectedProvider?.displayName ?? "IA"
            let modelSuffix = appState.aiModel.isEmpty ? "" : " · \(appState.aiModel)"
            HStack(spacing: 6) {
                Circle()
                    .fill(NoopTheme.recoveryGreen)
                    .frame(width: 7, height: 7)
                    .shadow(color: NoopTheme.recoveryGreen.opacity(0.8), radius: 4)
                Text("\(provider)\(modelSuffix)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [
                                NoopTheme.recoveryGreen.opacity(0.22),
                                NoopTheme.strainCyan.opacity(0.18)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
            )
            .overlay(
                Capsule()
                    .strokeBorder(NoopTheme.strainCyan.opacity(0.35), lineWidth: 1)
            )
        } else {
            Button {
                appState.selectedTab = .settings
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.caption2.weight(.semibold))
                    Text("Moteur local · Ajouter clé API →")
                        .font(.caption.weight(.medium))
                }
                .foregroundStyle(NoopTheme.recoveryYellow)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    Capsule()
                        .fill(NoopTheme.recoveryYellow.opacity(0.12))
                )
                .overlay(
                    Capsule()
                        .strokeBorder(NoopTheme.recoveryYellow.opacity(0.35), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private func metricChip(title: String, value: String, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textMuted)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(valueColor)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(NoopTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoopTheme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Message feed

    private var messageFeed: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    if appState.coachMessages.isEmpty && !appState.isSendingCoach {
                        emptyState
                    } else {
                        ForEach(appState.coachMessages) { message in
                            messageBubble(message)
                                .id(message.id)
                        }
                        if appState.isSendingCoach {
                            typingIndicator
                                .id("typing")
                        }
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .clipped()
            .onChange(of: appState.coachMessages.count) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: appState.isSendingCoach) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onAppear {
                scrollToBottom(proxy: proxy, animated: false)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool = true) {
        guard !appState.coachMessages.isEmpty || appState.isSendingCoach else { return }
        let action = {
            proxy.scrollTo("bottom", anchor: .bottom)
        }
        if animated {
            withAnimation(.easeOut(duration: 0.35)) {
                action()
            }
        } else {
            action()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [
                                    NoopTheme.strainCyan.opacity(0.35),
                                    NoopTheme.sleepLavender.opacity(0.15),
                                    .clear
                                ],
                                center: .center,
                                startRadius: 8,
                                endRadius: 44
                            )
                        )
                        .frame(width: 88, height: 88)
                    Image(systemName: "sparkles")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [NoopTheme.strainCyan, NoopTheme.sleepLavender],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .symbolRenderingMode(.hierarchical)
                }

                Text("Coach performance IA")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)

                Text(
                    "J'ai accès à tes 30 derniers jours, au Health Monitor, à ta dette de sommeil et aux corrélations du journal pour des conseils personnalisés."
                )
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)

            VStack(spacing: 10) {
                ForEach(Self.emptySuggestions, id: \.self) { prompt in
                    suggestionCard(prompt, style: .prominent)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private enum SuggestionStyle {
        case prominent
        case compact
    }

    private func suggestionCard(_ text: String, style: SuggestionStyle) -> some View {
        Button {
            submit(text)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "text.bubble")
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.strainCyan)
                Text(text)
                    .font(style == .prominent ? .subheadline.weight(.medium) : .caption.weight(.medium))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(NoopTheme.textMuted)
            }
            .padding(style == .prominent ? 14 : 10)
            .background(style == .prominent ? NoopTheme.card : NoopTheme.cardElevated)
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(NoopTheme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(appState.isSendingCoach)
    }

    @ViewBuilder
    private func messageBubble(_ message: CoachMessage) -> some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: 48)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(message.content)
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textPrimary)
                        .multilineTextAlignment(.trailing)
                    Text(timestampLabel(message.timestamp))
                        .font(.caption2)
                        .foregroundStyle(NoopTheme.textMuted)
                }
                .padding(12)
                .background(NoopTheme.strainCyan.opacity(0.18))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(NoopTheme.strainCyan.opacity(0.35), lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }

        case .assistant:
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(NoopTheme.sleepLavender)
                        Text("Noop Coach")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(NoopTheme.textMuted)
                    }

                    coachMarkdownText(message.content)
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    HStack(spacing: 8) {
                        Text(timestampLabel(message.timestamp))
                        if let caption = message.modelUsed ?? message.providerUsed {
                            Text("·")
                            Text(caption)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
                }
                .padding(14)
                .background(Color(red: 0x11 / 255, green: 0x13 / 255, blue: 0x19 / 255))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(NoopTheme.border, lineWidth: 1)
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Spacer(minLength: 40)
            }
        }
    }

    @ViewBuilder
    private func coachMarkdownText(_ content: String) -> some View {
        if let attributed = try? AttributedString(markdown: content) {
            Text(attributed)
        } else {
            Text(content)
        }
    }

    private var typingIndicator: some View {
        HStack {
            HStack(alignment: .center, spacing: 6) {
                Image(systemName: "sparkles")
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.sleepLavender)
                TypingDotsView()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(Color(red: 0x11 / 255, green: 0x13 / 255, blue: 0x19 / 255))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(NoopTheme.border, lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Spacer(minLength: 40)
        }
    }

    // MARK: - Composer

    private var composerBar: some View {
        VStack(spacing: 0) {
            if !appState.coachMessages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.quickSuggestions, id: \.self) { prompt in
                            Button {
                                submit(prompt)
                            } label: {
                                Text(prompt)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(NoopTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(NoopTheme.cardElevated)
                                    .clipShape(Capsule())
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(NoopTheme.border, lineWidth: 1)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(appState.isSendingCoach)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                }
            }

            HStack(alignment: .bottom, spacing: 10) {
                TextField("Demande à Noop Coach...", text: $inputText, axis: .vertical)
                    .lineLimit(1 ... 4)
                    .textFieldStyle(.plain)
                    .focused($composerFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(NoopTheme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(NoopTheme.border, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .foregroundStyle(NoopTheme.textPrimary)
                    .disabled(appState.isSendingCoach)

                Button {
                    submit(trimmedInput)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(NoopTheme.background)
                        .frame(width: 40, height: 40)
                        .background(
                            Circle()
                                .fill(
                                    canSend
                                        ? NoopTheme.strainCyan
                                        : NoopTheme.strainCyan.opacity(0.35)
                                )
                        )
                }
                .disabled(!canSend || appState.isSendingCoach)
                .accessibilityLabel("Envoyer")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(NoopTheme.cardElevated.opacity(0.95))
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(NoopTheme.border)
                    .frame(height: 1)
            }
        }
    }

    private var canSend: Bool {
        !trimmedInput.isEmpty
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

    // MARK: - Helpers

    private func dataModeLabel(_ mode: DataMode) -> String {
        switch mode {
        case .synthetic: "Synthétique"
        case .live: "WHOOP Live"
        }
    }

    private func dayDate(from isoDay: String) -> Date {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: isoDay) ?? Date()
    }

    private func timestampLabel(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Typing indicator animation

private struct TypingDotsView: View {
    @State private var phase = 0

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0 ..< 3, id: \.self) { index in
                Circle()
                    .fill(NoopTheme.textMuted)
                    .frame(width: 6, height: 6)
                    .opacity(phase == index ? 1 : 0.35)
                    .scaleEffect(phase == index ? 1.1 : 0.9)
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.easeInOut(duration: 0.28)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}
import NoopCore
import SwiftUI
import UIKit

struct CoachView: View {
    @Environment(AppState.self) private var appState
    @State private var inputText = ""
    @State private var showMemorySheet = false
    @State private var showTelemetrySheet = false
    @FocusState private var composerFocused: Bool

    private var telemetry: CoachTelemetryContext {
        appState.telemetryContext
    }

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

    private static var quickSuggestions: [String] {
        [
            String(localized: "Résume ma journée en 3 points"),
            String(localized: "Strain cible pour aujourd'hui ?"),
            String(localized: "Comment améliorer ma recovery demain ?"),
        ]
    }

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
            .navigationTitle("Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showMemorySheet = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(NoopTheme.textSecondary)
                            if !appState.coachMemory.isEmpty {
                                Text("\(min(appState.coachMemory.count, 99))")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundStyle(NoopTheme.background)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(NoopTheme.sleepLavender))
                                    .offset(x: 6, y: -6)
                            }
                        }
                    }
                    .accessibilityLabel("Mémoire Coach")

                    Button {
                        showTelemetrySheet = true
                    } label: {
                        Image(systemName: "curlybraces")
                            .foregroundStyle(NoopTheme.textSecondary)
                    }
                    .accessibilityLabel("Données envoyées au coach")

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

                    Button {
                        appState.showSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .foregroundStyle(NoopTheme.textPrimary)
                    }
                    .accessibilityLabel("Réglages")
                }
            }
            .sheet(isPresented: $showMemorySheet) {
                CoachMemorySheet()
                    .statusToast()
            }
            .sheet(isPresented: $showTelemetrySheet) {
                TelemetryInspectorSheet()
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
                        title: String(localized: "Date"),
                        value: NoopTheme.formatShortDate(appState.coachDay.date),
                        valueColor: NoopTheme.textPrimary
                    )
                    if let recovery = appState.coachDay.recovery?.score?.recoveryScore {
                        metricChip(
                            title: VitalsMetric.recovery.title,
                            value: VitalsMetric.recovery.format(recovery),
                            valueColor: NoopTheme.recoveryColor(for: appState.coachDay.recoveryZone)
                        )
                    }
                    if let strain = appState.coachDay.cycle?.score?.strain {
                        metricChip(
                            title: String(localized: "Strain"),
                            value: VitalsMetric.strain.format(strain),
                            valueColor: NoopTheme.strainCyan
                        )
                    }
                    if let hrv = appState.coachDay.recovery?.score?.hrvRmssdMilli {
                        metricChip(
                            title: String(localized: "VFC"),
                            value: VitalsTile.hrv.format(hrv),
                            valueColor: NoopTheme.textPrimary
                        )
                    }
                    if let rhr = appState.coachDay.recovery?.score?.restingHeartRate {
                        metricChip(
                            title: VitalsTile.rhr.title,
                            value: VitalsTile.rhr.format(rhr),
                            valueColor: NoopTheme.textPrimary
                        )
                    }
                    if let sleep = appState.coachDay.sleep?.score?.sleepPerformancePercentage {
                        metricChip(
                            title: String(localized: "Sommeil"),
                            value: VitalsMetric.sleep.format(sleep),
                            valueColor: NoopTheme.sleepLavender
                        )
                    }
                    metricChip(
                        title: String(localized: "Source"),
                        value: dataModeLabel(appState.snapshot.mode),
                        valueColor: NoopTheme.textSecondary
                    )
                    metricChip(
                        title: String(localized: "Charge récente"),
                        value: telemetry.acwr.appFormatted(decimals: 2),
                        valueColor: acwrColor(telemetry.acwr)
                    )
                    if telemetry.illnessRiskLevel != .low {
                        metricChip(
                            title: String(localized: "Vigilance"),
                            value: telemetry.illnessRiskLevel.label,
                            valueColor: illnessRiskColor(telemetry.illnessRiskLevel)
                        )
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var engineStatusPill: some View {
        if appState.aiHasKey {
            let provider = appState.aiDetectedProvider?.displayName ?? String(localized: "IA")
            let modelSuffix = appState.aiModel.isEmpty ? "" : " · \(appState.aiModel)"
            HStack(spacing: 6) {
                Circle()
                    .fill(NoopTheme.recoveryGreen)
                    .frame(width: 7, height: 7)
                Text("\(provider)\(modelSuffix)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(NoopTheme.card)
            )
            .overlay(
                Capsule()
                    .strokeBorder(NoopTheme.border, lineWidth: 1)
            )
        } else {
            Button {
                appState.showSettings = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "cpu")
                        .font(.caption2.weight(.semibold))
                    Text("Coach local. Ajouter une clé")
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
                Image(systemName: "sparkles")
                    .font(.largeTitle.weight(.semibold))
                    .foregroundStyle(NoopTheme.sleepLavender)
                    .accessibilityHidden(true)

                Text("Ton coach")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(NoopTheme.textPrimary)

                Text(
                    "Je connais ta récupération, ton sommeil et ton sport des 30 derniers jours."
                )
                .font(.subheadline)
                .foregroundStyle(NoopTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)

            VStack(spacing: 10) {
                ForEach(emptySuggestions, id: \.self) { prompt in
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
                        Text("Coach IA")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(NoopTheme.textMuted)
                    }

                    coachMarkdownText(message.content)
                        .font(.subheadline)
                        .foregroundStyle(NoopTheme.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    ForEach(message.proposals ?? []) { proposal in
                        CoachProposalCard(proposal: proposal, message: message)
                    }

                    HStack(spacing: 8) {
                        Text(timestampLabel(message.timestamp))
                        if let caption = modelName(message) {
                            Text("·")
                            Text(caption)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(NoopTheme.textMuted)
                }
                .padding(14)
                .background(NoopTheme.card)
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
        // Full Markdown parsing drops line breaks in a `Text`: keep them, and turn headings and bullets into text.
        let readable = content
            .replacing(/(?m)^#{1,6}\s+(.+)$/) { "**\($0.output.1)**" }
            .replacing(/(?m)^(\s*)[-*]\s+/) { "\($0.output.1)• " }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        if let attributed = try? AttributedString(markdown: readable, options: options) {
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
            .background(NoopTheme.card)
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
                TextField("Pose une question au coach...", text: $inputText, axis: .vertical)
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

    /// The local engine is stored under its French name, whatever the language.
    private func modelName(_ message: CoachMessage) -> String? {
        message.modelUsed == NoopCoachService.localModelDisplayName
            ? String(localized: "Moteur physiologique local")
            : message.modelUsed ?? message.providerUsed
    }

    private func dataModeLabel(_ mode: DataMode) -> String {
        switch mode {
        case .bluetooth: "BLE 4.0"
        case .synthetic, .live: mode.label
        }
    }

    private func acwrColor(_ acwr: Double) -> Color {
        if acwr > 1.5 { return NoopTheme.recoveryRed }
        if (0.8 ... 1.3).contains(acwr) { return NoopTheme.recoveryGreen }
        return NoopTheme.recoveryYellow
    }

    private func illnessRiskColor(_ level: IllnessRiskLevel) -> Color {
        switch level {
        case .low: NoopTheme.recoveryGreen
        case .moderate: NoopTheme.recoveryYellow
        case .elevated: NoopTheme.recoveryRed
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
        date.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}

// MARK: - Coach memory sheet

struct CoachMemorySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: CoachMemoryCategory = .goal
    @State private var draftContent = ""

    private static var starterExamples: [(CoachMemoryCategory, String)] {
        [
            (.goal, String(localized: "Objectif : semi-marathon en 1h35")),
            (.preference, String(localized: "Sensible au café après 14h")),
        ]
    }

    private var trimmedDraft: String {
        draftContent.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    categoryPicker

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Nouvelle entrée")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NoopTheme.textSecondary)
                        TextField("Fait durable sur l'athlète…", text: $draftContent, axis: .vertical)
                            .lineLimit(2 ... 5)
                            .textFieldStyle(.plain)
                            .padding(12)
                            .background(NoopTheme.card)
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(NoopTheme.border, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(NoopTheme.textPrimary)
                    }

                    Button {
                        appState.addCoachMemory(category: selectedCategory, content: trimmedDraft)
                        draftContent = ""
                    } label: {
                        Text("Ajouter à la mémoire")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(trimmedDraft.isEmpty ? NoopTheme.textSecondary : NoopTheme.background)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        trimmedDraft.isEmpty
                                            ? NoopTheme.cardElevated
                                            : NoopTheme.strainCyan
                                    )
                            )
                    }
                    .disabled(trimmedDraft.isEmpty)
                    .buttonStyle(.plain)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Exemples")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(NoopTheme.textMuted)
                        ForEach(Self.starterExamples, id: \.1) { category, example in
                            Button {
                                selectedCategory = category
                                draftContent = example
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: category.sfSymbol)
                                        .font(.caption)
                                        .foregroundStyle(NoopTheme.strainCyan)
                                    Text(example)
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(NoopTheme.textPrimary)
                                        .multilineTextAlignment(.leading)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .padding(10)
                                .background(NoopTheme.cardElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .strokeBorder(NoopTheme.border, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !appState.coachMemory.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Mémoires enregistrées")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(NoopTheme.textSecondary)
                            ForEach(appState.coachMemory) { item in
                                HStack(spacing: 4) {
                                    memoryRow(item)
                                    Button(role: .destructive) {
                                        appState.deleteCoachMemory(id: item.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .frame(minWidth: 44, minHeight: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .accessibilityLabel("Supprimer")
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Mémoire Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .foregroundStyle(NoopTheme.strainCyan)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var categoryPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CoachMemoryCategory.allCases) { category in
                    let selected = selectedCategory == category
                    Button {
                        selectedCategory = category
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: category.sfSymbol)
                                .font(.caption2.weight(.semibold))
                            Text(category.label)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(selected ? NoopTheme.background : NoopTheme.textSecondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            Capsule()
                                .fill(selected ? NoopTheme.sleepLavender : NoopTheme.card)
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    selected ? NoopTheme.sleepLavender.opacity(0.6) : NoopTheme.border,
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func memoryRow(_ item: CoachMemoryItem) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: item.category.sfSymbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(NoopTheme.sleepLavender)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.category.label)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(NoopTheme.textMuted)
                Text(item.content)
                    .font(.subheadline)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button {
                appState.deleteCoachMemory(id: item.id)
            } label: {
                Image(systemName: "trash")
                    .font(.caption)
                    .foregroundStyle(NoopTheme.recoveryRed.opacity(0.85))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Supprimer")
        }
        .padding(12)
        .background(NoopTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(NoopTheme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Telemetry inspector sheet

private struct TelemetryInspectorSheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @State private var jsonCopied = false

    private var ctx: CoachTelemetryContext {
        appState.telemetryContext
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    summaryGrid

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Payload JSON (prompt IA)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(NoopTheme.textSecondary)

                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(appState.telemetryJSON.isEmpty ? "{}" : appState.telemetryJSON)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(NoopTheme.textPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(12)
                        .background(Color(hex: 0x0C0E12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(NoopTheme.border, lineWidth: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                        Button {
                            UIPasteboard.general.string = appState.telemetryJSON
                            jsonCopied = true
                            Task {
                                try? await Task.sleep(for: .seconds(2))
                                jsonCopied = false
                            }
                        } label: {
                            HStack {
                                Image(systemName: jsonCopied ? "checkmark.circle.fill" : "doc.on.doc")
                                Text(jsonCopied ? "Copié !" : "Copier le JSON")
                                    .font(.subheadline.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(NoopTheme.background)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(jsonCopied ? NoopTheme.recoveryGreen : NoopTheme.strainCyan)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(16)
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Télémétrie")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fermer") { dismiss() }
                        .foregroundStyle(NoopTheme.strainCyan)
                }
            }
        }
        .presentationDragIndicator(.visible)
    }

    private var summaryGrid: some View {
        LazyVGrid(
            columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
            spacing: 10
        ) {
            telemetryCell(title: "ln(rMSSD)", value: formatOptional(ctx.lnRmssdToday, decimals: 2))
            telemetryCell(title: "HRV z-score", value: formatOptional(ctx.hrvZScore, decimals: 2))
            telemetryCell(title: String(localized: "HRV CV 7j"), value: formatPercentOptional(ctx.hrvCV7dPct))
            telemetryCell(
                title: String(localized: "ACWR (7j/28j)"),
                value: String(format: "%.2f", ctx.acwr),
                valueColor: acwrInspectorColor(ctx.acwr)
            )
            telemetryCell(title: String(localized: "Monotonie 7j"), value: String(format: "%.2f", ctx.monotonyIndex7d))
            telemetryCell(
                title: String(localized: "Zones Z1–Z2"),
                value: String(format: "%.0f%%", ctx.zoneDistribution7d.polarizedLowIntensityPct)
            )
            telemetryCell(
                title: String(localized: "Dérive circadienne"),
                value: formatMinutesOptional(ctx.circadianMidpointDriftMin)
            )
            illnessRiskCell
        }
    }

    private var illnessRiskCell: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Risque maladie")
                .font(.caption2)
                .foregroundStyle(NoopTheme.textMuted)
            Text(ctx.illnessRiskLevel.label)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(illnessInspectorColor(ctx.illnessRiskLevel))
            if !ctx.illnessTriggers.isEmpty {
                Text(ctx.illnessTriggers.joined(separator: " · "))
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(NoopTheme.textSecondary)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(NoopTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoopTheme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func telemetryCell(
        title: String,
        value: String,
        valueColor: Color = NoopTheme.textPrimary
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(NoopTheme.textMuted)
            Text(value)
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(valueColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(NoopTheme.card)
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(NoopTheme.border, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func formatOptional(_ value: Double?, decimals: Int) -> String {
        guard let value else { return "—" }
        return String(format: "%.\(decimals)f", value)
    }

    private func formatPercentOptional(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.1f%%", value)
    }

    private func formatMinutesOptional(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f min", value)
    }

    private func acwrInspectorColor(_ acwr: Double) -> Color {
        if acwr > 1.5 { return NoopTheme.recoveryRed }
        if (0.8 ... 1.3).contains(acwr) { return NoopTheme.recoveryGreen }
        return NoopTheme.recoveryYellow
    }

    private func illnessInspectorColor(_ level: IllnessRiskLevel) -> Color {
        switch level {
        case .low: NoopTheme.recoveryGreen
        case .moderate: NoopTheme.recoveryYellow
        case .elevated: NoopTheme.recoveryRed
        }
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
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
                    .accessibilityLabel("Inspecteur télémétrie JSON")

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
            .sheet(isPresented: $showMemorySheet) {
                CoachMemorySheet()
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
                    metricChip(
                        title: "ACWR",
                        value: String(format: "%.2f", telemetry.acwr),
                        valueColor: acwrColor(telemetry.acwr)
                    )
                    if telemetry.illnessRiskLevel != .low {
                        metricChip(
                            title: "Vigilance",
                            value: telemetry.illnessRiskLevel.labelFr,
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
                        Text("Coach IA")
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

    private func dataModeLabel(_ mode: DataMode) -> String {
        switch mode {
        case .bluetooth: "BLE 4.0"
        case .synthetic: "Synthétique"
        case .live: "API Cloud"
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
        date.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - Coach memory sheet

private struct CoachMemorySheet: View {
    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedCategory: CoachMemoryCategory = .goal
    @State private var draftContent = ""

    private static let starterExamples: [(CoachMemoryCategory, String)] = [
        (.goal, "Objectif : semi-marathon en 1h35"),
        (.preference, "Sensible au café après 14h"),
    ]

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
                            .foregroundStyle(NoopTheme.background)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(
                                        trimmedDraft.isEmpty
                                            ? NoopTheme.strainCyan.opacity(0.35)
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
                            List {
                                ForEach(appState.coachMemory) { item in
                                    memoryRow(item)
                                        .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))
                                        .listRowSeparator(.hidden)
                                        .listRowBackground(Color.clear)
                                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                            Button(role: .destructive) {
                                                appState.deleteCoachMemory(id: item.id)
                                            } label: {
                                                Label("Supprimer", systemImage: "trash")
                                            }
                                        }
                                }
                            }
                            .listStyle(.plain)
                            .scrollContentBackground(.hidden)
                            .scrollDisabled(true)
                            .frame(height: CGFloat(appState.coachMemory.count) * 92)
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
                            Text(category.labelFr)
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
                Text(item.category.labelFr)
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
            telemetryCell(title: "HRV CV 7j", value: formatPercentOptional(ctx.hrvCV7dPct))
            telemetryCell(
                title: "ACWR (7j/28j)",
                value: String(format: "%.2f", ctx.acwr),
                valueColor: acwrInspectorColor(ctx.acwr)
            )
            telemetryCell(title: "Monotonie 7j", value: String(format: "%.2f", ctx.monotonyIndex7d))
            telemetryCell(
                title: "Zones Z1–Z2",
                value: String(format: "%.0f%%", ctx.zoneDistribution7d.polarizedLowIntensityPct)
            )
            telemetryCell(
                title: "Dérive circadienne",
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
            Text(ctx.illnessRiskLevel.labelFr)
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
import NoopCore
import SwiftUI

/// What the user wrote sits in a soft bubble; the coach answers straight on the background.
struct CoachMessageView: View {
    let message: CoachMessage

    @Environment(AppState.self) private var appState

    var body: some View {
        switch message.role {
        case .user:
            HStack {
                Spacer(minLength: NoopTheme.Space.xl)
                VStack(alignment: .trailing, spacing: NoopTheme.Space.xxs) {
                    Text(message.content)
                        .font(.body)
                        .foregroundStyle(NoopTheme.textPrimary)
                        .padding(.horizontal, NoopTheme.Space.m)
                        .padding(.vertical, NoopTheme.Space.s)
                        .background(
                            NoopTheme.cardElevated,
                            in: RoundedRectangle(cornerRadius: NoopTheme.Radius.inner, style: .continuous)
                        )
                    footnote(timestamp)
                }
            }

        case .assistant:
            VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
                Label { Text("Coach IA") } icon: { CoachLogo().frame(width: 16, height: 16) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(NoopTheme.textSecondary)

                answer

                ForEach(message.proposals ?? []) { proposal in
                    CoachProposalCard(proposal: proposal, message: message)
                }
                CoachAcceptAllButton(message: message)

                footnote(modelName.map { "\(timestamp) · \($0)" } ?? timestamp)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func footnote(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(NoopTheme.textMuted)
    }

    /// The first line stands out above the visuals, the rest of the text under them.
    @ViewBuilder
    private var answer: some View {
        let visuals = message.visuals ?? []
        let content = message.content.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = content.split(separator: "\n", maxSplits: 1).map(String.init)
        let first = lines.first ?? ""
        let rest = lines.count > 1 ? lines[1].trimmingCharacters(in: .whitespacesAndNewlines) : ""
        let hasHeadline = !visuals.isEmpty || (!rest.isEmpty && Self.readable(first).characters.count <= 90)

        if hasHeadline, !first.isEmpty {
            markdownText(first)
                .font(.title3.weight(.semibold))
        }
        ForEach(Array(visuals.enumerated()), id: \.offset) { _, visual in
            CoachVisualView(visual: visual, date: message.timestamp)
        }
        if !hasHeadline {
            markdownText(content)
        } else if !rest.isEmpty {
            markdownText(rest)
        }
    }

    private func markdownText(_ content: String) -> some View {
        Text(Self.readable(content))
            .foregroundStyle(NoopTheme.textPrimary)
    }

    /// The answer as shown, also what VoiceOver is given.
    static func readable(_ content: String) -> AttributedString {
        // Full Markdown parsing drops line breaks in a `Text`: keep them, and turn headings and bullets into text.
        let source = content
            .replacing(/(?m)^#{1,6}\s+(.+)$/) { "**\($0.output.1)**" }
            .replacing(/(?m)^(\s*)[-*]\s+/) { "\($0.output.1)• " }
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var attributed = try? AttributedString(markdown: source, options: options) else {
            return AttributedString(content)
        }
        // The answer can repeat text from outside (food names): a link in it must never be tappable.
        attributed.link = nil
        return attributed
    }

    /// The local engine is stored under its French name, whatever the language.
    private var modelName: String? {
        if message.modelUsed == NoopCoachService.localModelDisplayName {
            return String(localized: "Moteur physiologique local")
        }
        if message.providerUsed == NoopCoachService.serverProviderId, let model = message.modelUsed {
            return CoachModel.readableName(model, in: appState.coachServer?.models ?? [])
        }
        return message.modelUsed ?? message.providerUsed
    }

    private var timestamp: String {
        message.timestamp.formatted(.dateTime.hour().minute().locale(AppLocale.current))
    }
}

/// Three dots while the answer is being written. Still with Reduce Motion.
struct CoachTypingIndicator: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = 0

    var body: some View {
        HStack(spacing: NoopTheme.Space.xxs) {
            ForEach(0 ..< 3, id: \.self) { index in
                Circle()
                    .fill(NoopTheme.textMuted)
                    .frame(width: 8, height: 8)
                    .opacity(reduceMotion || phase == index ? 1 : 0.35)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement()
        .accessibilityLabel("Le coach écrit…")
        .task(id: reduceMotion) {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(420))
                withAnimation(.easeInOut(duration: 0.28)) {
                    phase = (phase + 1) % 3
                }
            }
        }
    }
}

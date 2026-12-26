import NoopCore
import SwiftUI

/// A meal said or written in one sentence, sent for a proposal of foods.
struct DescribeMealView: View {
    let date: String
    /// The meal whose + was tapped.
    var meal: Meal?
    /// Held by the page, so that an unsent sentence survives closing the sheet.
    @Binding var text: String

    @Environment(AppState.self) private var appState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var dictation = Dictation()
    @State private var proposal: SentenceProposalModel?
    /// The foods are in: this sheet closes behind the proposal.
    @State private var isAdded = false
    @FocusState private var isEditing: Bool

    private static let limit = 500

    private var sentence: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: NoopTheme.Space.m) {
                    field
                    VStack(spacing: NoopTheme.Space.xs) {
                        VoiceButton(dictation: dictation, size: .large, action: dictate)
                        Text("Touche pour parler, ou écris")
                            .font(.footnote)
                            .foregroundStyle(NoopTheme.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    VoiceNotes(dictation: dictation)
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, NoopTheme.Space.screen)
                .padding(.vertical, NoopTheme.Space.m)
            }
            .noopKeyboard(showsDone: false)
            .safeAreaInset(edge: .bottom) {
                if !dictation.isActive, !sentence.isEmpty {
                    Button("Continuer", action: send)
                        .buttonStyle(.noopPrimary)
                        .noopActionBar()
                }
            }
            .background(NoopTheme.background.ignoresSafeArea())
            .navigationTitle("Qu'as-tu mangé ?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer") { dismiss() }
                }
            }
        }
        // Half a screen is too short at the largest text sizes.
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .onChange(of: text) { previous, _ in
            // The Return key of a multi-line field adds a line: here it sends.
            if text.contains(where: \.isNewline) {
                text = TypedText.withoutLineBreaks(text, previous: previous)
                if !sentence.isEmpty, !dictation.isActive { send() }
            }
            if text.count > Self.limit { text = String(text.prefix(Self.limit)) }
        }
        .onDisappear { dictation.cancel() }
        .sheet(item: $proposal, onDismiss: { if isAdded { dismiss() } }) { model in
            SentenceProposalView(model: model) {
                text = ""
                isAdded = true
            }
        }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
        return HStack(alignment: .bottom, spacing: NoopTheme.Space.xxs) {
            TextField(
                "Dis ce que tu as mangé",
                text: $text,
                prompt: Text("Dis ce que tu as mangé").foregroundStyle(NoopTheme.textMuted),
                axis: .vertical
            )
                .lineLimit(3...6)
                .accessibilityLabel("Dis ce que tu as mangé")
                .focused($isEditing)
                .disabled(dictation.isActive)
                .foregroundStyle(NoopTheme.textPrimary)
                .padding(.vertical, NoopTheme.Space.s)
                .padding(.leading, NoopTheme.Space.m)
                .padding(.trailing, isEditing ? 0 : NoopTheme.Space.m)

            if isEditing {
                KeyboardCloseButton()
            }
        }
        .background(NoopTheme.card, in: shape)
        .noopContrastOutline(shape)
        .overlay {
            if isEditing { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
        }
    }

    private func dictate() {
        isEditing = false
        let typed = sentence
        let write = { (before: String, said: String) in
            text = String((before.isEmpty ? said : "\(before) \(said)").prefix(Self.limit))
        }
        dictation.toggle(server: appState.nutrition.voice(for: .meal), onText: { write(typed, $0) }) { said in
            // The whole sentence came at once: its proposal opens without another tap. What was typed
            // is read now: it can have changed before a second try.
            write(sentence, said)
            send()
        }
    }

    private func send() {
        isEditing = false
        dictation.clearProblem()
        proposal = SentenceProposalModel(sentence: sentence, date: date, section: meal)
    }
}

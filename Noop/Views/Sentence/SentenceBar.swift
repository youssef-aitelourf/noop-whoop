import NoopCore
import SwiftUI

struct SentenceBar: View {
    let date: String

    @Environment(AppState.self) private var appState
    @State private var text = ""
    @State private var dictation = Dictation()
    @State private var proposal: SentenceProposalModel?
    @FocusState private var isEditing: Bool

    private static let limit = 500

    private var sentence: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: NoopTheme.Space.xs) {
            HStack(alignment: .bottom, spacing: NoopTheme.Space.xxs) {
                TextField(
                    "Dis ce que tu as mangé",
                    text: $text,
                    prompt: Text("Dis ce que tu as mangé").foregroundStyle(NoopTheme.textMuted),
                    axis: .vertical
                )
                    // One row when empty: a long placeholder would wrap at large sizes.
                    .lineLimit(text.isEmpty ? 1...1 : 1...4)
                    .accessibilityLabel("Dis ce que tu as mangé")
                    .focused($isEditing)
                    .disabled(dictation.isActive)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
                    .padding(.leading, NoopTheme.Space.m)
                    .frame(minHeight: 44)

                VoiceButton(dictation: dictation, action: dictate)
                if !dictation.isActive, !sentence.isEmpty {
                    button("arrow.up.circle.fill", label: Text("Envoyer"), color: NoopTheme.accent, action: send)
                }
            }
            .noopGlass(in: shape)
            .overlay {
                if isEditing { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
            }

            VoiceNotes(dictation: dictation)
        }
        .padding(.horizontal, NoopTheme.Space.m)
        .padding(.bottom, NoopTheme.Space.xs)
        .noopFadeBackdrop(fade: NoopTheme.Space.s)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onChange(of: text) { previous, _ in
            // The Return key of a multi-line field adds a line: here it sends.
            if text.contains(where: \.isNewline) {
                text = TypedText.withoutLineBreaks(text, previous: previous)
                if !sentence.isEmpty, !dictation.isActive { send() }
            }
            if text.count > Self.limit { text = String(text.prefix(Self.limit)) }
        }
        .onDisappear { dictation.cancel() }
        .sheet(item: $proposal) { model in
            SentenceProposalView(model: model) { text = "" }
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
    }

    private func button(_ symbol: String, label: Text, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(color)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            Label { label } icon: { Image(systemName: symbol) }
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
        proposal = SentenceProposalModel(sentence: sentence, date: date)
    }
}

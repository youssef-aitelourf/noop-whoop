import NoopCore
import SwiftUI
import UIKit

struct SentenceBar: View {
    let date: String

    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var dictation = Dictation()
    @State private var proposal: SentenceProposalModel?
    @AppStorage("noop.dictation.appleNoticeShown") private var noticeShown = false
    @State private var showsAppleNotice = false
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

                if dictation.isActive {
                    button("stop.circle.fill", label: Text("Arrêter la dictée"), color: NoopTheme.accent, action: dictate)
                } else {
                    button("mic.fill", label: Text("Dicter"), color: NoopTheme.textSecondary, action: dictate)
                    if !sentence.isEmpty {
                        button("arrow.up.circle.fill", label: Text("Envoyer"), color: NoopTheme.accent, action: send)
                    }
                }
            }
            .noopGlass(in: shape)
            .overlay {
                if isEditing { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
            }

            notes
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
        .onChange(of: dictation.isSentToApple) { _, isSent in
            guard isSent, !noticeShown else { return }
            noticeShown = true
            showsAppleNotice = true
        }
        .onDisappear { dictation.cancel() }
        .sheet(item: $proposal) { model in
            SentenceProposalView(model: model) { text = "" }
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
    }

    @ViewBuilder
    private var notes: some View {
        if showsAppleNotice {
            note(Text("Ta voix est envoyée à Apple pour être transcrite."))
        }
        if let problem = dictation.problem {
            note(Text(verbatim: problem.message))
            if problem == .denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button("Ouvrir les réglages") { openURL(settings) }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: 44)
                    .padding(.horizontal, NoopTheme.Space.s)
                    .noopGlass(in: Capsule())
            }
        }
    }

    private func note(_ text: Text) -> some View {
        text
            .font(.footnote)
            .foregroundStyle(NoopTheme.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, NoopTheme.Space.s)
            .padding(.vertical, NoopTheme.Space.xs)
            .noopGlass(in: RoundedRectangle(cornerRadius: NoopTheme.Radius.small, style: .continuous))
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
        dictation.toggle { said in
            text = String((typed.isEmpty ? said : "\(typed) \(said)").prefix(Self.limit))
        }
    }

    private func send() {
        isEditing = false
        dictation.clearProblem()
        showsAppleNotice = false
        proposal = SentenceProposalModel(sentence: sentence, date: date)
    }
}

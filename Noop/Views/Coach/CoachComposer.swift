import NoopCore
import SwiftUI

/// Question field floating above the conversation, with quick questions once it has started.
struct CoachComposer: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let showsSuggestions: Bool
    let submit: (String) -> Void

    @Environment(AppState.self) private var appState
    @State private var dictation = Dictation()

    /// The same questions as at the top of the page: only what the data can answer.
    private var quickSuggestions: [String] {
        let date = appState.coachDay.date
        return CoachAdvice(appState.coachAdviceInput, page: appState.selectedTab).questions.map { $0.text(on: date) }
    }

    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// A dictation keeps its button, even once words are in the field.
    private var showsMicrophone: Bool { dictation.isActive || isEmpty }

    var body: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if showsSuggestions {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        ForEach(quickSuggestions, id: \.self) { prompt in
                            CoachSuggestionPill(text: prompt) {
                                dictation.cancel()
                                submit(prompt)
                            }
                        }
                    }
                    .padding(.horizontal, NoopTheme.Space.m)
                }
                .disabled(appState.isSendingCoach)
            }

            HStack(alignment: .bottom, spacing: NoopTheme.Space.xxs) {
                TextField(
                    "Pose une question au coach...",
                    text: $text,
                    prompt: Text("Pose une question au coach...").foregroundStyle(NoopTheme.textMuted),
                    axis: .vertical
                )
                    // One row when empty: a long placeholder would wrap at large sizes.
                    .lineLimit(text.isEmpty ? 1 ... 1 : 1 ... 4)
                    .focused(isFocused)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
                    .padding(.leading, NoopTheme.Space.m)
                    .frame(minHeight: 44)
                    .disabled(appState.isSendingCoach || dictation.isActive)

                if isFocused.wrappedValue {
                    KeyboardCloseButton()
                }

                if showsMicrophone {
                    VoiceButton(dictation: dictation, action: dictate)
                        .disabled(appState.isSendingCoach && !dictation.isActive)
                } else {
                    sendButton
                }
            }
            .noopGlass(in: shape)
            .overlay {
                if isFocused.wrappedValue { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
            }
            .padding(.horizontal, NoopTheme.Space.m)

            VoiceNotes(dictation: dictation)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, NoopTheme.Space.m)
        }
        .padding(.bottom, NoopTheme.Space.xs)
        .noopFadeBackdrop(fade: NoopTheme.Space.s)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .onDisappear { dictation.cancel() }
    }

    private var sendButton: some View {
        Button {
            dictation.clearProblem()
            submit(text)
        } label: {
            Image(systemName: "arrow.up.circle.fill")
                .font(.title2)
                .foregroundStyle(appState.isSendingCoach ? NoopTheme.textMuted.opacity(0.5) : NoopTheme.accent)
                .frame(minWidth: 44, minHeight: 44)
        }
        .buttonStyle(.pressable)
        .disabled(appState.isSendingCoach)
        .accessibilityLabel("Envoyer")
        .accessibilityShowsLargeContentViewer {
            Label("Envoyer", systemImage: "arrow.up.circle.fill")
        }
    }

    private func dictate() {
        isFocused.wrappedValue = false
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let joined = { (before: String, said: String) in before.isEmpty ? said : "\(before) \(said)" }
        dictation.toggle(server: appState.nutrition.voice(for: .coach), onText: { text = joined(typed, $0) }) { said in
            // What was typed is read now: it can have changed before a second try.
            let question = joined(text.trimmingCharacters(in: .whitespacesAndNewlines), said)
            // A question asked meanwhile is being answered: this one waits in the field.
            if appState.isSendingCoach {
                text = question
            } else {
                submit(question)
            }
        }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
    }
}

/// A ready-made question.
struct CoachSuggestionPill: View {
    let text: String
    var fillsWidth = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            Text(verbatim: text)
                .font(fillsWidth ? .subheadline : .footnote)
                .foregroundStyle(isEnabled ? NoopTheme.textPrimary : NoopTheme.textMuted)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, NoopTheme.Space.m)
                .padding(.vertical, NoopTheme.Space.xs)
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 44, alignment: .leading)
                .background(
                    NoopTheme.card,
                    in: RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous)
                )
                .noopContrastOutline(RoundedRectangle(cornerRadius: NoopTheme.Radius.card, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

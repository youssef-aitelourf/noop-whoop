import SwiftUI

/// Question field floating above the conversation, with quick questions once it has started.
struct CoachComposer: View {
    @Binding var text: String
    var isFocused: FocusState<Bool>.Binding
    let showsSuggestions: Bool
    let submit: (String) -> Void

    @Environment(AppState.self) private var appState

    private static var quickSuggestions: [String] {
        [
            String(localized: "Résume ma journée en 3 points"),
            String(localized: "Strain cible pour aujourd'hui ?"),
            String(localized: "Comment améliorer ma recovery demain ?"),
        ]
    }

    private var canSend: Bool {
        !appState.isSendingCoach && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: NoopTheme.Space.xs) {
            if showsSuggestions {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: NoopTheme.Space.xs) {
                        ForEach(Self.quickSuggestions, id: \.self) { prompt in
                            CoachSuggestionPill(text: prompt) { submit(prompt) }
                        }
                    }
                    .padding(.horizontal, NoopTheme.Space.m)
                }
                .disabled(appState.isSendingCoach)
            }

            HStack(alignment: .bottom, spacing: NoopTheme.Space.xxs) {
                TextField("Pose une question au coach...", text: $text, axis: .vertical)
                    // One row when empty: a long placeholder would wrap at large sizes.
                    .lineLimit(text.isEmpty ? 1 ... 1 : 1 ... 4)
                    .focused(isFocused)
                    .foregroundStyle(NoopTheme.textPrimary)
                    .padding(.vertical, NoopTheme.Space.s)
                    .padding(.leading, NoopTheme.Space.m)
                    .frame(minHeight: 44)
                    .disabled(appState.isSendingCoach)

                Button {
                    submit(text)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.title2)
                        .foregroundStyle(canSend ? NoopTheme.accent : NoopTheme.textMuted.opacity(0.5))
                        .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.pressable)
                .disabled(!canSend)
                .accessibilityLabel("Envoyer")
                .accessibilityShowsLargeContentViewer {
                    Label("Envoyer", systemImage: "arrow.up.circle.fill")
                }
            }
            .noopGlass(in: shape)
            .overlay {
                if isFocused.wrappedValue { shape.strokeBorder(NoopTheme.accent, lineWidth: 2) }
            }
            .padding(.horizontal, NoopTheme.Space.m)
        }
        .padding(.bottom, NoopTheme.Space.xs)
        .noopFadeBackdrop(fade: NoopTheme.Space.s)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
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

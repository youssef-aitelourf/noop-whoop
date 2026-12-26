import SwiftUI
import UIKit

/// The microphone of a text field: starts, stops, or cancels the transcription.
struct VoiceButton: View {
    enum Size {
        /// Inside a field.
        case inline
        /// The main control of its screen: a round button of its own.
        case large
    }

    let dictation: Dictation
    var size = Size.inline
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLarge: Bool { size == .large }

    private var symbol: String {
        if dictation.isTranscribing { return isLarge ? "xmark" : "xmark.circle.fill" }
        // The large button is already a circle.
        if dictation.isActive { return isLarge ? "stop.fill" : "stop.circle.fill" }
        return "mic.fill"
    }

    private var ink: Color {
        if isLarge { return NoopTheme.onAccent }
        return dictation.isActive ? NoopTheme.accent : NoopTheme.textSecondary
    }

    private var label: Text {
        if dictation.isTranscribing { return Text("Annuler la transcription") }
        return dictation.isActive ? Text("Arrêter la dictée") : Text("Dicter")
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(isLarge ? .title : .title2)
                // Larger symbols would spill out of the circle.
                .dynamicTypeSize(...(isLarge ? .xxxLarge : .accessibility5))
                .foregroundStyle(ink)
                .frame(minWidth: isLarge ? 72 : 44, minHeight: isLarge ? 72 : 44)
                .background {
                    if isLarge { Circle().fill(NoopTheme.accent) }
                }
                // A halo that follows the voice. Still with Reduce Motion.
                .background {
                    if dictation.isRecording {
                        Circle()
                            .fill(NoopTheme.accent.opacity(0.15))
                            // Around the large button, not under it.
                            .scaleEffect((reduceMotion ? 0.9 : 0.7 + 0.3 * dictation.level) * (isLarge ? 1.45 : 1))
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: dictation.level)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityShowsLargeContentViewer {
            Label { label } icon: { Image(systemName: symbol) }
        }
    }
}

/// What the dictation is doing or could not do, under its field.
struct VoiceNotes: View {
    let dictation: Dictation

    @Environment(\.openURL) private var openURL

    var body: some View {
        if let notice = dictation.notice {
            note(Text(verbatim: notice.message))
        }
        if dictation.isRecording {
            note(Text("J'écoute…"))
        }
        if dictation.isTranscribing {
            note(Text("Transcription…"))
        }
        if let problem = dictation.problem {
            note(Text(verbatim: problem.message))
            if problem.needsSettings, let settings = URL(string: UIApplication.openSettingsURLString) {
                action("Ouvrir les réglages") { openURL(settings) }
            }
            if dictation.canRetry {
                action("Réessayer") { dictation.retry() }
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

    private func action(_ title: LocalizedStringKey, perform: @escaping () -> Void) -> some View {
        Button(title, action: perform)
            .font(.footnote.weight(.semibold))
            .frame(minHeight: 44)
            .padding(.horizontal, NoopTheme.Space.s)
            .noopGlass(in: Capsule())
    }
}

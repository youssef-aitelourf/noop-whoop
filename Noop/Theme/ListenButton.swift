import AVFoundation
import NoopCore
import SwiftUI

/// Reads a summary aloud. Absent when the option is off.
struct ListenButton: View {
    let text: () -> String

    @Environment(AccessibilityOptions.self) private var options
    @State private var speaker = Speaker()

    init(text: @escaping () -> String) {
        self.text = text
    }

    var body: some View {
        if options.showsListen {
            Button {
                if speaker.isSpeaking {
                    speaker.stop()
                } else {
                    speaker.speak(text())
                }
            } label: {
                if speaker.isSpeaking {
                    Label("Arrêter", systemImage: "stop.fill")
                } else {
                    Label("Écouter", systemImage: "speaker.wave.2.fill")
                }
            }
            .buttonStyle(.noopPill)
            .onDisappear { speaker.stop() }
        }
    }
}

@Observable
@MainActor
private final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false

    @ObservationIgnored private lazy var synthesizer: AVSpeechSynthesizer = {
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.delegate = self
        return synthesizer
    }()
    /// Only give back an audio session that was taken: the dictation uses it too.
    @ObservationIgnored private var holdsSession = false

    func speak(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)
        holdsSession = true
        let utterance = AVSpeechUtterance(string: text)
        // The coach may have answered in another language than the app's.
        let language = CoachLanguage.detect(text) ?? .current
        utterance.voice = AVSpeechSynthesisVoice(language: language == .english ? "en-US" : "fr-FR")
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard holdsSession else { return }
        synthesizer.stopSpeaking(at: .immediate)
        release()
    }

    private func release() {
        isSpeaking = false
        guard holdsSession else { return }
        holdsSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Late calls for an earlier text must not cut the current one.
    private func ended() {
        if !synthesizer.isSpeaking { release() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.ended() }
    }
}

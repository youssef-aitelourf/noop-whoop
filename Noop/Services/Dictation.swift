import AVFoundation
import NoopCore
import Observation
import Speech
import UIKit

/// Turns speech into text for one dictation at a time. Audio and words are never stored or logged.
@Observable
@MainActor
final class Dictation {
    enum Problem: Equatable {
        case denied, unavailable, noMicrophone, interrupted, nothingHeard, failed

        var message: String {
            switch self {
            case .denied: String(localized: "Pour dicter, autorise le micro et la reconnaissance vocale dans les réglages de l'iPhone.")
            case .unavailable: String(localized: "La dictée n'est pas disponible pour le moment. Tu peux écrire ta phrase.")
            case .noMicrophone: String(localized: "Aucun micro disponible. Tu peux écrire ta phrase.")
            case .interrupted: String(localized: "La dictée a été interrompue. Touche le micro pour reprendre.")
            case .nothingHeard: String(localized: "Je n'ai rien entendu. Touche le micro pour réessayer.")
            case .failed: String(localized: "La dictée s'est arrêtée. Réessaie.")
            }
        }
    }

    private enum Phase {
        case idle, starting, listening
        /// The microphone is off, the last words are still on their way.
        case finishing
    }

    private var phase = Phase.idle
    private(set) var problem: Problem?
    /// True once a dictation has started that Apple's servers transcribe.
    private(set) var isSentToApple = false

    var isActive: Bool { phase != .idle }

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var holdsAudioSession = false
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var onText: ((String) -> Void)?
    /// Changes with every start and end, so that late callbacks are ignored.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var earlierSegments = ""
    @ObservationIgnored private var segment = ""
    @ObservationIgnored private var segmentEnded = false

    private static var spokenLanguage: Locale {
        Locale(identifier: AppLanguage.current == .english ? "en-US" : "fr-FR")
    }
    private static let pauseBeforeFirstWord = Duration.seconds(5)
    private static let pauseBetweenWords = Duration.seconds(2)
    private static let longest = Duration.seconds(60)
    private static let lastWordsDelay = Duration.milliseconds(1500)

    /// Starts listening, or stops. `onText` receives everything said so far, again at each new word.
    func toggle(onText: @escaping (String) -> Void) {
        switch phase {
        case .idle:
            phase = .starting
            problem = nil
            session += 1
            self.onText = onText
            let current = session
            Task { await start(current) }
        case .starting: end()
        case .listening: finish()
        case .finishing: break
        }
    }

    /// Stops at once and keeps the words already received.
    func cancel() {
        if isActive { end() }
    }

    func clearProblem() {
        problem = nil
    }

    // MARK: Starting

    private func start(_ current: Int) async {
        let speech = await Self.speechAuthorization()
        guard current == session else { return }
        guard speech == .authorized else { return end(.denied) }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard current == session else { return }
        guard microphone else { return end(.denied) }
        // A permission answered after the user has left the app must not open the microphone.
        guard UIApplication.shared.applicationState != .background else { return end() }
        guard let recognizer = SFSpeechRecognizer(locale: Self.spokenLanguage), recognizer.isAvailable else {
            return end(.unavailable)
        }
        do {
            try listen(with: recognizer, session: current)
        } catch {
            end(.failed)
        }
    }

    private func listen(with recognizer: SFSpeechRecognizer, session current: Int) throws {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audio.setActive(true)
        holdsAudioSession = true

        // Without an input, reaching for the engine's input node or tapping it crashes.
        guard audio.isInputAvailable else { return end(.noMicrophone) }
        let engine = AVAudioEngine()
        let format = engine.inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return end(.noMicrophone) }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        if !recognizer.supportsOnDeviceRecognition { isSentToApple = true }

        self.engine = engine
        Self.installTap(on: engine.inputNode, feeding: request)
        engine.prepare()
        try engine.start()

        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let endsSegment = result?.speechRecognitionMetadata != nil
            let failed = error != nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.receive(text, isFinal: isFinal, endsSegment: endsSegment, failed: failed, session: current)
                }
            }
        }
        observe(engine)
        phase = .listening
        waitForSilence(Self.pauseBeforeFirstWord)
        limit = after(Self.longest) { $0.finish() }
    }

    // Nonisolated: a closure written in a main actor method would trap on the audio thread.
    private nonisolated static func installTap(on node: AVAudioInputNode, feeding request: SFSpeechAudioBufferRecognitionRequest) {
        nonisolated(unsafe) let request = request
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, _ in
            request.append(buffer)
        }
    }

    private nonisolated static func speechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { @Sendable status in
                continuation.resume(returning: status)
            }
        }
    }

    // MARK: Listening

    private func receive(_ text: String?, isFinal: Bool, endsSegment: Bool, failed: Bool, session current: Int) {
        guard current == session else { return }
        if let text, !text.isEmpty {
            // On the device, the transcription can start over after a pause: keep what came before.
            if segmentEnded, text.count < segment.count / 2 {
                earlierSegments = joined(earlierSegments, segment)
                segment = ""
            }
            segmentEnded = endsSegment
            if text != segment {
                segment = text
                onText?(joined(earlierSegments, segment))
                if phase == .listening { waitForSilence(Self.pauseBetweenWords) }
            }
        }
        if failed {
            end(!segment.isEmpty ? nil : phase == .finishing ? .nothingHeard : .failed)
        } else if isFinal {
            end(segment.isEmpty ? .nothingHeard : nil)
        }
    }

    private func joined(_ first: String, _ second: String) -> String {
        [first, second].filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func waitForSilence(_ pause: Duration) {
        silence?.cancel()
        silence = after(pause) { $0.finish() }
    }

    private func after(_ delay: Duration, _ action: @escaping @MainActor (Dictation) -> Void) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            action(self)
        }
    }

    private func observe(_ engine: AVAudioEngine) {
        watch(AVAudioSession.interruptionNotification, object: nil) { $0.end(.interrupted) }
        watch(.AVAudioEngineConfigurationChange, object: engine) { $0.end(.interrupted) }
        watch(UIApplication.didEnterBackgroundNotification, object: nil) { $0.end() }
    }

    private func watch(_ name: Notification.Name, object: AnyObject?, _ action: @escaping @MainActor @Sendable (Dictation) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { @Sendable [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        })
    }

    // MARK: Stopping

    /// Closes the microphone, then leaves a moment for the last words.
    private func finish() {
        guard phase == .listening else { return }
        phase = .finishing
        silence?.cancel()
        limit?.cancel()
        stopAudio()
        request?.endAudio()
        silence = after(Self.lastWordsDelay) { $0.end($0.segment.isEmpty ? .nothingHeard : nil) }
    }

    private func stopAudio() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        guard holdsAudioSession else { return }
        holdsAudioSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func end(_ problem: Problem? = nil) {
        session += 1
        silence?.cancel()
        limit?.cancel()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        onText = nil
        earlierSegments = ""
        segment = ""
        segmentEnded = false
        phase = .idle
        self.problem = problem
    }
}

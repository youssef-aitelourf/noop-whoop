import AVFoundation
import NoopCore
import Observation
import Speech
import UIKit

/// Turns speech into text for one dictation at a time, through the user's server or else Apple.
/// Audio and words are only held in memory, and never logged.
@Observable
@MainActor
final class Dictation {
    enum Problem: Equatable {
        case denied, microphoneDenied, unavailable, noMicrophone, interrupted, nothingHeard, failed
        case serverTooOld, voiceOff, offline, quota, noAnswer
        case refused(String)

        var needsSettings: Bool { self == .denied || self == .microphoneDenied }

        var message: String {
            switch self {
            case .denied: String(localized: "Pour dicter, autorise le micro et la reconnaissance vocale dans les réglages de l'iPhone.")
            case .unavailable: String(localized: "La dictée n'est pas disponible pour le moment. Tu peux écrire ta phrase.")
            case .noMicrophone: String(localized: "Aucun micro disponible. Tu peux écrire ta phrase.")
            case .interrupted: String(localized: "La dictée a été interrompue. Touche le micro pour reprendre.")
            case .nothingHeard: String(localized: "Je n'ai rien entendu. Touche le micro pour réessayer.")
            case .failed: String(localized: "La dictée s'est arrêtée. Réessaie.")
            case .microphoneDenied: String(localized: "Pour dicter, autorise le micro dans les réglages de l'iPhone.")
            case .serverTooOld: String(localized: "Ton serveur ne sait pas encore écouter. Touche le micro : la dictée d'Apple prend le relais.")
            case .voiceOff: String(localized: "La voix n'est pas activée sur ton serveur. Touche le micro : la dictée d'Apple prend le relais.")
            case .offline: String(localized: "Envoi impossible. Vérifie ta connexion, puis réessaie.")
            case .quota: String(localized: "Limite de voix atteinte pour aujourd'hui. Tu peux écrire ta phrase.")
            case .noAnswer: String(localized: "La transcription n'a pas marché. Réessaie.")
            case .refused(let message): message
            }
        }
    }

    /// Said once, the first time the voice leaves the iPhone that way.
    enum Notice {
        case apple, server

        var message: String {
            switch self {
            case .apple: String(localized: "Ta voix est envoyée à Apple pour être transcrite.")
            case .server: String(localized: "Ta voix est envoyée à ton serveur, puis à Gemini (Google) par OpenRouter, sans être conservée.")
            }
        }

        fileprivate var shownKey: String {
            switch self {
            case .apple: "noop.dictation.appleNoticeShown"
            case .server: "noop.dictation.geminiNoticeShown"
            }
        }
    }

    /// Sends a WAV recording to be transcribed.
    typealias Transcriber = @MainActor (Data) async throws -> String

    /// A recording on its way to the server, kept to try again.
    private struct Take {
        let audio: Data
        let transcribe: Transcriber
        let deliver: (String) -> Void
    }

    private enum Phase {
        case idle, starting, listening
        /// The microphone is off, the last words are still on their way.
        case finishing
        /// The recording is with the server.
        case transcribing
    }

    private var phase = Phase.idle
    private(set) var problem: Problem?
    private(set) var notice: Notice?
    /// How loud the voice is, from 0 to 1, while recording for the server.
    private(set) var level: Double = 0
    private(set) var isRecording = false
    private var unsent: Take?

    var isActive: Bool { phase != .idle }
    var isTranscribing: Bool { phase == .transcribing }
    var canRetry: Bool { phase == .idle && unsent != nil }

    /// The server cannot transcribe: Apple does until the app is launched again.
    private static var serverUnusable = false

    @ObservationIgnored private var engine: AVAudioEngine?
    @ObservationIgnored private var holdsAudioSession = false
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var task: SFSpeechRecognitionTask?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var silence: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var onText: ((String) -> Void)?
    @ObservationIgnored private var server: Transcriber?
    @ObservationIgnored private var onTranscript: ((String) -> Void)?
    @ObservationIgnored private var pcm = Data()
    @ObservationIgnored private var detector = SpeechEndDetector()
    @ObservationIgnored private var upload: Task<Void, Never>?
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

    /// Starts listening, or stops. With a `server`, `onTranscript` receives the whole text once. With
    /// Apple, `onText` receives everything said so far, again at each new word.
    func toggle(
        server: Transcriber?, onText: @escaping (String) -> Void, onTranscript: @escaping (String) -> Void
    ) {
        switch phase {
        case .idle:
            phase = .starting
            problem = nil
            notice = nil
            unsent = nil
            session += 1
            self.onText = onText
            self.onTranscript = onTranscript
            self.server = Self.serverUnusable ? nil : server
            let current = session
            Task { await start(current) }
        case .starting: end()
        case .listening:
            if isRecording { finishRecording(byUser: true) } else { finish() }
        case .finishing: break
        case .transcribing: end()
        }
    }

    /// Sends the kept recording again.
    func retry() {
        guard phase == .idle, let take = unsent else { return }
        unsent = nil
        problem = nil
        session += 1
        send(take)
    }

    /// Stops at once and keeps the words already received.
    func cancel() {
        unsent = nil
        if isActive { end() }
    }

    func clearProblem() {
        problem = nil
        // The server's notice stays: a transcript is sent at once, often before it could be read.
        if notice == .apple { notice = nil }
        unsent = nil
    }

    // MARK: Starting

    private func start(_ current: Int) async {
        // Recording for the server only needs the microphone.
        if server == nil {
            let speech = await Self.speechAuthorization()
            guard current == session else { return }
            guard speech == .authorized else { return end(.denied) }
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard current == session else { return }
        guard microphone else { return end(server == nil ? .denied : .microphoneDenied) }
        // A permission answered after the user has left the app must not open the microphone.
        guard UIApplication.shared.applicationState != .background else { return end() }
        if server != nil {
            do { try record(session: current) } catch { end(.failed) }
            return
        }
        guard let recognizer = SFSpeechRecognizer(locale: Self.spokenLanguage), recognizer.isAvailable else {
            return end(.unavailable)
        }
        do {
            try listen(with: recognizer, session: current)
        } catch {
            end(.failed)
        }
    }

    /// Takes the audio session and gives an engine with a working input, nil without one.
    private func openMicrophone() throws -> AVAudioEngine? {
        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.record, mode: .measurement, options: .duckOthers)
        try audio.setActive(true)
        holdsAudioSession = true

        // Without an input, reaching for the engine's input node or tapping it crashes.
        guard audio.isInputAvailable else { return nil }
        let engine = AVAudioEngine()
        let format = engine.inputNode.inputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { return nil }
        return engine
    }

    private func listen(with recognizer: SFSpeechRecognizer, session current: Int) throws {
        guard let engine = try openMicrophone() else { return end(.noMicrophone) }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        if !recognizer.supportsOnDeviceRecognition { announce(.apple) }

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

    private func announce(_ notice: Notice) {
        guard !UserDefaults.standard.bool(forKey: notice.shownKey) else { return }
        UserDefaults.standard.set(true, forKey: notice.shownKey)
        self.notice = notice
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

    // MARK: Recording for the server

    private func record(session current: Int) throws {
        guard let engine = try openMicrophone() else { return end(.noMicrophone) }
        announce(.server)
        pcm = Data()
        detector = SpeechEndDetector()
        self.engine = engine
        VoiceRecorder.installTap(on: engine.inputNode) { @Sendable [weak self] chunk in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.hear(chunk, session: current) }
            }
        }
        engine.prepare()
        try engine.start()
        observe(engine)
        phase = .listening
        isRecording = true
        // The detector follows the audio received: this covers an input that sends none.
        limit = after(.seconds(SpeechEndDetector.longest + 2)) { $0.finishRecording(byUser: false) }
    }

    private func hear(_ chunk: Data?, session current: Int) {
        guard current == session, phase == .listening else { return }
        guard let chunk else { return end(.failed) }
        pcm.append(chunk)
        let decibels = SpeechLevel.decibels(pcm16: chunk)
        level = SpeechLevel.normalized(decibels)
        let seconds = Double(pcm.count / 2) / Double(VoiceRecorder.sampleRate)
        if detector.hear(decibels, at: seconds) != .listening { finishRecording(byUser: false) }
    }

    /// A tap sends what was recorded. Otherwise nothing leaves the iPhone unless speech was heard.
    private func finishRecording(byUser: Bool) {
        guard phase == .listening, let server, let onTranscript else { return }
        limit?.cancel()
        removeObservers()
        stopAudio()
        guard !pcm.isEmpty, byUser || detector.heardSpeech else { return end(.nothingHeard) }
        let audio = WavAudio.file(pcm16: pcm, sampleRate: VoiceRecorder.sampleRate)
        pcm = Data()
        send(Take(audio: audio, transcribe: server, deliver: onTranscript))
    }

    private func send(_ take: Take) {
        phase = .transcribing
        let current = session
        upload = Task { [weak self] in
            do {
                let text = try await take.transcribe(take.audio)
                self?.deliver(text, of: take, session: current)
            } catch {
                self?.fail(error, of: take, session: current)
            }
        }
    }

    private func deliver(_ text: String, of take: Take, session current: Int) {
        guard current == session else { return }
        let said = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        upload = nil
        guard !said.isEmpty else { return end(.nothingHeard) }
        end()
        take.deliver(said)
    }

    private func fail(_ error: any Error, of take: Take, session current: Int) {
        guard current == session else { return }
        upload = nil
        var problem: Problem?
        var keeps = false
        switch error {
        case is CancellationError: break
        case NoopServerError.refused(status: 404, _):
            Self.serverUnusable = true
            problem = .serverTooOld
        case NoopServerError.refused(status: 503, _):
            Self.serverUnusable = true
            problem = .voiceOff
        case NoopServerError.refused(status: 429, _): problem = .quota
        case NoopServerError.offline: (problem, keeps) = (.offline, true)
        case NoopServerError.refused(status: 500..., _), NoopServerError.unexpectedAnswer:
            (problem, keeps) = (.noAnswer, true)
        default: problem = .refused(error.localizedDescription)
        }
        end(problem)
        if keeps { unsent = take }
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
        isRecording = false
        level = 0
        guard holdsAudioSession else { return }
        holdsAudioSession = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func removeObservers() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func end(_ problem: Problem? = nil) {
        session += 1
        silence?.cancel()
        limit?.cancel()
        upload?.cancel()
        upload = nil
        removeObservers()
        stopAudio()
        task?.cancel()
        task = nil
        request = nil
        onText = nil
        onTranscript = nil
        server = nil
        pcm = Data()
        earlierSegments = ""
        segment = ""
        segmentEnded = false
        phase = .idle
        self.problem = problem
    }
}

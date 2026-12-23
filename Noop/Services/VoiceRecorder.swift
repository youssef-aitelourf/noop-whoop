import AVFoundation

/// Gives the microphone's audio as 16 kHz mono 16-bit PCM. It only passes it on: nothing is written.
/// The audio session belongs to `Dictation`.
enum VoiceRecorder {
    static let sampleRate = 16_000

    /// `deliver` is called on the audio thread, with nil when the input cannot be converted. Not isolated:
    /// a closure written in a main actor method would trap on that thread.
    static func installTap(on node: AVAudioInputNode, deliver: @escaping @Sendable (Data?) -> Void) {
        // Only the audio thread touches it.
        nonisolated(unsafe) var converter: AVAudioConverter?
        node.installTap(onBus: 0, bufferSize: 1024, format: nil) { @Sendable buffer, _ in
            if converter == nil, let output = AVAudioFormat(
                commonFormat: .pcmFormatInt16, sampleRate: Double(sampleRate), channels: 1, interleaved: true
            ) {
                converter = AVAudioConverter(from: buffer.format, to: output)
            }
            guard let converter else { return deliver(nil) }
            let ratio = Double(sampleRate) / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else {
                return deliver(nil)
            }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            var error: NSError?
            let status = converter.convert(to: converted, error: &error) { _, state in
                defer { pending = nil }
                state.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            guard status != .error, let samples = converted.int16ChannelData else { return deliver(nil) }
            deliver(Data(bytes: samples[0], count: Int(converted.frameLength) * MemoryLayout<Int16>.size))
        }
    }
}

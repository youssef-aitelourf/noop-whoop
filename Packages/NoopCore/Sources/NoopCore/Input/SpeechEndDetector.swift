import Foundation

/// Loudness of a piece of recording, in decibels below full scale.
public enum SpeechLevel {
    public static let silence: Float = -160

    public static func decibels(pcm16: Data) -> Float {
        let count = pcm16.count / 2
        guard count > 0 else { return silence }
        let sum = pcm16.withUnsafeBytes { bytes in
            (0..<count).reduce(Double(0)) { sum, index in
                let sample = Double(Int16(littleEndian: bytes.loadUnaligned(fromByteOffset: index * 2, as: Int16.self)))
                return sum + sample * sample
            }
        }
        let mean = (sum / Double(count)).squareRoot() / 32768
        return mean > 0 ? max(Float(20 * log10(mean)), silence) : silence
    }

    /// From 0 (quiet) to 1 (loud voice), for an indicator.
    public static func normalized(_ decibels: Float) -> Double {
        Double(min(max((decibels + 55) / 40, 0), 1))
    }
}

/// Says when to stop recording: nothing said, silence after speech, or the longest recording.
public struct SpeechEndDetector: Sendable {
    public enum Decision: Equatable, Sendable {
        case listening, nothingSaid, finished, tooLong
    }

    public static let waitForSpeech: TimeInterval = 5
    public static let silenceAfterSpeech: TimeInterval = 2
    public static let longest: TimeInterval = 60

    /// Speech stands this far above the ambient noise.
    private static let margin: Float = 10
    /// The ambient noise is the quietest moment of the last seconds, within these bounds: a recording
    /// can start on digital silence, or on someone already speaking.
    private static let noiseBounds: ClosedRange<Float> = -65 ... -30
    private static let noiseWindow: TimeInterval = 8
    /// Shorter than this in all, a loud moment is a knock or a click.
    private static let shortestSpeech: TimeInterval = 0.15

    private var heard: [(level: Float, time: TimeInterval, duration: TimeInterval)] = []
    public private(set) var heardSpeech = false

    public init() {}

    /// `level` in decibels, for the piece of recording that ends `time` seconds after the start.
    public mutating func hear(_ level: Float, at time: TimeInterval) -> Decision {
        heard.append((level, time, time - (heard.last?.time ?? 0)))
        // Digital silence, while the microphone opens, says nothing about the room.
        let quietest = heard.lazy.filter { $0.time > time - Self.noiseWindow && $0.level > -90 }.map(\.level).min()
        let noise = min(max(quietest ?? Self.noiseBounds.lowerBound, Self.noiseBounds.lowerBound), Self.noiseBounds.upperBound)
        // Earlier pieces are judged again: words said at once stand out once the room has been heard.
        let speech = heard.filter { $0.level > noise + Self.margin }
        if speech.reduce(0, { $0 + $1.duration }) >= Self.shortestSpeech { heardSpeech = true }

        if time >= Self.longest { return .tooLong }
        if !heardSpeech { return time >= Self.waitForSpeech ? .nothingSaid : .listening }
        // Once the noise has risen above what was said, the silence counts from the start.
        return time - (speech.last?.time ?? 0) >= Self.silenceAfterSpeech ? .finished : .listening
    }
}

import Foundation

/// A WAV file around 16-bit mono PCM.
public enum WavAudio {
    /// `pcm16` holds little-endian samples.
    public static func file(pcm16: Data, sampleRate: Int) -> Data {
        var file = Data(capacity: 44 + pcm16.count)
        func text(_ value: String) { file.append(contentsOf: value.utf8) }
        func number<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }
        text("RIFF")
        number(UInt32(36 + pcm16.count))
        text("WAVE")
        text("fmt ")
        number(UInt32(16))
        number(UInt16(1)) // PCM
        number(UInt16(1)) // mono
        number(UInt32(sampleRate))
        number(UInt32(sampleRate * 2)) // bytes per second
        number(UInt16(2)) // bytes per sample
        number(UInt16(16))
        text("data")
        number(UInt32(pcm16.count))
        file.append(pcm16)
        return file
    }
}

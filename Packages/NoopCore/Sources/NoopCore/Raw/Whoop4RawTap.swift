import Foundation

/// Looks at each notification just enough to choose its lane and to hide the strap's keys.
/// It changes nothing else, and never drops anything.
public struct Whoop4RawTap: Sendable {
    public struct Tapped: Equatable, Sendable {
        public let lane: RawLane
        public let kind: RawKind
        public let payload: Data
    }

    /// Packet type of the optical signal and of the movement at 100 Hz.
    public static let streamType: UInt8 = 43
    static let replyType: UInt8 = 0x24
    static let helloCommand: UInt8 = 35
    /// Where the answer to `hello` holds a key and a signature, in the frame. Never written down.
    static let secretBytes = 33..<87
    static let replyChannel: UInt16 = 3

    private struct Frame {
        let type: UInt8
        let command: UInt8
        let total: Int
        var offset = 0

        var isHello: Bool { type == Whoop4RawTap.replyType && command == Whoop4RawTap.helloCommand }
    }

    private var current: [UInt16: Frame] = [:]

    public init() {}

    /// A new connection starts with a new frame.
    public mutating func reset() { current = [:] }

    public mutating func tap(channel: UInt16, _ data: Data) -> Tapped {
        guard (3...5).contains(channel), !data.isEmpty else {
            return Tapped(lane: .strap, kind: .received, payload: data)
        }
        var bytes = [UInt8](data)
        var index = 0
        var isStream = true
        var isMasked = false
        while index < bytes.count {
            var next = current[channel]
            // Begins here, even if the one before was not complete. Never in the middle of the keys.
            if index == 0, next?.isHello != true, let first = Self.header(bytes, at: 0) { next = first }
            guard var frame = next ?? Self.header(bytes, at: index) else {
                // Out of step. On the reply channel these bytes could be the end of a key.
                isStream = false
                if channel == Self.replyChannel {
                    for position in index..<bytes.count { bytes[position] = 0 }
                    isMasked = true
                }
                break
            }
            let end = min(frame.total, frame.offset + bytes.count - index)
            if frame.isHello {
                for position in Self.secretBytes where (frame.offset..<end).contains(position) {
                    bytes[index + position - frame.offset] = 0
                    isMasked = true
                }
            }
            isStream = isStream && frame.type == Self.streamType
            index += end - frame.offset
            frame.offset = end
            current[channel] = end < frame.total ? frame : nil
        }
        return Tapped(lane: isStream ? .stream : .strap, kind: isMasked ? .masked : .received, payload: Data(bytes))
    }

    private static func header(_ bytes: [UInt8], at index: Int) -> Frame? {
        guard bytes.count - index >= 7, bytes[index] == Whoop4Frame.sof else { return nil }
        let length = Int(bytes[index + 1]) | Int(bytes[index + 2]) << 8
        guard (Whoop4Frame.minLengthField...Whoop4Frame.maxLengthField).contains(length),
              Whoop4Frame.crc8([bytes[index + 1], bytes[index + 2]]) == bytes[index + 3]
        else { return nil }
        return Frame(type: bytes[index + 4], command: bytes[index + 6], total: length + 4)
    }
}

import Foundation

/// What a raw file holds. See docs/raw-format.md: this format is read again years later, never change it.
public enum RawKind: UInt8, Sendable, CaseIterable {
    /// A Bluetooth notification, exactly as received.
    case received = 1
    /// A command, exactly as sent.
    case sent = 2
    /// JSON written by the app: connection, disconnection, clock.
    case note = 3
    /// The value of a characteristic that was read once.
    case read = 4
    /// A notification whose secret bytes were replaced by zeros.
    case masked = 5
    /// A part of a copy of the app's own data.
    case appFile = 6
}

/// Files are sent one lane at a time: the heavy one can wait for Wi-Fi.
public enum RawLane: String, Sendable, CaseIterable {
    /// Memory, heart rate, events, replies.
    case strap
    /// Optical signal and movement.
    case stream
    /// Copy of the app's data.
    case app
}

public struct RawRecord: Equatable, Sendable {
    public let kind: RawKind
    /// Short Bluetooth identifier of the characteristic, 0 when there is none.
    public let channel: UInt16
    /// Grows from one record to the next, across files, lanes and launches.
    public let sequence: UInt64
    /// The iPhone's clock, in milliseconds since 1970.
    public let phoneMs: Int64
    public let payload: Data

    public init(kind: RawKind, channel: UInt16, sequence: UInt64, phoneMs: Int64, payload: Data) {
        self.kind = kind
        self.channel = channel
        self.sequence = sequence
        self.phoneMs = phoneMs
        self.payload = payload
    }

    static let marker: UInt8 = 0xA7
    static let headerSize = 24

    public func encoded() -> Data {
        var data = Data(capacity: Self.headerSize + payload.count + 4)
        data.append(Self.marker)
        data.append(kind.rawValue)
        data.appendLittleEndian(channel)
        data.appendLittleEndian(UInt32(payload.count))
        data.appendLittleEndian(sequence)
        data.appendLittleEndian(UInt64(bitPattern: phoneMs))
        data.append(payload)
        data.appendLittleEndian(RawChecksum.crc32(data))
        return data
    }
}

public enum RawFormat {
    public static let magic = Data("NOOPRAW1".utf8)

    /// The whole records at the start of `content`, and how many bytes they take. Stops at the first
    /// damaged one: a file cut by a crash gives back all that was written before.
    public static func records(in content: Data) -> (records: [RawRecord], length: Int) {
        let bytes = [UInt8](content)
        guard bytes.starts(with: magic) else { return ([], 0) }
        var records: [RawRecord] = []
        var offset = magic.count
        while offset + RawRecord.headerSize + 4 <= bytes.count, bytes[offset] == RawRecord.marker,
              let kind = RawKind(rawValue: bytes[offset + 1]) {
            let length = Int(number(bytes, offset + 4, 4))
            let end = offset + RawRecord.headerSize + length
            guard end + 4 <= bytes.count,
                  RawChecksum.crc32(bytes[offset..<end]) == UInt32(number(bytes, end, 4))
            else { break }
            records.append(RawRecord(
                kind: kind,
                channel: UInt16(number(bytes, offset + 2, 2)),
                sequence: number(bytes, offset + 8, 8),
                phoneMs: Int64(bitPattern: number(bytes, offset + 16, 8)),
                payload: Data(bytes[(offset + RawRecord.headerSize)..<end])
            ))
            offset = end + 4
        }
        return (records, offset)
    }

    /// Raw DEFLATE, without a zlib header.
    public static func pack(_ content: Data) throws -> Data {
        try (content as NSData).compressed(using: .zlib) as Data
    }

    public static func unpack(_ file: Data) throws -> Data {
        try (file as NSData).decompressed(using: .zlib) as Data
    }

    private static func number(_ bytes: [UInt8], _ offset: Int, _ count: Int) -> UInt64 {
        (0..<count).reduce(0) { $0 | UInt64(bytes[offset + $1]) << (8 * UInt64($1)) }
    }
}

enum RawChecksum {
    private static let table: [UInt32] = (0..<256).map { index in
        (0..<8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? (value >> 1) ^ 0xEDB8_8320 : value >> 1 }
    }

    /// The usual CRC-32, the one of zlib.
    static func crc32(_ bytes: some Sequence<UInt8>) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        for byte in bytes { value = table[Int(UInt8(truncatingIfNeeded: value) ^ byte)] ^ (value >> 8) }
        return ~value
    }
}

private extension Data {
    mutating func appendLittleEndian(_ value: some FixedWidthInteger) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

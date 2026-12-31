import Foundation

// MARK: - WHOOP 4.0 (Harvard / 41.17.6.0) BLE GATT UUIDs

public enum Whoop4UUID {
    public static let service = "61080001-8d6d-82b8-614a-1c8cb0f8dcc6"
    public static let cmdToStrap = "61080002-8d6d-82b8-614a-1c8cb0f8dcc6"
    public static let cmdFromStrap = "61080003-8d6d-82b8-614a-1c8cb0f8dcc6"
    public static let eventsFromStrap = "61080004-8d6d-82b8-614a-1c8cb0f8dcc6"
    public static let dataFromStrap = "61080005-8d6d-82b8-614a-1c8cb0f8dcc6"
    public static let standardHRService = "180D"
    public static let standardHRMeasurement = "2A37"
}

// MARK: - Checksums (CRC-8 & IEEE 802.3 CRC-32)

public enum Whoop4CRC {
    /// Standard SMBus CRC-8 (poly `0x07`, init `0x00`, MSB-first, no final XOR),
    /// computed over the 2 little-endian length bytes `[lenLo, lenHi]`.
    public static func crc8(_ bytes: [UInt8]) -> UInt8 {
        var crc: UInt8 = 0x00
        for byte in bytes {
            crc ^= byte
            for _ in 0..<8 {
                if (crc & 0x80) != 0 {
                    crc = (crc << 1) ^ 0x07
                } else {
                    crc <<= 1
                }
            }
        }
        return crc
    }

    /// Standard zlib / IEEE 802.3 reflected CRC-32 (poly `0xEDB88320`, init `0xFFFFFFFF`,
    /// final XOR `0xFFFFFFFF`), computed over `frame[4..<length]`.
    public static func crc32(_ bytes: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in bytes {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if (crc & 1) != 0 {
                    crc = (crc >> 1) ^ 0xEDB8_8320
                } else {
                    crc >>= 1
                }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}

// MARK: - WHOOP 4.0 Wire Frame Envelope

/// Wire frame layout:
/// - `[0]`           = `0xAA` (SOF)
/// - `[1..2]`        = `length` (`UInt16` LE) = `inner.count + 4` (minimum 7)
/// - `[3]`           = `crc8([lenLo, lenHi])`
/// - `[4..<length]`  = `inner` (`[packetType, seq, cmd, payload...]`)
/// - `[length..<length+4]` = `crc32(inner)` (`UInt32` LE)
/// Total frame byte length = `length + 4`.
public struct Whoop4Frame: Sendable, Equatable {
    public static let sof: UInt8 = 0xAA
    public static let minLengthField: Int = 7
    public static let maxLengthField: Int = 4_096

    public let packetType: UInt8
    public let seq: UInt8
    public let cmd: UInt8
    public let payload: Data
    public let rawFrame: Data

    public init(
        packetType: UInt8,
        seq: UInt8,
        cmd: UInt8,
        payload: Data,
        rawFrame: Data
    ) {
        self.packetType = packetType
        self.seq = seq
        self.cmd = cmd
        self.payload = payload
        self.rawFrame = rawFrame
    }

    public var count: Int {
        rawFrame.count
    }

    public subscript(index: Int) -> UInt8 {
        rawFrame[rawFrame.startIndex + index]
    }

    public static func crc8(_ bytes: [UInt8]) -> UInt8 {
        Whoop4CRC.crc8(bytes)
    }

    public static func crc32(_ bytes: Data) -> UInt32 {
        Whoop4CRC.crc32(bytes)
    }

    public static func encode(
        packetType: UInt8,
        seq: UInt8,
        cmd: UInt8,
        payload: Data = Data()
    ) -> Data {
        var inner = Data(capacity: 3 + payload.count)
        inner.append(packetType)
        inner.append(seq)
        inner.append(cmd)
        inner.append(payload)

        let lengthValue = UInt16(clamping: inner.count + 4)
        let lenLo = UInt8(lengthValue & 0xFF)
        let lenHi = UInt8((lengthValue >> 8) & 0xFF)
        let headerCrc = crc8([lenLo, lenHi])
        let bodyCrc = crc32(inner)

        var frame = Data(capacity: Int(lengthValue) + 4)
        frame.append(sof)
        frame.append(lenLo)
        frame.append(lenHi)
        frame.append(headerCrc)
        frame.append(inner)
        frame.append(UInt8(bodyCrc & 0xFF))
        frame.append(UInt8((bodyCrc >> 8) & 0xFF))
        frame.append(UInt8((bodyCrc >> 16) & 0xFF))
        frame.append(UInt8((bodyCrc >> 24) & 0xFF))
        return frame
    }

    public static func validateAndParse(_ raw: Data) -> Whoop4Frame? {
        guard raw.count >= minLengthField + 4 else { return nil }
        let base = raw.startIndex
        guard raw[base] == sof else { return nil }

        let lenLo = raw[base + 1]
        let lenHi = raw[base + 2]
        let length = Int(lenLo) | (Int(lenHi) << 8)
        guard length >= minLengthField,
              length <= maxLengthField,
              length + 4 <= raw.count else {
            return nil
        }

        let expectedCrc8 = crc8([lenLo, lenHi])
        guard raw[base + 3] == expectedCrc8 else { return nil }

        let inner = Data(raw[(base + 4)..<(base + length)])
        guard inner.count >= 3 else { return nil }

        let expectedCrc32 = crc32(inner)
        let c0 = UInt32(raw[base + length])
        let c1 = UInt32(raw[base + length + 1]) << 8
        let c2 = UInt32(raw[base + length + 2]) << 16
        let c3 = UInt32(raw[base + length + 3]) << 24
        let actualCrc32 = c0 | c1 | c2 | c3
        guard actualCrc32 == expectedCrc32 else { return nil }

        let cleanFrame = Data(raw[base..<(base + length + 4)])
        let packetType = inner[inner.startIndex]
        let seq = inner[inner.startIndex + 1]
        let cmd = inner[inner.startIndex + 2]
        let payload = inner.count > 3
            ? Data(inner[(inner.startIndex + 3)..<inner.endIndex])
            : Data()

        return Whoop4Frame(
            packetType: packetType,
            seq: seq,
            cmd: cmd,
            payload: payload,
            rawFrame: cleanFrame
        )
    }
}

// MARK: - Streaming BLE MTU Frame Reassembler

public struct Whoop4FrameReassembler: Sendable {
    public static let maxBufferCapacity = 65_536

    private var buffer = Data()
    /// Bytes that belonged to no whole frame: something was damaged or lost on the way.
    public private(set) var skippedBytes = 0

    public init() {}

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }

    public mutating func append(_ chunk: Data) -> [Whoop4Frame] {
        guard !chunk.isEmpty else { return [] }
        buffer.append(chunk)

        if buffer.count > Self.maxBufferCapacity {
            let overflow = buffer.count - Self.maxBufferCapacity
            buffer.removeFirst(overflow)
            skippedBytes += overflow
        }

        var emitted: [Whoop4Frame] = []
        var cursor = buffer.startIndex
        let end = buffer.endIndex

        while cursor < end {
            // 1. Scan forward to next SOF (0xAA)
            guard let sofIndex = buffer[cursor..<end].firstIndex(of: Whoop4Frame.sof) else {
                skippedBytes += end - cursor
                cursor = end
                break
            }
            skippedBytes += sofIndex - cursor
            cursor = sofIndex

            // 2. Need at least 4 header bytes [0xAA, lenLo, lenHi, crc8]
            let remaining = end - cursor
            guard remaining >= 4 else {
                break
            }

            let lenLo = buffer[cursor + 1]
            let lenHi = buffer[cursor + 2]
            let length = Int(lenLo) | (Int(lenHi) << 8)
            let headerCrc = buffer[cursor + 3]

            // 3. Validate header length & CRC-8 BEFORE waiting for `length + 4` bytes.
            //    If invalid, advance past this 0xAA byte immediately to resync.
            if length < Whoop4Frame.minLengthField
                || length > Whoop4Frame.maxLengthField
                || Whoop4Frame.crc8([lenLo, lenHi]) != headerCrc {
                cursor += 1
                skippedBytes += 1
                continue
            }

            // 4. Wait until the full `length + 4` frame has arrived across BLE notifications
            let totalFrameSize = length + 4
            guard remaining >= totalFrameSize else {
                break
            }

            // 5. Validate full frame (including IEEE CRC-32)
            let candidate = Data(buffer[cursor..<(cursor + totalFrameSize)])
            if let frame = Whoop4Frame.validateAndParse(candidate) {
                emitted.append(frame)
                cursor += totalFrameSize
            } else {
                // Corrupted payload/CRC-32: advance 1 byte past SOF so any valid frame inside can resync
                cursor += 1
                skippedBytes += 1
            }
        }

        if cursor > buffer.startIndex {
            if cursor >= end {
                buffer.removeAll(keepingCapacity: true)
            } else {
                buffer = Data(buffer[cursor..<end])
            }
        }

        return emitted
    }
}

// MARK: - WHOOP 4.0 Outbound Commands (Characteristic 61080002)

public enum Whoop4Command {
    private static let commandPacketType: UInt8 = 0x23

    public static func toggleRealtimeHR(enabled: Bool, seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 3,
            payload: Data([enabled ? 0x01 : 0x00])
        )
    }

    public static func getBatteryLevel(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 26
        )
    }

    /// The two clock forms WHOOP 4.0 firmwares accept: seconds then four zero bytes, or five on 41.17.x.
    /// Each firmware ignores the other form, so both are sent with the same second.
    public static func setClock(unix: UInt32, legacy: Bool, seq: UInt8) -> Data {
        var payload = Data((0..<4).map { UInt8(truncatingIfNeeded: unix >> (8 * UInt32($0))) })
        payload.append(Data(repeating: 0x00, count: legacy ? 5 : 4))
        return Whoop4Frame.encode(packetType: commandPacketType, seq: seq, cmd: 10, payload: payload)
    }

    public static func getHelloHarvard(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 35
        )
    }

    public static func stopRawR10R11(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 63,
            payload: Data([0x00])
        )
    }

    /// The optical signal and the movement at 100 Hz. Turning it on is `stopRawR10R11` with a one.
    public static func startRawR10R11(seq: UInt8) -> Data {
        Whoop4Frame.encode(packetType: commandPacketType, seq: seq, cmd: 63, payload: Data([0x01]))
    }

    /// Commands that only read: versions, stored range, position, battery details.
    public static let readOnlyCommands: [UInt8] = [7, 34, 84, 98]

    public static func readOnly(_ command: UInt8, seq: UInt8) -> Data? {
        guard readOnlyCommands.contains(command) else { return nil }
        return Whoop4Frame.encode(packetType: commandPacketType, seq: seq, cmd: command, payload: Data([0x00]))
    }

    public static func getDataRange(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 34
        )
    }

    public static func sendHistoricalData(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 22,
            payload: Data([0x00])
        )
    }

    /// Acknowledges a committed historical chunk back to the strap.
    /// Preserves the exact 8-byte `ackBlock8` captured from `HISTORY_END` (`frame[17..<25]`).
    public static func historicalDataResult(ackBlock8: Data, seq: UInt8) -> Data {
        var payload = Data(capacity: 9)
        payload.append(0x01)
        if ackBlock8.count == 8 {
            payload.append(ackBlock8)
        } else if ackBlock8.count > 8 {
            payload.append(ackBlock8.prefix(8))
        } else {
            payload.append(ackBlock8)
            payload.append(Data(repeating: 0x00, count: 8 - ackBlock8.count))
        }
        return Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 23,
            payload: payload
        )
    }

    public static func abortHistoricalTransmits(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 20
        )
    }

    /// Triggers a preset haptic vibration pattern on WHOOP 4.0 (cmd 79 = RUN_HAPTICS_PATTERN).
    /// Payload `[patternId, numLoops, 0, 0, 0]` — `patternId = 2` is the confirmed alarm/notification buzz.
    public static func runHapticsPattern(patternId: UInt8 = 2, loops: UInt8 = 3, seq: UInt8) -> Data {
        let clampedLoops = max(1, min(10, loops))
        return Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 79,
            payload: Data([patternId, clampedLoops, 0x00, 0x00, 0x00])
        )
    }

    /// Stops any in-progress haptic pattern on WHOOP 4.0 (cmd 122 = STOP_HAPTICS).
    public static func stopHaptics(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 122,
            payload: Data([0x00])
        )
    }

    /// Arms the WHOOP 4.0 firmware alarm for a UTC Unix timestamp (cmd 66 = SET_ALARM_TIME).
    /// Confirmed 9-byte payload: `[0x01] + epochSec (UInt32 LE) + [0x00, 0x00] (subseconds) + [0x00, 0x00] (haptic mode).
    /// Always send `setClock` immediately before this so the strap RTC is UTC-accurate.
    public static func setAlarmTime(unix: UInt32, seq: UInt8) -> Data {
        let payload = Data([
            0x01,
            UInt8(unix & 0xFF),
            UInt8((unix >> 8) & 0xFF),
            UInt8((unix >> 16) & 0xFF),
            UInt8((unix >> 24) & 0xFF),
            0x00, 0x00,
            0x00, 0x00,
        ])
        return Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 66,
            payload: payload
        )
    }

    /// Reads the currently armed firmware alarm epoch from WHOOP 4.0 (cmd 67 = GET_ALARM_TIME).
    public static func getAlarmTime(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 67,
            payload: Data([0x01])
        )
    }

    /// Triggers an immediate alarm vibration on WHOOP 4.0 (cmd 68 = RUN_ALARM).
    public static func runAlarm(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 68,
            payload: Data([0x01])
        )
    }

    /// Disarms the currently armed firmware alarm on WHOOP 4.0 (cmd 69 = DISABLE_ALARM).
    public static func disableAlarm(seq: UInt8) -> Data {
        Whoop4Frame.encode(
            packetType: commandPacketType,
            seq: seq,
            cmd: 69,
            payload: Data([0x01])
        )
    }
}

// MARK: - Decoded WHOOP 4.0 Packets

public enum Whoop4Packet: Sendable, Equatable {
    case commandResponse(cmd: UInt8, originSeq: UInt8, result: UInt8, body: Data)
    case batteryLevel(percent: Double)
    case helloHarvard(serial: String?)
    case realtimeHR(BleSensorSample)
    case historicalRecord(BleSensorSample)
    /// A stored record this version cannot read. Its raw frame must be kept before the batch is acknowledged.
    case unreadableHistory(version: UInt8)
    case historyStart
    case historyEnd(unix: UInt32, ackBlock8: Data)
    case historyComplete
    case event(number: UInt8, raw: Data)
    case unknown(packetType: UInt8, length: Int)
}

// MARK: - WHOOP 4.0 & Standard BLE HR Decoder

public enum Whoop4Decoder {
    private static let minPlausibleUnixTimestamp: Int64 = 1_577_836_800 // 2020-01-01T00:00:00Z

    public static func decode(frame: Whoop4Frame) -> Whoop4Packet {
        let raw = frame.rawFrame
        let innerEnd = raw.count - 4
        guard innerEnd >= 7 else {
            return .unknown(packetType: frame.packetType, length: raw.count)
        }

        switch frame.packetType {
        case 0x24: // 36 — COMMAND_RESPONSE
            return decodeCommandResponse(frame: frame)

        case 0x28: // 40 — REALTIME_HR
            return decodeRealtimeHR(raw: raw, innerEnd: innerEnd, packetType: frame.packetType)

        case 0x2F: // 47 — HISTORICAL_RECORD
            return decodeHistoricalRecord(raw: raw, innerEnd: innerEnd, packetType: frame.packetType)

        case 0x30: // 48 — EVENT
            return decodeEvent(frame: frame)

        case 49, 56: // 0x31 / 0x38 — HISTORY METADATA
            return decodeHistoryMetadata(raw: raw, innerEnd: innerEnd, packetType: frame.packetType)

        default:
            return .unknown(packetType: frame.packetType, length: raw.count)
        }
    }

    /// Bluetooth SIG Heart Rate Measurement (`0x2A37`) parser.
    /// Supports 8-bit & 16-bit HR, Sensor Contact status bits, Energy Expended skip,
    /// and RR-intervals in `1/1024 s` ticks converted via `(ticks * 1000 + 512) / 1024`.
    public static func decodeStandardHRMeasurement(
        _ data: Data,
        timestamp: Int64 = Int64(Date().timeIntervalSince1970)
    ) -> BleSensorSample? {
        guard data.count >= 2 else { return nil }
        let base = data.startIndex
        let flags = data[base]
        var cursor = 1

        let is16BitHR = (flags & 0x01) != 0
        let heartRate: Int
        if is16BitHR {
            guard cursor + 2 <= data.count else { return nil }
            heartRate = Int(readUInt16LE(data, at: cursor))
            cursor += 2
        } else {
            heartRate = Int(data[base + cursor])
            cursor += 1
        }

        let contactBits = (flags >> 1) & 0x03
        let skinContact: Bool = (contactBits == 0x02) ? false : true

        // Bit 3: Energy Expended present (2 bytes UINT16)
        let hasEnergyExpended = (flags & 0x08) != 0
        if hasEnergyExpended {
            guard cursor + 2 <= data.count else { return nil }
            cursor += 2
        }

        // Bit 4: One or more RR-Interval values present (UINT16 in 1/1024 s)
        var rrIntervalsMs: [Int] = []
        let hasRRIntervals = (flags & 0x10) != 0
        if hasRRIntervals {
            while cursor + 2 <= data.count {
                let ticks = Int(readUInt16LE(data, at: cursor))
                cursor += 2
                if ticks > 0 {
                    let ms = (ticks * 1_000 + 512) / 1_024
                    if ms > 0 {
                        rrIntervalsMs.append(ms)
                    }
                }
            }
        }

        return BleSensorSample(
            timestamp: timestamp,
            heartRate: heartRate,
            rrIntervalsMs: rrIntervalsMs,
            accelMagnitudeG: nil,
            skinContact: skinContact,
            skinTempRaw: nil,
            spo2RawRed: nil,
            spo2RawIr: nil,
            respirationRaw: nil,
            source: .standardHR
        )
    }

    // MARK: - Packet-Specific Decoders

    private static func decodeCommandResponse(frame: Whoop4Frame) -> Whoop4Packet {
        // Payload: sequence of the request being answered, result, then the body (frame byte 9).
        let cmd = frame.cmd
        let payload = frame.payload
        let originSeq: UInt8 = payload.first ?? 0
        let result: UInt8 = payload.count > 1 ? payload[payload.startIndex + 1] : 0
        let body = Data(payload.dropFirst(2))

        switch cmd {
        case 26: // GET_BATTERY_LEVEL: u16le tenths of a percent. An impossible charge is not shown.
            if body.count >= 2 {
                let tenths = readUInt16LE(body, at: 0)
                if (1...1_000).contains(tenths) { return .batteryLevel(percent: Double(tenths) / 10.0) }
            }
            return .commandResponse(cmd: cmd, originSeq: originSeq, result: result, body: body)

        case 35: // GET_HELLO_HARVARD: 9-byte ASCII serial at body[14..<23] if body[23] == 0x00; NEVER expose bytes 24..78
            let serial = extractHarvardSerial(from: body)
            return .helloHarvard(serial: serial)

        default:
            return .commandResponse(cmd: cmd, originSeq: originSeq, result: result, body: body)
        }
    }

    /// WHOOP 4.0 proprietary events (`packetType == 0x30`).
    /// Event #3 (`BATTERY_LEVEL`, emitted ~every 8 min) carries accurate tenths-of-a-percent SoC
    /// at payload offset 10 (frame byte 17), unlike GATT `0x2A19` which frequently reports stale `10%`.
    private static func decodeEvent(frame: Whoop4Frame) -> Whoop4Packet {
        if frame.cmd == 3, frame.payload.count >= 12 {
            let tenths = readUInt16LE(frame.payload, at: 10)
            if (1...1_050).contains(tenths) {
                return .batteryLevel(percent: min(100.0, Double(tenths) / 10.0))
            }
        }
        return .event(number: frame.cmd, raw: frame.payload)
    }

    private static func extractHarvardSerial(from body: Data) -> String? {
        let base = body.startIndex
        guard body.count >= 24, body[base + 23] == 0x00 else {
            return nil
        }
        let slice = body[(base + 14)..<(base + 23)]
        for byte in slice {
            // Printable non-control ASCII only
            guard byte >= 0x20 && byte <= 0x7E else {
                return nil
            }
        }
        let decoded = String(bytes: slice, encoding: .ascii)?.trimmingCharacters(in: .whitespaces)
        return (decoded?.isEmpty == false) ? decoded : nil
    }

    private static func decodeRealtimeHR(
        raw: Data,
        innerEnd: Int,
        packetType: UInt8
    ) -> Whoop4Packet {
        // PacketType 40 (0x28): unix u32le at frame 6, hr u8 at frame 12, rrCount u8 at frame 13, rr u16le ms at 14 + 2i
        guard innerEnd >= 14 else {
            return .unknown(packetType: packetType, length: raw.count)
        }
        let base = raw.startIndex
        let unix = Int64(readUInt32LE(raw, at: 6))
        let hr = Int(raw[base + 12])
        let rrCount = Int(raw[base + 13])

        var rrs: [Int] = []
        if rrCount > 0 {
            rrs.reserveCapacity(min(rrCount, 8))
            for i in 0..<rrCount {
                let offset = 14 + 2 * i
                guard offset + 2 <= innerEnd else { break }
                let rr = Int(readUInt16LE(raw, at: offset))
                if rr > 0 {
                    rrs.append(rr)
                }
            }
        }

        let sample = BleSensorSample(
            timestamp: unix,
            heartRate: hr,
            rrIntervalsMs: rrs,
            skinContact: true,
            source: .realtime
        )
        return .realtimeHR(sample)
    }

    private static func decodeHistoricalRecord(
        raw: Data,
        innerEnd: Int,
        packetType: UInt8
    ) -> Whoop4Packet {
        // PacketType 47 (0x2F). The layout version is frame[5].
        let base = raw.startIndex
        let version = raw[base + 5]
        guard innerEnd >= 23, [5, 7, 9, 12, 24, 25].contains(version) else {
            return .unreadableHistory(version: version)
        }

        let unix = Int64(readUInt32LE(raw, at: 11))
        let maxPlausible = Int64(Date().timeIntervalSince1970) + 86_400
        guard unix >= minPlausibleUnixTimestamp && unix <= maxPlausible else {
            return .unreadableHistory(version: version)
        }
        if version == 25 { return decodeMotionRecord(raw: raw, innerEnd: innerEnd, unix: unix) }
        let hasSensorBlock = version == 12 || version == 24

        let hr = Int(raw[base + 21])
        let rrCount = Int(raw[base + 22])
        // R-R slots are frame[23...30] (4 x u16); frame[32] is the R-R quality flag and frame[35]
        // beat confidence (noop_forge#86/#87). Same cap as raw_decoder.py (MAX_RR_PER_RECORD = 4).
        let rrEndBound = min(31, innerEnd)
        var rrs: [Int] = []
        if rrCount > 0 {
            rrs.reserveCapacity(min(rrCount, 8))
            for i in 0..<rrCount {
                let offset = 23 + 2 * i
                guard offset + 2 <= rrEndBound else { break }
                let rr = Int(readUInt16LE(raw, at: offset))
                if rr > 0 {
                    rrs.append(rr)
                }
            }
        }

        let accelG: Double?
        let accelX: Double?
        let accelY: Double?
        let accelZ: Double?
        if hasSensorBlock, innerEnd >= 52 {
            let gx = Double(readFloat32LE(raw, at: 40))
            let gy = Double(readFloat32LE(raw, at: 44))
            let gz = Double(readFloat32LE(raw, at: 48))
            if gx.isFinite && gy.isFinite && gz.isFinite {
                accelX = gx
                accelY = gy
                accelZ = gz
                accelG = (gx * gx + gy * gy + gz * gz).squareRoot()
            } else {
                accelX = nil
                accelY = nil
                accelZ = nil
                accelG = nil
            }
        } else {
            accelX = nil
            accelY = nil
            accelZ = nil
            accelG = nil
        }

        // frame[55] is the top byte of the f32 at frame[52] (noop_forge#86), not a contact flag:
        // v24/v12 carry no wear bit here, so wear is derived from a valid HR (`BleSensorSample.isWorn`).
        let skinContact = true
        let spo2RawRed: Int? = hasSensorBlock && innerEnd >= 70 ? Int(readUInt16LE(raw, at: 68)) : nil
        let spo2RawIr: Int? = hasSensorBlock && innerEnd >= 72 ? Int(readUInt16LE(raw, at: 70)) : nil
        let skinTempRaw: Int? = hasSensorBlock && innerEnd >= 74 ? Int(readUInt16LE(raw, at: 72)) : nil
        let skinTempV24DeciC: Int? = {
            guard hasSensorBlock, innerEnd >= 78 else { return nil }
            let val = Int(readUInt16LE(raw, at: 76))
            return (100...550).contains(val) ? val : nil
        }()
        let respirationRaw: Int? = hasSensorBlock && innerEnd >= 82 ? Int(readUInt16LE(raw, at: 80)) : nil
        // OpenStrap/protocol#90 & ryanbr/noop#2945: frame[86] emits a candidate strap-computed SpO2 %
        // (70...100) only during ~30 s optical measurement windows (~every 19 min) when slots 2/3
        // (frame[80], frame[82]) are active (idle values are 0x0c01 / 0x0c02).
        let spo2CandidatePct: Int? = {
            guard hasSensorBlock, innerEnd >= 87 else { return nil }
            let slot2 = readUInt16LE(raw, at: 80)
            let slot3 = readUInt16LE(raw, at: 82)
            let slotsActive = (slot2 != 0x0C01 || slot3 != 0x0C02) && (slot2 != 0 || slot3 != 0)
            guard slotsActive else { return nil }
            let candidate = Int(raw[base + 86])
            return (70...100).contains(candidate) ? candidate : nil
        }()
        // noop_forge#87, OpenStrap/edge#1374: frame[84] bits 4-5 = strap sleep state
        // (0 wake, 1 still, 2 asleep, 3 up). Only known on v24.
        let strapSleepState: Int? = version == 24 && innerEnd >= 85 ? Int((raw[base + 84] >> 4) & 0x03) : nil

        let sample = BleSensorSample(
            timestamp: unix,
            heartRate: hr,
            rrIntervalsMs: rrs,
            accelMagnitudeG: accelG,
            accelX: accelX,
            accelY: accelY,
            accelZ: accelZ,
            skinContact: skinContact,
            skinTempRaw: skinTempRaw,
            skinTempV24DeciC: skinTempV24DeciC,
            spo2RawRed: spo2RawRed,
            spo2RawIr: spo2RawIr,
            spo2CandidatePct: spo2CandidatePct,
            respirationRaw: respirationRaw,
            strapSleepState: strapSleepState,
            source: .historical
        )
        return .historicalRecord(sample)
    }

    /// Version 25 stores the time and the movement, but no heart rate: `heartRate` stays at 0 and the
    /// store keeps the one received live for the same second.
    private static func decodeMotionRecord(raw: Data, innerEnd: Int, unix: Int64) -> Whoop4Packet {
        guard innerEnd >= 79 else { return .unreadableHistory(version: 25) }
        let axes = [73, 75, 77].map { Double(Int16(bitPattern: readUInt16LE(raw, at: $0))) / 16_384 }
        let magnitude = axes.reduce(0) { $0 + $1 * $1 }.squareRoot()
        guard (0.5...1.5).contains(magnitude) else { return .unreadableHistory(version: 25) }
        return .historicalRecord(
            BleSensorSample(
                timestamp: unix,
                heartRate: 0,
                accelMagnitudeG: magnitude,
                accelX: axes[0],
                accelY: axes[1],
                accelZ: axes[2],
                source: .historical
            )
        )
    }

    private static func decodeHistoryMetadata(
        raw: Data,
        innerEnd: Int,
        packetType: UInt8
    ) -> Whoop4Packet {
        let base = raw.startIndex
        let subtype = raw[base + 6]
        switch subtype {
        case 1:
            return .historyStart
        case 2:
            guard innerEnd >= 25 else {
                return .unknown(packetType: packetType, length: raw.count)
            }
            let unix = readUInt32LE(raw, at: 7)
            let ackBlock8 = Data(raw[(base + 17)..<(base + 25)])
            return .historyEnd(unix: unix, ackBlock8: ackBlock8)
        case 3:
            return .historyComplete
        default:
            return .unknown(packetType: packetType, length: raw.count)
        }
    }

    // MARK: - Little-Endian Binary Readers

    private static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        let idx = data.startIndex + offset
        return UInt16(data[idx]) | (UInt16(data[idx + 1]) << 8)
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let idx = data.startIndex + offset
        let b0 = UInt32(data[idx])
        let b1 = UInt32(data[idx + 1]) << 8
        let b2 = UInt32(data[idx + 2]) << 16
        let b3 = UInt32(data[idx + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func readFloat32LE(_ data: Data, at offset: Int) -> Float {
        Float(bitPattern: readUInt32LE(data, at: offset))
    }
}

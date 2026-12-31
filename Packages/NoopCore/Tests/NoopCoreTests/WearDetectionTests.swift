import Foundation
import Testing
@testable import NoopCore

/// Audit 31/12/2026: WHOOP 4.0 v24 frame[55] is the top byte of the f32 at frame[52]
/// (noop_forge#86), not a wear flag. Wear is a valid heart rate (25...250 bpm).
@Suite("Wear detection — frame[55] is not a contact flag")
struct WearDetectionTests {

    static func makeV24Frame(
        unix: UInt32, hr: UInt8, byte55: UInt8, rrCount: UInt8 = 0, rrs: [UInt16] = [],
        byte84: UInt8 = 0, version: UInt8 = 24, innerCount: Int = 100
    ) -> Data {
        var inner = Data(repeating: 0, count: innerCount) // 104-byte frame by default
        inner[0] = 47
        inner[1] = version
        inner[7] = UInt8(unix & 0xFF)
        inner[8] = UInt8((unix >> 8) & 0xFF)
        inner[9] = UInt8((unix >> 16) & 0xFF)
        inner[10] = UInt8((unix >> 24) & 0xFF)
        inner[17] = hr // frame[21]
        inner[18] = rrCount // frame[22]
        for (i, rr) in rrs.enumerated() {
            inner[19 + 2 * i] = UInt8(rr & 0xFF) // frame[23 + 2i]
            inner[20 + 2 * i] = UInt8((rr >> 8) & 0xFF)
        }
        let gz = Float(1.0).bitPattern
        inner[44] = UInt8(gz & 0xFF)
        inner[45] = UInt8((gz >> 8) & 0xFF)
        inner[46] = UInt8((gz >> 16) & 0xFF)
        inner[47] = UInt8((gz >> 24) & 0xFF)
        inner[51] = byte55 // frame[55]
        inner[76] = 0x01 // frame[80] idle optical slot
        inner[77] = 0x0C
        inner[78] = 0x02
        inner[79] = 0x0C
        if innerCount > 80 { inner[80] = byte84 } // frame[84]
        let lengthField = UInt16(inner.count + 4)
        let lenBytes: [UInt8] = [UInt8(lengthField & 0xFF), UInt8((lengthField >> 8) & 0xFF)]
        let crc32 = Whoop4CRC.crc32(inner)
        var wire = Data([Whoop4Frame.sof, lenBytes[0], lenBytes[1], Whoop4CRC.crc8(lenBytes)])
        wire.append(inner)
        wire.append(contentsOf: [UInt8(crc32 & 0xFF), UInt8((crc32 >> 8) & 0xFF), UInt8((crc32 >> 16) & 0xFF), UInt8((crc32 >> 24) & 0xFF)])
        return wire
    }

    static func decode(_ raw: Data) throws -> BleSensorSample? {
        let frame = try #require(Whoop4Frame.validateAndParse(raw))
        guard case .historicalRecord(let s) = Whoop4Decoder.decode(frame: frame) else { return nil }
        return s
    }

    @Test("A v24 frame with frame[55] == 0 and a valid HR is worn")
    func v24FrameWithByte55ZeroIsWorn() throws {
        let s = try #require(try Self.decode(Self.makeV24Frame(unix: 1_798_505_000, hr: 60, byte55: 0)))
        #expect(s.isWorn)
    }

    @Test("Zero heart rate is not worn, whatever frame[55] holds")
    func zeroHeartRateIsNotWorn() throws {
        let s = try #require(try Self.decode(Self.makeV24Frame(unix: 1_798_505_000, hr: 0, byte55: 70)))
        #expect(!s.isWorn)
    }

    @Test("Sleep is identical whether or not some samples carry frame[55] == 0")
    func sleepIgnoresByte55() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current
        let midnight = cal.date(from: DateComponents(year: 2026, month: 12, day: 29))!
        let ref = cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 12))!
        let dayStart = Int64(midnight.timeIntervalSince1970)
        func night(noisy: Bool) -> [BleSensorSample] {
            stride(from: 30 * 60, to: 6 * 3600, by: 1).map { sec in
                let ts = dayStart + Int64(sec)
                return BleSensorSample(
                    timestamp: ts, heartRate: 52 + Int(sin(Double(sec) / 900.0) * 3.0), rrIntervalsMs: [1100],
                    accelMagnitudeG: 1.0, accelX: 0.01, accelY: 0.02, accelZ: 0.999,
                    skinContact: !(noisy && ts % 50 == 0), source: .historical
                )
            }
        }
        func build(_ s: [BleSensorSample]) -> WhoopDataset {
            LocalBiometricScorer.buildDataset(
                from: s,
                profile: WhoopProfile(userId: 1, email: "", firstName: "A", lastName: ""),
                bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 72, maxHeartRate: 199),
                referenceDate: ref
            )
        }
        let a = try #require(build(night(noisy: false)).sleeps.last?.score?.stageSummary)
        let b = try #require(build(night(noisy: true)).sleeps.last?.score?.stageSummary)
        #expect(a.totalAsleepMilli == b.totalAsleepMilli)
        #expect(a.totalInBedTimeMilli == b.totalInBedTimeMilli)
    }

    @Test("At most 4 R-R are read: frame[23...30]; frame[32] and frame[35] are other fields")
    func rrCountCap() throws {
        let raw = Self.makeV24Frame(unix: 1_798_505_000, hr: 60, byte55: 0, rrCount: 6, rrs: [1000, 1010, 1020, 1030, 1040, 1050])
        let s = try #require(try Self.decode(raw))
        #expect(s.rrIntervalsMs == [1000, 1010, 1020, 1030])
    }
}

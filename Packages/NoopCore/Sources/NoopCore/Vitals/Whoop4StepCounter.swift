import Foundation

/// Constants of the pure WHOOP 4.0 step detector.
public enum Whoop4StepConfig {
    /// Default detection threshold, in g, after gravity removal and smoothing.
    public static let defaultThresholdG = 0.07
    public static let minimumThresholdG = 0.03
    public static let maximumThresholdG = 0.25
    public static let sampleRateHz = 100.0
    public static let samplesPerSecond = 100
    /// 1.0 s moving average that removes gravity / DC.
    public static let gravityWindowSamples = 101
    /// 0.17 s moving average low-pass (~3 Hz).
    public static let smoothingWindowSamples = 17
    /// 350 ms refractory period, about 171 steps per minute at most.
    public static let minPeakDistanceSamples = 35
    /// 1300 ms: the longest gap between two steps of the same walk.
    public static let maxWalkIntervalSamples = 130
    /// Three consecutive plausible peaks before a run counts as walking.
    public static let defaultMinimumConsecutivePeaks = 3
    /// Raw samples kept between two 1 s packets (>= 1 s gravity window + smoothing warm-up).
    public static let overlapSamples = 150

    public static func clampedThreshold(_ value: Double) -> Double {
        guard value.isFinite else { return defaultThresholdG }
        return min(max(value, minimumThresholdG), maximumThresholdG)
    }
}

/// Decodes the 100 Hz accelerometer of `REALTIME_RAW_DATA` frames (type 43, cmd 41 or 43).
public enum Whoop4RawDataDecoder {
    public static let streamPacketType: UInt8 = 43
    public static let realtimeRawCommand: UInt8 = 41
    /// Real WHOOP 4.0 straps emit 100 Hz 6-axis IMU frames with `cmd == 41` and `cmd == 43`
    /// (both 1928 bytes, identical columnar accel/gyro layout); optical frames use `cmd == 0`.
    public static let realtimeRawCommands: Set<UInt8> = [41, 43]
    /// Total frame size, SOF and CRC-32 included.
    public static let minimumFrameSize = 1296
    /// Offsets in the raw frame, SOF and header included.
    public static let accelXOffset = 89
    public static let accelYOffset = 289
    public static let accelZOffset = 489
    public static let sampleCount = 100
    /// `Int16` counts to g.
    public static let accelScale = 1.0 / 4096.0

    /// The 100 three-axis magnitudes per frame, in g. Nil for any other frame (optical `cmd == 0` included).
    public static func decodeAccelMagnitudes(from frame: Whoop4Frame) -> [Double]? {
        guard frame.packetType == streamPacketType,
              realtimeRawCommands.contains(frame.cmd),
              frame.rawFrame.count >= minimumFrameSize
        else { return nil }

        let raw = frame.rawFrame
        let base = raw.startIndex
        var magnitudes = [Double](repeating: 0, count: sampleCount)
        for index in 0..<sampleCount {
            let byteOffset = 2 * index
            let x = Double(Int16(bitPattern: readUInt16LE(raw, at: base + accelXOffset + byteOffset))) * accelScale
            let y = Double(Int16(bitPattern: readUInt16LE(raw, at: base + accelYOffset + byteOffset))) * accelScale
            let z = Double(Int16(bitPattern: readUInt16LE(raw, at: base + accelZOffset + byteOffset))) * accelScale
            magnitudes[index] = (x * x + y * y + z * z).squareRoot()
        }
        return magnitudes
    }

    /// Magnitudes of every realtime raw frame, in order. Other frames are skipped, never invented.
    public static func decodeMagnitudes(from frames: [Whoop4Frame]) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(frames.count * sampleCount)
        for frame in frames {
            if let magnitudes = decodeAccelMagnitudes(from: frame) {
                result.append(contentsOf: magnitudes)
            }
        }
        return result
    }

    private static func readUInt16LE(_ data: Data, at index: Int) -> UInt16 {
        UInt16(data[index]) | (UInt16(data[index + 1]) << 8)
    }
}

public struct Whoop4StepResult: Equatable, Sendable {
    public let totalSteps: Int
    /// Steps keyed by `Int(timestamp / 60)`, in minutes since 1970.
    public let stepsByMinute: [Int: Int]

    public init(totalSteps: Int, stepsByMinute: [Int: Int]) {
        self.totalSteps = totalSteps
        self.stepsByMinute = stepsByMinute
    }

    public var isEmpty: Bool { totalSteps == 0 }
}

/// Pure step counter working on WHOOP 4.0 100 Hz accelerometer magnitudes.
///
/// Pipeline: 3-axis norm → 1.0 s moving average removed (gravity) → 0.17 s moving average
/// (low-pass ~3 Hz) → local peaks above the threshold with a 35-sample refractory period.
/// Peaks only count when they form a run of at least `minimumConsecutivePeaks` consecutive
/// peaks spaced like a walk (350...1300 ms), so an isolated wrist gesture counts nothing.
///
/// Streaming keeps a 1.5 s overlap of raw samples, so a packet boundary loses no step and a
/// stream gives the same result as the batch call on the same samples.
public struct Whoop4StepCounter: Sendable {
    private struct Peak: Sendable {
        let index: Int
        let timestamp: TimeInterval
    }

    private var thresholdValue: Double
    private var minimumRunPeaks: Int

    /// Threshold in g, clamped to `0.03...0.25`.
    public var thresholdG: Double {
        get { thresholdValue }
        set { thresholdValue = Whoop4StepConfig.clampedThreshold(newValue) }
    }

    /// Minimum number of consecutive plausible peaks for them to count (>= 1).
    public var minimumConsecutivePeaks: Int {
        get { minimumRunPeaks }
        set { minimumRunPeaks = max(1, newValue) }
    }

    public private(set) var stepsByMinute: [Int: Int] = [:]
    public private(set) var totalSteps: Int = 0

    // Streaming state.
    private var rawTail: [Double] = []
    private var tailTimes: [Double] = []
    private var totalSamples = 0
    private var finalizedThrough = 0
    private var lastAcceptedPeak: Peak?
    private var currentRun: [Peak] = []
    private var committedRunPeaks: Int = 0

    public init(
        thresholdG: Double = Whoop4StepConfig.defaultThresholdG,
        minimumConsecutivePeaks: Int = Whoop4StepConfig.defaultMinimumConsecutivePeaks
    ) {
        self.thresholdValue = Whoop4StepConfig.clampedThreshold(thresholdG)
        self.minimumRunPeaks = max(1, minimumConsecutivePeaks)
    }

    public mutating func reset() {
        stepsByMinute.removeAll()
        totalSteps = 0
        rawTail.removeAll()
        tailTimes.removeAll()
        totalSamples = 0
        finalizedThrough = 0
        lastAcceptedPeak = nil
        currentRun.removeAll()
    }

    /// Adds one 100 Hz block starting at `startTimestamp` (seconds since 1970).
    public mutating func ingest(magnitudes: [Double], at startTimestamp: TimeInterval) {
        guard !magnitudes.isEmpty else { return }
        let previousTotal = totalSamples
        let newCount = magnitudes.count
        let contextCount = rawTail.count
        let tailStart = previousTotal - contextCount

        var rawAll = rawTail
        rawAll.append(contentsOf: magnitudes)
        var timesAll = tailTimes
        timesAll.reserveCapacity(contextCount + newCount)
        for offset in 0..<newCount {
            timesAll.append(startTimestamp + Double(offset) / Whoop4StepConfig.sampleRateHz)
        }

        // Keep the overlap for the next block.
        rawTail.append(contentsOf: magnitudes)
        tailTimes.append(contentsOf: timesAll.suffix(newCount))
        if rawTail.count > Whoop4StepConfig.overlapSamples {
            let drop = rawTail.count - Whoop4StepConfig.overlapSamples
            rawTail.removeFirst(drop)
            tailTimes.removeFirst(drop)
        }
        totalSamples += newCount

        let filtered = Self.filtered(rawAll)
        // The last sample stays pending until a right neighbour arrives (or `finish`).
        let finalizeEnd = max(finalizedThrough, totalSamples - 1)
        if finalizedThrough < finalizeEnd {
            detectPeaks(
                filtered: filtered,
                times: timesAll,
                tailStart: tailStart,
                from: finalizedThrough,
                to: finalizeEnd
            )
            finalizedThrough = finalizeEnd
        }

        if let lastPeak = currentRun.last, let newest = timesAll.last,
           newest - lastPeak.timestamp > Self.maxWalkIntervalSeconds + Self.epsilon {
            finalizeCurrentRun()
        }
    }

    /// Decodes a realtime raw frame and counts its samples. Returns false when the frame is not one.
    @discardableResult
    public mutating func ingest(frame: Whoop4Frame, at startTimestamp: TimeInterval) -> Bool {
        guard let magnitudes = Whoop4RawDataDecoder.decodeAccelMagnitudes(from: frame) else { return false }
        ingest(magnitudes: magnitudes, at: startTimestamp)
        return true
    }

    /// Flushes the pending sample and the open run of peaks, and clears the raw overlap buffer
    /// so a later stream resume starts without mixing samples across a BLE gap.
    public mutating func finish() {
        if finalizedThrough < totalSamples {
            let tailStart = totalSamples - rawTail.count
            let filtered = Self.filtered(rawTail)
            detectPeaks(
                filtered: filtered,
                times: tailTimes,
                tailStart: tailStart,
                from: finalizedThrough,
                to: totalSamples
            )
            finalizedThrough = totalSamples
        }
        finalizeCurrentRun()
        rawTail.removeAll(keepingCapacity: true)
        tailTimes.removeAll(keepingCapacity: true)
        lastAcceptedPeak = nil
    }

    /// Steps per local day (`YYYY-MM-DD`), aggregated from the minute table.
    public func stepsByDay(timeZone: TimeZone = .current) -> [String: Int] {
        Self.stepsByDay(fromMinuteCounts: stepsByMinute, timeZone: timeZone)
    }

    public static func stepsByDay(fromMinuteCounts counts: [Int: Int], timeZone: TimeZone = .current) -> [String: Int] {
        var days: [String: Int] = [:]
        for (minute, steps) in counts where steps > 0 {
            let date = Date(timeIntervalSince1970: Double(minute) * 60.0)
            days[LocalDay.key(for: date, timeZone: timeZone), default: 0] += steps
        }
        return days
    }

    /// Batch count over recorded 100 Hz magnitudes: same algorithm as the streaming mode.
    public static func countSteps(
        in magnitudes100Hz: [Double],
        startTimestamp: TimeInterval = 0,
        thresholdG: Double = Whoop4StepConfig.defaultThresholdG,
        minimumConsecutivePeaks: Int = Whoop4StepConfig.defaultMinimumConsecutivePeaks
    ) -> Whoop4StepResult {
        var counter = Whoop4StepCounter(
            thresholdG: thresholdG,
            minimumConsecutivePeaks: minimumConsecutivePeaks
        )
        counter.ingest(magnitudes: magnitudes100Hz, at: startTimestamp)
        counter.finish()
        return Whoop4StepResult(totalSteps: counter.totalSteps, stepsByMinute: counter.stepsByMinute)
    }

    // MARK: - Pipeline

    private static let epsilon = 1e-9
    private static let minWalkIntervalSeconds = Double(Whoop4StepConfig.minPeakDistanceSamples) / Whoop4StepConfig.sampleRateHz
    private static let maxWalkIntervalSeconds = Double(Whoop4StepConfig.maxWalkIntervalSamples) / Whoop4StepConfig.sampleRateHz

    /// Causal moving averages. For any index with enough history, depends only on that sample and earlier ones.
    private static func filtered(_ raw: [Double]) -> [Double] {
        let gravityWindow = Whoop4StepConfig.gravityWindowSamples
        let smoothingWindow = Whoop4StepConfig.smoothingWindowSamples
        guard !raw.isEmpty else { return [] }

        var withoutGravity = [Double](repeating: 0, count: raw.count)
        var sum = 0.0
        for index in 0..<raw.count {
            sum += raw[index]
            if index >= gravityWindow { sum -= raw[index - gravityWindow] }
            let count = min(index + 1, gravityWindow)
            withoutGravity[index] = raw[index] - sum / Double(count)
        }

        var smoothed = [Double](repeating: 0, count: raw.count)
        var smoothSum = 0.0
        for index in 0..<raw.count {
            smoothSum += withoutGravity[index]
            if index >= smoothingWindow { smoothSum -= withoutGravity[index - smoothingWindow] }
            let count = min(index + 1, smoothingWindow)
            smoothed[index] = smoothSum / Double(count)
        }
        return smoothed
    }

    private mutating func detectPeaks(
        filtered: [Double],
        times: [Double],
        tailStart: Int,
        from: Int,
        to: Int
    ) {
        guard from < to else { return }
        for absolute in from..<to {
            let local = absolute - tailStart
            guard local >= 0, local < filtered.count else { continue }
            let value = filtered[local]
            guard value.isFinite, value > thresholdValue else { continue }
            if local > 0, value <= filtered[local - 1] { continue }
            if local + 1 < filtered.count, value < filtered[local + 1] { continue }

            let timestamp = times[local]
            if let last = lastAcceptedPeak,
               timestamp - last.timestamp < Self.minWalkIntervalSeconds - Self.epsilon {
                continue
            }

            let peak = Peak(index: absolute, timestamp: timestamp)
            lastAcceptedPeak = peak
            accept(peak)
        }
    }

    private mutating func accept(_ peak: Peak) {
        if let last = currentRun.last {
            let interval = peak.timestamp - last.timestamp
            if interval >= Self.minWalkIntervalSeconds - Self.epsilon,
               interval <= Self.maxWalkIntervalSeconds + Self.epsilon {
                currentRun.append(peak)
                if currentRun.count >= minimumRunPeaks {
                    commitPendingRunPeaks()
                }
                return
            }
            finalizeCurrentRun()
        }
        currentRun = [peak]
        committedRunPeaks = 0
        if currentRun.count >= minimumRunPeaks {
            commitPendingRunPeaks()
        }
    }

    private mutating func commitPendingRunPeaks() {
        guard currentRun.count >= minimumRunPeaks, committedRunPeaks < currentRun.count else { return }
        for index in committedRunPeaks..<currentRun.count {
            let peak = currentRun[index]
            let minute = Int(peak.timestamp / 60.0)
            stepsByMinute[minute, default: 0] += 1
            totalSteps += 1
        }
        committedRunPeaks = currentRun.count
    }

    private mutating func finalizeCurrentRun() {
        guard !currentRun.isEmpty else { return }
        if currentRun.count >= minimumRunPeaks {
            commitPendingRunPeaks()
        }
        currentRun.removeAll(keepingCapacity: true)
        committedRunPeaks = 0
    }
}

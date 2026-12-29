import Foundation
import Testing
@testable import NoopCore

@Suite("LiveWorkoutEngine & WHOOP 4.0 Haptics")
struct LiveWorkoutEngineTests {

    @Test("Whoop4Command.runHapticsPattern encodes valid cmd 79 frame with 5-byte payload")
    func hapticsCommandFrame() throws {
        let data = Whoop4Command.runHapticsPattern(patternId: 2, loops: 3, seq: 9)
        let frame = try #require(Whoop4Frame.validateAndParse(data))
        #expect(frame.packetType == 0x23)
        #expect(frame.seq == 9)
        #expect(frame.cmd == 79)
        #expect(Array(frame.payload) == [2, 3, 0, 0, 0])

        let stopData = Whoop4Command.stopHaptics(seq: 10)
        let stopFrame = try #require(Whoop4Frame.validateAndParse(stopData))
        #expect(stopFrame.cmd == 122)
        #expect(Array(stopFrame.payload) == [0])
    }

    @Test("Fixed mode arms above threshold+15 and buzzes after 3s at or below threshold")
    func fixedModeRestRecoveryBuzz() {
        var monitor = RestRecoveryMonitor(
            isEnabled: true,
            mode: .fixed,
            fixedThresholdBpm: 110,
            restingHR: 60,
            maxHR: 190
        )
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)

        // Below arming (125 bpm): stays waiting.
        #expect(monitor.ingest(bpm: 118, at: t0) == nil)
        #expect(monitor.phase == .waitingForSet)

        // Set peak at 148 bpm -> arms.
        #expect(monitor.ingest(bpm: 148, at: t0.addingTimeInterval(5)) == nil)
        if case .inSet(let peak, _) = monitor.phase {
            #expect(peak == 148)
        } else {
            Issue.record("Expected inSet phase")
        }

        // Drops by >= 5 bpm -> recovering.
        #expect(monitor.ingest(bpm: 136, at: t0.addingTimeInterval(15)) == nil)
        if case .recovering = monitor.phase {
        } else {
            Issue.record("Expected recovering phase")
        }

        // Drops to 108 bpm -> needs 3 consecutive seconds at/below 110.
        #expect(monitor.ingest(bpm: 108, at: t0.addingTimeInterval(35)) == nil)
        #expect(monitor.ingest(bpm: 109, at: t0.addingTimeInterval(37)) == nil)
        let reason = monitor.ingest(bpm: 107, at: t0.addingTimeInterval(38.5))
        #expect(reason == .targetReached(targetBpm: 110))
        #expect(monitor.buzzCount == 0) // Not counted until BLE actually delivers the buzz.
        monitor.recordBuzzDelivered(at: t0.addingTimeInterval(38.5))
        #expect(monitor.buzzCount == 1)

        // Re-arms on next set after >= 10 s.
        #expect(monitor.ingest(bpm: 142, at: t0.addingTimeInterval(55)) == nil)
        if case .inSet(let peak, _) = monitor.phase {
            #expect(peak == 142)
        } else {
            Issue.record("Expected re-armed inSet phase")
        }
    }

    @Test("Adaptive mode uses Karvonen baseline and detects late-session recovery plateau")
    func adaptiveModePlateauAndDrift() {
        var monitor = RestRecoveryMonitor(
            isEnabled: true,
            mode: .adaptive,
            restingHR: 58,
            maxHR: 190
        )
        // Karvonen base = 58 + 0.35 * 132 = 104.2 bpm.
        #expect(abs(monitor.karvonenBaselineBpm - 104.2) < 0.2)

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        // Heavy squat peak at 166 bpm.
        #expect(monitor.ingest(bpm: 166, at: t0) == nil)
        // Rest begins at t+10s.
        #expect(monitor.ingest(bpm: 152, at: t0.addingTimeInterval(10)) == nil)

        // Late-session fatigue: HR settles around 120 bpm (above 112 target, but 46 bpm below peak).
        var fired: RestRecoveryReason?
        for sec in stride(from: 20, through: 75, by: 5) {
            let bpm = sec < 50 ? 140.0 - Double(sec - 20) * 0.6 : 120.0 + Double((sec / 5) % 2)
            if let r = monitor.ingest(bpm: bpm, at: t0.addingTimeInterval(Double(sec))) {
                fired = r
                break
            }
        }
        #expect(fired == .plateauReached(bpm: 120) || fired == .plateauReached(bpm: 121))
        #expect(monitor.adaptiveDriftOffset > 0)
        #expect(monitor.adaptiveDriftOffset <= 10)
    }

    @Test("LiveWorkoutSessionState tracks HR stats, zones, strain, steps, and exports ManualSession")
    func liveWorkoutSessionLifecycle() {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        var session = LiveWorkoutSessionState(
            sport: .running,
            startedAt: start,
            startDayKey: "2026-12-28",
            userMaxHR: 200,
            userRestingHR: 60
        )

        // 10 samples at 150 bpm (75% HRmax -> Zone 3), 1 s apart.
        for i in 0..<10 {
            let reason = session.ingestHeartRate(150, at: start.addingTimeInterval(Double(i)))
            #expect(reason == nil) // Running does not fire strength rest cues.
        }
        session.workoutSteps = 240

        #expect(session.currentHR == 150)
        #expect(session.averageHR == 150)
        #expect(session.maxHR == 150)
        #expect(session.currentZone == 3)
        #expect(session.zoneSeconds[3] >= 9)
        #expect(session.liveStrain > 0)

        // Missing weight or missing age must return nil calories (never invent a value).
        #expect(session.estimatedKilocalories(at: start.addingTimeInterval(600), kilograms: nil, ageYears: 28, sex: .male) == nil)
        #expect(session.estimatedKilocalories(at: start.addingTimeInterval(600), kilograms: 75, ageYears: nil, sex: .male) == nil)
        let kcal = session.estimatedKilocalories(at: start.addingTimeInterval(600), kilograms: 75, ageYears: 28, sex: .male)
        #expect((kcal ?? 0) > 50)

        let manual = session.toManualSession(endedAt: start.addingTimeInterval(1200))
        #expect(manual.sportId == LiveWorkoutSport.running.rawValue)
        #expect(manual.date == "2026-12-28")
        #expect(manual.minutes == 20)
        #expect(manual.steps == 240)
    }

    @Test("Whoop4StepCounter emits steps live during continuous walking without waiting for a pause")
    func continuousWalkEmitsStepsLive() {
        var counter = Whoop4StepCounter(thresholdG: 0.08)
        let start = 1_700_000_000.0
        // 10 seconds of steady 1.8 Hz walking sinusoid (no pause!)
        let count = 10 * Whoop4StepConfig.samplesPerSecond
        let samples = (0..<count).map { i -> Double in
            1.0 + 0.25 * sin(2.0 * .pi * 1.8 * Double(i) / Whoop4StepConfig.sampleRateHz)
        }
        // Feed in 1-second chunks like live 100 Hz BLE frames; do NOT call finish().
        for sec in 0..<10 {
            let chunk = Array(samples[(sec * 100)..<((sec + 1) * 100)])
            counter.ingest(magnitudes: chunk, at: start + Double(sec))
        }
        #expect(counter.totalSteps >= 14)
    }

    @Test("Sleep scorer detects a brief 3-minute nocturnal awakening and produces multi-stage hypnogram")
    func sleepDetectsBriefAwakeningAndHypnogram() throws {
        var cal = Calendar(identifier: .gregorian)
        let tz = TimeZone(identifier: "Europe/Paris")!
        cal.timeZone = tz
        // 6.5h night from 2026-12-29 00:00 to 06:30, 1 sample every 10 s
        let nightStart = try #require(cal.date(from: DateComponents(year: 2026, month: 12, day: 29, hour: 0, minute: 0)))
        var samples: [BleSensorSample] = []
        for sec in stride(from: 0, to: Int(6.5 * 3600), by: 10) {
            let ts = Int64(nightStart.timeIntervalSince1970) + Int64(sec)
            let isAwake = (sec >= 3 * 3600 + 2400 && sec < 3 * 3600 + 2580) // 03:40..03:43 (3 min)
            let cyclePhase = Double(sec % 5400) / 5400.0
            let hr: Int
            if isAwake {
                hr = 102
            } else if cyclePhase < 0.35 {
                hr = 52 // calm deep
            } else if cyclePhase > 0.65 {
                hr = 57 + ((sec / 10) % 5) // REM-like fluctuation
            } else {
                hr = 55
            }
            samples.append(BleSensorSample(
                timestamp: ts,
                heartRate: hr,
                rrIntervalsMs: [1000],
                accelMagnitudeG: isAwake ? 1.15 : 1.0
            ))
        }

        let dataset = LocalBiometricScorer.buildDataset(
            from: samples,
            profile: WhoopProfile(userId: 1, email: "test@example.com", firstName: "Test", lastName: "User"),
            bodyMeasurement: WhoopBodyMeasurement(heightMeter: 1.78, weightKilogram: 78, maxHeartRate: 192),
            referenceDate: nightStart.addingTimeInterval(8 * 3600)
        )
        let sleep = try #require(dataset.sleeps.first?.score)
        #expect(sleep.stageSummary.totalAwakeTimeMilli >= 120_000)
        #expect(sleep.stageSummary.disturbanceCount >= 1)
        let segments = try #require(sleep.stages)
        #expect(segments.count >= 4)
        #expect(segments.contains(where: { $0.stage == .awake }))
        #expect(segments.contains(where: { $0.stage == .deep }))
        #expect(segments.contains(where: { $0.stage == .rem }))
    }

    @Test("SessionHistory keeps user strength session duration and sport over shorter auto-detected BLE bout")
    func sessionHistoryPreservesStrengthDuration() throws {
        let start = Date(timeIntervalSince1970: 1_798_524_000) // 07:00 Paris
        let manual = ManualSession(date: "2026-12-29", sportId: 45, start: start, minutes: 70, steps: 900)
        let bleStart = ISO8601DateFormatter().string(from: start.addingTimeInterval(25 * 60))
        let bleEnd = ISO8601DateFormatter().string(from: start.addingTimeInterval(57 * 60))
        let bleWorkout = WhoopWorkout(
            id: "ble-workout-2026-12-29-1",
            userId: 1,
            createdAt: bleEnd,
            updatedAt: bleEnd,
            start: bleStart,
            end: bleEnd,
            timezoneOffset: "+01:00",
            sportId: -1,
            sportName: "Activity",
            scoreState: .scored,
            score: nil
        )
        let entries = SessionHistory.entries(
            sessions: [manual],
            workouts: [(date: "2026-12-29", workout: bleWorkout)],
            merges: true,
            kilograms: { _ in 80 }
        )
        #expect(entries.count == 1)
        #expect(entries[0].sportId == 45)
        #expect(entries[0].minutes == 70)
    }

    @Test("LiveWorkoutSessionState.backdateStart moves startedAt earlier and folds historical HR")
    func backdateWorkoutStart() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_600)
        var state = LiveWorkoutSessionState(sport: .strength, startedAt: t0, startDayKey: "2026-12-29")
        let earlier = t0.addingTimeInterval(-600)
        let hist = (0..<5).map { i in
            BleSensorSample(timestamp: Int64(earlier.timeIntervalSince1970) + Int64(i * 5), heartRate: 135)
        }
        state.backdateStart(to: earlier, dayKey: "2026-12-29", historicalSamples: hist)
        #expect(state.startedAt == earlier)
        #expect(state.sampleCount == 5)
        #expect(state.maxHR == 135)
    }
}

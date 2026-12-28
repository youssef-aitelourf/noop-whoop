import Foundation
import NoopCore
import Observation

private struct PersistedStepCalibrationState: Codable, Sendable {
    var dayKey: String
    var strapStepsByMinute: [Int: Int]
    var pedometerTodaySteps: Int?
    var healthKitTodaySteps: Int?
    var mergedToday: MergedDaySteps?
    var sessions: [StepCalibrationSession]
    var sourcesByDay: [String: StepSource]?
}

/// Manages WHOOP 4.0 100 Hz step counting, per-minute iPhone/WHOOP step fusion for today,
/// and interactive step calibration walks.
@Observable
@MainActor
final class StepCalibrationStore {
    enum Phase: Equatable {
        case ready
        case running(startedAt: Date)
        case result(StepCalibrationSession)
    }

    static let thresholdDefaultsKey = "whoop4StepThresholdG"
    /// 60 minutes at 100 Hz = 360,000 Doubles (~2.88 MB).
    static let maxCalibrationSamples = 60 * 60 * Whoop4StepConfig.samplesPerSecond
    private static let maxStoredSessions = 50
    private static let maxStoredSourceDays = 90
    private static let recentMinutesRequeryWindow = 3
    private static let persistThrottleSeconds: TimeInterval = 15

    // MARK: Observable state

    private(set) var phase: Phase = .ready
    private(set) var thresholdG: Double
    private(set) var activeSessionThresholdG: Double
    private(set) var livePhoneSteps: Int = 0
    private(set) var liveStrapSteps: Int = 0
    private(set) var isFinishing: Bool = false
    private(set) var sessions: [StepCalibrationSession] = []
    private(set) var mergedToday = MergedDaySteps(total: 0, phoneSteps: 0, strapAddedSteps: 0, source: .none)
    private(set) var todayStrapSteps: Int = 0
    private(set) var lastImuReceivedAt: Date?

    var isCalibrating: Bool {
        if case .running = phase { true } else { false }
    }

    var hasTodayStrapSteps: Bool { todayStrapSteps > 0 }

    /// True when 100 Hz IMU packets arrived within the last few seconds.
    func isReceiving100Hz(at now: Date = Date()) -> Bool {
        guard let lastImuReceivedAt else { return false }
        return now.timeIntervalSince(lastImuReceivedAt) < 8
    }

    // MARK: Callbacks

    @ObservationIgnored var onRecordNote: ((String, [String: String]) -> Void)?
    @ObservationIgnored var onMergedTodayUpdated: ((String, MergedDaySteps) -> Void)?
    @ObservationIgnored var onCalibrationStateChanged: (() -> Void)?

    // MARK: Private state

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var isUnreadable = false
    @ObservationIgnored private var currentDayKey: String
    @ObservationIgnored private var dayCounter: Whoop4StepCounter
    @ObservationIgnored private var lastObservedCounterMinutes: [Int: Int] = [:]
    @ObservationIgnored private var lastObservedCounterTotal = 0
    @ObservationIgnored private var nextExpectedImuTimestamp: TimeInterval?

    @ObservationIgnored private var todayStrapByMinute: [Int: Int] = [:]
    @ObservationIgnored private var cachedPhoneByMinute: [Int: Int] = [:]
    @ObservationIgnored private var pedometerTodaySteps: Int?
    @ObservationIgnored private var healthKitTodaySteps: Int?
    @ObservationIgnored private var sourcesByDay: [String: StepSource] = [:]

    @ObservationIgnored private var activeSessionId: UUID?
    @ObservationIgnored private var sessionCounter = Whoop4StepCounter()
    @ObservationIgnored private var sessionMagnitudes: [Double] = []
    @ObservationIgnored private var sessionSamplesCappedAt: Date?
    @ObservationIgnored private let livePedometer = LivePedometerSession()

    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var pendingRefresh = false
    @ObservationIgnored private var isRefreshingMerge = false
    @ObservationIgnored private var lastSavedAt: Date = .distantPast

    init(
        folder: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent(),
        defaults: UserDefaults = .standard
    ) {
        self.fileURL = folder.appending(path: "step-calibration.json")
        let storedThreshold = (defaults.object(forKey: Self.thresholdDefaultsKey) as? Double)
            ?? Whoop4StepConfig.defaultThresholdG
        let clamped = Whoop4StepConfig.clampedThreshold(storedThreshold)
        self.thresholdG = clamped
        self.activeSessionThresholdG = clamped
        self.currentDayKey = LocalDay.today
        self.dayCounter = Whoop4StepCounter(thresholdG: clamped)
        reload()
    }

    func reload() {
        let read = StoredFile.read(at: fileURL) { data in
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PersistedStepCalibrationState.self, from: data)
        }
        isUnreadable = read.isUnreadable
        guard let saved = read.value else { return }

        sessions = saved.sessions
        sourcesByDay = saved.sourcesByDay ?? [:]
        let today = LocalDay.today
        currentDayKey = today
        if saved.dayKey == today {
            todayStrapByMinute = saved.strapStepsByMinute.filter { $0.value > 0 }
            todayStrapSteps = todayStrapByMinute.values.reduce(0, +)
            pedometerTodaySteps = saved.pedometerTodaySteps
            healthKitTodaySteps = saved.healthKitTodaySteps
            if let merged = saved.mergedToday {
                mergedToday = merged
            } else if todayStrapSteps > 0 || (pedometerTodaySteps ?? 0) > 0 {
                mergedToday = StepMerger.mergeDayTotal(
                    phoneDayTotal: pedometerTodaySteps ?? healthKitTodaySteps,
                    phoneByMinute: nil,
                    strapByMinute: todayStrapByMinute
                )
            }
        }
    }

    /// Reconciles today's baseline when `AppState` loads or restores `stepsByDay` before CoreMotion runs.
    func reconcileRestoredTodaySteps(_ storedSteps: Int?, forDay dayKey: String) {
        rollOverDayIfNeeded(today: dayKey)
        guard let storedSteps, storedSteps > 0 else { return }
        let knownStrapAdded = mergedToday.strapAddedSteps
        let impliedPhone = max(0, storedSteps - knownStrapAdded)
        if impliedPhone > (pedometerTodaySteps ?? 0) && impliedPhone > (healthKitTodaySteps ?? 0) {
            healthKitTodaySteps = impliedPhone
            updateConservativeMerge()
        }
    }

    // MARK: Provenance

    func stepSource(on date: String, hasStoredSteps: Bool) -> StepSource {
        if date == currentDayKey, mergedToday.source != .none, hasStoredSteps {
            return mergedToday.source
        }
        if let saved = sourcesByDay[date], saved != .none, hasStoredSteps {
            return saved
        }
        return hasStoredSteps ? .phone : .none
    }

    // MARK: 100 Hz IMU Ingestion

    func ingestImu(magnitudes: [Double], at receivedAt: Date) {
        guard !magnitudes.isEmpty else { return }
        let today = LocalDay.key(for: receivedAt)
        rollOverDayIfNeeded(today: today)

        let duration = Double(magnitudes.count) / Whoop4StepConfig.sampleRateHz
        let approxStart = receivedAt.timeIntervalSince1970 - duration
        var absorbedAny = false
        let startTimestamp: TimeInterval
        if let expected = nextExpectedImuTimestamp, abs(approxStart - expected) <= 2.5 {
            startTimestamp = expected
        } else {
            if nextExpectedImuTimestamp != nil {
                dayCounter.finish()
                absorbedAny = absorbDayCounterDeltas()
            }
            startTimestamp = max(approxStart, nextExpectedImuTimestamp ?? 0)
        }
        nextExpectedImuTimestamp = startTimestamp + duration
        lastImuReceivedAt = receivedAt

        dayCounter.ingest(magnitudes: magnitudes, at: startTimestamp)
        if absorbDayCounterDeltas() || absorbedAny {
            saveThrottled(at: receivedAt)
            scheduleTodayMergeRefresh()
        }

        if case .running = phase, !isFinishing, sessionMagnitudes.count < Self.maxCalibrationSamples {
            let remaining = Self.maxCalibrationSamples - sessionMagnitudes.count
            let slice = magnitudes.count <= remaining ? magnitudes : Array(magnitudes.prefix(remaining))
            let sessionTimestamp = Double(sessionMagnitudes.count) / Whoop4StepConfig.sampleRateHz
            sessionMagnitudes.append(contentsOf: slice)
            sessionCounter.ingest(magnitudes: slice, at: sessionTimestamp)
            liveStrapSteps = sessionCounter.totalSteps
            if sessionMagnitudes.count >= Self.maxCalibrationSamples, sessionSamplesCappedAt == nil {
                sessionSamplesCappedAt = receivedAt
            }
        }
    }

    // MARK: Today iPhone + WHOOP Fusion

    func notePedometerTodaySteps(_ steps: Int?, forDay dayKey: String) {
        rollOverDayIfNeeded(today: dayKey)
        if let steps, steps > 0 {
            pedometerTodaySteps = max(pedometerTodaySteps ?? 0, steps)
        }
        updateConservativeMerge()
    }

    func noteHealthKitTodaySteps(_ steps: Int?, forDay dayKey: String) {
        rollOverDayIfNeeded(today: dayKey)
        if let steps, steps > 0 {
            healthKitTodaySteps = max(healthKitTodaySteps ?? 0, steps)
        }
        updateConservativeMerge()
    }

    /// Synchronous merge using already-queried minute data (never guesses unqueried minutes when CoreMotion is authorized).
    func resolvedTodaySteps(fallbackStored: Int?) -> MergedDaySteps {
        rollOverDayIfNeeded(today: LocalDay.today)
        if mergedToday.total > 0 {
            return mergedToday
        }
        if let fallbackStored, fallbackStored > 0 {
            return MergedDaySteps(total: fallbackStored, phoneSteps: fallbackStored, strapAddedSteps: 0, source: .phone)
        }
        return mergedToday
    }

    /// Flushes any pending step peak in the live 100 Hz day counter before reading `todayStrapSteps`.
    func flushDayCounter() {
        dayCounter.finish()
        if absorbDayCounterDeltas() {
            updateConservativeMerge()
            saveNow()
        }
    }

    func scheduleTodayMergeRefresh(immediate: Bool = false) {
        if immediate {
            refreshTask?.cancel()
            refreshTask = nil
        } else if refreshTask != nil {
            // Throttle instead of cancelling forever while continuous 100 Hz frames arrive.
            return
        }
        refreshTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .seconds(4))
            }
            guard !Task.isCancelled, let self else { return }
            self.refreshTask = nil
            await self.refreshTodayMerge()
        }
    }

    func refreshTodayMerge() async {
        if isRefreshingMerge {
            pendingRefresh = true
            return
        }
        isRefreshingMerge = true
        defer {
            isRefreshingMerge = false
            if pendingRefresh {
                pendingRefresh = false
                scheduleTodayMergeRefresh()
            }
        }

        let today = LocalDay.today
        rollOverDayIfNeeded(today: today)
        let activeStrapMinutes = todayStrapByMinute.filter { $0.value > 0 }.map(\.key)

        if StepCounter.isAuthorized {
            if let freshPedToday = try? await StepCounter.steps(until: Date()), freshPedToday > 0 {
                pedometerTodaySteps = max(pedometerTodaySteps ?? 0, freshPedToday)
            }
            if !activeStrapMinutes.isEmpty {
                let currentMinute = Int(Date().timeIntervalSince1970 / 60.0)
                let minutesToQuery = activeStrapMinutes.filter { minute in
                    cachedPhoneByMinute[minute] == nil || minute >= currentMinute - Self.recentMinutesRequeryWindow
                }
                if !minutesToQuery.isEmpty {
                    let queried = await StepCounter.stepsByMinute(forMinutes: minutesToQuery)
                    // Only cache minutes Core Motion actually answered; failed minutes stay nil
                    // (unverified) and will be retried instead of being misread as 0 iPhone steps.
                    for (minute, count) in queried {
                        cachedPhoneByMinute[minute] = count
                    }
                }
            }
        }

        guard LocalDay.today == today else { return }
        let previous = mergedToday
        updateConservativeMerge()
        if mergedToday != previous {
            saveNow()
        }
        if mergedToday.total > 0 {
            onMergedTodayUpdated?(today, mergedToday)
        }
    }

    private func updateConservativeMerge() {
        let pedTotal = pedometerTodaySteps ?? 0
        let hkTotal = healthKitTodaySteps ?? 0
        let phoneTotal = max(pedTotal, hkTotal)

        let merged: MergedDaySteps
        if StepCounter.isAuthorized {
            // Only WHOOP minutes already confirmed against CMPedometer are eligible to add steps.
            let verifiedStrapMinutes = todayStrapByMinute.filter { cachedPhoneByMinute[$0.key] != nil }
            if !verifiedStrapMinutes.isEmpty {
                var effectivePhoneByMinute: [Int: Int] = [:]
                var sumOnVerified = 0
                for minute in verifiedStrapMinutes.keys {
                    let count = max(0, cachedPhoneByMinute[minute] ?? 0)
                    effectivePhoneByMinute[minute] = count
                    sumOnVerified += count
                }
                let remainingPhone = max(0, pedTotal - sumOnVerified)
                if remainingPhone > 0 {
                    effectivePhoneByMinute[-1] = remainingPhone
                }
                let pedMerged = StepMerger.mergeMinutes(
                    phoneByMinute: effectivePhoneByMinute,
                    strapByMinute: verifiedStrapMinutes
                )
                // If another HealthKit device (e.g. Apple Watch) recorded a higher daily total without
                // CMPedometer minute detail, never undercount it and never double-add WHOOP onto it.
                if hkTotal > pedMerged.total {
                    merged = MergedDaySteps(total: hkTotal, phoneSteps: hkTotal, strapAddedSteps: 0, source: .phone)
                } else {
                    merged = pedMerged
                }
            } else {
                merged = StepMerger.mergeDayTotal(
                    phoneDayTotal: phoneTotal > 0 ? phoneTotal : nil,
                    phoneByMinute: nil,
                    strapByMinute: [:]
                )
            }
        } else {
            merged = StepMerger.mergeDayTotal(
                phoneDayTotal: phoneTotal > 0 ? phoneTotal : nil,
                phoneByMinute: nil,
                strapByMinute: todayStrapByMinute
            )
        }

        mergedToday = merged
        if merged.source != .none {
            sourcesByDay[currentDayKey] = merged.source
            pruneOldSources()
        }
    }

    // MARK: Calibration Lifecycle

    func startCalibration() {
        guard !isCalibrating else { return }
        let now = Date()
        let sessionId = UUID()
        activeSessionId = sessionId
        activeSessionThresholdG = thresholdG
        sessionCounter = Whoop4StepCounter(thresholdG: thresholdG)
        sessionMagnitudes.removeAll(keepingCapacity: false)
        sessionMagnitudes.reserveCapacity(5 * 60 * Whoop4StepConfig.samplesPerSecond)
        sessionSamplesCappedAt = nil
        livePhoneSteps = 0
        liveStrapSteps = 0
        isFinishing = false
        phase = .running(startedAt: now)

        onCalibrationStateChanged?()
        livePedometer.start(from: now) { [weak self] steps in
            self?.livePhoneSteps = steps
        }
        onRecordNote?("step-calibration-start", [
            "sessionId": sessionId.uuidString,
            "startedAt": Self.isoFormatter.string(from: now),
            "thresholdG": Self.dotDecimal(thresholdG, places: 3),
        ])
    }

    @discardableResult
    func finishCalibration() async -> StepCalibrationSession? {
        guard case .running(let startedAt) = phase, !isFinishing else { return nil }
        isFinishing = true
        defer { isFinishing = false }

        livePedometer.stop()
        let endedAt = max(startedAt, sessionSamplesCappedAt ?? Date())
        // Freeze the WHOOP 100 Hz samples BEFORE awaiting Core Motion so both sources cover
        // the exact same [startedAt, endedAt] window.
        let magnitudes = sessionMagnitudes
        let usedThreshold = activeSessionThresholdG
        sessionMagnitudes.removeAll(keepingCapacity: false)

        let queriedPhoneSteps = await StepCounter.steps(from: startedAt, to: endedAt)
        let phoneSteps = queriedPhoneSteps > 0 ? queriedPhoneSteps : livePhoneSteps

        let strapSteps = magnitudes.isEmpty
            ? 0
            : Whoop4StepCounter.countSteps(in: magnitudes, thresholdG: usedThreshold).totalSteps
        let recommendedG = StepCalibration.recommendThreshold(
            for: magnitudes,
            referencePhoneSteps: phoneSteps,
            currentThresholdG: usedThreshold
        )

        let session = StepCalibrationSession(
            id: activeSessionId ?? UUID(),
            startedAt: startedAt,
            endedAt: endedAt,
            phoneSteps: phoneSteps,
            strapSteps: strapSteps,
            thresholdUsedG: usedThreshold,
            recommendedThresholdG: recommendedG
        )

        let recordedSamples = magnitudes.count
        sessionCounter.reset()
        activeSessionId = nil
        sessionSamplesCappedAt = nil

        sessions.append(session)
        if sessions.count > Self.maxStoredSessions {
            sessions.removeFirst(sessions.count - Self.maxStoredSessions)
        }
        phase = .result(session)
        saveNow()

        onRecordNote?("step-calibration-end", [
            "sessionId": session.id.uuidString,
            "startedAt": Self.isoFormatter.string(from: session.startedAt),
            "endedAt": Self.isoFormatter.string(from: session.endedAt),
            "samples": String(recordedSamples),
            "phoneSteps": String(session.phoneSteps),
            "strapSteps": String(session.strapSteps),
            "thresholdG": Self.dotDecimal(session.thresholdUsedG, places: 3),
            "recommendedG": session.recommendedThresholdG.map { Self.dotDecimal($0, places: 3) } ?? "",
        ])
        onCalibrationStateChanged?()
        scheduleTodayMergeRefresh(immediate: true)
        return session
    }

    func applyThreshold(_ value: Double, defaults: UserDefaults = .standard) {
        let clamped = Whoop4StepConfig.clampedThreshold(value)
        thresholdG = clamped
        dayCounter.thresholdG = clamped
        defaults.set(clamped, forKey: Self.thresholdDefaultsKey)
        if case .result = phase {
            phase = .ready
        }
        saveNow()
    }

    func keepCurrentThreshold() {
        if case .result = phase {
            phase = .ready
        }
    }

    // MARK: Internals & Persistence

    @discardableResult
    private func absorbDayCounterDeltas() -> Bool {
        guard dayCounter.totalSteps != lastObservedCounterTotal else { return false }
        var addedAny = false
        for (minute, count) in dayCounter.stepsByMinute {
            let delta = count - (lastObservedCounterMinutes[minute] ?? 0)
            guard delta > 0 else { continue }
            let minuteDay = LocalDay.key(for: Date(timeIntervalSince1970: Double(minute) * 60.0))
            if minuteDay == currentDayKey {
                todayStrapByMinute[minute, default: 0] += delta
                addedAny = true
            }
        }
        lastObservedCounterMinutes = dayCounter.stepsByMinute
        lastObservedCounterTotal = dayCounter.totalSteps
        if addedAny {
            todayStrapSteps = todayStrapByMinute.values.reduce(0, +)
        }
        return addedAny
    }

    private func rollOverDayIfNeeded(today: String) {
        guard today != currentDayKey else { return }
        dayCounter.finish()
        _ = absorbDayCounterDeltas()
        if mergedToday.source != .none {
            sourcesByDay[currentDayKey] = mergedToday.source
        }
        pruneOldSources()

        currentDayKey = today
        todayStrapByMinute = [:]
        todayStrapSteps = 0
        cachedPhoneByMinute = [:]
        pedometerTodaySteps = nil
        healthKitTodaySteps = nil
        mergedToday = MergedDaySteps(total: 0, phoneSteps: 0, strapAddedSteps: 0, source: .none)
        dayCounter = Whoop4StepCounter(thresholdG: thresholdG)
        lastObservedCounterMinutes = [:]
        lastObservedCounterTotal = 0
        nextExpectedImuTimestamp = nil
        saveNow()
    }

    private func pruneOldSources() {
        guard sourcesByDay.count > Self.maxStoredSourceDays else { return }
        let keptKeys = Set(sourcesByDay.keys.sorted().suffix(Self.maxStoredSourceDays))
        sourcesByDay = sourcesByDay.filter { keptKeys.contains($0.key) }
    }

    private func saveThrottled(at now: Date) {
        guard now.timeIntervalSince(lastSavedAt) >= Self.persistThrottleSeconds else { return }
        saveNow()
    }

    private func saveNow() {
        guard !isUnreadable else { return }
        let state = PersistedStepCalibrationState(
            dayKey: currentDayKey,
            strapStepsByMinute: todayStrapByMinute,
            pedometerTodaySteps: pedometerTodaySteps,
            healthKitTodaySteps: healthKitTodaySteps,
            mergedToday: mergedToday,
            sessions: sessions,
            sourcesByDay: sourcesByDay
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(state) else { return }
        let directory = fileURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: directory.path) {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        lastSavedAt = Date()
    }

    private nonisolated static var isoFormatter: ISO8601DateFormatter { ISO8601DateFormatter() }

    private nonisolated static func dotDecimal(_ value: Double, places: Int) -> String {
        String(format: "%.\(places)f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

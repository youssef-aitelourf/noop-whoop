import Foundation
import NoopCore
import Observation

private struct PersistedStrapAlarms: Codable, Equatable, Sendable {
    var alarms: [StrapAlarm]
    var armedAlarmId: UUID?
    var armedFireDate: Date?
}

/// Manages multiple WHOOP 4.0 wrist alarms and automatically arms the single earliest upcoming
/// occurrence onto the strap's firmware alarm slot.
@Observable
@MainActor
final class StrapAlarmStore {
    enum StrapSyncState: Equatable {
        case none
        case armed(alarm: StrapAlarm, fireDate: Date)
        case pendingConnection(alarm: StrapAlarm, fireDate: Date)
    }

    private(set) var alarms: [StrapAlarm] = []
    private(set) var syncState: StrapSyncState = .none

    @ObservationIgnored var onSetStrapAlarm: ((Date) -> Bool)?
    @ObservationIgnored var onDisableStrapAlarm: (() -> Bool)?

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var armedAlarmId: UUID?
    @ObservationIgnored private var armedFireDate: Date?
    @ObservationIgnored private var lastSentEpoch: Int64?
    @ObservationIgnored private var lastPersistedState: PersistedStrapAlarms?
    @ObservationIgnored private var lastRetryAt: Date = .distantPast
    @ObservationIgnored private var lastTimeZoneId: String = TimeZone.current.identifier

    init(folder: URL = NoopPersistence.shared.fileURL.deletingLastPathComponent()) {
        self.fileURL = folder.appending(path: "strap-alarms.json")
        reload()
    }

    func reload() {
        let read = StoredFile.read(at: fileURL) { data in
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return try decoder.decode(PersistedStrapAlarms.self, from: data)
        }
        guard let saved = read.value else { return }
        alarms = Self.sorted(saved.alarms)
        armedAlarmId = saved.armedAlarmId
        armedFireDate = saved.armedFireDate
        lastPersistedState = saved
        refreshSyncState(strapConnected: false, now: Date())
    }

    func save(_ alarm: StrapAlarm, strapConnected: Bool) {
        var next = alarms.filter { $0.id != alarm.id }
        next.append(alarm)
        alarms = Self.sorted(next)
        syncToStrap(strapConnected: strapConnected, force: true)
    }

    func toggle(id: UUID, strapConnected: Bool) {
        guard let idx = alarms.firstIndex(where: { $0.id == id }) else { return }
        alarms[idx].isEnabled.toggle()
        syncToStrap(strapConnected: strapConnected, force: true)
    }

    func delete(id: UUID, strapConnected: Bool) {
        alarms.removeAll { $0.id == id }
        syncToStrap(strapConnected: strapConnected, force: true)
    }

    /// Called on live BLE ticks (even in background) so multiple alarms in the same day
    /// automatically roll forward to the next alarm seconds after the previous one fires,
    /// and timezone changes re-arm the strap for the new local wall-clock time.
    func handleRealtimeTick(strapConnected: Bool, now: Date = Date()) {
        guard strapConnected else { return }
        let currentTZ = TimeZone.current.identifier
        if currentTZ != lastTimeZoneId {
            lastTimeZoneId = currentTZ
            syncToStrap(strapConnected: true, force: true, now: now)
            return
        }
        if let fire = armedFireDate, now >= fire.addingTimeInterval(2) {
            syncToStrap(strapConnected: true, force: true, now: now)
            return
        }
        if case .pendingConnection = syncState, now.timeIntervalSince(lastRetryAt) >= 30 {
            lastRetryAt = now
            syncToStrap(strapConnected: true, force: true, now: now)
        }
    }

    func syncToStrap(strapConnected: Bool, force: Bool = false, now: Date = Date()) {
        lastTimeZoneId = TimeZone.current.identifier
        let cleaned = StrapAlarmSchedule.disablingElapsedOneShot(
            in: alarms,
            armedAlarmId: armedAlarmId,
            armedFireDate: armedFireDate,
            now: now
        )
        if cleaned != alarms {
            alarms = Self.sorted(cleaned)
            armedAlarmId = nil
            armedFireDate = nil
            lastSentEpoch = nil
        }

        guard let next = StrapAlarmSchedule.nextScheduled(from: alarms, after: now) else {
            let hadArmed = armedFireDate != nil || lastSentEpoch != nil
            armedAlarmId = nil
            armedFireDate = nil
            if strapConnected && (force || hadArmed) {
                if onDisableStrapAlarm?() == true {
                    lastSentEpoch = nil
                }
            }
            syncState = .none
            persistIfChanged()
            return
        }

        let targetEpoch = Int64(next.fireDate.timeIntervalSince1970)
        if strapConnected {
            let needsSend = force || lastSentEpoch != targetEpoch || armedAlarmId != next.alarm.id
            if needsSend {
                if onSetStrapAlarm?(next.fireDate) == true {
                    lastSentEpoch = targetEpoch
                    armedAlarmId = next.alarm.id
                    armedFireDate = next.fireDate
                    syncState = .armed(alarm: next.alarm, fireDate: next.fireDate)
                } else {
                    syncState = .pendingConnection(alarm: next.alarm, fireDate: next.fireDate)
                }
            } else {
                syncState = .armed(alarm: next.alarm, fireDate: next.fireDate)
            }
        } else {
            // Do NOT mark armedAlarmId/armedFireDate while offline: an un-armed one-shot must not
            // be auto-disabled as if it had rung on the strap.
            syncState = .pendingConnection(alarm: next.alarm, fireDate: next.fireDate)
        }
        persistIfChanged()
    }

    private func refreshSyncState(strapConnected: Bool, now: Date) {
        guard let next = StrapAlarmSchedule.nextScheduled(from: alarms, after: now) else {
            syncState = .none
            return
        }
        if strapConnected, lastSentEpoch == Int64(next.fireDate.timeIntervalSince1970) {
            syncState = .armed(alarm: next.alarm, fireDate: next.fireDate)
        } else {
            syncState = .pendingConnection(alarm: next.alarm, fireDate: next.fireDate)
        }
    }

    private func persistIfChanged() {
        let state = PersistedStrapAlarms(
            alarms: alarms,
            armedAlarmId: armedAlarmId,
            armedFireDate: armedFireDate
        )
        guard state != lastPersistedState else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        if (try? data.write(to: fileURL, options: .atomic)) != nil {
            lastPersistedState = state
        }
    }

    private static func sorted(_ list: [StrapAlarm]) -> [StrapAlarm] {
        list.sorted { lhs, rhs in
            if lhs.hour != rhs.hour { return lhs.hour < rhs.hour }
            if lhs.minute != rhs.minute { return lhs.minute < rhs.minute }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}
